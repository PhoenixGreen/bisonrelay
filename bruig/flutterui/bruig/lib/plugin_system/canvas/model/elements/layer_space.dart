import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart'
    show Keyframe;
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';

// layer_space.dart is where a picture's layers are: a place in layer units
// and the rectangle it is in a frame, a layer under a press, the box round
// everything drawn, and the layers kept where they were on the page as the
// frame is moved or sized.

/// layerRect is where [place], in layer units, is in a frame drawn at
/// [inner], before any turn; layerPlace is the reverse.
Rect layerRect(Rect inner, Rect place) => Rect.fromLTWH(
      inner.left + place.left / layerUnits * inner.width,
      inner.top + place.top / layerUnits * inner.height,
      place.width / layerUnits * inner.width,
      place.height / layerUnits * inner.height,
    );

Rect layerPlace(Rect inner, Rect rect) {
  var w = inner.width == 0 ? 1 : inner.width;
  var h = inner.height == 0 ? 1 : inner.height;
  return Rect.fromLTWH(
    (rect.left - inner.left) / w * layerUnits,
    (rect.top - inner.top) / h * layerUnits,
    rect.width / w * layerUnits,
    rect.height / h * layerUnits,
  );
}

/// placeFor is where a [picture]-shaped picture added to a frame at
/// [inner] goes: inside the middle two thirds, whole, covering little.
Rect placeFor(Rect inner, Size picture) => layerPlace(
    inner,
    fittedToPicture(
        Rect.fromCenter(
            center: inner.center,
            width: inner.width * 2 / 3,
            height: inner.height * 2 / 3),
        picture,
        BoxHolds.inside));

/// LayerSpace maps between the canvas and a picture layer of an element:
/// the element laid on the page where it is drawn ([place], its box [box]),
/// then the layer's turn about its own middle. On the stage the place is the
/// painter's on the frame shown, so a layer's handles, a press on it and a
/// brush on it land where it is drawn however the frame moves, turns, sizes
/// or squashes the picture; with no frame, [LayerSpace.atRest].
class LayerSpace {
  final Rect inner;
  final Rect rect;

  /// place is where the element's box is laid on the page.
  final ElementPlace place;
  final double _layerTurn;

  LayerSpace(ImageElement e, ImageLayer layer, this.place, Rect box)
      : inner = e.box.inner(box),
        rect = layerRect(e.box.inner(box), layer.place),
        _layerTurn = layer.turn * math.pi / 180;

  /// atRest is [e]'s layer [layer] where the element rests, turned and
  /// slanted as it rests: what asks with no frame (the model, the masks
  /// worked out off the stage).
  LayerSpace.atRest(ImageElement e, ImageLayer layer)
      : this(e, layer, e.placedBy(Keyframe.rest), e.bounds);

  static Offset _turned(Offset p, Offset about, double a) {
    var d = p - about;
    var c = math.cos(a), s = math.sin(a);
    return about + Offset(d.dx * c - d.dy * s, d.dx * s + d.dy * c);
  }

  /// toFrame and fromFrame map canvas points to and from the element's
  /// unturned space ([inner], [rect]); toLayer and fromLayer the layer's.
  /// Where only its own turn and slant lay the box out, as it rests, they
  /// are worked about its middle by that turn and slant alone, so a picture
  /// at rest gives the very same numbers whichever way it is asked.
  Offset toFrame(Offset canvasPoint) => place.turnsAndSlantsOnly
      ? place.centre + place.frame.invert(canvasPoint - place.centre)
      : place.unplace(canvasPoint);

  Offset fromFrame(Offset p) => place.turnsAndSlantsOnly
      ? place.centre + place.frame.apply(p - place.centre)
      : place.place(p);

  Offset toLayer(Offset canvasPoint) =>
      _turned(toFrame(canvasPoint), rect.center, -_layerTurn);

  Offset fromLayer(Offset p) => fromFrame(_turned(p, rect.center, _layerTurn));

  /// corners are its four corners on the canvas, clockwise from top-left.
  List<Offset> get corners => [
        rect.topLeft,
        rect.topRight,
        rect.bottomRight,
        rect.bottomLeft
      ].map(fromLayer).toList();

