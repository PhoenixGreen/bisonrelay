import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart'
    show Keyframe;
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart'
    show VectorCue;
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/layer_blend.dart';
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart' show MotionKind;
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

export 'package:bruig/plugin_system/canvas/model/layer_blend.dart'
    show LayerBlend;

// image_layers.dart is the layers an Image element is composited from, and
// where each one sits. The element's own fields are the base layer, which
// fills the frame, so a picture with no layers is a stack of one. Other
// layers (placed pictures, fills, adjustments, textures, paint) each have
// their own blend, opacity and clipping.

/// layerUnits is how many units a picture layer's place is measured in,
/// across and down the frame: fractions of the frame, so the composite
/// scales with the element; a thousand rather than one, since code working
/// on an ImageElement's box (cropping's eight-unit minimum) expects numbers
/// about that size.
const double layerUnits = 1000;

/// baseLayerId is the id the base layer always has. There is only ever one.
const String baseLayerId = "base";

enum LayerKind {
  /// base is the element's own picture, filling the frame.
  base("Picture"),

  /// picture is another picture, placed anywhere in the frame.
  picture("Picture"),

  /// fill is a colour or a fade over the whole frame.
  fill("Colour"),

  /// adjustment changes the layers under it. See image_adjustment.dart.
  adjustment("Adjustment"),

  /// texture draws grain, paper and the like (image_effects.dart).
  texture("Texture"),

  /// paint is brushwork laid over the layers under it. See image_strokes.dart.
  paint("Paint");

  final String label;
  const LayerKind(this.label);

  static LayerKind fromName(String? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => LayerKind.picture);
}

/// LayerContent is what a layer holds for its kind, apart from its settings
/// as a layer: one sort for each [LayerKind], so a colour layer holds a
/// colour and nothing else, and what is read or kept of a layer is what it
/// can draw.
sealed class LayerContent {
  const LayerContent();

  LayerKind get kind;

  /// mapColours maps what it is drawn with; the very same content where no
  /// colour changed.
  LayerContent mapColours(ColourMap f);
}

/// BaseContent is the base layer's: where the element's own picture sits
/// and whether it is mirrored. The picture and its mask are the element's.
final class BaseContent extends LayerContent {
  /// place is where the base picture sits, in [layerUnits], once moved or
  /// kept in place on a resize; null fills the frame.
  final Rect? place;
  final bool flipX;
  final bool flipY;

  const BaseContent({this.place, this.flipX = false, this.flipY = false});

  @override
  LayerKind get kind => LayerKind.base;

  @override
  BaseContent mapColours(ColourMap f) => this;
}

/// PictureContent is a picture layer's: its picture, which holds its place
/// and turn in the frame, and whether it is mirrored there.
final class PictureContent extends LayerContent {
  final PictureLook look;
  final bool flipX;
  final bool flipY;

  const PictureContent(this.look, {this.flipX = false, this.flipY = false});

  @override
  LayerKind get kind => LayerKind.picture;

  @override
  PictureContent mapColours(ColourMap f) {
    var next = look.mapColours(f);
    return identical(next, look)
        ? this
        : PictureContent(next, flipX: flipX, flipY: flipY);
  }
}

/// FramedContent is a layer over the whole frame, which shows where its own
/// [mask] lets it: marks in fractions of the frame.
sealed class FramedContent extends LayerContent {
  final ImageMask mask;

  const FramedContent({this.mask = const ImageMask()});

  FramedContent withMask(ImageMask mask);
}

/// FillContent is a colour or a fade over the frame.
final class FillContent extends FramedContent {
  final PaintSpec fill;

  const FillContent(this.fill, {super.mask});

  @override
  LayerKind get kind => LayerKind.fill;

  @override
  FillContent withMask(ImageMask mask) => FillContent(fill, mask: mask);

  @override
  FillContent mapColours(ColourMap f) {
    var next = fill.mapColours(f);
    return identical(next, fill) ? this : FillContent(next, mask: mask);
  }
}

/// AdjustmentContent changes the layers under it (image_adjustment.dart).
final class AdjustmentContent extends FramedContent {
  final ImageAdjustment adjust;

  const AdjustmentContent(this.adjust, {super.mask});

  @override
  LayerKind get kind => LayerKind.adjustment;

  @override
  AdjustmentContent withMask(ImageMask mask) =>
      AdjustmentContent(adjust, mask: mask);

  @override
  AdjustmentContent mapColours(ColourMap f) {
    var next = adjust.mapColours(f);
    return identical(next, adjust) ? this : AdjustmentContent(next, mask: mask);
  }
}

/// TextureContent draws grain, paper and the like (image_effects.dart).
final class TextureContent extends FramedContent {
  final TextureSpec texture;

  const TextureContent(this.texture, {super.mask});

  @override
  LayerKind get kind => LayerKind.texture;

  @override
  TextureContent withMask(ImageMask mask) =>
      TextureContent(texture, mask: mask);

