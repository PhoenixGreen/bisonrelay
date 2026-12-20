import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/json_read.dart';

// bones.dart is a drawing's skeleton: bones joined at their ends, each with
// the shapes tied to it, posed by turning them -- a character's limbs moved
// without drawing them again. Tier 1 of the bone tool (reports/Bone tool):
// each shape follows one bone whole.
//
// A bone is kept as it stands at rest, in the drawing's own units: where it
// starts (its joint), which way it points and how long it is, and its
// parent. A pose is how far each bone is turned from rest, about its joint,
// and where the root has been moved; a child turns with its parent. The
// drawing's points never move while posing -- posed, they are drawn
// through their bone's turn (posedPoint) -- so the rest pose is never lost.

/// maxBones is the most bones a drawing is read with, and the most pins and
/// turns and moves in a pose: past any skeleton built by hand.
const int maxBones = 200;

/// maxBoneIdLength is the longest a bone's id is read as: an id is made
/// here, and short.
const int maxBoneIdLength = 40;

/// maxBoneTurn is how far a bone is read as turned, in degrees: ten turns
/// either way, so a bone wound round by hand stays as wound.
const double maxBoneTurn = 3600;

/// VectorBone is one bone at rest.
class VectorBone {
  final String id;
  final String name;

  /// parent is the bone it hangs from, or empty for a root.
  final String parent;

  /// x and y are where it starts, its joint, in the drawing's units.
  final double x, y;

  /// angle is which way it points at rest, in degrees clockwise from right;
  /// length how long it is.
  final double angle, length;

  /// minTurn and maxTurn bound how far a pose turns it from rest, in
  /// degrees (a knee that bends one way); null for free.
  final double? minTurn, maxTurn;

  /// smooth is whether it bends smoothly where it hangs from its parent:
  /// points of a shape tied to either near that joint are pulled by both
  /// (bone_skin.dart), so a sleeve curves round an elbow rather than
  /// folding at a hinge. Tier 2 of the bone tool.
  final bool smooth;

  /// flip is whether, reached by its end, the joint above it bends the
  /// other way (a knee forward, not back): each limb its own.
  final bool flip;

  const VectorBone({
    required this.id,
    this.name = "",
    this.parent = "",
    required this.x,
    required this.y,
    required this.angle,
    required this.length,
    this.minTurn,
    this.maxTurn,
    this.smooth = false,
    this.flip = false,
  });

  Offset get start => Offset(x, y);

  /// end is where it ends at rest.
  Offset get end {
    var a = angle * math.pi / 180;
    return Offset(x + math.cos(a) * length, y + math.sin(a) * length);
  }

  bool get limited => minTurn != null || maxTurn != null;

  /// clampTurn is [turn] held to its limits.
  double clampTurn(double turn) {
    var t = turn;
    if (minTurn case var lo?) t = math.max(t, lo);
    if (maxTurn case var hi?) t = math.min(t, hi);
    return t;
  }

  VectorBone copyWith({
    String? name,
    String? parent,
    double? x,
    double? y,
    double? angle,
    double? length,
    double? minTurn,
    double? maxTurn,
    bool clearLimits = false,
    bool? smooth,
    bool? flip,
  }) =>
      VectorBone(
        id: id,
        name: name ?? this.name,
        parent: parent ?? this.parent,
        x: x ?? this.x,
        y: y ?? this.y,
        angle: angle ?? this.angle,
        length: length ?? this.length,
        minTurn: clearLimits ? null : minTurn ?? this.minTurn,
        maxTurn: clearLimits ? null : maxTurn ?? this.maxTurn,
        smooth: smooth ?? this.smooth,
        flip: flip ?? this.flip,
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        if (name.isNotEmpty) "name": name,
        if (parent.isNotEmpty) "parent": parent,
        "x": _r(x),
        "y": _r(y),
        "a": _r(angle),
        "l": _r(length),
        if (minTurn != null) "min": _r(minTurn!),
        if (maxTurn != null) "max": _r(maxTurn!),
        if (smooth) "smooth": true,
        if (flip) "flip": true,
      };

