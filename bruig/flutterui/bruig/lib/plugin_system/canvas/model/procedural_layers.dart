import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/model/layer_blend.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

export 'package:bruig/plugin_system/canvas/model/layer_blend.dart'
    show LayerBlend;

// procedural_layers.dart is the patterns laid over a background's own, each
// a whole background recipe laid on with an opacity and a blend.

/// BackgroundLayer is one pattern laid over a background. Its [spec]'s
/// pattern is drawn with its own turn, fades and finish (opacity, blur,
/// glow, focus, clear), and a plain layer's base colour; its light, grain,
/// scanlines, grade and vignette are not, being the background's. It keeps
/// the background's time at its own speed.
class BackgroundLayer {
  final ProceduralSpec spec;
  final double opacity;
  final LayerBlend blend;
  final bool visible;

  const BackgroundLayer({
    required this.spec,
    this.opacity = 1,
    this.blend = LayerBlend.normal,
    this.visible = true,
  });

  BackgroundLayer copyWith({
    ProceduralSpec? spec,
    double? opacity,
    LayerBlend? blend,
    bool? visible,
  }) =>
      BackgroundLayer(
        spec: spec ?? this.spec,
        opacity: opacity ?? this.opacity,
        blend: blend ?? this.blend,
        visible: visible ?? this.visible,
      );

  /// mapColours maps the layer's pattern, shown only while the layer is
  /// visible and not wholly faded out, and then only what a layer draws.
  BackgroundLayer mapColours(ColourMap f) {
    var next =
        spec.mapColours(f.shownOnlyIf(visible && opacity > 0), asLayer: true);
    return identical(next, spec) ? this : copyWith(spec: next);
  }

  Map<String, dynamic> toJson() => {
        // A layer's own layers are not drawn, so they are not kept.
        "spec": spec.copyWith(layers: const []).toJson(),
        if (opacity != 1) "opacity": opacity,
        if (blend != LayerBlend.normal) "blend": blend.name,
        if (!visible) "hidden": true,
      };

  factory BackgroundLayer.fromJson(Map<String, dynamic> json) =>
      BackgroundLayer(
        spec: json["spec"] is Map
            ? ProceduralSpec.fromJson(
                    (json["spec"] as Map).cast<String, dynamic>())
                .copyWith(layers: const [])
            : const ProceduralSpec(),
        opacity: jsonDouble(json["opacity"], 1).clamp(0.0, 1.0),
        blend: LayerBlend.fromName(jsonStr(json["blend"])),
        visible: !jsonBool(json["hidden"], false),
      );
}