  @override
  TextureContent mapColours(ColourMap f) {
    var next = texture.mapColours(f);
    return identical(next, texture) ? this : TextureContent(next, mask: mask);
  }
}

/// PaintContent is brushwork laid over the layers under it, in order (see
/// image_strokes.dart).
final class PaintContent extends FramedContent {
  final List<StrokeMark> strokes;

  const PaintContent(this.strokes, {super.mask});

  @override
  LayerKind get kind => LayerKind.paint;

  @override
  PaintContent withMask(ImageMask mask) => PaintContent(strokes, mask: mask);

  @override
  PaintContent mapColours(ColourMap f) {
    var next = mappedList(strokes, (s) => s.mapColours(f));
    return identical(next, strokes) ? this : PaintContent(next, mask: mask);
  }
}

/// _black is a colour layer's colour as made.
const PaintSpec _black = PaintSpec(Color(0xFF000000));

/// ImageLayer is one layer of a picture: its settings as a layer (name,
/// showing, blend, opacity, clipping, effects, loop and cue), which every
/// kind has, and its [content], which is its kind's own.
class ImageLayer {
  final String id;

  /// name is the layer's name in the panel; empty is named for its content.
  final String name;

  final bool visible;

  /// locked stops the layer being picked, moved, sized or painted on the
  /// canvas; it is still drawn and set from the panel.
  final bool locked;

  /// loop is the layer's own loop, on top of the whole picture's; a drift
  /// here moves the layer's box, not the picture inside it.
  final ElementLoop loop;
  final double opacity;
  final LayerBlend blend;

  /// clip draws the layer only where the layer below has something; a run of
  /// clipped layers all clip to the first unclipped layer under them.
  final bool clip;

  /// effects are done to the layer as it is drawn.
  final List<LayerEffect> effects;

  /// cue is when the layer comes in, relative to the one under it, while the
  /// picture arrives: with it, after it, or after [cueGap] frames (negative
  /// overlaps). [cueLength] is its frames, or null for the whole arrival.
  final VectorCue cue;
  final int cueGap;
  final int? cueLength;

  final LayerContent content;

  const ImageLayer.holding(
    this.content, {
    required this.id,
    this.name = "",
    this.visible = true,
    this.locked = false,
    this.loop = const ElementLoop(),
    this.opacity = 1,
    this.blend = LayerBlend.normal,
    this.clip = false,
    this.effects = const [],
    this.cue = VectorCue.together,
    this.cueGap = 0,
    this.cueLength,
  });

  /// ImageLayer is a layer of [kind] holding what of [look], [flipX],
  /// [flipY], [fill], [adjust], [texture], [strokes], [mask] and
  /// [basePlace] that kind holds; the rest are not its and are not kept.
  factory ImageLayer({
    required String id,
    required LayerKind kind,
    String name = "",
    bool visible = true,
    bool locked = false,
    ElementLoop loop = const ElementLoop(),
    double opacity = 1,
    LayerBlend blend = LayerBlend.normal,
    bool clip = false,
    PictureLook? look,
    bool flipX = false,
    bool flipY = false,
    PaintSpec fill = _black,
    ImageAdjustment adjust = const ImageAdjustment(),
    TextureSpec texture = const TextureSpec(),
    List<LayerEffect> effects = const [],
    List<StrokeMark> strokes = const [],
    VectorCue cue = VectorCue.together,
    int cueGap = 0,
    int? cueLength,
    ImageMask mask = const ImageMask(),
    Rect? basePlace,
  }) =>
      ImageLayer.holding(
        switch (kind) {
          LayerKind.base =>
            BaseContent(place: basePlace, flipX: flipX, flipY: flipY),
          LayerKind.picture => PictureContent(look ?? const PictureLook(),
              flipX: flipX, flipY: flipY),
          LayerKind.fill => FillContent(fill, mask: mask),
          LayerKind.adjustment => AdjustmentContent(adjust, mask: mask),
          LayerKind.texture => TextureContent(texture, mask: mask),
          LayerKind.paint => PaintContent(strokes, mask: mask),
        },
        id: id,
        name: name,
        visible: visible,
        locked: locked,
        loop: loop,
        opacity: opacity,
        blend: blend,
        clip: clip,
        effects: effects,
        cue: cue,
        cueGap: cueGap,
        cueLength: cueLength,
      );

  static const ImageLayer base =
      ImageLayer.holding(BaseContent(), id: baseLayerId);

  LayerKind get kind => content.kind;

  bool get isBase => content is BaseContent;

  // What one kind holds, asked of any layer: a kind that does not hold it
  // answers as a new layer of the kind that does, so a panel or painter
  // reads it without asking the kind first.

  /// look is a picture layer's picture, null for any other.
  PictureLook? get look => switch (content) {
        PictureContent c => c.look,
        _ => null,
      };

  /// flipX and flipY mirror a picture (a layer's or the base) in place.
  bool get flipX => switch (content) {
        BaseContent c => c.flipX,
        PictureContent c => c.flipX,
        _ => false,
      };

