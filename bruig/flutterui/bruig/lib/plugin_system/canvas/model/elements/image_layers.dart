import 'dart:convert';
import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';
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
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

export 'package:bruig/plugin_system/canvas/model/layer_blend.dart'
    show LayerBlend;

// image_layers.dart is the layers an Image element is composited from: what
// each holds, its settings as a layer, and which picture and mask it has.
// The element's own fields are the base layer, which fills the frame, so a
// picture with no layers is a stack of one. Other layers (placed pictures,
// fills, adjustments, textures, paint) each have their own blend, opacity
// and clipping. Where they sit is layer_space.dart; how they arrive one at
// a time, layer_timing.dart; a look carried to another picture,
// look_actions.dart.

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
  base("Base picture"),

  /// picture is another picture, placed anywhere in the frame.
  picture("Picture"),

  /// fill is a colour or a fade over the whole frame.
  fill("Colour fill"),

  /// adjustment changes the layers under it. See image_adjustment.dart.
  adjustment("Adjustment"),

  /// texture draws grain, paper and the like (image_effects.dart).
  texture("Texture"),

  /// paint is brushwork laid over the layers under it. See image_strokes.dart.
  paint("Paint");

  /// label is the kind's name, as a person sees it on a layer's row, on the
  /// tile that adds one, and over its settings. A layer's own name is
  /// layerName's.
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

  /// isRetouchLayer marks the picture's Retouch layer, which retouching
  /// across the whole frame paints on (ImageLayer.retouching): known by what
  /// it is, so a layer a person names Retouch is not taken for it.
  final bool isRetouchLayer;

  const PaintContent(this.strokes, {super.mask, this.isRetouchLayer = false});

  @override
  LayerKind get kind => LayerKind.paint;

  @override
  PaintContent withMask(ImageMask mask) =>
      PaintContent(strokes, mask: mask, isRetouchLayer: isRetouchLayer);

  @override
  PaintContent mapColours(ColourMap f) {
    var next = mappedList(strokes, (s) => s.mapColours(f));
    return identical(next, strokes)
        ? this
        : PaintContent(next, mask: mask, isRetouchLayer: isRetouchLayer);
  }
}

/// retouchLayerName is the Retouch layer's name as made, and how a file
/// with no mark on it knows the layer (see PaintContent.isRetouchLayer).
const retouchLayerName = "Retouch";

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
  /// A layer has no time of its own, so [VectorCue.at] (a drawing's shapes
  /// can be set to one) is drawn as after; the panel never offers it.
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

  /// isPicture is whether this layer is a picture: the element's own or
  /// another, each with a look of its own (see lookOf).
  bool get isPicture => content is BaseContent || content is PictureContent;

  /// placedIn is whether this layer is a picture with a place of its own
  /// in [e]'s frame, moved, sized and turned as a layer: a picture layer,
  /// or the base once there are layers over it. A plain picture's base is
  /// its frame, placed as the element is.
  bool placedIn(ImageElement e) => isPicture && (!isBase || e.layered);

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

  /// isRetouchLayer is whether this is the picture's Retouch layer (see
  /// PaintContent.isRetouchLayer).
  bool get isRetouchLayer => switch (content) {
        PaintContent c => c.isRetouchLayer,
        _ => false,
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
          id: newElementId(), blend: kind.blend);

  factory ImageLayer.painting() =>
      ImageLayer.holding(const PaintContent([]), id: newElementId());

  /// retouching is a new Retouch layer: the paint layer retouching across
  /// the whole frame goes on.
  factory ImageLayer.retouching() =>
      ImageLayer.holding(const PaintContent([], isRetouchLayer: true),
          id: newElementId(), name: retouchLayerName);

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
        PaintContent c => PaintContent(strokes ?? c.strokes,
            mask: c.mask, isRetouchLayer: c.isRetouchLayer),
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
        FramedContent _ => this,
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
        // Not "fx", which is the effects'; so the pair is "flipX" and "fy",
        // as layers have always been saved.
        if (flipX) "flipX": true,
        if (flipY) "fy": true,
        if (content case FillContent c) "fill": c.fill.toJson(),
        if (content case AdjustmentContent c) "adjust": c.adjust.toJson(),
        if (content case TextureContent c) "texture": c.texture.toJson(),
        if (effects.isNotEmpty) "fx": [for (var f in effects) f.toJson()],
        if (strokes.isNotEmpty) "strokes": [for (var s in strokes) s.toJson()],
        // Left out where the name already says it (_isRetouchLayerFromJson).
        if (content case PaintContent c
            when c.isRetouchLayer != (name == retouchLayerName))
          "retouch": c.isRetouchLayer,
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
        content = PaintContent(strokesFromJson(json["strokes"]),
            mask: mask(), isRetouchLayer: _isRetouchLayerFromJson(json));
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

  /// _isRetouchLayerFromJson is whether a saved paint layer is the Retouch
  /// layer. An older build's file has no mark and knows the layer only by
  /// its name, so a missing mark is read from the name, and the mark is
  /// saved wherever the name would say otherwise.
  static bool _isRetouchLayerFromJson(Map<String, dynamic> json) => jsonBool(
      json["retouch"], jsonLabel(json["name"], "") == retouchLayerName);

  static Rect? _basePlaceFromJson(Object? raw) => switch (raw) {
        [num l, num t, num w, num h]
            when l.isFinite && t.isFinite && w.isFinite && h.isFinite =>
          Rect.fromLTWH(
              l.toDouble().clamp(-_maxLayerPlace, _maxLayerPlace),
              t.toDouble().clamp(-_maxLayerPlace, _maxLayerPlace),
              w.toDouble().clamp(0.0, _maxLayerPlace),
              h.toDouble().clamp(0.0, _maxLayerPlace)),
        _ => null,
      };
}

/// _maxLayerPlace is how far, in [layerUnits], a base picture's place is
/// read as lying from its frame, and how large: a thousand frames, far past
/// where a picture is moved or grown to by hand, and few enough that what
/// it makes the frame grow to stays a size that can be drawn.
const double _maxLayerPlace = 1000 * layerUnits;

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

/// layerName is what a layer is called: its own name, or what it is, in
/// its kind's words (LayerKind.label) where nothing finer says more. A
/// picture layer is numbered by its [index] in the stack, where one is
/// given, as the layers list tells them apart.
String layerName(ImageLayer layer, [int? index]) {
  if (layer.name.isNotEmpty) return layer.name;
  return switch (layer.content) {
    PictureContent _ when index != null => "${layer.kind.label} ${index + 1}",
    FillContent c when c.fill.fades => "Fade",
    AdjustmentContent c => c.adjust.kind.label,
    TextureContent c => c.texture.kind.label,
    BaseContent _ ||
    PictureContent _ ||
    FillContent _ ||
    PaintContent _ =>
      layer.kind.label,
  };
}
