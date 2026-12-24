import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/json_read.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart'
    show Amount;

// stage_camera.dart is a 3D stage's camera: how far round and above the
// stage it stands, how far off, its lens and its aim, each a "cam." channel
// on the stage's carrier's track (see cameraChannel), and the named shots
// the stage panel offers.

/// StageCamera is where a stage's camera stands and how it sees: seen
/// through by a StageView (render/stage3d/stage3d_view.dart).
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

  /// over is this camera with whatever [frame]'s keyframe pins.
  StageCamera over(Keyframe frame) {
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
