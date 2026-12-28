import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';
import 'package:bruig/plugin_system/canvas/model/json_read.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart'
    show Amount;
import 'package:bruig/plugin_system/canvas/model/stage_camera.dart';

// stage_set.dart is a 3D stage's settings: a floor and a back wall seen
// through a camera, carried by a background whose backdrop is a stage (see
// BackgroundElement.staged, backdrop.dart); drawn by render/stage3d.
// Characters stand at spots on its floor, so moving the camera moves them
// together. Its camera is stage_camera.dart.

enum FloorPattern {
  plain("Plain"),
  grid("Grid"),
  tiles("Tiles"),
  boards("Boards"),
  grass("Grass");

  final String label;
  const FloorPattern(this.label);

  static FloorPattern fromName(String? name) =>
      values.firstWhere((p) => p.name == name, orElse: () => grid);
}

/// StageLight is how the stage is lit: a colour laid over everything on
/// it, how strongly, and which way the shadows fall.
enum StageLight {
  studio("Studio", Color(0x00000000), 0),
  daylight("Daylight", Color(0xFFFFF4D6), 0.08),
  goldenHour("Golden hour", Color(0xFFFF9A3C), 0.22),
  night("Night", Color(0xFF1B2A6B), 0.45),
  noir("Noir", Color(0xFF000000), 0.35),
  toonFlat("Toon flat", Color(0x00000000), 0);

  final String label;
  final Color tint;
  final double strength;
  const StageLight(this.label, this.tint, this.strength);

  static StageLight fromName(String? name) =>
      values.firstWhere((l) => l.name == name, orElse: () => studio);

  /// shadows is whether things cast shadows on the floor in this light.
  bool get shadows => this != toonFlat;

  /// shadowSlant is which way and how far the shadows fall, as metres
  /// across the floor for each metre of height.
  double get shadowSlant => switch (this) {
        goldenHour => 0.3,
        daylight => 0.0875,
        night => -0.05,
        _ => 0.0375,
      };
}

/// StageSet is a stage's settings: its camera, floor, wall and light. Its
/// carrier gives it a box to fill and a track for its camera's keys.
class StageSet {
  final StageCamera camera;
  final Color floor;
  final FloorPattern pattern;

  /// size is how far the floor runs each way from the middle, in metres.
  final double size;

  /// wall is whether there is a back wall, or floor to the horizon.
  final bool wall;
  final Color wallColor;
  final Color sky;

  /// light is one of the named lights, whose colours are the app's: not put
  /// through mapColours.
  final StageLight light;

  const StageSet({
    this.camera = const StageCamera(),
    this.floor = const Color(0xFFC9B391),
    this.pattern = FloorPattern.grid,
    this.size = 6,
    this.wall = true,
    this.wallColor = const Color(0xFFE9DCC6),
    this.sky = const Color(0xFFBFE0F4),
    this.light = StageLight.studio,
  });

  /// initial is a stage as first made, every setting its default: what a
  /// background that becomes a stage starts from, and what one with none
  /// set draws.
  static const initial = StageSet();

  /// sizeRange is how far the floor may run each way, in metres.
  static const sizeRange = Amount(1, 50);

  /// wallHeight is how high the back wall stands, in metres.
  static const double wallHeight = 3;

  /// wallZ is the plane a flat hung on the back wall is drawn on: a
  /// centimetre in front of the wall, so the wall never shows through it.
  double get wallZ => -size + 0.01;

  /// cameraAt is the stage's own camera on [frame], [track]'s keys over its
  /// settings. A Camera element directing it is the drawing's to work out
  /// (StageCameraOf, render/stage3d/stage3d_staging.dart), not the stage's.
  StageCamera cameraAt(ElementTrack? track, int frame) =>
      camera.over(track?.at(frame) ?? Keyframe.rest);

  StageSet copyWith({
    StageCamera? camera,
    Color? floor,
    FloorPattern? pattern,
    double? size,
    bool? wall,
    Color? wallColor,
    Color? sky,
    StageLight? light,
  }) =>
      StageSet(
          camera: camera ?? this.camera,
          floor: floor ?? this.floor,
          pattern: pattern ?? this.pattern,
          size: sizeRange.hold(size ?? this.size),
          wall: wall ?? this.wall,
          wallColor: wallColor ?? this.wallColor,
          sky: sky ?? this.sky,
          light: light ?? this.light);

  @override
  bool operator ==(Object other) =>
      other is StageSet &&
      other.camera == camera &&
      other.floor == floor &&
      other.pattern == pattern &&
      other.size == size &&
      other.wall == wall &&
      other.wallColor == wallColor &&
      other.sky == sky &&
      other.light == light;

  @override
  int get hashCode =>
      Object.hash(camera, floor, pattern, size, wall, wallColor, sky, light);

  /// mapColours maps the floor, the wall (hidden with no wall) and the sky.
  /// The light is a named one, and is left alone.
  StageSet mapColours(ColourMap f) {
    var p = ColourPass(f);
    var floor = p(this.floor);
    var wallColor = p(this.wallColor, shown: wall);
    var sky = p(this.sky);
    if (!p.changed) return this;
    return copyWith(floor: floor, wallColor: wallColor, sky: sky);
  }

  Map<String, dynamic> toJson() => {
        "camera": camera.toJson(),
        "floor": colorToJson(floor),
        "pattern": pattern.name,
        "size": size,
        "wall": wall,
        "wallColor": colorToJson(wallColor),
        "sky": colorToJson(sky),
        "light": light.name,
      };

  factory StageSet.fromJson(Map<String, dynamic> json) {
    const d = initial;
    return StageSet(
        camera: StageCamera.fromJson(json["camera"]),
        floor: colorFromJson(json["floor"], d.floor),
        pattern: FloorPattern.fromName(jsonStr(json["pattern"])),
        size: sizeRange.read(json["size"], d.size),
        wall: jsonBool(json["wall"], d.wall),
        wallColor: colorFromJson(json["wallColor"], d.wallColor),
        sky: colorFromJson(json["sky"], d.sky),
        light: StageLight.fromName(jsonStr(json["light"])));
  }
}

/// CarriedStage is a stage's camera as its carrier shows it: on the
/// carrier's track.
extension CarriedStage on Carried<StageSet> {
  StageCamera cameraAt(int frame) => value.cameraAt(track, frame);

  /// moves is whether the stage itself is a different picture from frame to
  /// frame: its camera keyed. A Camera element directing it is the
  /// document's, not the stage's.
  bool get moves => track?.keys.isNotEmpty ?? false;
}