  bool get flipY => switch (content) {
        BaseContent c => c.flipY,
        PictureContent c => c.flipY,
        _ => false,
      };

  /// basePlace is where the base picture sits (see BaseContent.place); null
  /// for any other layer.
  Rect? get basePlace => switch (content) {
        BaseContent c => c.place,
        _ => null,
      };

  PaintSpec get fill => switch (content) {
        FillContent c => c.fill,
        _ => _black,
      };

  ImageAdjustment get adjust => switch (content) {
        AdjustmentContent c => c.adjust,
        _ => const ImageAdjustment(),
      };

  TextureSpec get texture => switch (content) {
        TextureContent c => c.texture,
        _ => const TextureSpec(),
      };

  /// strokes are a paint layer's brushwork, in order.
  List<StrokeMark> get strokes => switch (content) {
        PaintContent c => c.strokes,
        _ => const [],
      };

  /// mask is where over the frame a [framed] layer shows. A picture's mask
  /// is its look's and the base's the element's: see maskOf.
  ImageMask get mask => switch (content) {
        FramedContent c => c.mask,
        _ => const ImageMask(),
      };

  /// retouchesUnder is whether this paint layer retouches everything under
  /// it in the frame, not one picture. See paintRetouchUnder.
  bool get retouchesUnder => strokes.any((s) => s.kind.retouches);

  /// framed is whether this layer's mask is over the frame, not a picture.
  bool get framed => content is FramedContent;

  /// plain is whether this is an untouched base layer: as good as none.
  /// Asked of what it saves, so a setting added to a layer is counted
  /// without being listed here.
  bool get plain => isBase && jsonEncode(toJson()) == _plainBase;

  static final String _plainBase = jsonEncode(base.toJson());

  factory ImageLayer.picture(String assetId, Rect place) => ImageLayer.holding(
        PictureContent(PictureLook(
            assetId: assetId,
            fit: ImageFit.stretch,
            place: place,
            // A picture keeps its proportions unless told otherwise.
            keepsProportions: true)),
        id: newElementId(),
      );

  factory ImageLayer.adjusting(AdjustKind kind) =>
      ImageLayer.holding(AdjustmentContent(ImageAdjustment(kind: kind)),
          id: newElementId());

  /// texturing is a new texture layer of [kind], in its usual blend.
  factory ImageLayer.texturing(TextureKind kind) =>
      ImageLayer.holding(TextureContent(TextureSpec(kind: kind)),
          id: newElementId(), blend: LayerBlend.fromName(kind.blend));

  factory ImageLayer.painting() =>
      ImageLayer.holding(const PaintContent([]), id: newElementId());

  factory ImageLayer.solid(PaintSpec fill) =>
      ImageLayer.holding(FillContent(fill), id: newElementId());

  /// place is where a picture layer sits, in layer units.
  Rect get place => switch (content) {
        PictureContent c => c.look.place,
        BaseContent(place: var p?) => p,
        _ => const Rect.fromLTWH(0, 0, layerUnits, layerUnits),
      };

  /// turn is a picture layer's rotation within the frame, in degrees.
  double get turn => look?.turn ?? 0;

  /// copyWith is this layer with the settings given; of [look], [flipX],
  /// [flipY], [fill], [adjust], [texture], [strokes] and [basePlace], only
  /// what its kind holds is taken, and [mask] goes where [masked] puts it.
  ImageLayer copyWith({
    String? id,
    String? name,
    bool? visible,
    bool? locked,
    ElementLoop? loop,
    double? opacity,
    LayerBlend? blend,
    bool? clip,
    PictureLook? look,
    bool? flipX,
    bool? flipY,
    PaintSpec? fill,
    ImageAdjustment? adjust,
    TextureSpec? texture,
    List<LayerEffect>? effects,
    List<StrokeMark>? strokes,
    VectorCue? cue,
    int? cueGap,
    int? cueLength,
    bool clearCueLength = false,
    ImageMask? mask,
    Rect? basePlace,
    bool clearBasePlace = false,
  }) {
    var next = ImageLayer.holding(
      switch (content) {
        BaseContent c => BaseContent(
            place: clearBasePlace ? null : basePlace ?? c.place,
            flipX: flipX ?? c.flipX,
            flipY: flipY ?? c.flipY),
        PictureContent c => PictureContent(look ?? c.look,
            flipX: flipX ?? c.flipX, flipY: flipY ?? c.flipY),
        FillContent c => FillContent(fill ?? c.fill, mask: c.mask),
        AdjustmentContent c =>
          AdjustmentContent(adjust ?? c.adjust, mask: c.mask),
        TextureContent c => TextureContent(texture ?? c.texture, mask: c.mask),
        PaintContent c => PaintContent(strokes ?? c.strokes, mask: c.mask),
      },
      id: id ?? this.id,
      name: name ?? this.name,
      visible: visible ?? this.visible,
      locked: locked ?? this.locked,
      loop: loop ?? this.loop,
      opacity: (opacity ?? this.opacity).clamp(0.0, 1.0),
      blend: blend ?? this.blend,
      clip: clip ?? this.clip,
      effects: effects ?? this.effects,
      cue: cue ?? this.cue,
      cueGap: cueGap ?? this.cueGap,
      cueLength: clearCueLength ? null : cueLength ?? this.cueLength,
    );
    return mask == null ? next : next.masked(mask);
  }