  static VectorBone? fromJson(Object? json) {
    if (json is! Map) return null;
    var id = json["id"];
    // A place or a length within the drawing's range; an angle within ten
    // turns either way.
    double? d(String k, double most) =>
        jsonNum(json[k])?.toDouble().clamp(-most, most);
    var x = d("x", maxDrawingCoordinate),
        y = d("y", maxDrawingCoordinate),
        a = d("a", maxBoneTurn),
        l = d("l", maxDrawingCoordinate);
    if (id is! String ||
        id.isEmpty ||
        id.length > maxBoneIdLength ||
        x == null ||
        y == null ||
        a == null ||
        l == null) {
      return null;
    }
    var name = json["name"];
    var parent = json["parent"];
    return VectorBone(
      id: id,
      name: name is String && name.length <= 60 ? name : "",
      parent: parent is String && parent.length <= 40 ? parent : "",
      x: x,
      y: y,
      angle: a,
      length: math.max(0.0, l),
      minTurn: d("min", 360),
      maxTurn: d("max", 360),
      smooth: json["smooth"] == true,
      flip: json["flip"] == true,
    );
  }

  // A number worked out as no number is saved as nought, which a file can
  // hold, rather than losing the whole canvas as it is saved; one too big to
  // round to hundredths is saved as it is.
  static double _r(double v) {
    if (!v.isFinite) return 0;
    var r = (v * 100).roundToDouble() / 100;
    return r.isFinite ? r : v;
  }
}

/// BonePose is a pose: each bone's turn from rest in degrees, and each
/// root's move, in the drawing's units. Bones it does not name are at rest.
class BonePose {
  final Map<String, double> turns;
  final Map<String, Offset> moves;
  const BonePose({this.turns = const {}, this.moves = const {}});

  static const rest = BonePose();

  bool get isRest =>
      turns.values.every((t) => t == 0) &&
      moves.values.every((m) => m == Offset.zero);

  double turnOf(String id) => turns[id] ?? 0;

  BonePose withTurn(String id, double turn) =>
      BonePose(turns: {...turns, id: turn}, moves: moves);
  BonePose withMove(String id, Offset by) =>
      BonePose(turns: turns, moves: {...moves, id: by});

  Map<String, dynamic> toJson() => {
        if (turns.isNotEmpty)
          "t": {
            for (var e in turns.entries)
              e.key: (e.value * 100).roundToDouble() / 100
          },
        if (moves.isNotEmpty)
          "m": {
            for (var e in moves.entries)
              e.key: [
                (e.value.dx * 100).roundToDouble() / 100,
                (e.value.dy * 100).roundToDouble() / 100
              ]
          },
      };

