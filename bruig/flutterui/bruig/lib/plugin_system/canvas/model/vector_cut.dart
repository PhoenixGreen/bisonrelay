import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/vector_geometry.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

// vector_cut.dart is the knife: a freehand line cuts a shape into pieces.
// The shape stays one shape (one fill, animation and row); its runs are
// shared among the pieces, each its own part (VectorPath.part).
//
// The shape's segments are split where the knife crosses them, so curves
// stay curves; only the cut line is new. The sides are a hairline apart so
// they neither touch nor overlap.

/// _run joins [segs] into a run; when [closed], the last ends at the first.
VectorPath _run(List<VectorSegment> segs,
    {required bool closed, int part = 0}) {
  var nodes = <VectorNode>[];
  for (var (i, s) in segs.indexed) {
    var before = i > 0 ? segs[i - 1] : (closed ? segs.last : null);
    nodes.add(_node(s.p0, before, s));
  }
  if (!closed && segs.isNotEmpty) {
    nodes.add(_node(segs.last.p3, segs.last, null));
  }
  return VectorPath(nodes, closed: closed, part: part);
}

/// _node is a point at [at] with the handles of the segments either side.
VectorNode _node(Offset at, VectorSegment? into, VectorSegment? outOf) {
  var inH = into == null || into.straight ? Offset.zero : into.c2 - at;
  var outH = outOf == null || outOf.straight ? Offset.zero : outOf.c1 - at;
  // Smooth where the two handles carry on in one line.
  var smooth = inH.distanceSquared > 1e-12 &&
      outH.distanceSquared > 1e-12 &&
      (inH.dx * outH.dy - inH.dy * outH.dx).abs() <
          1e-3 * inH.distance * outH.distance &&
      inH.dx * outH.dx + inH.dy * outH.dy < 0;
  return VectorNode(at.dx, at.dy,
      inX: inH.dx, inY: inH.dy, outX: outH.dx, outY: outH.dy, smooth: smooth);
}

/// _left is [d] turned to the side a run's filled area is kept on.
Offset _left(Offset d) {
  var l = d.distance;
  return l == 0 ? Offset.zero : Offset(d.dy, -d.dx) / l;
}

/// _crossings is where [s] crosses the knife from [a] to [b]: the distance
/// along each, 0 to 1.
List<(double, double)> _crossings(VectorSegment s, Offset a, Offset b) {
  var d = b - a;
  var len2 = d.distanceSquared;
  if (len2 == 0) return const [];
  double side(Offset p) => (d.dx * (p.dy - a.dy) - d.dy * (p.dx - a.dx));
  double along(Offset p) =>
      ((p.dx - a.dx) * d.dx + (p.dy - a.dy) * d.dy) / len2;
  var out = <(double, double)>[];
  void take(double t) {
    var u = along(s.at(t));
    if (u < -1e-9 || u > 1 + 1e-9) return;
    out.add((t, u.clamp(0.0, 1.0)));
  }

  if (s.straight) {
    var f0 = side(s.p0), f1 = side(s.p3);
    if ((f0 > 0 && f1 > 0) || (f0 < 0 && f1 < 0) || f0 == f1) return out;
    take(f0 / (f0 - f1));
    return out;
  }
  // Where the distance from the knife's line changes sign, found by
  // stepping and narrowing in.
  const steps = 32;
  double f(double t) => side(s.at(t));
  var prev = f(0);
  for (var i = 1; i <= steps; i++) {
    var t1 = i / steps, cur = f(t1);
    if (prev == 0 && i == 1) take(0);
    if ((prev < 0 && cur >= 0) || (prev > 0 && cur <= 0)) {
      var lo = (i - 1) / steps, hi = t1, flo = prev;
      for (var k = 0; k < 40; k++) {
        var mid = (lo + hi) / 2, fm = f(mid);
        if ((flo < 0) == (fm < 0)) {
          lo = mid;
          flo = fm;
        } else {
          hi = mid;
        }
      }
      take((lo + hi) / 2);
    }
    prev = cur;
  }
  return out;
}

/// _Hit is one knife crossing: which run, how far round it, how far along
/// the knife, and where.
class _Hit {
  final int run;
  final double c;
  final double s;
  final Offset at;
  _Hit(this.run, this.c, this.s, this.at);
}

/// _knifeAt is the point [s] along [knife], a whole number per point.
Offset _knifeAt(List<Offset> knife, double s) {
  var k = s.floor().clamp(0, knife.length - 2);
  return Offset.lerp(knife[k], knife[k + 1], s - k)!;
}