  /// masked is this layer with [mask] as the mask it holds: a picture
  /// layer's look's, a framed layer's own over the frame. The base layer's
  /// mask is the element's (see withMask), so it is left as it is.
  ImageLayer masked(ImageMask mask) => switch (content) {
        PictureContent c => _holding(PictureContent(c.look.copyWith(mask: mask),
            flipX: c.flipX, flipY: c.flipY)),
        FramedContent c => _holding(c.withMask(mask)),
        BaseContent _ => this,
      };

  /// _holding is this layer's settings holding [content].
  ImageLayer _holding(LayerContent content,
          {ElementLoop? loop, List<LayerEffect>? effects}) =>
      ImageLayer.holding(content,
          id: id,
          name: name,
          visible: visible,
          locked: locked,
          loop: loop ?? this.loop,
          opacity: opacity,
          blend: blend,
          clip: clip,
          effects: effects ?? this.effects,
          cue: cue,
          cueGap: cueGap,
          cueLength: cueLength);

  /// mapColours maps everything the layer is drawn with, all hidden while
  /// it is hidden or wholly faded: its loop, its content and its effects.
  ImageLayer mapColours(ColourMap f) {
    var g = f.shownOnlyIf(visible && opacity > 0);
    var p = ColourPass(g);
    var loop = p.part(this.loop, (l) => l.mapColours(g));
    var content = p.part(this.content, (c) => c.mapColours(g));
    var effects = p.list(this.effects, (x) => x.mapColours(g));
    if (!p.changed) return this;
    return _holding(content, loop: loop, effects: effects);
  }

  /// placed is this picture layer or base layer moved to [place], and a
  /// picture layer turned to [turn].
  ImageLayer placed(Rect place, {double? turn}) => switch (content) {
        PictureContent c =>
          copyWith(look: c.look.copyWith(place: place, turn: turn)),
        BaseContent _ => copyWith(basePlace: place),
        _ => this,
      };

  Map<String, dynamic> toJson() => {
        "id": id,
        "k": kind.name,
        if (name.isNotEmpty) "name": name,
        if (!visible) "hide": true,
        if (locked) "lock": true,
        if (loop.on) "loop": loop.toJson(),
        if (opacity != 1) "op": opacity,
        if (blend != LayerBlend.normal) "blend": blend.name,
        if (clip) "clip": true,
        if (look case var l?) "look": l.toJson(),
        // Not "fx": that key is the effects'.
        if (flipX) "flipX": true,
        if (flipY) "fy": true,
        if (content case FillContent c) "fill": c.fill.toJson(),
        if (content case AdjustmentContent c) "adjust": c.adjust.toJson(),
        if (content case TextureContent c) "texture": c.texture.toJson(),
        if (effects.isNotEmpty) "fx": [for (var f in effects) f.toJson()],
        if (strokes.isNotEmpty) "strokes": [for (var s in strokes) s.toJson()],
        if (cue != VectorCue.together) "cue": cue.name,
        if (cueGap != 0) "gap": cueGap,
        if (cueLength != null) "len": cueLength,
        if (!mask.empty) "mask": mask.toJson(),
        if (basePlace case var p?) "place": [p.left, p.top, p.width, p.height],
      };

  /// fromJson reads a layer, and of what it saves only what its kind holds;
  /// null for a picture layer with no picture.
  static ImageLayer? fromJson(Map<String, dynamic> json) {
    var kind = LayerKind.fromName(jsonStr(json["k"]));
    bool flip(String key) => jsonBool(json[key], false);
    ImageMask mask() =>
        jsonSpec(json["mask"], ImageMask.fromJson, const ImageMask());
    LayerContent content;
    switch (kind) {
      case LayerKind.base:
        content = BaseContent(
            place: _basePlaceFromJson(json["place"]),
            flipX: flip("flipX"),
            flipY: flip("fy"));
      case LayerKind.picture:
        if (json["look"] case Map<String, dynamic> look) {
          content = PictureContent(PictureLook.fromJson(look),
              flipX: flip("flipX"), flipY: flip("fy"));
        } else {
          return null;
        }
      case LayerKind.fill:
        content = FillContent(
            PaintSpec.fromJson(json["fill"], const Color(0xFF000000)),
            mask: mask());
      case LayerKind.adjustment:
        content = AdjustmentContent(
            jsonSpec(json["adjust"], ImageAdjustment.fromJson,
                const ImageAdjustment()),
            mask: mask());
      case LayerKind.texture:
        content = TextureContent(
            jsonSpec(
                json["texture"], TextureSpec.fromJson, const TextureSpec()),
            mask: mask());
      case LayerKind.paint:
        content = PaintContent(strokesFromJson(json["strokes"]), mask: mask());
    }
    return settingsFromJson(json, content);
  }

