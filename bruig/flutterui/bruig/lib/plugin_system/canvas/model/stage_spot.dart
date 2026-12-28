import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/json_read.dart';

// stage_spot.dart is where an element stands on a 3D stage: which stage,
// where on its floor, how big in metres, which way round, and how it stands
// (upright, turned to the camera, laid flat, or hung on the back wall). A 3D
// character stands there as itself; any other element is drawn flat and set
// into the stage in perspective. See render/stage3d/stage3d_staging.dart.

enum SpotStand {
  upright("Stands upright"),
  camera("Faces the camera"),
  floor("Lies on the floor"),
  wall("On the back wall");

  final String label;
  const SpotStand(this.label);

  static SpotStand fromName(Object? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => upright);
}

/// _spotChannel is the keyframe channel one spot setting is pinned on.
String _spotChannel(String setting) => "spot.$setting";

/// StageSpot is where one element stands on a stage, and how.
class StageSpot {
  /// stage is the stage's id: a Background element showing one, or the
  /// canvas background's.
  final String stage;

  /// x is metres across the floor from its middle, to the right as the
  /// camera first sees it; z metres towards where the camera starts; lift
  /// metres off the floor -- or up the wall, for one hung on it.
  final double x, z, lift;

  /// height is its box's longer side in metres, the other following the
  /// box's shape. A 3D character ignores it and keeps its made height.
  final double height;

  /// facing is which way round it stands, in degrees, before the camera is
  /// taken into account: nought faces where the camera starts.
  final double facing;

  /// stand is how it stands: upright, turned to the camera, laid on the
  /// floor or hung on the wall.
  final SpotStand stand;

  const StageSpot(this.stage,
      {this.x = 0,
      this.z = 0,
      this.lift = 0,
      this.height = 1.6,
      this.facing = 0,
      this.stand = SpotStand.upright});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = StageSpot("");

  /// _maxPlace is how far across or nearer it is held either way, in
  /// metres: twice the largest floor's reach, so one dragged off the floor
  /// keeps its place while a received one cannot stand without end.
  static const double _maxPlace = 100;

  /// _maxFacing is how far round it is held either way: ten turns, as a
  /// stage camera's yaw is, so a spot keyed round and round keeps its turns.
  static const double _maxFacing = 3600;

  StageSpot copyWith(
          {String? stage,
          double? x,
          double? z,
          double? lift,
          double? height,
          double? facing,
          SpotStand? stand}) =>
      StageSpot(stage ?? this.stage,
          x: (x ?? this.x).clamp(-_maxPlace, _maxPlace),
          z: (z ?? this.z).clamp(-_maxPlace, _maxPlace),
          lift: (lift ?? this.lift).clamp(-10.0, 30.0),
          height: (height ?? this.height).clamp(0.05, 30.0),
          facing: (facing ?? this.facing).clamp(-_maxFacing, _maxFacing),
          stand: stand ?? this.stand);

  /// channels are the settings a keyframe pins, by their channels.
  Map<String, double> get channels => {
        _spotChannel("x"): x,
        _spotChannel("z"): z,
        _spotChannel("lift"): lift,
        _spotChannel("height"): height,
        _spotChannel("facing"): facing,
      };

  /// over is this spot with whatever [frame]'s keyframe pins.
  StageSpot over(Keyframe frame) {
    final v = frame.values;
    if (v.isEmpty) return this;
    return copyWith(
        x: v[_spotChannel("x")],
        z: v[_spotChannel("z")],
        lift: v[_spotChannel("lift")],
        height: v[_spotChannel("height")],
        facing: v[_spotChannel("facing")]);
  }

  Map<String, dynamic> toJson() => {
        "stage": stage,
        if (x != _defaults.x) "x": x,
        if (z != _defaults.z) "z": z,
        if (lift != _defaults.lift) "lift": lift,
        if (height != _defaults.height) "height": height,
        if (facing != _defaults.facing) "facing": facing,
        if (stand != _defaults.stand) "stand": stand.name,
      };

  static StageSpot? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = jsonId(json["stage"], "");
    if (id.isEmpty) return null;
    return StageSpot(id, stand: SpotStand.fromName(json["stand"])).copyWith(
        x: jsonDouble(json["x"], _defaults.x),
        z: jsonDouble(json["z"], _defaults.z),
        lift: jsonDouble(json["lift"], _defaults.lift),
        height: jsonDouble(json["height"], _defaults.height),
        facing: jsonDouble(json["facing"], _defaults.facing));
  }

  @override
  bool operator ==(Object other) =>
      other is StageSpot &&
      other.stage == stage &&
      other.x == x &&
      other.z == z &&
      other.lift == lift &&
      other.height == height &&
      other.facing == facing &&
      other.stand == stand;

  @override
  int get hashCode => Object.hash(stage, x, z, lift, height, facing, stand);
}
