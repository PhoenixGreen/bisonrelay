import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';
import 'package:bruig/plugin_system/canvas/model/json_read.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart'
    show Amount;

// stage_set.dart is a 3D stage's settings: a floor and a back wall seen
// through a camera, carried by a background whose backdrop is a stage (see
// BackgroundElement.staged, backdrop.dart); drawn by render/stage.
// Characters stand at spots on its floor, so moving the camera moves them
// together. Each camera setting is a "cam." channel on the carrier's track
// (see cameraChannel), kept as keyframes when tracks become clips.

/// StageCamera is one camera setting (render/stage/stage_camera.dart).
class StageCamera {
  /// yaw is how far round the stage the camera has been swung, in degrees:
  /// round to its right as it grows.
  final double yaw;

  /// pitch is how far above the stage it looks down from, in degrees.
  final double pitch;

  /// distance is how far from what it looks at, in metres.
  final double distance;

  /// lens is its focal length in millimetres, as on a real camera: 24 is
  /// wide, 50 natural, 85 a portrait lens.
  final double lens;

  /// tx, ty and tz move what it looks at from a metre above the middle of
  /// the floor, in metres: across, up and nearer.
  final double tx, ty, tz;

  const StageCamera(
      {this.yaw = 0,
      this.pitch = 12,
      this.distance = 7,
      this.lens = 35,
      this.tx = 0,
      this.ty = 0,
      this.tz = 0});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = StageCamera();

  static const double minDistance = 1.5;
  static const double maxDistance = 40;

  /// The range each setting is held to, said once for what an edit or a
  /// saved one is held to and what the stage's panel offers.
  static const pitchRange = Amount(-10, 89);
  static const distanceRange = Amount(minDistance, maxDistance);
  static const lensRange = Amount(12, 200);

  /// aimAcross and aimNearer are how far the aim moves across and nearer,
  /// aimUp how far up: never far below the floor.
  static const aimAcross = Amount(-50, 50);
  static const aimUp = Amount(-10, 30);
  static const aimNearer = Amount(-50, 50);

  /// orbitRange is the turn either way the panel's Orbit offers; yawRange,
  /// ten times it, is how far round the camera is held, so one swung round
  /// and round by dragging keeps its turns while a received one cannot hold
  /// a turn without end.
  static const orbitRange = Amount(-360, 360);
  static const yawRange = Amount(-3600, 3600);

  StageCamera copyWith(
          {double? yaw,
          double? pitch,
          double? distance,
          double? lens,
          double? tx,
          double? ty,
          double? tz}) =>
      StageCamera(
        yaw: yawRange.hold(yaw ?? this.yaw),
        pitch: pitchRange.hold(pitch ?? this.pitch),
        distance: distanceRange.hold(distance ?? this.distance),
        lens: lensRange.hold(lens ?? this.lens),
        tx: aimAcross.hold(tx ?? this.tx),
        ty: aimUp.hold(ty ?? this.ty),
        tz: aimNearer.hold(tz ?? this.tz),
      );

  @override
  bool operator ==(Object other) =>
      other is StageCamera &&
      other.yaw == yaw &&
      other.pitch == pitch &&
      other.distance == distance &&
      other.lens == lens &&
      other.tx == tx &&
      other.ty == ty &&
      other.tz == tz;

  @override
  int get hashCode => Object.hash(yaw, pitch, distance, lens, tx, ty, tz);

  /// _over is this camera with whatever [frame]'s keyframe pins.
  StageCamera _over(Keyframe frame) {
    var v = frame.values;
    if (v.isEmpty) return this;
    return copyWith(
        yaw: v[cameraChannel("yaw")],
        pitch: v[cameraChannel("pitch")],
        distance: v[cameraChannel("distance")],
        lens: v[cameraChannel("lens")],
        tx: v[cameraChannel("tx")],
        ty: v[cameraChannel("ty")],
        tz: v[cameraChannel("tz")]);
  }

