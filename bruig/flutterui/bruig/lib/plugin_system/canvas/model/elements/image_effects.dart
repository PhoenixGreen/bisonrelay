import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';
import 'package:bruig/plugin_system/canvas/model/layer_blend.dart';

// image_effects.dart holds the effects done to a layer as it is drawn
// (shadow, glow, blur) and what a texture layer draws (grain, paper...).
// Both list their settings per kind as AdjustParams. Distances are
// thousandths of the frame's shorter side, so a shadow scales with the
// picture.

enum EffectKind {
  dropShadow("Drop shadow", [
    AdjustParam("angle", "Angle", 0, 360, 135, percent: false),
    AdjustParam("distance", "Distance", 0, 200, 12, percent: false),
    AdjustParam("blur", "Blur", 0, 200, 18, percent: false),
    AdjustParam("spread", "Spread", 0, 100, 0, percent: false),
    AdjustParam("opacity", "Opacity", 0, 1, 0.6),
  ]),
  outerGlow("Outer glow", [
    AdjustParam("size", "Size", 0, 200, 30, percent: false),
    AdjustParam("spread", "Spread", 0, 100, 6, percent: false),
    AdjustParam("opacity", "Opacity", 0, 1, 0.8),
  ]),
  innerShadow("Inner shadow", [
    AdjustParam("angle", "Angle", 0, 360, 135, percent: false),
    AdjustParam("distance", "Distance", 0, 200, 8, percent: false),
    AdjustParam("blur", "Blur", 0, 200, 14, percent: false),
    AdjustParam("opacity", "Opacity", 0, 1, 0.6),
  ]),
  blur("Blur", [
    AdjustParam("amount", "Amount", 0, 200, 8, percent: false),
  ]),
  motionBlur("Motion blur", [
    AdjustParam("angle", "Angle", 0, 360, 0, percent: false),
    AdjustParam("distance", "Distance", 0, 400, 40, percent: false),
  ]),
  zoomBlur("Zoom blur", [
    AdjustParam("amount", "Amount", 0, 1, 0.15),
    AdjustParam("x", "Across", 0, 1, 0.5),
    AdjustParam("y", "Down", 0, 1, 0.5),
  ]),
  fringe("Colour fringe", [
    AdjustParam("angle", "Angle", 0, 360, 0, percent: false),
    AdjustParam("distance", "Distance", 0, 60, 4, percent: false),
  ]);

  final String label;
  final List<AdjustParam> params;
  const EffectKind(this.label, this.params);

  static EffectKind fromName(String? name) => values
      .firstWhere((k) => k.name == name, orElse: () => EffectKind.dropShadow);

  /// reach is how far past the layer [f], one of this kind, draws, in
  /// thousandths of the frame's shorter side: what a picture that is not
  /// cut to its frame is drawn in room for. A blur is a sigma of half its
  /// figure and fades out over three of those, so it reaches one and a half
  /// times its figure. Never less than it draws.
  double reach(LayerEffect f) => switch (this) {
        dropShadow =>
          f.value("distance") + f.value("blur") * 1.5 + f.value("spread"),
        outerGlow => f.value("size") * 1.5 + f.value("spread"),
        // Drawn on the layer alone, so it reaches nothing past it; given a
        // shadow's room all the same, which costs a little and cuts nothing.
        innerShadow => f.value("distance") + f.value("blur") * 1.5,
        blur => f.value("amount") * 1.5,
        // Its copies spread half the distance either way: the whole of it
        // is room to spare.
        motionBlur => f.value("distance"),
        // How much bigger its last copy is: of the whole frame, not of a
        // thousandth of it.
        zoomBlur => f.value("amount") * 1000,
        fringe => f.value("distance"),
      };

  bool get usesColour =>
      this == dropShadow || this == outerGlow || this == innerShadow;

  Color get _startColour =>
      this == outerGlow ? const Color(0xFFFFE9A8) : const Color(0xFF000000);
}

class LayerEffect {
  final EffectKind kind;
  final bool on;
  final Map<String, double> values;
  final Color? _colour;