/// _knifeBetween is the knife from [s0] to [s1], its own points included.
List<Offset> _knifeBetween(List<Offset> knife, double s0, double s1) => [
      _knifeAt(knife, s0),
      for (var k = s0.floor() + 1; k <= s1.ceil() - 1; k++)
        if (k > s0 && k < s1) knife[k],
      _knifeAt(knife, s1),
    ];

/// _area is a closed polygon's area, signed by its direction.
double _area(List<Offset> pts) {
  var a = 0.0;
  for (var i = 0; i < pts.length; i++) {
    var p = pts[i], q = pts[(i + 1) % pts.length];
    a += p.dx * q.dy - q.dx * p.dy;
  }
  return a / 2;
}

/// _flat is a closed run as a polygon, for inside tests.
List<Offset> _flat(List<VectorSegment> segs) => [
      for (var s in segs)
        if (s.straight)
          s.p0
        else
          for (var i = 0; i < 8; i++) s.at(i / 8),
    ];

Path _polygon(List<Offset> pts) => Path()..addPolygon(pts, true);

/// partsOf is [shape]'s parts: one, until cut.
Set<int> partsOf(VectorShape shape) => {for (var r in shape.paths) r.part};

/// cutShape cuts [shape] along [knife] (drawing units), each piece its own
/// part, the sides [gap] apart. Null where the knife does not go right
/// through.
VectorShape? cutShape(VectorShape shape, List<Offset> knife, double gap) {
  var pts = <Offset>[];
  for (var p in knife) {
    if (pts.isEmpty || (p - pts.last).distanceSquared > 1e-10) pts.add(p);
  }
  if (pts.length < 2 || shape.paths.isEmpty) return null;
  var area = shape.path;
  var bounds = area.getBounds();
  var eps = math.max(1e-4, bounds.longestSide * 1e-4);
  var nextPart = partsOf(shape).fold(0, math.max) + 1;
  int newPart() => nextPart++;

  var (runs, runOf) = _leftTurned(shape, area, eps);
  var hits = _knifeHits(runs, pts, eps);
  var cut = hits.length >= 2 ? _cutFaces(runs, hits, pts, area, gap) : null;
  var pieces = <VectorPath>[];
  if (cut case (var faces, var touched)) {
    var shapes = <(List<Offset>, int)>[];
    for (var face in faces) {
      var part = newPart();
      shapes.add((_flat(face), part));
      pieces.add(_run(face, closed: true, part: part));
    }
    // Runs the knife missed (a hole, an island) go with the piece they
    // are inside, or keep their own part where inside none.
    for (var r = 0; r < runs.length; r++) {
      if (touched.contains(r)) continue;
      var original = shape.paths[runOf[r]];
      var probe = runs[r].first.at(0.5);
      (List<Offset>, int)? home;
      for (var s in shapes) {
        if (!_polygon(s.$1).contains(probe)) continue;
        if (home == null || _area(s.$1).abs() < _area(home.$1).abs()) {
          home = s;
        }
      }
      pieces.add(home == null ? original : original.copyWith(part: home.$2));
    }
  } else {
    for (var r = 0; r < runs.length; r++) {
      pieces.add(shape.paths[runOf[r]]);
    }
  }
  var cutAny = cut != null;

  // Open runs are cut at each crossing, each stretch its own part.
  for (var run in shape.paths) {
    if (run.closed && run.nodes.length >= 2) continue;
    var stretches =
        run.nodes.length < 2 ? null : _cutOpen(run, pts, gap, newPart);
    if (stretches == null) {
      pieces.add(run);
      continue;
    }
    cutAny = true;
    pieces.addAll(stretches);
  }

  if (!cutAny) return null;
  return shape.copyWith(paths: pieces);
}

/// _leftTurned is [shape]'s closed runs as segments, each turned so its area
/// is on the left, so the walk round a piece goes one way for all of them,
/// holes included; and where each is among the shape's runs.
(List<List<VectorSegment>>, List<int>) _leftTurned(
    VectorShape shape, Path area, double eps) {
  var runs = <List<VectorSegment>>[];
  var runOf = <int>[];
  for (var (i, run) in shape.paths.indexed) {
    if (!run.closed || run.nodes.length < 2) continue;
    var segs = segmentsOf(run);
    var probe = segs.first;
    var mid = probe.at(0.5), toward = _left(probe.tangent(0.5));
    if (!area.contains(mid + toward * eps) &&
        area.contains(mid - toward * eps)) {
      segs = [for (var s in segs.reversed) s.reversed];
    }
    runs.add(segs);
    runOf.add(i);
  }
  return (runs, runOf);
}