  /// settingsFromJson is [content] with the settings as a layer [json]
  /// saves: what every kind has.
  static ImageLayer settingsFromJson(
          Map<String, dynamic> json, LayerContent content) =>
      ImageLayer.holding(
        content,
        id: content is BaseContent
            ? baseLayerId
            : jsonId(json["id"], newElementId()),
        name: jsonLabel(json["name"], ""),
        visible: !jsonBool(json["hide"], false),
        locked: jsonBool(json["lock"], false),
        loop: jsonSpec(json["loop"], ElementLoop.fromJson, const ElementLoop()),
        opacity: jsonDouble(json["op"], 1).clamp(0.0, 1.0),
        blend: LayerBlend.fromName(jsonStr(json["blend"])),
        clip: jsonBool(json["clip"], false),
        effects: layerEffectsFromJson(json["fx"]),
        cue: VectorCue.values.where((c) => c.name == json["cue"]).firstOrNull ??
            VectorCue.together,
        // A layer comes in within the longest a scene runs.
        cueGap: jsonDouble(json["gap"], 0)
            .clamp(-maxFrameCount.toDouble(), maxFrameCount.toDouble())
            .round(),
        cueLength: jsonNum(json["len"]) == null
            ? null
            : jsonDouble(json["len"], 1)
                .clamp(1.0, maxFrameCount.toDouble())
                .round(),
      );

  static Rect? _basePlaceFromJson(Object? raw) => switch (raw) {
        [num l, num t, num w, num h]
            when l.isFinite && t.isFinite && w.isFinite && h.isFinite =>
          Rect.fromLTWH(
              l.toDouble().clamp(-maxLayerPlace, maxLayerPlace),
              t.toDouble().clamp(-maxLayerPlace, maxLayerPlace),
              w.toDouble().clamp(0.0, maxLayerPlace),
              h.toDouble().clamp(0.0, maxLayerPlace)),
        _ => null,
      };
}

/// maxLayerPlace is how far, in [layerUnits], a base picture's place is
/// read as lying from its frame, and how large: a thousand frames, far past
/// where a picture is moved or grown to by hand, and few enough that what
/// it makes the frame grow to stays a size that can be drawn.
const double maxLayerPlace = 1000 * layerUnits;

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
/// [inner] goes: the middle two thirds, whole, covering little.
Rect placeFor(Rect inner, Size picture) {
  var room = Size(inner.width * 2 / 3, inner.height * 2 / 3);
  var aspect = picture.height <= 0 ? 1.0 : picture.width / picture.height;
  var w = room.width, h = w / aspect;
  if (h > room.height) {
    h = room.height;
    w = h * aspect;
  }
  return layerPlace(
      inner, Rect.fromCenter(center: inner.center, width: w, height: h));
}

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

// Which picture and which mask a layer has

/// lookOf is the picture layer [layerId] of [e] draws: the element's own for
/// the base layer, a picture layer's look, or null for a layer with none.
PictureLook? lookOf(ImageElement e, String layerId) =>
    switch (e.layerById(layerId)?.content) {
      BaseContent _ => e.baseLook,
      PictureContent c => c.look,
      _ => null,
    };

/// withLook is [e] with the picture lookOf gives for [layerId] as [look].
ImageElement withLook(ImageElement e, String layerId, PictureLook look) =>
    switch (e.layerById(layerId)?.content) {
      BaseContent _ => e.withBaseLook(look),
      PictureContent _ => e.withLayer(layerId, (l) => l.copyWith(look: look)),
      _ => e,
    };

/// maskOf is the mask over what layer [layerId] of [e] shows: the element's
/// for the base, a picture layer's look's, a framed layer's own over the
/// frame; null for no such layer.
ImageMask? maskOf(ImageElement e, String layerId) =>
    switch (e.layerById(layerId)?.content) {
      BaseContent _ => e.mask,
      PictureContent c => c.look.mask,
      FramedContent c => c.mask,
      null => null,
    };

/// withMask is [e] with [mask] as the mask maskOf gives for [layerId].
ImageElement withMask(ImageElement e, String layerId, ImageMask mask) =>
    switch (e.layerById(layerId)?.content) {
      BaseContent _ => e.copyWith(mask: mask),
      PictureContent _ ||
      FramedContent _ =>
        e.withLayer(layerId, (l) => l.masked(mask)),
      null => e,
    };

/// lookElementOf is lookOf for code written for a whole picture element:
/// for the base layer the element itself, whose picture it is; for a
/// picture layer its look standing as an element, its place the box (see
/// PictureLook.asElement); null for a layer with no picture.
ImageElement? lookElementOf(ImageElement e, String layerId) =>
    switch (e.layerById(layerId)?.content) {
      BaseContent _ => e,
      PictureContent c => c.look.asElement(),
      _ => null,
    };

