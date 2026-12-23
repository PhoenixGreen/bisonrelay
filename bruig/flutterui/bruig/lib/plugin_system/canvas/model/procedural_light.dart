import 'dart:ui' show Color;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

// procedural_light.dart is the light thrown across a generated background.
// It is drawn over the finished pattern, so it works on every style and a
// new style needs no lighting code.

/// LightSpec is one light (a spotlight) over a background.
class LightSpec {
  /// on is whether there is a light at all; off by default.
  final bool on;

  /// color is the colour of the light itself, not the surface.
  final Color color;

  /// brightness is how strong it is; past one it burns towards white.
  final double brightness;

  /// size is the pool's radius as a fraction of the longer side, so it holds
  /// at any export width.
  final double size;

  /// falloff is how sharply the light stops: 0 fades out from the middle, 1
  /// is a hard-edged circle.
  final double falloff;

  /// x and y are where it is, 0 to 1 from the left and top.
  final double x;
  final double y;

  /// direction is the compass bearing the light is thrown along, in degrees
  /// (0 up, 90 right). It shows only with [reach]: straight on is a circle.
  /// It runs a whole turn either way, to directionMost.
  final double direction;
  static const double directionMost = 360;

  /// reach is how far the light rakes: 0 is straight on (a round pool), 1
  /// almost along the surface (a long one). The pool is thrown forward from
  /// [x], [y], so they place its near edge, not its middle.
  final double reach;

  const LightSpec({
    this.on = false,
    this.color = const Color(0xFFFFF2D0),
    this.brightness = 0.8,
    this.size = 0.45,
    this.falloff = 0.35,
    this.x = 0.5,
    this.y = 0.3,
    this.direction = 180,
    this.reach = 0,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = LightSpec();

  LightSpec copyWith({
    bool? on,
    Color? color,
    double? brightness,
    double? size,
    double? falloff,
    double? x,
    double? y,
    double? direction,
    double? reach,
  }) =>
      LightSpec(
        on: on ?? this.on,
        color: color ?? this.color,
        brightness: brightness ?? this.brightness,
        size: size ?? this.size,
        falloff: falloff ?? this.falloff,
        x: x ?? this.x,
        y: y ?? this.y,
        direction: direction ?? this.direction,
        reach: reach ?? this.reach,
      );

  /// mapColours maps the light's colour, shown only while the light is on
  /// (as it is saved).
  LightSpec mapColours(ColourMap f) {
    var next = f(color, shown: on);
    return next == color ? this : copyWith(color: next);
  }

  Map<String, dynamic> toJson() => {
        "on": on,
        "color": colorToJson(color),
        "brightness": brightness,
        "size": size,
        "falloff": falloff,
        "x": x,
        "y": y,
        "direction": direction,
        "reach": reach,
      };

  factory LightSpec.fromJson(Map<String, dynamic> json) => LightSpec(
        on: jsonBool(json["on"], false),
        color: colorFromJson(json["color"], _defaults.color),
        brightness: jsonDouble(json["brightness"], _defaults.brightness)
            .clamp(0.0, 2.0),
        size: jsonDouble(json["size"], _defaults.size).clamp(0.01, 3.0),
        falloff: jsonDouble(json["falloff"], _defaults.falloff).clamp(0.0, 1.0),
        x: jsonDouble(json["x"], _defaults.x).clamp(-1.0, 2.0),
        y: jsonDouble(json["y"], _defaults.y).clamp(-1.0, 2.0),
        direction: jsonDouble(json["direction"], _defaults.direction)
            .clamp(-directionMost, directionMost),
        reach: jsonDouble(json["reach"], _defaults.reach).clamp(0.0, 1.0),
      );
}

/// MetalSpec is the Metal background's own settings. The shared colours
/// are the metal (base), the sheen along the brushing (main) and the rust
/// (accent).
class MetalSpec {
  /// roughness is how coarse the brushing is: 0 almost glassy, 1 heavily
  /// ground.
  final double roughness;

  /// rust is how far the corrosion has spread, from none to eaten through.
  final double rust;

  /// damage is the knocks: scratches across the grain and dents in it.
  final double damage;

  /// shine is polished against matt: the highlight's width and strength.
  final double shine;

  const MetalSpec({
    this.roughness = 0.45,
    this.rust = 0,
    this.damage = 0.15,
    this.shine = 0.55,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = MetalSpec();

  MetalSpec copyWith({
    double? roughness,
    double? rust,
    double? damage,
    double? shine,
  }) =>
      MetalSpec(
        roughness: roughness ?? this.roughness,
        rust: rust ?? this.rust,
        damage: damage ?? this.damage,
        shine: shine ?? this.shine,
      );

  Map<String, dynamic> toJson() => {
        "roughness": roughness,
        "rust": rust,
        "damage": damage,
        "shine": shine,
      };

  factory MetalSpec.fromJson(Map<String, dynamic> json) => MetalSpec(
        roughness:
            jsonDouble(json["roughness"], _defaults.roughness).clamp(0.0, 1.0),
        rust: jsonDouble(json["rust"], _defaults.rust).clamp(0.0, 1.0),
        damage: jsonDouble(json["damage"], _defaults.damage).clamp(0.0, 1.0),
        shine: jsonDouble(json["shine"], _defaults.shine).clamp(0.0, 1.0),
      );
}
