import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/bones.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';

// bone_skin.dart is tier 2 of the bone tool: bending. A shape tied to a bone
// moves with it whole (tier 1) unless the bone meets another at a smooth
// joint (VectorBone.smooth) or its points are painted (VectorShape.weights).
// Then each point is pulled by several bones at once, each by its weight,
// and goes to the weighted mix of where each would take it -- a sleeve
// curves round the elbow. Weights near a smooth joint are worked out from
// how near the point is to each bone; the weight brush paints over them.

/// BoneSkin is what working out weights needs of a skeleton: its bones by
/// id, and each bone's children.
class BoneSkin {
  final Map<String, VectorBone> byId;
  final Map<String, List<VectorBone>> children;

  BoneSkin(List<VectorBone> bones)
      : byId = {for (var b in bones) b.id: b},
        children = {
          for (var b in bones)
            if (b.parent.isNotEmpty) b.parent: [for (var c in bones) if (c.parent == b.parent) c],
        };

  /// neighbours are the bones [id] meets at a smooth joint: its parent
  /// where it is smooth, and each child that is.
  List<VectorBone> neighbours(String id) {
    var b = byId[id];
    if (b == null) return const [];
    var parent = b.smooth ? byId[b.parent] : null;
    return [
      if (parent != null) parent,
      for (var c in children[id] ?? const <VectorBone>[])
        if (c.smooth) c,
    ];
  }

  /// bends is whether shape [s] is pulled point by point rather than whole.
  bool bends(VectorShape s) => s.weights.isNotEmpty || (s.bone.isNotEmpty && neighbours(s.bone).isNotEmpty);

  /// weightsAt is how hard each bone pulls point [index] of shape [s], at
  /// [p] at rest: what is left over (painted short of 1, with nothing else
  /// pulling) keeps the point where it is.
  Map<String, double> weightsAt(VectorShape s, int index, Offset p) {
    var out = <String, double>{};
    var tied = byId[s.bone];
    if (tied != null) {
      var near = neighbours(tied.id);
      if (near.isEmpty) {
        out[tied.id] = 1;
      } else {
        // The tied bone and the nearest bone it meets smoothly, each by how
        // near: half and half on the line between, nearly all its own a
        // little way along.
        var eps = math.max(tied.length * 0.02, 1e-6);
        double pull(VectorBone b) => 1 / math.pow(_toLine(p, b.start, b.end) + eps, 4);
        var other = near.reduce((a, b) => _toLine(p, a.start, a.end) <= _toLine(p, b.start, b.end) ? a : b);
        var mine = pull(tied), theirs = pull(other);
        out[tied.id] = mine / (mine + theirs);
        out[other.id] = theirs / (mine + theirs);
      }
    }
    // Painted pulls over those: the rest share what is left, as they stood.
    var painted = <String, double>{
      for (var MapEntry(key: bone, value: points) in s.weights.entries)
        if (points[index] case var w? when byId.containsKey(bone)) bone: w,
    };
    if (painted.isEmpty) return out;
    var sumPainted = painted.values.fold(0.0, (a, b) => a + b);
    if (sumPainted >= 1) return {for (var MapEntry(:key, :value) in painted.entries) key: value / sumPainted};
    var others = {
      for (var MapEntry(:key, :value) in out.entries)
        if (!painted.containsKey(key)) key: value
    };
    var sumOthers = others.values.fold(0.0, (a, b) => a + b);
    var left = 1 - sumPainted;
    return {
      ...painted,
      if (sumOthers > 0)
        for (var MapEntry(:key, :value) in others.entries) key: value / sumOthers * left,
    };
  }

  /// skinned is [s] posed point by point by [turns]: each point and its
  /// handles to the weighted mix of where each bone pulling it takes them.
  VectorShape skinned(VectorShape s, Map<String, BoneTurn> turns) {
    var index = 0;
    return s.copyWith(paths: [
      for (var run in s.paths)
        run.copyWith(nodes: [
          for (var n in run.nodes)
            () {
              var w = weightsAt(s, index++, Offset(n.x, n.y));
              Offset move(Offset q) {
                var sum = 0.0;
                var at = Offset.zero;
                for (var MapEntry(key: bone, value: k) in w.entries) {
                  var t = turns[bone];
                  if (t == null || k <= 0) continue;
                  at += t.apply(q) * k;
                  sum += k;
                }
                return at + q * (1 - sum).clamp(0.0, 1.0);
              }

              var at = move(Offset(n.x, n.y));
              var inn = move(n.inHandle) - at;
              var out = move(n.outHandle) - at;
              return n.copyWith(x: at.dx, y: at.dy, inX: inn.dx, inY: inn.dy, outX: out.dx, outY: out.dy);
            }(),
        ]),
    ]);
  }
}

double _toLine(Offset p, Offset a, Offset b) {
  var ab = b - a;
  var len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  var t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}