/// _knifeHits is where [knife] crosses [runs]: one crossing, not two, where
/// it passes through a node.
List<_Hit> _knifeHits(
    List<List<VectorSegment>> runs, List<Offset> knife, double eps) {
  var hits = <_Hit>[];
  for (var (r, segs) in runs.indexed) {
    var mine = <_Hit>[];
    for (var (j, seg) in segs.indexed) {
      for (var k = 0; k < knife.length - 1; k++) {
        for (var (t, u) in _crossings(seg, knife[k], knife[k + 1])) {
          mine.add(_Hit(r, j + t, k + u, seg.at(t)));
        }
      }
    }
    mine.sort((a, b) => a.c.compareTo(b.c));
    for (var h in mine) {
      if (hits.any((o) => o.run == r && (o.at - h.at).distance < eps * 4)) {
        continue;
      }
      hits.add(h);
    }
  }
  return hits;
}

/// _cutFaces is the pieces the knife's cuts make of the closed [runs], each
/// a closed walk with the cut pulled [gap] / 2 back on its side, and which
/// runs the cuts met; null where the cuts do not make whole pieces.
(List<List<VectorSegment>>, Set<int>)? _cutFaces(List<List<VectorSegment>> runs,
    List<_Hit> hits, List<Offset> pts, Path area, double gap) {
  hits.sort((a, b) => a.s.compareTo(b.s));
  // The cuts are the knife's stretches inside the shape. Each crossing
  // ends one cut and is where the walk turns off its run onto it.
  var partner = <_Hit, (_Hit, List<Offset>)>{};
  for (var i = 0; i + 1 < hits.length; i++) {
    var a = hits[i], b = hits[i + 1];
    if ((b.s - a.s) < 1e-9) continue;
    if (!area.contains(_knifeAt(pts, (a.s + b.s) / 2))) continue;
    if (partner.containsKey(a) || partner.containsKey(b)) return null;
    var line = _knifeBetween(pts, a.s, b.s);
    partner[a] = (b, line);
    partner[b] = (a, line.reversed.toList());
  }
  if (partner.isEmpty) return null;

  // Each run split into stretches where cuts meet it.
  var touched = <int>{};
  var arcFrom = <_Hit, (_Hit, List<VectorSegment>)>{};
  for (var r = 0; r < runs.length; r++) {
    var on = [
      for (var h in partner.keys)
        if (h.run == r) h
    ]..sort((a, b) => a.c.compareTo(b.c));
    if (on.isEmpty) continue;
    touched.add(r);
    var segs = runs[r];
    for (var i = 0; i < on.length; i++) {
      var a = on[i], b = on[(i + 1) % on.length];
      arcFrom[a] = (b, _arc(segs, a.c, b.c, wraps: i == on.length - 1));
    }
  }

  // Round each piece: along a run to a cut, across, and on along the
  // run it comes out on, until back at the start.
  var done = <_Hit>{};
  var faces = <List<VectorSegment>>[];
  for (var start in arcFrom.keys) {
    if (done.contains(start)) continue;
    var face = <VectorSegment>[];
    var cur = start;
    var guard = 0;
    while (guard++ < 4 * arcFrom.length + 4) {
      done.add(cur);
      var (end, arc) = arcFrom[cur]!;
      var (across, line) = partner[end]!;
      // The cut pulled half the gap to this side: the piece is on its
      // left, as for every run.
      var q = _offsetLine(line, gap / 2);
      var lead = q.first - end.at, trail = q.last - across.at;
      var moved = [...arc];
      if (moved.isNotEmpty) {
        moved[moved.length - 1] = moved.last.moved(end: lead);
      }
      face.addAll(moved);
      for (var i = 0; i + 1 < q.length; i++) {
        face.add(VectorSegment.straight(q[i], q[i + 1]));
      }
      cur = across;
      if (identical(cur, start)) break;
      // The next run starts where this cut ends.
      var (_, nextArc) = arcFrom[cur]!;
      if (nextArc.isNotEmpty) {
        arcFrom[cur] = (
          arcFrom[cur]!.$1,
          [nextArc.first.moved(start: trail), ...nextArc.skip(1)]
        );
      }
    }
    if (!identical(cur, start)) return null;
    // Back at the first run's start.
    if (face.isNotEmpty) {
      var gapAt = face.last.p3 - face.first.p0;
      face[0] = face.first.moved(start: gapAt);
    }
    faces.add(face);
  }
  return (faces, touched);
}