/// withLookElement is [e] with [next] as what lookElementOf gives for
/// [layerId]: for the base, [next] is the element.
ImageElement withLookElement(
        ImageElement e, String layerId, ImageElement next) =>
    switch (e.layerById(layerId)?.content) {
      BaseContent _ => next,
      PictureContent _ => e.withLayer(
          layerId, (l) => l.copyWith(look: PictureLook.fromElement(next))),
      _ => e,
    };

/// layerName is what a layer is called in the layers list.
String layerName(ImageLayer layer, int index) {
  if (layer.name.isNotEmpty) return layer.name;
  return switch (layer.kind) {
    LayerKind.base => "Base picture",
    LayerKind.picture => "Picture ${index + 1}",
    LayerKind.fill => layer.fill.fades ? "Fade" : "Colour",
    LayerKind.adjustment => layer.adjust.kind.label,
    LayerKind.texture => layer.texture.kind.label,
    LayerKind.paint => "Paint",
  };
}

/// withPictureProportions is a picture layer's look, standing as an element
/// (see lookElementOf), with its place given [picture]'s proportions in a
/// frame at [inner], keeping width and middle.
ImageElement withPictureProportions(
    ImageElement look, Rect inner, Size picture) {
  if (picture.width <= 0 || picture.height <= 0) return look;
  var rect =
      layerRect(inner, Rect.fromLTWH(look.x, look.y, look.width, look.height));
  var height = rect.width * picture.height / picture.width;
  var place = layerPlace(inner,
      Rect.fromCenter(center: rect.center, width: rect.width, height: height));
  return look.withBase(
      x: place.left,
      y: place.top,
      width: place.width,
      height: place.height) as ImageElement;
}

// Arriving a layer at a time

/// layerNaturalTimes is each layer's (start, length) in its own frames
/// before fitting: starts by cue from the bottom's, lengths or [span].
List<(double, double)> layerNaturalTimes(List<ImageLayer> stack, int span) {
  var natural = <(double, double)>[];
  for (var (i, l) in stack.indexed) {
    var length = math.max(1, l.cueLength ?? span).toDouble();
    var start = 0.0;
    if (i > 0) {
      var (before, took) = natural[i - 1];
      start = switch (l.cue) {
        VectorCue.together => before,
        // A layer is never set to a time (see PartsCard): as after.
        VectorCue.after || VectorCue.at => before + took,
        VectorCue.gap => math.max(before, before + took + l.cueGap),
      };
    }
    natural.add((start, length));
  }
  return natural;
}

/// layerNaturalLength is how many of their own frames [stack]'s layers
/// take, first start to last finish.
double layerNaturalLength(List<ImageLayer> stack, int span) {
  var times = layerNaturalTimes(stack, span);
  if (times.isEmpty) return span.toDouble();
  return times.map((t) => t.$1 + t.$2).reduce(math.max);
}

/// layerTimes is each layer's (start, length) in frames from the arrival's
/// start, the whole scaled to fit the arrival's [span].
List<(double, double)> layerTimes(List<ImageLayer> stack, int span) {
  var natural = layerNaturalTimes(stack, span);
  if (natural.isEmpty) return natural;
  var whole = layerNaturalLength(stack, span);
  var k = whole <= 0 ? 1.0 : span / whole;
  return [for (var (s, l) in natural) (s * k, l * k)];
}

/// imageArrivalSpan is where [e]'s arrival starts on the timeline and how
/// many frames it takes at [rate], or null with none. See own_motion.dart.
(int, int)? imageArrivalSpan(ImageElement e, int rate) =>
    ownSpan(e, MotionKind.arrive, rate);

/// withLayerTimingBaked is [e] with its layers' timing written out in
/// timeline frames as it plays (lengths set, gaps scaled by the arrival's
/// stretch), so an edit to one layer is in frames that can be seen.
ImageElement withLayerTimingBaked(ImageElement e, int rate) {
  var span = imageArrivalSpan(e, rate)?.$2;
  if (span == null) return e;
  var stack = e.stack;
  var whole = layerNaturalLength(stack, span);
  var k = whole <= 0 ? 1.0 : span / whole;
  return e.withLayers([
    for (var l in stack)
      l.copyWith(
          cueLength: math.max(1, ((l.cueLength ?? span) * k).round()),
          cueGap: (l.cueGap * k).round())
  ]);
}

/// withLayerSpanFitted is [e] with its arrival covering every layer's.
ImageElement withLayerSpanFitted(ImageElement e, int rate) {
  var arrival = imageArrivalSpan(e, rate);
  if (arrival == null) return e;
  var (at, span) = arrival;
  var whole = layerNaturalLength(e.stack, span).round();
  if (whole == span || whole < 1) return e;
  return withOwnSpan(e, MotionKind.arrive, at, at + whole, rate)
      as ImageElement;
}

