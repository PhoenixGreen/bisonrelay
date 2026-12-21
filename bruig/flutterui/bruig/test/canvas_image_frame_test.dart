import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_hit_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:async';
import 'support/canvas_app.dart';
import 'dart:math' as math;
import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/render/image_silhouette.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:bruig/plugin_system/canvas/ui/controller/image_tools.dart';

// canvas_image_frame_test.dart is a picture's frame as an artboard: sized,
// it is sized round its layers rather than stretching them -- unless it is
// told to scale its content -- and the base picture has a place of its own
// in it; and the frame growing to take in what is put past it.

final _layer =
    ImageLayer.picture("aaaaaaaaaaaaaaa1", const Rect.fromLTWH(0, 0, 500, 500));

ImageElement _element({bool scale = false}) => ImageElement(
      const ElementBase(id: "i", x: 100, y: 100, width: 200, height: 200),
      assetId: "basebasebasebase",
      layers: [ImageLayer.base, _layer],
      scaleContent: scale,
    );

/// onPage is where a layer of [e] is on the page.
Rect onPage(ImageElement e, String id) =>
    layerRect(e.box.inner(e.bounds), e.layerById(id)!.place);

class _Pictures extends CanvasImageSource {
  final Map<String, ui.Image> images;
  _Pictures(this.images);
  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) =>
      images[assetId];
}