/// _cutOpen is open [run] cut at each crossing of [knife], each stretch a
/// part of its own from [newPart], the gap taken out at each cut; null where
/// the knife does not cross it.
List<VectorPath>? _cutOpen(
    VectorPath run, List<Offset> knife, double gap, int Function() newPart) {
  var segs = segmentsOf(run);
  var at = <double>[];
  for (var (j, seg) in segs.indexed) {
    for (var k = 0; k < knife.length - 1; k++) {
      for (var (t, _) in _crossings(seg, knife[k], knife[k + 1])) {
        var c = j + t;
        if (at.every((o) => (o - c).abs() > 1e-6)) at.add(c);
      }
    }
  }
  if (at.isEmpty) return null;
  at.sort();
  var cuts = [0.0, ...at, segs.length.toDouble()];
  var stretches = <VectorPath>[];
  for (var i = 0; i + 1 < cuts.length; i++) {
    var from = cuts[i], to = cuts[i + 1];
    // Half the gap off each end that was cut, measured along the run.
    if (i > 0) from = _alongBy(segs, from, gap / 2);
    if (i + 2 < cuts.length) to = _alongBy(segs, to, -gap / 2);
    if (to <= from) continue;
    var stretch = _arc(segs, from, to, wraps: false);
    if (stretch.isEmpty) continue;
    stretches.add(_run(stretch, closed: false, part: newPart()));
  }
  return stretches;
}

/// _alongBy is [by] further along [segs] from [c] (back when negative), as
/// segment number plus distance.
double _alongBy(List<VectorSegment> segs, double c, double by) {
  var j = c.floor().clamp(0, segs.length - 1);
  var t = c - j;
  var speed = segs[j].tangent(t.clamp(0.0, 1.0)).distance;
  if (speed <= 0) return c;
  return (c + by / speed).clamp(j.toDouble(), j + 1.0);
}

/// _arc is [segs] from [c0] to [c1] (segment plus distance), wrapping past
/// the end where it [wraps].
List<VectorSegment> _arc(List<VectorSegment> segs, double c0, double c1,
    {required bool wraps}) {
  var n = segs.length;
  var out = <VectorSegment>[];
  var j0 = c0.floor().clamp(0, n - 1), t0 = c0 - j0;
  var end = wraps ? c1 + n : c1;
  var j1 = end.floor(), t1 = end - j1;
  if (t1 == 0 && j1 > j0) {
    j1 -= 1;
    t1 = 1;
  }
  for (var j = j0; j <= j1; j++) {
    var seg = segs[j % n];
    var a = j == j0 ? t0 : 0.0;
    var b = j == j1 ? t1 : 1.0;
    if (b - a < 1e-9) continue;
    out.add(seg.between(a, b));
  }
  return out;
}

/// _offsetLine moves [line] [by] to its left, each point along the average
/// of its two stretches.
List<Offset> _offsetLine(List<Offset> line, double by) {
  if (by == 0 || line.length < 2) return line;
  return [
    for (var i = 0; i < line.length; i++)
      line[i] +
          (() {
            var a = i > 0 ? _left(line[i] - line[i - 1]) : null;
            var b = i + 1 < line.length ? _left(line[i + 1] - line[i]) : null;
            var n = a == null ? b! : (b == null ? a : a + b);
            var l = n.distance;
            return l == 0 ? Offset.zero : n / l * by;
          })(),
  ];
}

/// partPath is [shape]'s part [part] alone: how a test sees where each
/// piece of a cut lies. The painter and the tools go by whole runs.
@visibleForTesting
Path partPath(VectorShape shape, int part) => VectorShape(
      paths: [
        for (var r in shape.paths)
          if (r.part == part) r
      ],
      evenOdd: shape.evenOdd,
    ).path;

/// partAt is the part at [at] (inside an area, or within [reach] of a
/// line), or null. Where one is inside another, the smaller.
int? partAt(VectorShape shape, Offset at, double reach) {
  int? best;
  var bestSize = double.infinity;
  for (var part in partsOf(shape)) {
    var runs = [
      for (var r in shape.paths)
        if (r.part == part) r
    ];
    var area = VectorShape(paths: [
      for (var r in runs)
        if (r.closed) r
    ], evenOdd: shape.evenOdd)
        .path;
    var hit = area.contains(at);
    if (!hit) {
      var lines = VectorShape(paths: runs).path;
      var near = math.max(reach, shape.strokeWidth / 2);
      for (var m in lines.computeMetrics()) {
        for (var d = 0.0; d <= m.length && !hit; d += math.max(0.5, near / 2)) {
          var p = m.getTangentForOffset(d)?.position;
          if (p != null && (p - at).distance <= near) hit = true;
        }
        if (hit) break;
      }
    }
    if (!hit) continue;
    var b = VectorShape(paths: runs).path.getBounds();
    var size = b.width * b.height;
    if (size < bestSize) {
      best = part;
      bestSize = size;
    }
  }
  return best;
}