/// withLayerStartAt is [e] with layer [index] (not the first) cued to start
/// [start] layer frames into the arrival, never before the layer under it.
ImageElement withLayerStartAt(ImageElement e, int index, int start, int span) {
  var stack = e.stack;
  if (index <= 0 || index >= stack.length) return e;
  var (before, took) = layerNaturalTimes(stack, span)[index - 1];
  var end = (before + took).round();
  var id = stack[index].id;
  if (start <= before.round()) {
    return e.withLayer(
        id, (l) => l.copyWith(cue: VectorCue.together, cueGap: 0));
  }
  if (start == end) {
    return e.withLayer(id, (l) => l.copyWith(cue: VectorCue.after, cueGap: 0));
  }
  return e.withLayer(
      id, (l) => l.copyWith(cue: VectorCue.gap, cueGap: start - end));
}

ImageElement withLayerLength(ImageElement e, int index, int length) {
  var stack = e.stack;
  if (index < 0 || index >= stack.length) return e;
  return e.withLayer(
      stack[index].id, (l) => l.copyWith(cueLength: math.max(1, length)));
}

/// layersSequenced is whether [stack] comes in a layer at a time.
bool layersSequenced(List<ImageLayer> stack) =>
    stack.skip(1).any((l) => l.cue != VectorCue.together) ||
    stack.any((l) => l.cueLength != null);

/// withLayersStaggered is [e] with its layers coming in bottom first, each
/// starting a third of [span] before the one under it finishes.
ImageElement withLayersStaggered(ImageElement e, int span) {
  var overlap = -(span / 3).round();
  return e.withLayers([
    for (var (i, l) in e.stack.indexed)
      i == 0
          ? l.copyWith(cue: VectorCue.together, cueGap: 0, clearCueLength: true)
          : l.copyWith(
              cue: VectorCue.gap, cueGap: overlap, clearCueLength: true)
  ]);
}

ImageElement withLayersTogether(ImageElement e) => e.withLayers([
      for (var l in e.stack)
        l.copyWith(cue: VectorCue.together, cueGap: 0, clearCueLength: true)
    ]);

// Looks and actions

/// lookKinds are a look's layer kinds: what is done to a picture.
const lookKinds = {LayerKind.adjustment, LayerKind.texture, LayerKind.fill};

/// isPictureCopy is whether [l] is a copy of [e]'s own picture laid over or
/// under it -- what an action keeps as "a copy of the picture", since a
/// glow, a double exposure or a split of the colours is drawn from one.
bool isPictureCopy(ImageElement e, ImageLayer l) =>
    l.kind == LayerKind.picture && e.hasImage && l.look?.assetId == e.assetId;

/// inLook is whether layer [l] of [e] is part of its look: what a look or
/// an action keeps and what wearing another takes off.
bool inLook(ImageElement e, ImageLayer l) =>
    lookKinds.contains(l.kind) || isPictureCopy(e, l);

/// pictureCopy is a layer drawing [e]'s own picture over the frame, as the
/// base draws it -- its crop, cut-out and colours -- moved by [shift]:
/// across and down by fractions of the base's place, then sized by the
/// last two.
ImageLayer pictureCopy(ImageElement e,
    {List<double> shift = const [0, 0, 1, 1]}) {
  var base = e.stack.firstWhere((l) => l.isBase, orElse: () => ImageLayer.base);
  var at = base.place;
  var place = Rect.fromLTWH(at.left + shift[0] * at.width,
      at.top + shift[1] * at.height, at.width * shift[2], at.height * shift[3]);
  return ImageLayer.holding(
    PictureContent(
        e.baseLook.copyWith(
            outline: const ImageOutline(),
            clearFrame: true,
            place: place,
            turn: 0,
            keepsProportions: true),
        flipX: base.flipX,
        flipY: base.flipY),
    id: newElementId(),
    name: "Copy of the picture",
  );
}

/// lookData is [e]'s look for other pictures: its [inLook] layers, each
/// under or over the base, and the base's blend, opacity, effects. [only]
/// keeps just the layers with those ids (the base's settings count as the
/// base's id); null keeps them all.
Map<String, dynamic> lookData(ImageElement e, {Set<String>? only}) {
  var stack = e.stack;
  var baseAt = stack.indexWhere((l) => l.isBase);
  var base = stack[baseAt];
  var withBase = only == null || only.contains(base.id);
  var at = base.place;
  return {
    "base": {
      if (withBase && base.blend != LayerBlend.normal) "blend": base.blend.name,
      if (withBase && base.opacity != 1) "op": base.opacity,
      if (withBase && base.effects.isNotEmpty)
        "fx": [for (var f in base.effects) f.toJson()],
    },
    "layers": [
      for (var (i, l) in stack.indexed)
        if (inLook(e, l) && (only == null || only.contains(l.id)))
          if (isPictureCopy(e, l))
            {
              ...{
                for (var entry in l.toJson().entries)
                  if (entry.key != "look" && entry.key != "id")
                    entry.key: entry.value
              },
              // How it is coloured, never which picture.
              "copy": l.look!.colours.toJson(),
              "shift": [
                if (at.width == 0 || at.height == 0) ...[
                  0,
                  0,
                  1,
                  1
                ] else ...[
                  (l.place.left - at.left) / at.width,
                  (l.place.top - at.top) / at.height,
                  l.place.width / at.width,
                  l.place.height / at.height,
                ]
              ],
              "under": i < baseAt,
            }
          else
            {...l.toJson(), "under": i < baseAt}
    ],
  };
}