void main() {
  group("resizing the frame", () {
    test("keeps every layer its size, where it is on the page", () {
      var e = _element();
      var picture = onPage(e, _layer.id), base = onPage(e, baseLayerId);
      var wider = e.withBase(width: 400) as ImageElement;
      expect(onPage(wider, _layer.id), picture);
      expect(onPage(wider, baseLayerId), base,
          reason: "the base picture too: the frame grew round it");
    });

    test("from the left edge as well as the right", () {
      var e = _element();
      var picture = onPage(e, _layer.id);
      var grown = e.withBase(x: 50, width: 250) as ImageElement;
      var at = onPage(grown, _layer.id);
      expect(at.left, closeTo(picture.left, 1e-9));
      expect(at.width, closeTo(picture.width, 1e-9));
    });

    test("scales everything with it when told to", () {
      var e = _element(scale: true);
      var wider = e.withBase(width: 400) as ImageElement;
      expect(wider.layerById(_layer.id)!.place, _layer.place,
          reason: "the same share of a bigger frame");
      expect(onPage(wider, _layer.id).width, 200);
    });

    test("a picture with no layers is its picture, filling its frame", () {
      var plain = const ImageElement(
          ElementBase(id: "p", x: 0, y: 0, width: 200, height: 200),
          assetId: "basebasebasebase");
      var wider = plain.withBase(width: 400) as ImageElement;
      expect(wider.layered, isFalse);
      expect(onPage(wider, baseLayerId).width, 400);
    });

    test("paint stays where it was painted", () {
      var e = _element().withLayers([
        ImageLayer.base,
        ImageLayer(id: "paint", kind: LayerKind.paint, strokes: const [
          StrokeMark(
              kind: StrokeKind.paint, points: [Offset(0.5, 0.5)], radius: 0.05),
        ]),
      ]);
      var wider = e.withBase(width: 400) as ImageElement;
      var s = wider.layerById("paint")!.strokes.single;
      // The middle of the old frame, 200 across from its left, is a quarter
      // of the way across the new one.
      expect(s.points.single.dx, closeTo(0.25, 1e-9));
      expect(s.points.single.dy, closeTo(0.5, 1e-9));
      expect(s.radius, closeTo(0.05, 1e-9),
          reason: "the shorter side did not change");
    });
  });

  group("the base picture's own place", () {
    test("comes back as it was saved", () {
      var e = _element().withLayer(baseLayerId,
          (l) => l.copyWith(basePlace: const Rect.fromLTWH(0, 0, 500, 1000)));
      var back = elementFromJson(e.toJson()) as ImageElement;
      expect(back.layerById(baseLayerId)!.place,
          const Rect.fromLTWH(0, 0, 500, 1000));
    });

    test("a new picture in the base fills its frame again", () {
      var e = _element().withLayer(baseLayerId,
          (l) => l.copyWith(basePlace: const Rect.fromLTWH(0, 0, 500, 1000)));
      var fitted = fitToPicture(e, const Size(400, 200));
      expect(fitted.layerById(baseLayerId)!.place,
          const Rect.fromLTWH(0, 0, layerUnits, layerUnits));
    });

    test("is where it is drawn", () async {
      Future<ui.Image> solid(List<int> rgba) async {
        var pixels = Uint8List(4 * 4 * 4);
        for (var i = 0; i < 16; i++) {
          pixels.setRange(i * 4, i * 4 + 4, rgba);
        }
        var done = ui.ImmutableBuffer.fromUint8List(pixels);
        var desc = ui.ImageDescriptor.raw(await done,
            width: 4, height: 4, pixelFormat: ui.PixelFormat.rgba8888);
        var codec = await desc.instantiateCodec();
        return (await codec.getNextFrame()).image;
      }

      var images = _Pictures({
        "red": await solid([255, 0, 0, 255]),
        "blue": await solid([0, 0, 255, 255]),
      });
      // A blue layer over the right half, and the red base in the left
      // half only: nothing at all under the frame's top right.
      var e = ImageElement(
          const ElementBase(id: "i", x: 0, y: 0, width: 100, height: 100),
          assetId: "red",
          fit: ImageFit.stretch,
          layers: [
            ImageLayer(
                id: baseLayerId,
                kind: LayerKind.base,
                basePlace: const Rect.fromLTWH(0, 0, 500, 1000)),
            ImageLayer.picture("blue", const Rect.fromLTWH(500, 500, 500, 500))
                .copyWith(
                    look: const PictureLook(
                        place: Rect.fromLTWH(500, 500, 500, 500),
                        assetId: "blue",
                        fit: ImageFit.stretch)),
          ]);
      var document = CanvasDocument(
          size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
          elements: [e]);
      var image = await renderFrame(document, images: images);
      var raw =
          (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
      List<int> at(int x, int y) {
        var i = (y * image.width + x) * 4;
        return [raw[i], raw[i + 1], raw[i + 2]];
      }

      expect(at(25, 50), [255, 0, 0], reason: "the base, in its half");
      expect(at(75, 75), [0, 0, 255], reason: "the layer");
      expect(at(75, 25), isNot([255, 0, 0]),
          reason: "the base does not reach past its place");
      image.dispose();
    });
  });

  test(
      "an oblong picture cut to a circle is a circle, and to a square a square, "
      "as a shape is", () async {
    var pixels = Uint8List(4 * 4 * 4);
    for (var i = 0; i < 16; i++) {
      pixels.setRange(i * 4, i * 4 + 4, [255, 0, 0, 255]);
    }
    var desc = ui.ImageDescriptor.raw(
        await ui.ImmutableBuffer.fromUint8List(pixels),
        width: 4,
        height: 4,
        pixelFormat: ui.PixelFormat.rgba8888);
    var red = (await (await desc.instantiateCodec()).getNextFrame()).image;
    addTearDown(red.dispose);
    Future<List<int>> at(ShapeKind frame, int x, int y) async {
      var e = ImageElement(
          const ElementBase(id: "i", x: 0, y: 0, width: 200, height: 100),
          assetId: "red",
          fit: ImageFit.stretch,
          frame: frame);
      var document = CanvasDocument(
          size: const CanvasSize(
              width: 200, ratio: CanvasRatio.custom, customRatio: 2),
          elements: [e]);
      var image = await renderFrame(document, images: _Pictures({"red": red}));
      try {
        var raw = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        var i = (y * image.width + x) * 4;
        return [raw[i], raw[i + 1], raw[i + 2]];
      } finally {
        image.dispose();
      }
    }

    // A point of the oblong inside its ellipse but outside the circle (and
    // the square) a shape that size is cut to, centred in its box.
    expect(await at(ShapeKind.circle, 100, 50), [255, 0, 0],
        reason: "the middle is drawn");
    expect(await at(ShapeKind.circle, 30, 50), isNot([255, 0, 0]));
    expect(await at(ShapeKind.square, 30, 50), isNot([255, 0, 0]));
  });

  group("cut to a shape", () {
    ImageElement cut(ShapeKind frame,
            {BoxSpec box = const BoxSpec(padding: 0)}) =>
        ImageElement(
            const ElementBase(id: "i", x: 100, y: 100, width: 200, height: 100),
            assetId: "red",
            fit: ImageFit.stretch,
            frame: frame,
            box: box);
    bool pressed(ImageElement e, Offset at) => StageHitTest(
            document: CanvasDocument(elements: [e]), frame: 0, scale: 1)
        .contains(e, at);

    test("it is pressed inside the shape it is drawn as, not its box's corners",
        () {
      // A circle 100 across in the middle of the oblong, about (200, 150).
      expect(pressed(cut(ShapeKind.circle), const Offset(200, 150)), isTrue);
      expect(pressed(cut(ShapeKind.circle), const Offset(160, 150)), isTrue);
      expect(pressed(cut(ShapeKind.circle), const Offset(120, 150)), isFalse,
          reason: "beside the circle, inside the box");
      expect(pressed(cut(ShapeKind.square), const Offset(120, 150)), isFalse);
      expect(pressed(cut(ShapeKind.ellipse), const Offset(120, 150)), isTrue,
          reason: "an ellipse fills the oblong");
      expect(pressed(cut(ShapeKind.ellipse), const Offset(104, 104)), isFalse,
          reason: "but not its corners");
    });

    test("a box that shows round it is pressed all over", () {
      var filled = cut(ShapeKind.circle,
          box: const BoxSpec(padding: 0, fill: Color(0xFF203040)));
      expect(pressed(filled, const Offset(120, 150)), isTrue);
    });

    test("a picture of layers that does not clip is pressed in its box", () {
      var e = cut(ShapeKind.circle)
          .copyWith(layers: [ImageLayer.base, _layer], clip: false);
      expect(pressed(e, const Offset(120, 150)), isTrue,
          reason: "nothing is cut, so the shape is not drawn");
    });
  });

  group("taking a file's shape", () {
    const box = Rect.fromLTWH(100, 100, 80, 80);

    test("inside the box, it never grows", () {
      expect(fittedToPicture(box, const Size(200, 100), BoxHolds.inside),
          const Rect.fromLTWH(100, 120, 80, 40));
      expect(fittedToPicture(box, const Size(100, 200), BoxHolds.inside),
          const Rect.fromLTWH(120, 100, 40, 80));
    });

    test("holding the width, the height follows", () {
      expect(fittedToPicture(box, const Size(100, 200), BoxHolds.width),
          const Rect.fromLTWH(100, 60, 80, 160));
    });

    test("holding the longest side, it lies along the picture's longer side",
        () {
      const wide = Rect.fromLTWH(0, 0, 120, 60);
      expect(fittedToPicture(wide, const Size(100, 200), BoxHolds.longest),
          const Rect.fromLTWH(30, -30, 60, 120));
      expect(fittedToPicture(wide, const Size(300, 100), BoxHolds.longest),
          const Rect.fromLTWH(0, 10, 120, 40));
    });

    test("a picture of no size leaves the box as it is", () {
      for (var holds in BoxHolds.values) {
        expect(fittedToPicture(box, const Size(0, 10), holds), box);
      }
    });
  });

  group("saved", () {
    test("whether it clips is written every time, on or off", () {
      var plain = cut0();
      expect(plain.toJson()["clip"], false);
      expect(plain.copyWith(clip: true).toJson()["clip"], true);
      expect(
          (elementFromJson(plain.copyWith(frame: ShapeKind.star).toJson())
                  as ImageElement)
              .clip,
          false,
          reason: "a framed picture saved unclipped comes back unclipped");
    });

    test("a save from before reads as it did: cut to a shape, it clips", () {
      var json = cut0().copyWith(frame: ShapeKind.star).toJson()
        ..remove("clip");
      expect((elementFromJson(json) as ImageElement).clip, isTrue);
      var rounded = cut0()
          .copyWith(box: const BoxSpec(padding: 0, borderRadius: 8))
          .toJson()
        ..remove("clip");
      expect((elementFromJson(rounded) as ImageElement).clip, isTrue);
      var plain = cut0().toJson()..remove("clip");
      expect((elementFromJson(plain) as ImageElement).clip, isFalse);
    });
  });

  test("its handles stay on its box, however far its outline reaches", () {
    // A resize is measured against this box (visualBoundsOf): grown by the
    // outline, a handle would come away from the pointer.
    var e = cut0().copyWith(outline: const ImageOutline(width: 30), layers: [
      ImageLayer.base.copyWith(effects: [
        const LayerEffect(kind: EffectKind.dropShadow)
            .withValue("distance", 200),
      ]),
    ]);
    expect(visualBoundsOf(e, CanvasDocument(elements: [e]), 0), e.bounds);
  });
  _growing();
}

/// cut0 is a plain picture, 200 by 100.
ImageElement cut0() => const ImageElement(
    ElementBase(id: "i", x: 100, y: 100, width: 200, height: 100),
    assetId: "red",
    fit: ImageFit.stretch);

// A picture's frame taking in what is put past it -- a stroke, a layer -- rather than cutting it off; clipping
// where it is asked to; and its border drawn over the picture.

class _GrowPictures implements CanvasImageSource {
  final Map<String, ui.Image> images;
  _GrowPictures(this.images);
  @override
  bool get loading => false;
  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) =>
      images[assetId];
  @override
  CanvasVector? resolveVector(String assetId) => null;
  @override
  ImageSilhouette? resolveOutline(String assetId, BackgroundRemoval removal) =>
      null;
}