  const LayerEffect({
    required this.kind,
    this.on = true,
    this.values = const {},
    Color? colour,
  }) : _colour = colour;

  Color get colour => _colour ?? kind._startColour;

  double value(String key) => ParamValues.value(kind.params, values, key);

  LayerEffect copyWith(
          {bool? on, Map<String, double>? values, Color? colour}) =>
      LayerEffect(
          kind: kind,
          on: on ?? this.on,
          values: values ?? this.values,
          colour: colour ?? _colour);

  /// mapColours maps the colour it was given, shown while it is on and of a
  /// kind drawn in a colour. With none given it draws in its kind's own,
  /// which is not the design's and is left alone.
  LayerEffect mapColours(ColourMap f) {
    var c = _colour;
    if (c == null) return this;
    var next = f(c, shown: on && kind.usesColour);
    return next == c ? this : copyWith(colour: next);
  }

  LayerEffect withValue(String key, double v) =>
      copyWith(values: ParamValues.withValue(kind.params, values, key, v));

  Map<String, dynamic> toJson() {
    var kept = ParamValues.within(kind.params, values);
    return {
      "k": kind.name,
      if (!on) "off": true,
      if (kept.isNotEmpty) "v": kept,
      if (_colour != null) "c": colorToJson(_colour),
    };
  }

  factory LayerEffect.fromJson(Map<String, dynamic> json) {
    var kind = EffectKind.fromName(jsonStr(json["k"]));
    return LayerEffect(
      kind: kind,
      on: !jsonBool(json["off"], false),
      values: ParamValues.fromJson(kind.params, json["v"]),
      colour: json["c"] == null ? null : colorFromJson(json["c"]),
    );
  }
}

/// layerEffectsFromJson reads a layer's effects, no more than
/// [maxLayerEffects] of them.
List<LayerEffect> layerEffectsFromJson(Object? raw) =>
    jsonObjects(raw, LayerEffect.fromJson, most: maxLayerEffects);

/// TextureKind is what a texture layer draws. [mode] is the texture
/// shader's mode, as an adjustment's is.
enum TextureKind {
  grain("Film grain", 0, LayerBlend.overlay, [
    AdjustParam("size", "Size", 0.5, 20, 1.5, decimals: 1, percent: false),
    AdjustParam("amount", "Amount", 0, 1, 0.4),
    AdjustParam("colourful", "Colour", 0, 1, 0),
  ]),
  paper("Paper", 1, LayerBlend.multiply, [
    AdjustParam("scale", "Scale", 5, 400, 60, percent: false),
    AdjustParam("fibres", "Fibres", 0, 1, 0.5),
    AdjustParam("amount", "Amount", 0, 1, 0.5),
  ]),
  grunge("Grunge", 2, LayerBlend.multiply, [
    AdjustParam("scale", "Scale", 5, 600, 120, percent: false),
    AdjustParam("cover", "Cover", 0, 1, 0.35),
    AdjustParam("roughness", "Roughness", 0, 1, 0.6),
  ]),
  dust("Dust and scratches", 3, LayerBlend.screen, [
    AdjustParam("specks", "Specks", 0, 1, 0.3),
    AdjustParam("scratches", "Scratches", 0, 1, 0.3),
    AdjustParam("size", "Size", 0.5, 10, 2, decimals: 1, percent: false),
  ]),
  vignette("Vignette", 4, LayerBlend.multiply, [
    AdjustParam("radius", "Radius", 0, 1, 0.55),
    AdjustParam("softness", "Softness", 0, 1, 0.5),
    AdjustParam("roundness", "Roundness", 0, 1, 0.5),
  ]),
  lightLeak("Light leak", 5, LayerBlend.screen, [
    AdjustParam("size", "Size", 0, 1, 0.5),
    AdjustParam("softness", "Softness", 0, 1, 0.7),
    AdjustParam("strength", "Strength", 0, 1, 0.8),
  ]),
  halftone("Halftone dots", 6, LayerBlend.multiply, [
    AdjustParam("cell", "Cell", 2, 100, 10, percent: false),
    AdjustParam("angle", "Angle", 0, 90, 45, percent: false),
    AdjustParam("dot", "Dot", 0, 1, 0.4),
  ]),
  lines("Scan lines", 7, LayerBlend.multiply, [
    AdjustParam("spacing", "Spacing", 1, 100, 6, percent: false),
    AdjustParam("thickness", "Thickness", 0, 1, 0.4),
    AdjustParam("angle", "Angle", 0, 180, 0, percent: false),
  ]);

