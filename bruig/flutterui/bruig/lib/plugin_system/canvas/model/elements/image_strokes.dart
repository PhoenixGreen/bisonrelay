import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

// image_strokes.dart is brushwork: paint on a paint layer, and retouching
// (clone, heal, dodge, burn, blur) done to a picture. Kept as strokes, not
// pixels: far smaller, and sharp at any export size. Paint points are
// fractions of the frame; retouching points fractions of the picture, so
// they stay on the blemish however the picture is moved or cropped.

enum StrokeKind {
  /// paint lays colour on a paint layer; erase takes it off again.
  paint("Paint"),
  erase("Erase"),

  /// clone copies the picture from somewhere else onto where it goes.
  clone("Clone"),

  /// heal fills where it goes with the colours round it.
  heal("Spot heal"),

  /// dodge lightens, burn darkens.
  dodge("Dodge"),
  burn("Burn"),

  /// blur softens what it goes over; sharpen crisps it.
  blur("Blur"),
  sharpen("Sharpen"),

  /// smudge drags colour along the way the brush goes.
  smudge("Smudge");

  final String label;
  const StrokeKind(this.label);

  static StrokeKind fromName(String? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => StrokeKind.paint);

  /// retouches is whether it is done to a picture, not a paint layer.
  bool get retouches => this != paint && this != erase;
}

/// BrushTip is the shape of a brush and how the pen drives it. The default
/// is the plain round brush, which a stroke saved without a tip uses.
class BrushTip {
  /// roundness is how round the tip is: 1 a circle, near 0 a flat nib.
  final double roundness;

  /// angle is which way a flat nib lies, in degrees from across.
  final double angle;

  /// followTilt turns the nib the way the pen leans, as a real nib does.
  final bool followTilt;

  /// spacing is how far apart the dabs are, as a share of the tip's width.
  final double spacing;

  /// scatter throws each dab off the line by up to this share of the tip.
  final double scatter;

  /// grain leaves gaps in the paint, as a pencil or chalk on paper does.
  final double grain;

  /// pressureSize is how much a light touch thins the line, pressureOpacity
  /// how much it fades it: nothing at 0, all of it at 1.
  final double pressureSize;
  final double pressureOpacity;

  /// pressureCurve shapes the pen's pressure: under 1 a light hand gets a
  /// full line sooner, over 1 it takes a firm press to get there.
  final double pressureCurve;

  /// tiltSize widens the line as the pen leans over, as a pencil's side does.
  final double tiltSize;