  bool contains(Offset canvasPoint) => rect.contains(toLayer(canvasPoint));

  /// resized is the layer's frame rectangle with [handle] (see boxHandles)
  /// dragged to [canvasPoint], the opposite side staying put on the canvas
  /// though the layer is turned: resized in the layer's space, then its new
  /// middle carried to where the old turn puts it.
  Rect resized(
      Offset canvasPoint, int handle, Rect Function(Rect, int, Offset) resize) {
    var local = toLayer(canvasPoint);
    var next = resize(rect, handle, local);
    var centre = _turned(next.center, rect.center, _layerTurn);
    return Rect.fromCenter(
        center: centre, width: next.width, height: next.height);
  }

  /// turnTo is the turn, in degrees, pointing its top at [canvasPoint].
  double turnTo(Offset canvasPoint) {
    var p = toFrame(canvasPoint) - rect.center;
    return (math.atan2(p.dy, p.dx) + math.pi / 2) * 180 / math.pi;
  }
}

/// layerAt is [e]'s topmost shown picture layer under [canvasPoint], or
/// the base; layers [locked] marks are pressed through. The element's box
/// is [box] laid on the page by [place], where it is drawn (see LayerSpace);
/// without them, where it rests.
ImageLayer layerAt(ImageElement e, Offset canvasPoint,
    {bool Function(ImageLayer)? locked, ElementPlace? place, Rect? box}) {
  for (var layer in e.stack.reversed) {
    if (!layer.visible || layer.kind != LayerKind.picture) continue;
    if (locked?.call(layer) ?? layer.locked) continue;
    var space = place == null || box == null
        ? LayerSpace.atRest(e, layer)
        : LayerSpace(e, layer, place, box);
    if (space.contains(canvasPoint)) return layer;
  }
  return e.stack.firstWhere((l) => l.isBase);
}

/// withCrop is [e] with [next] as the crop of layer [layerId]'s picture
/// and its place trimmed to match, so what is left stays where it was
/// (ImageElement.croppedTo for the base, PictureLook.croppedTo in the frame
/// for a picture layer).
ImageElement withCrop(ImageElement e, String layerId, ImageCrop next) {
  var layer = e.layerById(layerId);
  if (layer == null) return e;
  if (layer.isBase) return e.croppedTo(next);
  var look = layer.look;
  if (look == null) return e;
  var inner = e.box.inner(e.bounds);
  return withLook(
      e,
      layerId,
      look.croppedTo(next,
          flipX: layer.flipX,
          flipY: layer.flipY,
          unit: Size(inner.width / layerUnits, inner.height / layerUnits)));
}

/// withPictureFile is [e] with layer [layerId] drawing the picture
/// [assetId] ("" for none), given its proportions where its [size] is known,
/// so it is neither squashed nor cut: the whole element's box fitted to it
/// for the base (fitToPicture), a picture layer's place keeping its width
/// (PictureLook.withPictureProportions).
ImageElement withPictureFile(
    ImageElement e, String layerId, String assetId, Size? size) {
  var look = lookOf(e, layerId);
  if (look == null) return e;
  var next = look.copyWith(assetId: assetId);
  if (size == null) return withLook(e, layerId, next);
  if (e.layerById(layerId)!.isBase) {
    return fitToPicture(withLook(e, layerId, next), next.shownOf(size));
  }
  return withLook(
      e, layerId, next.withPictureProportions(e.box.inner(e.bounds), size));
}

/// _maskInPlace is a [ImageLayer.framed] layer with its mask's marks
/// (fractions of the frame) moved back to where they were on the page.
ImageLayer _maskInPlace(
    ImageLayer l, Offset Function(Offset) at, double shorter) {
  if (!l.framed || l.mask.marks.isEmpty) return l;
  return l.copyWith(
      mask: l.mask.copyWith(marks: [
    for (var m in l.mask.marks)
      m.copyWith(
          points: [for (var p in m.points) at(p)], radius: m.radius * shorter),
  ]));
}