  final String label;
  final int mode;

  /// blend is the blend a new layer of this texture starts with: grain
  /// lies over a picture, paper under its colours.
  final LayerBlend blend;
  final List<AdjustParam> params;
  const TextureKind(this.label, this.mode, this.blend, this.params);

  static TextureKind fromName(String? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => TextureKind.grain);

  Color get _startColour => switch (this) {
        paper => const Color(0xFFE9DFCB),
        grunge => const Color(0xFF3B3226),
        dust => const Color(0xFFFFFFFF),
        vignette => const Color(0xFF000000),
        lightLeak => const Color(0xFFFF7A2E),
        halftone || lines => const Color(0xFF1A1A1A),
        grain => const Color(0xFF808080),
      };

  Color get _startSecond =>
      this == lightLeak ? const Color(0xFFFFD25E) : const Color(0xFFFFFFFF);

  bool get usesColour => this != grain;
  bool get usesSecond => this == lightLeak;
}

class TextureSpec {
  final TextureKind kind;
  final Map<String, double> values;
  final Color? _colour, _second;

  /// seed picks which grain, which blotches, which leak: the same seed draws
  /// the same texture every time.
  final int seed;

  const TextureSpec({
    this.kind = TextureKind.grain,
    this.values = const {},
    Color? colour,
    Color? second,
    this.seed = 1,
  })  : _colour = colour,
        _second = second;

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = TextureSpec();

  Color get colour => _colour ?? kind._startColour;
  Color get second => _second ?? kind._startSecond;

  double value(String key) => ParamValues.value(kind.params, values, key);

  TextureSpec copyWith({
    TextureKind? kind,
    Map<String, double>? values,
    Color? colour,
    Color? second,
    int? seed,
    bool plainColours = false,
  }) =>
      TextureSpec(
        kind: kind ?? this.kind,
        values: values ?? this.values,
        colour: plainColours ? null : colour ?? _colour,
        second: plainColours ? null : second ?? _second,
        seed: seed ?? this.seed,
      );

  /// mapColours maps the colours it was given, the second shown only for a
  /// kind that uses one. One not given is its kind's own, which is not the
  /// design's and is left alone.
  TextureSpec mapColours(ColourMap f) {
    var p = ColourPass(f);
    var colour = p.orNone(_colour);
    var second = p.orNone(_second, shown: kind.usesSecond);
    if (!p.changed) return this;
    return copyWith(colour: colour, second: second);
  }

  TextureSpec withValue(String key, double v) =>
      copyWith(values: ParamValues.withValue(kind.params, values, key, v));

  Map<String, dynamic> toJson() {
    var kept = ParamValues.within(kind.params, values);
    return {
      "k": kind.name,
      if (kept.isNotEmpty) "v": kept,
      if (_colour != null) "c": colorToJson(_colour),
      if (_second != null) "c2": colorToJson(_second),
      if (seed != _defaults.seed) "seed": seed,
    };
  }

  factory TextureSpec.fromJson(Map<String, dynamic> json) {
    var kind = TextureKind.fromName(jsonStr(json["k"]));
    return TextureSpec(
      kind: kind,
      values: ParamValues.fromJson(kind.params, json["v"]),
      colour: json["c"] == null ? null : colorFromJson(json["c"]),
      second: json["c2"] == null ? null : colorFromJson(json["c2"]),
      seed: jsonDouble(json["seed"], _defaults.seed.toDouble()).round(),
    );
  }
}