/// lookLayers are the layers [data] (see lookData) puts on [e], fresh,
/// under the base and over it.
(List<ImageLayer>, List<ImageLayer>) lookLayers(
    ImageElement e, Map<String, dynamic> data) {
  var under = <ImageLayer>[], over = <ImageLayer>[];
  if (data["layers"] case List raw) {
    // Each layer is drawn again for every one over it: a received action
    // is kept to as many as a person would make.
    for (var item in raw.take(maxImageLayers)) {
      if (item is! Map<String, dynamic>) continue;
      ImageLayer? layer;
      if (item["copy"] is Map) {
        if (!e.hasImage) continue;
        layer = _copyFrom(e, item);
      } else {
        layer = ImageLayer.fromJson(item);
        if (layer != null && !lookKinds.contains(layer.kind)) layer = null;
      }
      if (layer == null) continue;
      // Fresh ids: a look worn by two pictures is two sets of layers.
      layer = layer.copyWith(id: newElementId());
      (item["under"] == true ? under : over).add(layer);
    }
  }
  return (under, over);
}

/// _copyFrom is the copy of [e]'s picture an action's [item] describes.
ImageLayer _copyFrom(ImageElement e, Map<String, dynamic> item) {
  var shift = switch (item["shift"]) {
    [num x, num y, num w, num h] when w > 0 && h > 0 => [
        x.toDouble().clamp(-4.0, 4.0),
        y.toDouble().clamp(-4.0, 4.0),
        w.toDouble().clamp(0.05, 8.0),
        h.toDouble().clamp(0.05, 8.0),
      ],
    _ => const [0.0, 0.0, 1.0, 1.0],
  };
  var copy = pictureCopy(e, shift: shift);
  var colours = PictureColours.fromJson(
      {for (var c in (item["copy"] as Map).entries) "${c.key}": c.value});
  var settings = ImageLayer.settingsFromJson(
      item,
      PictureContent(copy.look!.copyWith(colours: colours),
          flipX: item.containsKey("flipX")
              ? jsonBool(item["flipX"], false)
              : copy.flipX,
          flipY: item.containsKey("fy")
              ? jsonBool(item["fy"], false)
              : copy.flipY));
  // Of its settings as a layer, a copy keeps how it is shown and blended.
  return ImageLayer.holding(
    settings.content,
    id: copy.id,
    name: settings.name.isEmpty ? copy.name : settings.name,
    visible: settings.visible,
    opacity: settings.opacity,
    blend: settings.blend,
    clip: settings.clip,
    effects: settings.effects,
  );
}

/// withLookApplied is [e] wearing the look [data] (see lookData). Replacing,
/// it takes the place of [e]'s own: pictures and paint kept, [inLook]
/// layers swapped, the base's settings as the look has them. Not replacing,
/// the look is added to what is there, as an action is: its layers over
/// (and under) those already there, its effects after the base's own.
ImageElement withLookApplied(ImageElement e, Map<String, dynamic> data,
    {bool replace = true}) {
  var kept = [
    for (var l in e.stack)
      if (!replace || !inLook(e, l)) l
  ];
  var (under, over) = lookLayers(e, data);
  var base = data["base"] is Map<String, dynamic>
      ? data["base"] as Map<String, dynamic>
      : const <String, dynamic>{};
  var effects = layerEffectsFromJson(base["fx"]);
  var stack = <ImageLayer>[];
  for (var l in kept) {
    if (l.isBase) {
      stack.addAll(under);
      stack.add(replace
          ? l.copyWith(
              blend: LayerBlend.fromName(jsonStr(base["blend"])),
              opacity: jsonDouble(base["op"], 1),
              effects: effects,
            )
          : l.copyWith(
              blend: base["blend"] == null
                  ? null
                  : LayerBlend.fromName(jsonStr(base["blend"])),
              opacity: base["op"] == null ? null : jsonDouble(base["op"], 1),
              effects:
                  [...l.effects, ...effects].take(maxLayerEffects).toList(),
            ));
    } else {
      stack.add(l);
    }
  }
  stack.addAll(over);
  return e.withLayers(stack);
}

/// lookSteps is how many steps [data] (see lookData) takes: its layers and
/// the base's effects.
int lookSteps(Map<String, dynamic> data) {
  var n = data["layers"] is List ? (data["layers"] as List).length : 0;
  if (data["base"] case {"fx": List fx}) n += fx.length;
  return n;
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
/// strokes to their brush's reach; not whole-frame layers or effects. Null
/// for nothing.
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
          var reach = s.radius * short;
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
        _ => _maskInPlace(l, at, shorter),
      },
  ]);
}