/// contentRectOf is the box round everything drawn in [e]'s layers, in a
/// frame at [inner]: the base picture, picture layers (turned) and paint
/// strokes as far as their dabs reach (strokeReach); not whole-frame layers
/// or effects. Null for nothing.
Rect? contentRectOf(ImageElement e, Rect inner) {
  Rect? all;
  void add(Rect r) => all = all == null ? r : all!.expandToInclude(r);
  var short = math.min(inner.width, inner.height);
  for (var l in e.stack) {
    switch (l.kind) {
      case LayerKind.base:
        // As far as its warp bends it.
        if (e.hasImage) add(warpBounds(e.warp, layerRect(inner, l.place)));
      case LayerKind.picture:
        if (!(l.look?.hasImage ?? false)) continue;
        var place = layerRect(inner, l.place);
        var r = warpBounds(l.look!.warp, place);
        if (l.turn == 0) {
          add(r);
          continue;
        }
        // Turned about its place's middle, as it is drawn.
        var t = l.turn * math.pi / 180;
        var c = place.center;
        Offset turned(Offset p) {
          var d = p - c;
          return c +
              Offset(d.dx * math.cos(t) - d.dy * math.sin(t),
                  d.dx * math.sin(t) + d.dy * math.cos(t));
        }

        var corners = [
          turned(r.topLeft),
          turned(r.topRight),
          turned(r.bottomLeft),
          turned(r.bottomRight)
        ];
        add(Rect.fromLTRB(
            corners.map((p) => p.dx).reduce(math.min),
            corners.map((p) => p.dy).reduce(math.min),
            corners.map((p) => p.dx).reduce(math.max),
            corners.map((p) => p.dy).reduce(math.max)));
      case LayerKind.paint:
        for (var s in l.strokes) {
          // Rubbing out and retouching lay nothing down of their own.
          if (s.kind != StrokeKind.paint || s.points.isEmpty) continue;
          var reach = strokeReach(s, short);
          for (var p in s.points) {
            add(Rect.fromCircle(
                center: Offset(inner.left + p.dx * inner.width,
                    inner.top + p.dy * inner.height),
                radius: reach));
          }
        }
      case LayerKind.fill || LayerKind.texture || LayerKind.adjustment:
        break;
    }
  }
  return all;
}

/// keptInPlace is [now] ([was] with its frame moved or resized) with every
/// placed layer and paint stroke kept where it was on the page. A pure move
/// carries the layers; an unlayered picture fills its frame.
ImageElement keptInPlace(ImageElement was, ImageElement now) {
  if (!now.layered) return now;
  var a = was.box.inner(was.bounds), b = now.box.inner(now.bounds);
  // Compared within rounding: a moved frame's size, worked out from its
  // edges, comes out a hair different and must not count as a resize.
  bool same(double p, double q) => (p - q).abs() <= 1e-6 * math.max(1, p.abs());
  if (same(a.width, b.width) && same(a.height, b.height) ||
      a.isEmpty ||
      b.isEmpty) {
    return now;
  }
  Rect to(Rect place) => layerPlace(b, layerRect(a, place));
  Offset at(Offset f) => Offset((a.left + f.dx * a.width - b.left) / b.width,
      (a.top + f.dy * a.height - b.top) / b.height);
  var shorter = math.min(a.width, a.height) / math.min(b.width, b.height);
  return now.withLayers([
    for (var l in now.stack)
      switch (l.kind) {
        LayerKind.picture => l.placed(to(l.place), turn: l.turn),
        LayerKind.base => l.copyWith(basePlace: to(l.place)),
        LayerKind.paint => _maskInPlace(
            l.copyWith(strokes: [
              for (var s in l.strokes)
                s.copyWith(
                    points: [for (var p in s.points) at(p)],
                    radius: s.radius * shorter,
                    // A clone's source is a distance in frame fractions.
                    source: Offset(s.source.dx * a.width / b.width,
                        s.source.dy * a.height / b.height)),
            ]),
            at,
            shorter),
        LayerKind.fill ||
        LayerKind.texture ||
        LayerKind.adjustment =>
          _maskInPlace(l, at, shorter),
      },
  ]);
}