  Map<String, double> get channels => {
        cameraChannel("yaw"): yaw,
        cameraChannel("pitch"): pitch,
        cameraChannel("distance"): distance,
        cameraChannel("lens"): lens,
        cameraChannel("tx"): tx,
        cameraChannel("ty"): ty,
        cameraChannel("tz"): tz,
      };

  Map<String, dynamic> toJson() => {
        "yaw": yaw,
        "pitch": pitch,
        "distance": distance,
        "lens": lens,
        if (tx != _defaults.tx) "tx": tx,
        if (ty != _defaults.ty) "ty": ty,
        if (tz != _defaults.tz) "tz": tz,
      };

  factory StageCamera.fromJson(Object? json) {
    if (json is! Map) return _defaults;
    return _defaults.copyWith(
        yaw: jsonDouble(json["yaw"], _defaults.yaw),
        pitch: jsonDouble(json["pitch"], _defaults.pitch),
        distance: jsonDouble(json["distance"], _defaults.distance),
        lens: jsonDouble(json["lens"], _defaults.lens),
        tx: jsonDouble(json["tx"], _defaults.tx),
        ty: jsonDouble(json["ty"], _defaults.ty),
        tz: jsonDouble(json["tz"], _defaults.tz));
  }
}

/// cameraChannel is the keyframe channel one camera setting is pinned on.
String cameraChannel(String setting) => "cam.$setting";

class CameraShot {
  final String name;
  final StageCamera camera;
  const CameraShot(this.name, this.camera);
}

const List<CameraShot> cameraShots = [
  CameraShot("Wide", StageCamera(pitch: 14, distance: 11, lens: 24)),
  CameraShot("Medium", StageCamera(pitch: 10, distance: 7, lens: 35)),
  CameraShot("Close-up", StageCamera(pitch: 4, distance: 3.2, lens: 85)),
  CameraShot("Low angle", StageCamera(pitch: -6, distance: 6, lens: 28)),
  CameraShot("High angle", StageCamera(pitch: 40, distance: 9, lens: 35)),
  CameraShot("Top down", StageCamera(pitch: 85, distance: 12, lens: 35)),
  CameraShot("Side on", StageCamera(yaw: 90, pitch: 8, distance: 8, lens: 35)),
  CameraShot(
      "Three quarter", StageCamera(yaw: 35, pitch: 12, distance: 7, lens: 35)),
];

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
        goldenHour => 1.2,
        daylight => 0.35,
        night => -0.2,
        _ => 0.15,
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

  /// cameraAt is the camera on [frame], [track]'s keys over its own, or
  /// while drawn through a Camera element that Camera's, framing [box]: see
  /// [director].
  StageCamera cameraAt(ElementTrack? track, int frame, Rect box) {
    var own = _ownCameraAt(track, frame);
    return director?.call(own, box, frame) ?? own;
  }

  /// director is, while a frame is drawn through a Camera element, what it
  /// makes of a stage's own camera framing a box: set round the drawing,
  /// null otherwise (see directedBy in camera_3d.dart). While editing, the
  /// stage is seen through its own camera.
  static StageCamera? Function(StageCamera own, Rect box, int frame)? director;

  /// _ownCameraAt is the stage's own camera on [frame] of [track], whoever
  /// is directing.
  StageCamera _ownCameraAt(ElementTrack? track, int frame) =>
      camera._over(track?.at(frame) ?? Keyframe.rest);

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
/// carrier's track, framing the carrier's box.
extension CarriedStage on Carried<StageSet> {
  StageCamera cameraAt(int frame) => value.cameraAt(track, frame, box);

  /// ownCameraAt is the stage's own camera on [frame], whoever is directing.
  StageCamera ownCameraAt(int frame) => value._ownCameraAt(track, frame);

  /// moves is whether the stage itself is a different picture from frame to
  /// frame: its camera keyed. A Camera element directing it is the
  /// document's, not the stage's.
  bool get moves => track?.keys.isNotEmpty ?? false;
}