  const BrushTip({
    this.roundness = 1,
    this.angle = 0,
    this.followTilt = false,
    this.spacing = 0.2,
    this.scatter = 0,
    this.grain = 0,
    this.pressureSize = 0.75,
    this.pressureOpacity = 0,
    this.pressureCurve = 1,
    this.tiltSize = 0,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = BrushTip();

  BrushTip copyWith({
    double? roundness,
    double? angle,
    bool? followTilt,
    double? spacing,
    double? scatter,
    double? grain,
    double? pressureSize,
    double? pressureOpacity,
    double? pressureCurve,
    double? tiltSize,
  }) =>
      BrushTip(
        roundness: roundness ?? this.roundness,
        angle: angle ?? this.angle,
        followTilt: followTilt ?? this.followTilt,
        spacing: spacing ?? this.spacing,
        scatter: scatter ?? this.scatter,
        grain: grain ?? this.grain,
        pressureSize: pressureSize ?? this.pressureSize,
        pressureOpacity: pressureOpacity ?? this.pressureOpacity,
        pressureCurve: pressureCurve ?? this.pressureCurve,
        tiltSize: tiltSize ?? this.tiltSize,
      );

  bool get plain => this == const BrushTip();

  @override
  bool operator ==(Object other) =>
      other is BrushTip &&
      other.roundness == roundness &&
      other.angle == angle &&
      other.followTilt == followTilt &&
      other.spacing == spacing &&
      other.scatter == scatter &&
      other.grain == grain &&
      other.pressureSize == pressureSize &&
      other.pressureOpacity == pressureOpacity &&
      other.pressureCurve == pressureCurve &&
      other.tiltSize == tiltSize;

  @override
  int get hashCode => Object.hash(roundness, angle, followTilt, spacing,
      scatter, grain, pressureSize, pressureOpacity, pressureCurve, tiltSize);

  Map<String, dynamic> toJson() => {
        if (roundness != _defaults.roundness) "round": roundness,
        if (angle != _defaults.angle) "angle": angle,
        if (followTilt) "followTilt": true,
        if (spacing != _defaults.spacing) "spacing": spacing,
        if (scatter != _defaults.scatter) "scatter": scatter,
        if (grain != _defaults.grain) "grain": grain,
        if (pressureSize != _defaults.pressureSize) "pSize": pressureSize,
        if (pressureOpacity != _defaults.pressureOpacity)
          "pOpacity": pressureOpacity,
        if (pressureCurve != _defaults.pressureCurve) "pCurve": pressureCurve,
        if (tiltSize != _defaults.tiltSize) "tiltSize": tiltSize,
      };

  factory BrushTip.fromJson(Object? raw) {
    if (raw is! Map) return const BrushTip();
    double n(String k, double d, double lo, double hi) =>
        (raw[k] is num ? (raw[k] as num).toDouble() : d).clamp(lo, hi);
    return BrushTip(
      roundness: n("round", 1, 0.05, 1),
      angle: n("angle", 0, -180, 180),
      followTilt: raw["followTilt"] == true,
      spacing: n("spacing", 0.2, 0.02, 2),
      scatter: n("scatter", 0, 0, 2),
      grain: n("grain", 0, 0, 1),
      pressureSize: n("pSize", 0.75, 0, 1),
      pressureOpacity: n("pOpacity", 0, 0, 1),
      pressureCurve: n("pCurve", 1, 0.2, 5),
      tiltSize: n("tiltSize", 0, 0, 3),
    );
  }
}

/// BrushPreset is a brush with a name: a tip, and the size, softness and
/// strength it is usually used at.
class BrushPreset {
  final String id;
  final String name;
  final double size;
  final double hardness;
  final double strength;
  final BrushTip tip;

  const BrushPreset(this.id, this.name,
      {this.size = 0.03,
      this.hardness = 0.6,
      this.strength = 1,
      this.tip = const BrushTip()});

  Map<String, dynamic> toJson() => {
        "size": size,
        "hardness": hardness,
        "strength": strength,
        "tip": tip.toJson(),
      };

  factory BrushPreset.fromJson(
          String id, String name, Map<String, dynamic> j) =>
      BrushPreset(id, name,
          size: jsonDouble(j["size"], 0.03).clamp(0.001, 0.5),
          hardness: jsonDouble(j["hardness"], 0.6).clamp(0.0, 1.0),
          strength: jsonDouble(j["strength"], 1).clamp(0.01, 1.0),
          tip: BrushTip.fromJson(j["tip"]));
}

/// brushPresets are the brushes that come with the canvas.
const brushPresets = [
  BrushPreset("round", "Round"),
  BrushPreset("ink", "Ink pen",
      size: 0.012,
      hardness: 1,
      tip: BrushTip(spacing: 0.08, pressureSize: 0.95, pressureCurve: 1.4)),
  BrushPreset("pencil", "Pencil",
      size: 0.005,
      hardness: 0.9,
      tip: BrushTip(
          spacing: 0.15,
          grain: 0.55,
          pressureSize: 0.3,
          pressureOpacity: 0.6,
          tiltSize: 1.5)),
  BrushPreset("marker", "Marker",
      size: 0.025,
      hardness: 0.85,
      strength: 0.8,
      tip: BrushTip(roundness: 0.35, angle: 45, pressureSize: 0.1)),
  BrushPreset("calligraphy", "Calligraphy",
      size: 0.03,
      hardness: 0.95,
      tip: BrushTip(
          roundness: 0.15,
          angle: 40,
          followTilt: true,
          spacing: 0.06,
          pressureSize: 0.6)),
  BrushPreset("airbrush", "Airbrush",
      size: 0.06,
      hardness: 0,
      strength: 0.35,
      tip: BrushTip(spacing: 0.1, pressureSize: 0.2, pressureOpacity: 0.8)),
  BrushPreset("watercolour", "Watercolour",
      size: 0.05,
      hardness: 0.1,
      strength: 0.25,
      tip: BrushTip(spacing: 0.05, scatter: 0.1, pressureOpacity: 0.6)),
  BrushPreset("chalk", "Chalk",
      size: 0.03,
      hardness: 0.6,
      tip: BrushTip(spacing: 0.25, scatter: 0.3, grain: 0.7, tiltSize: 1)),
  BrushPreset("splatter", "Splatter",
      size: 0.02,
      hardness: 0.9,
      tip: BrushTip(spacing: 0.6, scatter: 1.2, grain: 0.3, pressureSize: 0.5)),
];

/// BrushPath is what every mark a round brush makes has: the line it went
/// along, the pen's pressure at each point, and the brush's size, hardness
/// and strength. Paint and retouching (StrokeMark), a mask's marks
/// (MaskMark) and the background brush (RemovalStroke) are each one, saved
/// under keys and with defaults of their own: each reads its share through
/// [readJson] and writes it with [pointsJson] and [pressureJson].
abstract class BrushPath {
  /// points are the path, in fractions of what the mark is on (a frame or
  /// a picture).
  final List<Offset> points;

  /// pressure is the pen's at each point, 0 to 1; empty for a mouse.
  final List<double> pressure;

  /// radius is a fraction of the shorter side of what the mark is on.
  final double radius;

  /// hardness is how abruptly a dab stops at its edge: 1 a cut disc, lower
  /// fading towards the rim.
  final double hardness;

  /// strength is how much the mark does at most: paint's opacity, how far
  /// dodging lightens, how much of the mask a mark covers.
  final double strength;

  const BrushPath({
    required this.points,
    this.pressure = const [],
    required this.radius,
    required this.hardness,
    this.strength = 1,
  });

  /// pointsJson are [points] as saved: flat pairs, a mark being hundreds of
  /// points, each rounded by [_roundedForSaving].
  List<double> get pointsJson => [
        for (var p in points) ...[
          _roundedForSaving(p.dx),
          _roundedForSaving(p.dy)
        ]
      ];

  /// pressureJson is [pressure] as saved, rounded as the points are.
  List<double> get pressureJson =>
      [for (var v in pressure) _roundedForSaving(v)];

  /// readJson is the part every mark has, as [json] saves it: its points
  /// ("p"), pressure ("pr"), radius ("r"), hardness (under [hardnessKey])
  /// and strength ("s"), each within its range, a missing radius or
  /// hardness being [radius] or [hardness].
  static ({
    List<Offset> points,
    List<double> pressure,
    double radius,
    double hardness,
    double strength
  }) readJson(Map<String, dynamic> json,
      {required double radius,
      required double hardness,
      String hardnessKey = "h"}) {
    var points = _markPointsFromJson(json["p"]);
    return (
      points: points,
      pressure: _pressuresFromJson(json["pr"], points.length),
      radius: jsonDouble(json["r"], radius).clamp(0.0005, 1.0),
      hardness: jsonDouble(json[hardnessKey], hardness).clamp(0.0, 1.0),
      strength: jsonDouble(json["s"], 1).clamp(0.0, 1.0),
    );
  }
}

/// _roundedForSaving is [v], a fraction of a frame or a picture, to five
/// places: finer than any pixel, and a saved mark's numbers are short.
double _roundedForSaving(double v) => (v * 100000).round() / 100000;

class StrokeMark extends BrushPath {
  final StrokeKind kind;

  /// colour is paint's colour.
  final Color colour;

  /// source is where a clone copies from, offset from the stroke's points.
  final Offset source;

  final BrushTip tip;

  /// tilt is the pen's lean at each point, across and down, each -1 to 1;
  /// empty for a mouse, or a pen that does not say.
  final List<Offset> tilt;

  const StrokeMark({
    required this.kind,
    required super.points,
    super.pressure,
    super.radius = 0.02,
    super.hardness = 0.6,
    super.strength,
    this.colour = const Color(0xFF000000),
    this.source = Offset.zero,
    this.tip = const BrushTip(),
    this.tilt = const [],
  });

  StrokeMark copyWith(
          {List<Offset>? points,
          List<double>? pressure,
          List<Offset>? tilt,
          double? radius,
          Offset? source,
          Color? colour}) =>
      StrokeMark(
        kind: kind,
        points: points ?? this.points,
        pressure: pressure ?? this.pressure,
        radius: radius ?? this.radius,
        hardness: hardness,
        strength: strength,
        colour: colour ?? this.colour,
        source: source ?? this.source,
        tip: tip,
        tilt: tilt ?? this.tilt,
      );

  /// mapColours maps the stroke's paint, shown only for a paint stroke (as
  /// it is saved): the others take their colour from the picture.
  StrokeMark mapColours(ColourMap f) {
    var next = f(colour, shown: kind == StrokeKind.paint);
    return next == colour ? this : copyWith(colour: next);
  }

  Map<String, dynamic> toJson() => {
        "k": kind.name,
        "p": pointsJson,
        if (pressure.isNotEmpty) "pr": pressureJson,
        "r": radius,
        "h": hardness,
        if (strength != 1) "s": strength,
        if (kind == StrokeKind.paint) "c": colorToJson(colour),
        if (kind == StrokeKind.clone) "src": [source.dx, source.dy],
        if (!tip.plain) "tip": tip.toJson(),
        if (tilt.isNotEmpty)
          "tl": [
            for (var t in tilt) ...[
              _roundedForSaving(t.dx),
              _roundedForSaving(t.dy)
            ]
          ],
      };

  factory StrokeMark.fromJson(Map<String, dynamic> json) {
    var path = BrushPath.readJson(json, radius: 0.02, hardness: 0.6);
    var points = path.points;
    var src = json["src"];
    var rawTilt = json["tl"];
    var tilt = <Offset>[];
    if (rawTilt is List) {
      for (var i = 0;
          i + 1 < rawTilt.length && tilt.length < points.length;
          i += 2) {
        var x = rawTilt[i], y = rawTilt[i + 1];
        if (x is num && y is num && x.isFinite && y.isFinite) {
          tilt.add(Offset(
              x.toDouble().clamp(-1.0, 1.0), y.toDouble().clamp(-1.0, 1.0)));
        }
      }
    }
    return StrokeMark(
      tip: BrushTip.fromJson(json["tip"]),
      tilt: tilt,
      kind: StrokeKind.fromName(jsonStr(json["k"])),
      points: points,
      pressure: path.pressure,
      radius: path.radius,
      hardness: path.hardness,
      strength: path.strength,
      colour: colorFromJson(json["c"], const Color(0xFF000000)),
      source: src is List && src.length == 2 && src[0] is num && src[1] is num
          ? Offset((src[0] as num).toDouble(), (src[1] as num).toDouble())
          : Offset.zero,
    );
  }
}

/// strokeReach is how far from its line [s]'s dabs reach, in the units of
/// [short], the shorter side of what its radius is a fraction of: a dab at
/// its widest, the pen leant right over, thrown off the line as far as its
/// scatter goes. The painter lays a stroke down in that much room, and a
/// picture's frame grows that far round it (contentRectOf).
double strokeReach(StrokeMark s, double short) =>
    s.radius * short * (1 + s.tip.tiltSize) * (1 + s.tip.scatter);

/// strokesFromJson reads a list of strokes, skipping what is not one, and
/// no more than [maxStrokes] of them.
List<StrokeMark> strokesFromJson(Object? raw) =>
    jsonObjects(raw, StrokeMark.fromJson, most: maxStrokes);

/// _markPointsFromJson reads the points of a stroke, a mask's mark or a
/// background removal's stroke: no more than [maxMarkPoints], and cut off
/// once the line through them has gone [_longest] frame-widths. Each is
/// laid down a dab every half pixel, and a received one zig-zagging across
/// the frame could be a billion of them.
List<Offset> _markPointsFromJson(Object? flat) =>
    _withinReach(fractionsFromJson(flat, most: maxMarkPoints));

/// _pressuresFromJson reads a pen's pressure at each of [points] points, 0
/// to 1: never more than there are points.
List<double> _pressuresFromJson(Object? raw, int points) => jsonList(
    raw, (v) => v is num && v.isFinite ? v.toDouble().clamp(0.0, 1.0) : null,
    most: points);

List<Offset> _withinReach(List<Offset> points) {
  var gone = 0.0;
  for (var i = 1; i < points.length; i++) {
    gone += (points[i] - points[i - 1]).distance;
    if (gone > _longest) return points.sublist(0, i);
  }
  return points;
}

const double _longest = 200;