Future<ui.Image> _solid(int w, int h, List<int> rgba) {
  var pixels = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    pixels.setRange(i * 4, i * 4 + 4, rgba);
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// _paintAt is a stroke of red at [points], fractions of the frame.
ImageLayer _paintAt(List<Offset> points, {double radius = 0.05}) =>
    ImageLayer(id: "paint", kind: LayerKind.paint, strokes: [
      StrokeMark(
          kind: StrokeKind.paint,
          points: points,
          radius: radius,
          hardness: 1,
          colour: const Color(0xFFFF0000)),
    ]);

/// _onPage is where [f], a fraction of [e]'s frame, is on the page.
Offset _onPage(ImageElement e, Offset f) {
  var inner = e.box.inner(e.bounds);
  var p =
      Offset(inner.left + f.dx * inner.width, inner.top + f.dy * inner.height);
  if (e.rotation == 0) return p;
  var c = e.bounds.center, t = e.rotation * math.pi / 180;
  var d = p - c;
  return c +
      Offset(d.dx * math.cos(t) - d.dy * math.sin(t),
          d.dx * math.sin(t) + d.dy * math.cos(t));
}

/// _drawn is where [f], a fraction of [e]'s frame, is drawn on the page as
/// it rests: turned and slanted about its middle.
Offset _drawn(ImageElement e, Offset f) {
  var inner = e.box.inner(e.bounds);
  return LayerSpace.atRest(e, ImageLayer.base).fromFrame(
      Offset(inner.left + f.dx * inner.width, inner.top + f.dy * inner.height));
}

void _growing() {
  group("the frame", () {
    ImageElement painted({double rotation = 0}) => ImageElement(
            ElementBase(
                id: "i",
                x: 100,
                y: 100,
                width: 200,
                height: 100,
                rotation: rotation),
            assetId: "white",
            fit: ImageFit.stretch,
            layers: [
              ImageLayer.base,
              _paintAt(const [Offset(0.5, 0.5), Offset(1.5, 0.5)]),
            ]);

    test("grows to take in a stroke painted past it, and nothing moves", () {
      var e = painted();
      var end = _onPage(e, const Offset(1.5, 0.5));
      var corner = _onPage(e, Offset.zero);
      var grown = e.grownToFit();
      // A stroke to 1.5 of the way across, and the brush's reach past it.
      expect(grown.width, closeTo(200 * 1.5 + 0.05 * 100, 0.01));
      expect(grown.x, 100);
      var stroke = grown.stack.last.strokes.single;
      expect(
          (_onPage(grown, stroke.points.last) - end).distance, lessThan(0.01));
      expect(stroke.radius * grown.height, closeTo(0.05 * 100, 0.01),
          reason: "the brush the same size on the page");
      var base = grown.stack.first;
      expect(
          layerRect(grown.box.inner(grown.bounds), base.place).topLeft, corner,
          reason: "the base picture where it was");
    });

    test("turned, it grows and everything stays where it was seen", () {
      var e = painted(rotation: 30);
      var end = _onPage(e, const Offset(1.5, 0.5));
      var start = _onPage(e, const Offset(0.5, 0.5));
      var grown = e.grownToFit();
      var points = grown.stack.last.strokes.single.points;
      expect((_onPage(grown, points.first) - start).distance, lessThan(0.01));
      expect((_onPage(grown, points.last) - end).distance, lessThan(0.01));
    });

    test("slanted, it grows and everything stays where it was seen", () {
      // Down past the bottom as well as across: a slant across moves
      // nothing as the frame widens, only as it deepens.
      var e = ImageElement(
          const ElementBase(
              id: "i", x: 100, y: 100, width: 200, height: 100, skewX: 20),
          assetId: "white",
          fit: ImageFit.stretch,
          layers: [
            ImageLayer.base,
            _paintAt(const [Offset(0.5, 0.5), Offset(1.5, 1.5)]),
          ]);
      var end = _drawn(e, const Offset(1.5, 1.5));
      var start = _drawn(e, const Offset(0.5, 0.5));
      var grown = e.grownToFit();
      expect(grown.width, greaterThan(e.width), reason: "it grew");
      var points = grown.stack.last.strokes.single.points;
      expect((_drawn(grown, points.first) - start).distance, lessThan(0.01));
      expect((_drawn(grown, points.last) - end).distance, lessThan(0.01));
    });

    test(
        "a scattered stroke past the edge grows the frame as far as it is drawn",
        () {
      // The Splatter brush: its dabs are thrown out to 2.2 of its radius.
      var splatter = brushPresets.firstWhere((b) => b.id == "splatter");
      var e = ImageElement(
          const ElementBase(id: "i", x: 100, y: 100, width: 200, height: 100),
          assetId: "white",
          fit: ImageFit.stretch,
          layers: [
            ImageLayer.base,
            ImageLayer(id: "paint", kind: LayerKind.paint, strokes: [
              StrokeMark(
                  kind: StrokeKind.paint,
                  points: const [Offset(0.5, 0.5), Offset(0.98, 0.5)],
                  radius: 0.05,
                  tip: splatter.tip),
            ]),
          ]);
      var reach =
          0.05 * 100 * (1 + splatter.tip.tiltSize) * (1 + splatter.tip.scatter);
      var grown = e.grownToFit();
      expect(
          grown.bounds.right, greaterThanOrEqualTo(100 + 0.98 * 200 + reach));
    });

    test("never shrinks by itself, and fits to its content when asked", () {
      var e = ImageElement(const ElementBase(id: "i", width: 400, height: 400),
          assetId: "white",
          layers: [
            ImageLayer.base
                .copyWith(basePlace: const Rect.fromLTWH(250, 250, 500, 500)),
            ImageLayer.solid(const PaintSpec(Color(0xFF00FF00))),
          ]);
      expect(identical(e.grownToFit(), e), isTrue);
      var fitted = e.fittedToContent();
      expect(fitted.bounds, const Rect.fromLTWH(100, 100, 200, 200));
    });

    test("moved, everything in it goes with it", () {
      // Edges far from round numbers: the frame's size, worked out from its
      // edges, comes out a hair different where it is moved to -- which read
      // as a resize, and left the layers behind on the page.
      var e = ImageElement(
          const ElementBase(
              id: "i",
              x: 374.6223314829666,
              y: 133.4284666657575,
              width: 612.7139758032177,
              height: 349.7104735245903),
          assetId: "white",
          layers: [
            ImageLayer.base.copyWith(
                basePlace: const Rect.fromLTWH(219.56, 527.77, 780.43, 472.22)),
            ImageLayer.picture("white", const Rect.fromLTWH(0, 0, 400, 400)),
          ]);
      var moved = e.withBase(x: e.x + 41.44, y: e.y + 24.11) as ImageElement;
      for (var i = 0; i < e.stack.length; i++) {
        expect(moved.stack[i].place, e.stack[i].place,
            reason: "${e.stack[i].kind} in the same place in the frame");
      }
      var layer = e.stack.last.id;
      expect(onPage(moved, layer).topLeft - onPage(e, layer).topLeft,
          offsetMoreOrLessEquals(const Offset(41.44, 24.11), epsilon: 1e-6),
          reason: "and on the page, as far as the frame moved");
      var c = CanvasController(const CanvasDocument().addElement(e));
      addTearDown(c.dispose);
      c.beginInteraction();
      c.replaceElement(moved, transient: true);
      c.endInteraction();
      expect(c.document.elementById("i")!.bounds, moved.bounds,
          reason: "not pulled back and grown round where it was");
    });

    test("does not grow when it clips", () {
      var e = painted().copyWith(clip: true);
      expect(identical(e.grownToFit(), e), isTrue);
    });

    test("an adjustment's mask stays where it was painted", () {
      var mask = const ImageMask(marks: [
        MaskMark(
            kind: MaskMarkKind.brush, points: [Offset(0.5, 0.5)], radius: 0.1),
      ]);
      var e = painted().withLayers([
        ...painted().stack,
        ImageLayer(id: "adj", kind: LayerKind.adjustment, mask: mask),
      ]);
      var at = _onPage(e, const Offset(0.5, 0.5));
      var grown = e.grownToFit();
      var mark = grown.layerById("adj")!.mask.marks.single;
      expect(
          (_onPage(grown, mark.points.single) - at).distance, lessThan(0.01));
    });
  });

  group("drawing", () {
    late _GrowPictures images;
    setUpAll(() async {
      images = _GrowPictures({
        "white": await _solid(4, 4, [255, 255, 255, 255]),
        "blue": await _solid(4, 4, [0, 0, 255, 255]),
      });
    });

    Future<List<int>> pixel(ImageElement e, int x, int y) async {
      var document = CanvasDocument(
          size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
          elements: [e]);
      var image = await renderFrame(document, images: images);
      try {
        var raw =
            await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        var i = (y * 100 + x) * 4;
        var p = raw!.buffer.asUint8List();
        return [p[i], p[i + 1], p[i + 2], p[i + 3]];
      } finally {
        image.dispose();
      }
    }

    ImageElement spilling({bool clip = false}) => ImageElement(
            const ElementBase(id: "i", x: 20, y: 20, width: 40, height: 40),
            assetId: "white",
            fit: ImageFit.stretch,
            clip: clip,
            layers: [
              ImageLayer.base,
              // Half of it past the right of the frame.
              ImageLayer.picture(
                  "blue", const Rect.fromLTWH(750, 250, 500, 500)),
            ]);

    test("a layer past the frame is drawn there, unless it clips", () async {
      expect(await pixel(spilling(), 65, 40), [0, 0, 255, 255]);
      expect(await pixel(spilling(clip: true), 65, 40), isNot([0, 0, 255, 255]),
          reason: "cut to the frame");
      expect(await pixel(spilling(clip: true), 55, 40), [0, 0, 255, 255]);
    });

    test("the border is drawn over the picture, with no padding", () async {
      var e = ImageElement(
          const ElementBase(id: "i", x: 20, y: 20, width: 40, height: 40),
          assetId: "blue",
          fit: ImageFit.stretch,
          box: const BoxSpec(
              padding: 0, borderWidth: 4, borderColor: Color(0xFFFF0000)));
      expect(await pixel(e, 21, 40), [255, 0, 0, 255]);
      expect(await pixel(e, 40, 40), [0, 0, 255, 255]);
    });
  });

  testWidgets("a stroke painted out past the frame grows it, in one step",
      semanticsEnabled: false, (tester) async {
    var key = GlobalKey<CanvasStageState>();
    var c = CanvasController(const CanvasDocument().addElement(ImageElement(
        const ElementBase(id: "i", x: 100, y: 100, width: 200, height: 200),
        assetId: "white",
        fit: ImageFit.stretch)));
    addTearDown(c.dispose);
    setTestScreen(tester, const Size(800, 600));
    await tester.pumpWidget(canvasApp(SizedBox(
        width: 800, height: 600, child: CanvasStage(key: key, controller: c))));
    await tester.runAsync(() async {
      c.images.putForTest("white", await _solid(4, 4, [200, 200, 200, 255]));
    });
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    c.selectOnly("i");
    c.editImage("i");
    c.imageTool = ImageTool.paint;
    await tester.pumpAndSettle();
    var stage = key.currentState!;
    var scale = stage.pageRect.width / c.document.size.width;
    Offset screen(Offset p) => stage.pageRect.topLeft + p * scale;

    // From inside the frame out past its right edge...
    await tester.dragFrom(
        screen(const Offset(250, 200)), const Offset(150, 0) * scale);
    await tester.pumpAndSettle();
    var e = c.document.elementById("i") as ImageElement;
    expect(e.width, greaterThan(240), reason: "grown to take the stroke in");
    expect(e.x, 100);
    expect(c.imageEditing, "i", reason: "still painting");

    // ...and from outside it altogether.
    await tester.dragFrom(
        screen(const Offset(150, 380)), const Offset(0, 60) * scale);
    await tester.pumpAndSettle();
    e = c.document.elementById("i") as ImageElement;
    expect(e.height, greaterThan(330));

    c.undo();
    c.undo();
    e = c.document.elementById("i") as ImageElement;
    expect(e.bounds, const Rect.fromLTWH(100, 100, 200, 200),
        reason: "each stroke and its frame one step");
  });
}