  static BonePose fromJson(Object? json) {
    if (json is! Map) return rest;
    // A turn or a move for each bone at most, each bone named by its id.
    double place(num v) =>
        v.toDouble().clamp(-maxDrawingCoordinate, maxDrawingCoordinate);
    return BonePose(
      turns: {
        if (json["t"] case Map t)
          for (var MapEntry(:key, :value) in t.entries.take(maxBones))
            if ((key, jsonNum(value)) case (String id, var turn?)
                when id.length <= maxBoneIdLength)
              id: turn.toDouble().clamp(-maxBoneTurn, maxBoneTurn),
      },
      moves: {
        if (json["m"] case Map m)
          for (var MapEntry(:key, :value) in m.entries.take(maxBones))
            if (value is List && value.length == 2)
              if ((key, jsonNum(value[0]), jsonNum(value[1]))
                  case (String id, var x?, var y?)
                  when id.length <= maxBoneIdLength)
                id: Offset(place(x), place(y)),
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BonePose &&
      _sameMap(turns, other.turns) &&
      _sameMap(moves, other.moves);

  @override
  int get hashCode => Object.hash(
      Object.hashAllUnordered(
          turns.entries.map((e) => Object.hash(e.key, e.value))),
      Object.hashAllUnordered(
          moves.entries.map((e) => Object.hash(e.key, e.value))));

  static bool _sameMap<T>(Map<String, T> a, Map<String, T> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
}

/// BoneTurn is a bone's posed place: the map from rest to posed for points
/// tied to it -- turned by [angle] radians about [pivot] (its rest joint),
/// then moved by [shift].
class BoneTurn {
  final Offset pivot;
  final double angle;
  final Offset shift;
  const BoneTurn(this.pivot, this.angle, this.shift);

  static const none = BoneTurn(Offset.zero, 0, Offset.zero);

  Offset apply(Offset p) {
    if (angle == 0) return p + shift;
    var c = math.cos(angle), s = math.sin(angle);
    var d = p - pivot;
    return pivot + Offset(d.dx * c - d.dy * s, d.dx * s + d.dy * c) + shift;
  }

  /// then is this followed by [next]: [next] applied to what this gives.
  /// Kept as one turn about a pivot and a shift.
  BoneTurn then(BoneTurn next) {
    // a(p) = R1(p - c1) + c1 + s1; b(q) = R2(q - c2) + c2 + s2.
    // b(a(p)) = R2R1(p - c1) + R2(c1 + s1 - c2) + c2 + s2: one turn about
    // c1 by the sum, and a shift.
    var angle2 = next.angle;
    var c = math.cos(angle2), s = math.sin(angle2);
    var d = pivot + shift - next.pivot;
    var moved = next.pivot +
        Offset(d.dx * c - d.dy * s, d.dx * s + d.dy * c) +
        next.shift;
    return BoneTurn(pivot, angle + angle2, moved - pivot);
  }
}

/// boneTurns is each bone's posed place under [pose]: its parent's,
/// followed by its own turn about its rest joint (a root's move first).
/// Bones are put in order, parents first; a bone whose parent is missing
/// or which loops is a root.
Map<String, BoneTurn> boneTurns(List<VectorBone> bones, BonePose pose) {
  var byId = {for (var b in bones) b.id: b};
  var out = <String, BoneTurn>{};
  BoneTurn of(VectorBone b, Set<String> seen) {
    if (out[b.id] case var known?) return known;
    var parent = byId[b.parent];
    BoneTurn base;
    if (parent == null || seen.contains(parent.id)) {
      base = BoneTurn(Offset.zero, 0, pose.moves[b.id] ?? Offset.zero);
    } else {
      base = of(parent, {...seen, b.id});
    }
    var own = BoneTurn(
        b.start, b.clampTurn(pose.turnOf(b.id)) * math.pi / 180, Offset.zero);
    var t = own.then(base);
    out[b.id] = t;
    return t;
  }

  for (var b in bones) {
    of(b, {b.id});
  }
  return out;
}

/// posedJoint and posedTip are where bone [b] starts and ends, posed.
Offset posedJoint(VectorBone b, Map<String, BoneTurn> turns) =>
    (turns[b.id] ?? BoneTurn.none).apply(b.start);
Offset posedTip(VectorBone b, Map<String, BoneTurn> turns) =>
    (turns[b.id] ?? BoneTurn.none).apply(b.end);

/// posedAngle is which way bone [b] points, posed, in degrees.
double posedAngle(VectorBone b, Map<String, BoneTurn> turns) =>
    b.angle + (turns[b.id]?.angle ?? 0) * 180 / math.pi;

/// childrenOf are the bones hanging from [id].
Iterable<VectorBone> childrenOf(List<VectorBone> bones, String id) =>
    bones.where((b) => b.parent == id);

/// descendantsOf are every bone below [id].
Set<String> descendantsOf(List<VectorBone> bones, String id) {
  var out = <String>{};
  var todo = [id];
  while (todo.isNotEmpty) {
    var at = todo.removeLast();
    for (var c in childrenOf(bones, at)) {
      if (out.add(c.id)) todo.add(c.id);
    }
  }
  return out;
}

/// rootOf is the root of [id]'s chain.
VectorBone? rootOf(List<VectorBone> bones, String id) {
  var byId = {for (var b in bones) b.id: b};
  var at = byId[id];
  var seen = <String>{};
  while (at != null &&
      at.parent.isNotEmpty &&
      byId[at.parent] != null &&
      seen.add(at.id)) {
    at = byId[at.parent];
  }
  return at;
}

/// turnToward is [pose] with bone [id] turned (forward kinematics) so it
/// points at [target], in the drawing's units, held to its limits.
BonePose turnToward(
    List<VectorBone> bones, BonePose pose, String id, Offset target) {
  var b = bones.where((x) => x.id == id).firstOrNull;
  if (b == null) return pose;
  var turns = boneTurns(bones, pose);
  var joint = posedJoint(b, turns);
  var want =
      math.atan2(target.dy - joint.dy, target.dx - joint.dx) * 180 / math.pi;
  var now = posedAngle(b, turns);
  var turn = pose.turnOf(id) + _wrap(want - now);
  return pose.withTurn(id, b.clampTurn(turn));
}

/// reachToward is [pose] with bone [id] and its parent bent (two-bone
/// inverse kinematics) so [id]'s tip reaches [target], as near as they
/// can; [flip] bends the other way. A bone with no parent is turned toward
/// it instead. Analytic, by the law of cosines (Juckett, "Analytic two-bone
/// IK in 2D"); held to each bone's limits.
BonePose reachToward(
    List<VectorBone> bones, BonePose pose, String id, Offset target,
    {bool flip = false}) {
  var byId = {for (var b in bones) b.id: b};
  var lower = byId[id];
  var upper = lower == null ? null : byId[lower.parent];
  if (lower == null) return pose;
  if (upper == null) return turnToward(bones, pose, id, target);
  var turns = boneTurns(bones, pose);
  var a = posedJoint(upper, turns);
  var l1 = upper.length, l2 = lower.length;
  if (l1 <= 0 || l2 <= 0) return turnToward(bones, pose, id, target);
  var d = (target - a).distance.clamp(1e-6, l1 + l2 - 1e-6).toDouble();
  if (d < (l1 - l2).abs()) d = (l1 - l2).abs() + 1e-6;
  var toTarget = math.atan2(target.dy - a.dy, target.dx - a.dx);
  // The angle at the shoulder between the upper bone and the target line,
  // and the elbow's bend.
  var cosA = ((l1 * l1 + d * d - l2 * l2) / (2 * l1 * d)).clamp(-1.0, 1.0);
  var cosB = ((l1 * l1 + l2 * l2 - d * d) / (2 * l1 * l2)).clamp(-1.0, 1.0);
  var sign = flip ? -1.0 : 1.0;
  var upperWorld = toTarget - sign * math.acos(cosA);
  var bend = sign * (math.pi - math.acos(cosB));
  var lowerWorld = upperWorld + bend;
  // As turns from rest: the upper's against where its parent has it, the
  // lower's against where the upper now has it.
  var parentTurn = (turns[upper.parent]?.angle ?? 0) * 180 / math.pi;
  var upperTurn = upper
      .clampTurn(_wrap(upperWorld * 180 / math.pi - upper.angle - parentTurn));
  var withUpper = pose.withTurn(upper.id, upperTurn);
  var t2 = boneTurns(bones, withUpper);
  var upperNow = (t2[upper.id]?.angle ?? 0) * 180 / math.pi;
  var lowerTurn = lower
      .clampTurn(_wrap(lowerWorld * 180 / math.pi - lower.angle - upperNow));
  return withUpper.withTurn(lower.id, lowerTurn);
}

/// moveRoot is [pose] with root [id] moved by [by]; bones in [pinned] keep
/// their tips where they were, reached by bending them and their parents.
BonePose moveRoot(List<VectorBone> bones, BonePose pose, String id, Offset by,
    {Set<String> pinned = const {}}) {
  var before = boneTurns(bones, pose);
  var held = {
    for (var p in pinned)
      if (bones.where((b) => b.id == p).firstOrNull case var b?)
        p: posedTip(b, before),
  };
  var moved = pose.withMove(id, (pose.moves[id] ?? Offset.zero) + by);
  for (var e in held.entries) {
    moved = reachToward(bones, moved, e.key, e.value);
  }
  return moved;
}

/// bakedBones are [bones] stood as [pose] has them, as a new rest.
List<VectorBone> bakedBones(List<VectorBone> bones, BonePose pose) {
  var turns = boneTurns(bones, pose);
  return [
    for (var b in bones)
      () {
        var j = posedJoint(b, turns);
        return b.copyWith(x: j.dx, y: j.dy, angle: _wrap(posedAngle(b, turns)));
      }(),
  ];
}

/// nearestBone is the bone whose line [p] is nearest, and how near, or
/// null with none.
(VectorBone, double)? nearestBone(
    List<VectorBone> bones, Offset p, Map<String, BoneTurn> turns) {
  (VectorBone, double)? best;
  for (var b in bones) {
    var a = posedJoint(b, turns), c = posedTip(b, turns);
    var d = _toSegment(p, a, c);
    if (best == null || d < best.$2) best = (b, d);
  }
  return best;
}

/// withJointMoved is [bones] at rest with the joint at [from] moved to
/// [to]: every bone starting there starts at [to], every bone ending there
/// ends there, each keeping its other end where it is (turned and stretched
/// to meet it) -- a joint put right after the skeleton is built.
List<VectorBone> withJointMoved(List<VectorBone> bones, Offset from, Offset to) {
  if ((to - from).distance < 1e-9) return bones;
  var near = 1e-6 * math.max(1.0, from.distance);
  VectorBone between(VectorBone b, Offset start, Offset tip) {
    var d = tip - start;
    return b.copyWith(
        x: start.dx,
        y: start.dy,
        angle: d.distance < 1e-9 ? b.angle : math.atan2(d.dy, d.dx) * 180 / math.pi,
        length: math.max(d.distance, 1e-3));
  }

  return [
    for (var b in bones)
      if ((b.start - from).distance <= near)
        between(b, to, b.end)
      else if ((b.end - from).distance <= near)
        between(b, b.start, to)
      else
        b,
  ];
}

/// withBoneMoved is [bones] at rest with bone [id] moved by [by], both its
/// ends: the bones joined to it stretch to stay joined.
List<VectorBone> withBoneMoved(List<VectorBone> bones, String id, Offset by) {
  var b = bones.where((b) => b.id == id).firstOrNull;
  if (b == null) return bones;
  var start = b.start, end = b.end;
  var next = withJointMoved(bones, start, start + by);
  return withJointMoved(next, end, end + by);
}

/// boneNearestPoints is the bone whose line [points] lie nearest on the
/// whole, at rest -- what a shape is tied to: a long sleeve goes with the
/// arm it runs along, not the bone nearest its middle -- or null with none.
VectorBone? boneNearestPoints(List<VectorBone> bones, List<Offset> points) {
  if (points.isEmpty) return null;
  VectorBone? best;
  var least = double.infinity;
  for (var b in bones) {
    var a = b.start, c = b.end;
    var sum = 0.0;
    for (var p in points) {
      sum += _toSegment(p, a, c);
    }
    if (sum < least) {
      least = sum;
      best = b;
    }
  }
  return best;
}

double _toSegment(Offset p, Offset a, Offset b) {
  var ab = b - a;
  var len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  var t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

double _wrap(double degrees) {
  var d = degrees % 360;
  if (d > 180) d -= 360;
  if (d <= -180) d += 360;
  return d;
}

/// bonesJson and bonesFromJson are a skeleton as kept in a frame's SVG
/// (data-bones): its bones and the pose they stood in.
String bonesJson(List<VectorBone> bones) =>
    jsonEncode([for (var b in bones) b.toJson()]);

List<VectorBone> bonesFromJson(String? json) {
  if (json == null || json.isEmpty) return const [];
  try {
    var raw = jsonDecode(json);
    if (raw is! List) return const [];
    return jsonList(raw, VectorBone.fromJson, most: maxBones);
  } catch (_) {
    return const [];
  }
}

/// weightsJson and weightsFromJson are a shape's painted weights as kept:
/// for each bone, its points and pulls in pairs, [point, pull, ...].
Map<String, List<num>> weightsJson(Map<String, Map<int, double>> weights) => {
      for (var MapEntry(key: bone, value: points) in weights.entries)
        if (points.isNotEmpty)
          bone: [
            for (var MapEntry(key: i, value: w) in points.entries) ...[i, (w * 1000).round() / 1000]
          ],
    };

///
/// A bone's pulls are read for no more than a brush mark's points, and
/// [most] pairs between all the bones; [looked] is told how many pairs were
/// looked at, kept or not, so a drawing being read can count them against
/// its own limit.
Map<String, Map<int, double>> weightsFromJson(Object? json,
    {int most = maxBones * maxMarkPoints, void Function(int pairs)? looked}) {
  if (json is! Map) return const {};
  var out = <String, Map<int, double>>{};
  var left = most;
  for (var MapEntry(:key, :value) in json.entries.take(maxBones)) {
    if (key is! String || key.length > maxBoneIdLength || value is! List) {
      continue;
    }
    var pairs = math.min(value.length ~/ 2, math.min(maxMarkPoints, left));
    left -= pairs;
    looked?.call(pairs);
    var points = <int, double>{};
    for (var i = 0; i < pairs * 2; i += 2) {
      // A point is counted through the shape's runs, so is no further on
      // than a drawing's points go.
      var at = jsonInt(value[i], -1), w = jsonNum(value[i + 1]);
      if (at >= 0 && at < maxDrawingPoints && w != null) {
        points[at] = w.toDouble().clamp(0.0, 1.0);
      }
    }
    if (points.isNotEmpty) out[key] = points;
  }
  return out;
}
