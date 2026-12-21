import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/vector_geometry.dart';

// vector_points.dart is a drawing edited point by point, in its own units:
// which point is which (VectorPick), and what a picked point or set of
// points can be made to do -- moved, lined up, added, cornered, taken out,
// copied and pasted, its handles and widths set. Nothing here knows where
// the drawing lies on the page; ui/drawing/vector_editing.dart turns a
// press there into a pick.

/// VectorPick is one point of a drawing: which shape, which run of it, and
/// which point along the run.
class VectorPick {
  final int shape;
  final int path;
  final int node;
  const VectorPick(this.shape, this.path, this.node);

  @override
  bool operator ==(Object other) =>
      other is VectorPick &&
      other.shape == shape &&
      other.path == path &&
      other.node == node;

  @override
  int get hashCode => Object.hash(shape, path, node);
}

/// vectorNodeAt is the point at [pick], or null where [e] has no such point.
VectorNode? vectorNodeAt(VectorElement e, VectorPick pick) {
  var shapes = e.shapes;
  if (shapes == null || pick.shape >= shapes.length) return null;
  var paths = shapes[pick.shape].paths;
  if (pick.path >= paths.length) return null;
  var nodes = paths[pick.path].nodes;
  return pick.node < nodes.length ? nodes[pick.node] : null;
}

/// withVectorNode is [e] with the point at [pick] replaced.
VectorElement withVectorNode(VectorElement e, VectorPick pick, VectorNode n) {
  var shape = e.shapes![pick.shape];
  var paths = [...shape.paths];
  var nodes = [...paths[pick.path].nodes];
  nodes[pick.node] = n;
  paths[pick.path] = paths[pick.path].copyWith(nodes: nodes);
  return e.withShape(pick.shape, shape.copyWith(paths: paths));
}

/// withHandles sets how the handles of [picks] move. Free leaves them; aligned
/// and mirrored line them up (a point with none gets a pair along its
/// neighbours' line), and mirrored evens their lengths.
VectorElement withHandles(
    VectorElement e, Set<VectorPick> picks, VectorHandles mode) {
  var next = e;
  for (var pick in picks) {
    var node = vectorNodeAt(next, pick);
    if (node == null) continue;
    if (mode == VectorHandles.free) {
      next = withVectorNode(
          next, pick, node.copyWith(smooth: false, mirrored: false));
      continue;
    }
    if (!node.hasIn && !node.hasOut) {
      next = withSmoothToggled(next, pick);
      node = vectorNodeAt(next, pick)!;
    }
    var outH = Offset(node.outX, node.outY), inH = Offset(node.inX, node.inY);
    var dir = outH.distance > 0
        ? outH / outH.distance
        : inH.distance > 0
            ? -inH / inH.distance
            : const Offset(1, 0);
    var (lin, lout) = mode == VectorHandles.mirrored
        ? (
            (outH.distance + inH.distance) / 2,
            (outH.distance + inH.distance) / 2
          )
        : (inH.distance, outH.distance);
    next = withVectorNode(
        next,
        pick,
        node.copyWith(
            outX: dir.dx * lout,
            outY: dir.dy * lout,
            inX: -dir.dx * lin,
            inY: -dir.dy * lin,
            smooth: true,
            mirrored: mode == VectorHandles.mirrored));
  }
  return next;
}

/// withEvenHandles makes each picked point's two handles the same length
/// (the middle of the two), each keeping its line.
VectorElement withEvenHandles(VectorElement e, Set<VectorPick> picks) {
  var next = e;
  for (var pick in picks) {
    var node = vectorNodeAt(next, pick);
    if (node == null || !node.hasIn || !node.hasOut) continue;
    var outH = Offset(node.outX, node.outY), inH = Offset(node.inX, node.inY);
    var l = (outH.distance + inH.distance) / 2;
    var o = outH / outH.distance * l, i = inH / inH.distance * l;
    next = withVectorNode(next, pick,
        node.copyWith(outX: o.dx, outY: o.dy, inX: i.dx, inY: i.dy));
  }
  return next;
}

/// withoutHandles takes the picked points' handles off: corners again.
VectorElement withoutHandles(VectorElement e, Set<VectorPick> picks) {
  var next = e;
  for (var pick in picks) {
    var node = vectorNodeAt(next, pick);
    if (node == null) continue;
    next = withVectorNode(
        next,
        pick,
        node.copyWith(
            inX: 0, inY: 0, outX: 0, outY: 0, smooth: false, mirrored: false));
  }
  return next;
}

/// VectorAlign is how the align tool lines points up.
enum VectorAlign {
  left("Align left"),
  centreX("Centre across"),
  right("Align right"),
  top("Align top"),
  centreY("Centre down"),
  bottom("Align bottom"),
  spreadX("Even across"),
  spreadY("Even down");

  final String label;
  const VectorAlign(this.label);

  /// fewest is how many must be picked for this to move anything: two to
  /// line up, three to spread, as the outermost two stay where they are.
  int get fewest => switch (this) {
        spreadX || spreadY => 3,
        left || centreX || right || top || centreY || bottom => 2,
      };
}

/// withAligned lines [picks] up as [how] says, in drawing units: to an edge or
/// the middle of their box, or spread evenly between the outermost two. A joint
/// counts as one point.
VectorElement withAligned(
    VectorElement e, Set<VectorPick> picks, VectorAlign how) {
  var all = joinedTo(e, picks);
  var places = <Offset>{
    for (var p in all)
      if (vectorNodeAt(e, p) case var n?) n.point,
  }.toList();
  if (places.length < 2) return e;
  var box = Rect.fromPoints(places.first, places.first);
  for (var p in places) {
    box = box.expandToInclude(Rect.fromPoints(p, p));
  }
  Map<Offset, Offset> spread(bool across) {
    var order = [...places]
      ..sort((a, b) => across ? a.dx.compareTo(b.dx) : a.dy.compareTo(b.dy));
    var from = across ? box.left : box.top;
    var step = ((across ? box.right : box.bottom) - from) / (order.length - 1);
    return {
      for (var (k, p) in order.indexed)
        p: across
            ? Offset(from + k * step, p.dy)
            : Offset(p.dx, from + k * step),
    };
  }

  var to = switch (how) {
    VectorAlign.left => {for (var p in places) p: Offset(box.left, p.dy)},
    VectorAlign.centreX => {
        for (var p in places) p: Offset(box.center.dx, p.dy)
      },
    VectorAlign.right => {for (var p in places) p: Offset(box.right, p.dy)},
    VectorAlign.top => {for (var p in places) p: Offset(p.dx, box.top)},
    VectorAlign.centreY => {
        for (var p in places) p: Offset(p.dx, box.center.dy)
      },
    VectorAlign.bottom => {for (var p in places) p: Offset(p.dx, box.bottom)},
    VectorAlign.spreadX => spread(true),
    VectorAlign.spreadY => spread(false),
  };
  var next = e;
  for (var pick in all) {
    var node = vectorNodeAt(e, pick);
    if (node == null) continue;
    next = withVectorNode(next, pick, node.moved(to[node.point]!));
  }
  return next;
}

/// joinedTo is [picks] plus every point lying exactly on one of them: the other
/// ends of a joint, which move as one point.
Set<VectorPick> joinedTo(VectorElement e, Set<VectorPick> picks) {
  var at = <Offset>{
    for (var p in picks)
      if (vectorNodeAt(e, p) case var n?) n.point,
  };
  if (at.isEmpty) return picks;
  return {
    ...picks,
    for (var (s, shape) in (e.shapes ?? const <VectorShape>[]).indexed)
      for (var (p, run) in shape.paths.indexed)
        for (var (n, node) in run.nodes.indexed)
          if (at.any((a) => (a - node.point).distance < 1e-6))
            VectorPick(s, p, n),
  };
}

/// _split splits the segment [a]-[b] at [t] without changing its shape: [a] and
/// [b] with shortened handles, and the new point between, as thick as the line
/// is there.
(VectorNode, VectorNode, VectorNode) _split(
    VectorNode a, VectorNode b, double t) {
  var seg = VectorSegment.between(a, b);
  var width = a.width + (b.width - a.width) * t * t * (3 - 2 * t);
  if (seg.straight) {
    var on = seg.at(t);
    return (a, VectorNode(on.dx, on.dy, width: width), b);
  }
  var (first, second) = seg.split(t);
  var m = first.p3;
  return (
    a.copyWith(outX: first.c1.dx - a.x, outY: first.c1.dy - a.y),
    VectorNode(m.dx, m.dy,
        inX: first.c2.dx - m.dx,
        inY: first.c2.dy - m.dy,
        outX: second.c1.dx - m.dx,
        outY: second.c1.dy - m.dy,
        smooth: true,
        width: width),
    b.copyWith(inX: second.c2.dx - b.x, inY: second.c2.dy - b.y),
  );
}

/// withPointAdded puts a point [t] along the segment of [path] that starts at
/// point [from], keeping the curve's shape, and returns its pick too.
(VectorElement, VectorPick) withPointAdded(
    VectorElement e, int shape, int path, int from, double t) {
  var s = e.shapes![shape];
  var run = s.paths[path];
  var nodes = [...run.nodes];
  var bIndex = (from + 1) % nodes.length;
  var (a, added, b) = _split(nodes[from], nodes[bIndex], t);
  nodes[from] = a;
  nodes[bIndex] = b;
  nodes.insert(from + 1, added);
  var paths = [...s.paths];
  paths[path] = run.copyWith(nodes: nodes);
  return (
    e.withShape(shape, s.copyWith(paths: paths)),
    VectorPick(shape, path, from + 1)
  );
}

/// _unit is [v] made one unit long, or nought where it has no length.
Offset _unit(Offset v) => v.distance == 0 ? Offset.zero : v / v.distance;

/// cornerAt undoes a rounded corner (two corner points joined by a curve, as
/// withCornered and rounded boxes make) with the point at [pick] at one end. It
/// returns the drawing with the pair replaced by the sharp point where the
/// sides meet, that point's pick, how far back the rounding went, and the
/// pair's picks; null where there is no such corner.
(VectorElement, VectorPick, double, Set<VectorPick>)? cornerAt(
    VectorElement e, VectorPick pick) {
  var shapes = e.shapes;
  if (shapes == null || pick.shape >= shapes.length) return null;
  var s = shapes[pick.shape];
  if (pick.path >= s.paths.length) return null;
  var run = s.paths[pick.path];
  var nodes = run.nodes;
  var n = nodes.length;
  if (pick.node >= n || n < 3) return null;
  // The pair: this point and the next, or the one before and this.
  for (var j in [pick.node, pick.node - 1]) {
    if (!run.closed && (j < 1 || j + 2 > n)) continue;
    var ai = (j + n) % n, bi = (j + 1) % n;
    var a = nodes[ai], b = nodes[bi];
    if (!a.hasOut || !b.hasIn || a.smooth || b.smooth) continue;
    var prev = nodes[(ai - 1 + n) % n], next = nodes[(bi + 1) % n];
    // The way the line runs into the first point, and out of the second.
    var into = _unit(a.hasIn ? -Offset(a.inX, a.inY) : a.point - prev.point);
    var outOf = _unit(b.hasOut ? Offset(b.outX, b.outY) : next.point - b.point);
    // Where the two sides meet: a + into*u == b - outOf*v, so
    // into*u + outOf*v == b - a.
    var det = into.dx * outOf.dy - into.dy * outOf.dx;
    if (det.abs() < 1e-9) continue;
    var d = b.point - a.point;
    var u = (d.dx * outOf.dy - d.dy * outOf.dx) / det;
    var v = (into.dx * d.dy - into.dy * d.dx) / det;
    if (u <= 0 || v <= 0) continue;
    var corner = a.point + into * u;
    var sharp = VectorNode(corner.dx, corner.dy,
        inX: a.inX, inY: a.inY, outX: b.outX, outY: b.outY);
    var kept = [...nodes];
    kept[ai] = sharp;
    kept.removeAt(bi);
    var at = bi == 0 ? ai - 1 : ai;
    var paths = [...s.paths];
    paths[pick.path] = run.copyWith(nodes: kept);
    return (
      e.withShape(pick.shape, s.copyWith(paths: paths)),
      VectorPick(pick.shape, pick.path, at),
      (u + v) / 2,
      {
        VectorPick(pick.shape, pick.path, ai),
        VectorPick(pick.shape, pick.path, bi),
      },
    );
  }
  return null;
}

/// withCornered rounds (or, without [round], cuts) the corner at [pick],
/// [reach] back along each side in drawing units and never past halfway: one
/// point becomes two, joined by a near-circular curve or a straight cut. Null
/// for a line's end, or a joint, whose other lines would be left behind.
(VectorElement, Set<VectorPick>)? withCornered(
    VectorElement e, VectorPick pick, double reach,
    {bool round = true}) {
  var shapes = e.shapes;
  if (shapes == null || pick.shape >= shapes.length) return null;
  var s = shapes[pick.shape];
  if (pick.path >= s.paths.length) return null;
  var run = s.paths[pick.path];
  var nodes = [...run.nodes];
  var i = pick.node, n = nodes.length;
  if (i >= n || n < 3 && !run.closed || n < 2) return null;
  if (!run.closed && (i == 0 || i == n - 1)) return null;
  if (joinedTo(e, {pick}).length > 1) return null;
  var prev = (i - 1 + n) % n, next = (i + 1) % n;
  double length(VectorNode a, VectorNode b) {
    var seg = Path()..moveTo(a.x, a.y);
    if (!a.hasOut && !b.hasIn) {
      seg.lineTo(b.x, b.y);
    } else {
      seg.cubicTo(a.outHandle.dx, a.outHandle.dy, b.inHandle.dx, b.inHandle.dy,
          b.x, b.y);
    }
    var m = seg.computeMetrics().toList();
    return m.isEmpty ? 0 : m.first.length;
  }

  var p = nodes[i];
  var l1 = length(nodes[prev], p), l2 = length(p, nodes[next]);
  if (l1 <= 0 || l2 <= 0) return null;
  var d = math.min(reach, math.min(l1, l2) * 0.49);
  if (d <= 0) return null;
  var (a2, m1, _) = _split(nodes[prev], p, 1 - d / l1);
  var (_, m2, b2) = _split(p, nodes[next], d / l2);
  // Which way the line runs at each new point, towards the corner and away.
  var u1 =
      m1.hasOut ? _unit(Offset(m1.outX, m1.outY)) : _unit(p.point - m1.point);
  var u2 =
      m2.hasOut ? _unit(Offset(m2.outX, m2.outY)) : _unit(m2.point - p.point);
  var h = 0.0;
  if (round) {
    var turn = math.acos((u1.dx * u2.dx + u1.dy * u2.dy).clamp(-1.0, 1.0));
    // The handle length that makes the curve a circle's arc, as near as a
    // cubic can, for a corner turning [turn].
    if (turn > 1e-3 && turn < math.pi - 1e-3) {
      h = 4 / 3 * math.tan(turn / 4) * d / math.tan(turn / 2);
    }
  }
  var c1 = m1.copyWith(
      outX: u1.dx * h, outY: u1.dy * h, smooth: false, mirrored: false);
  var c2 = m2.copyWith(
      inX: -u2.dx * h, inY: -u2.dy * h, smooth: false, mirrored: false);
  nodes[prev] = a2;
  nodes[next] = b2;
  nodes.replaceRange(i, i + 1, [c1, c2]);
  var paths = [...s.paths];
  paths[pick.path] = run.copyWith(nodes: nodes);
  return (
    e.withShape(pick.shape, s.copyWith(paths: paths)),
    {
      VectorPick(pick.shape, pick.path, i),
      VectorPick(pick.shape, pick.path, i + 1)
    }
  );
}

/// withoutPoint is [e] with the point at [pick] taken out. A run left with
/// fewer than two points goes, and a shape left with no runs goes with it.
VectorElement withoutPoint(VectorElement e, VectorPick pick) =>
    withoutPoints(e, {pick});

/// withSmoothToggled makes the point at [pick] a corner, or smooth: a corner
/// loses its handles, and a point made smooth is given a pair along the line
/// between its neighbours, a third of the way to each.
VectorElement withSmoothToggled(VectorElement e, VectorPick pick) {
  var node = vectorNodeAt(e, pick);
  if (node == null) return e;
  if (node.smooth || node.hasIn || node.hasOut) {
    return withVectorNode(
        e,
        pick,
        node.copyWith(
            inX: 0, inY: 0, outX: 0, outY: 0, smooth: false, mirrored: false));
  }
  var run = e.shapes![pick.shape].paths[pick.path];
  var nodes = run.nodes;
  var i = pick.node;
  var hasPrev = run.closed || i > 0,
      hasNext = run.closed || i < nodes.length - 1;
  var prev =
      hasPrev ? nodes[(i - 1 + nodes.length) % nodes.length].point : null;
  var next = hasNext ? nodes[(i + 1) % nodes.length].point : null;
  var along = prev != null && next != null
      ? next - prev
      : next != null
          ? (next - node.point) * 2
          : prev != null
              ? (node.point - prev) * 2
              : const Offset(10, 0);
  var dir = along.distance == 0 ? const Offset(1, 0) : along / along.distance;
  var reachIn = prev == null ? 0.0 : (node.point - prev).distance / 3;
  var reachOut = next == null ? 0.0 : (next - node.point).distance / 3;
  return withVectorNode(
      e,
      pick,
      node.copyWith(
          inX: -dir.dx * reachIn,
          inY: -dir.dy * reachIn,
          outX: dir.dx * reachOut,
          outY: dir.dy * reachOut,
          smooth: true));
}

/// withPointsMoved moves [picks] [by] in drawing units, handles and all.
VectorElement withPointsMoved(
    VectorElement e, Set<VectorPick> picks, Offset by) {
  var shapes = [...?e.shapes];
  for (var pick in joinedTo(e, picks)) {
    if (pick.shape >= shapes.length) continue;
    var s = shapes[pick.shape];
    if (pick.path >= s.paths.length) continue;
    var paths = [...s.paths];
    var nodes = [...paths[pick.path].nodes];
    if (pick.node >= nodes.length) continue;
    var n = nodes[pick.node];
    nodes[pick.node] = n.moved(n.point + by);
    paths[pick.path] = paths[pick.path].copyWith(nodes: nodes);
    shapes[pick.shape] = s.copyWith(paths: paths);
  }
  // A shape moved whole takes its tints and rub-outs with it; one moved in
  // part leaves them where they were painted.
  var moved = joinedTo(e, picks);
  for (var (i, s) in (e.shapes ?? const <VectorShape>[]).indexed) {
    if (s.tints.isEmpty && s.erasures.isEmpty) continue;
    var whole = [
      for (var (p, run) in s.paths.indexed)
        for (var n = 0; n < run.nodes.length; n++) VectorPick(i, p, n),
    ].every(moved.contains);
    if (whole) shapes[i] = _strokesMoved(shapes[i], by);
  }
  return e.copyWith(shapes: shapes);
}

/// _strokesMoved is [s] with its tints and rub-outs moved [by].
VectorShape _strokesMoved(VectorShape s, Offset by) => s.copyWith(
      tints: [for (var t in s.tints) t.mapped((p) => p + by)],
      erasures: [for (var t in s.erasures) t.mapped((p) => p + by)],
    );

/// withoutPoints is [e] with all of [picks] taken out at once.
///
/// A point mid-line joins its neighbours up. A joint breaks the lines there
/// instead, each losing its end. A run left with fewer than two points goes,
/// and a shape left with no runs goes too. Picks that are gone are passed over.
VectorElement withoutPoints(VectorElement e, Set<VectorPick> picks) {
  var all = e.shapes ?? const <VectorShape>[];
  var joints = <Offset>{};
  var count = <Offset, int>{};
  for (var shape in all) {
    for (var run in shape.paths) {
      for (var n in run.nodes) {
        count[n.point] = (count[n.point] ?? 0) + 1;
      }
    }
  }
  for (var pick in picks) {
    if (vectorNodeAt(e, pick) case var n? when (count[n.point] ?? 0) > 1) {
      joints.add(n.point);
    }
  }
  // Every end of a joint taken out goes, not only the one picked.
  var gone = joinedTo(e, picks);

  var shapes = <VectorShape>[];
  var droppedBase = false;
  for (var (si, s) in all.indexed) {
    var paths = <VectorPath>[];
    var changed = false;
    for (var (pi, run) in s.paths.indexed) {
      var nodes = run.nodes;
      bool out(int ni) => gone.contains(VectorPick(si, pi, ni));
      if (![for (var i = 0; i < nodes.length; i++) i].any(out)) {
        paths.add(run);
        continue;
      }
      changed = true;
      bool breaks(int ni) => out(ni) && joints.contains(nodes[ni].point);
      var order = [for (var i = 0; i < nodes.length; i++) i];
      var closed = run.closed;
      // A closed run broken at a joint opens there: read from just after
      // the break, round to it.
      if (closed) {
        var at = order.indexWhere(breaks);
        if (at >= 0) {
          order = [...order.sublist(at + 1), ...order.sublist(0, at + 1)];
          closed = false;
        }
      }
      var piece = <VectorNode>[];
      void finish() {
        if (piece.length >= 2) {
          paths.add(VectorPath(piece, closed: closed, part: run.part));
        }
        piece = [];
      }

      for (var ni in order) {
        if (breaks(ni)) {
          finish();
        } else if (!out(ni)) {
          piece.add(nodes[ni]);
        }
      }
      finish();
    }
    if (!changed) {
      // A shape combining into one that went is a shape of its own.
      shapes.add(droppedBase && s.combine != null
          ? s.copyWith(clearCombine: true)
          : s);
      droppedBase = false;
    } else if (paths.isNotEmpty) {
      shapes.add(s.copyWith(
          paths: paths, clearCombine: droppedBase && s.combine != null));
      droppedBase = false;
    } else {
      droppedBase = s.combine == null || droppedBase;
    }
  }
  return e.copyWith(shapes: shapes);
}

/// connectedPicks is every point connected to shape [shape] at [at] (drawing
/// units): the run whose inside holds it (else the shape's first), and every
/// run joined to it at a joint, transitively, in any shape.
Set<VectorPick> connectedPicks(VectorElement e, int shape, Offset at) {
  var shapes = e.shapes ?? const <VectorShape>[];
  if (shape < 0 || shape >= shapes.length) return const {};
  var runs = shapes[shape].paths;
  if (runs.isEmpty) return const {};
  var start = 0;
  for (var (p, run) in runs.indexed) {
    if (run.closed &&
        (VectorShape(paths: [run]).path..fillType = PathFillType.nonZero)
            .contains(at)) {
      start = p;
    }
  }
  Set<VectorPick> whole(int s, int p) => {
        for (var n = 0; n < shapes[s].paths[p].nodes.length; n++)
          VectorPick(s, p, n),
      };
  var picks = whole(shape, start);
  var seen = {(shape, start)};
  while (true) {
    var more = <VectorPick>{};
    for (var j in joinedTo(e, picks).difference(picks)) {
      if (seen.add((j.shape, j.path))) more.addAll(whole(j.shape, j.path));
    }
    if (more.isEmpty) return picks;
    picks = {...picks, ...more};
  }
}

/// copiedShapes is what copying [picks] copies: each run's stretches of
/// consecutive picked points (the whole run, still closed, where all are
/// picked), each in a copy of its shape. A lone point has no line to copy.
List<VectorShape> copiedShapes(VectorElement e, Set<VectorPick> picks) {
  var out = <VectorShape>[];
  for (var (si, s) in (e.shapes ?? const <VectorShape>[]).indexed) {
    var runs = <VectorPath>[];
    for (var (pi, run) in s.paths.indexed) {
      var n = run.nodes.length;
      bool picked(int i) => picks.contains(VectorPick(si, pi, i));
      var count = [for (var i = 0; i < n; i++) i].where(picked).length;
      if (count == n) {
        runs.add(run);
        continue;
      }
      if (count < 2) continue;
      // Read from just after a point not picked, so a stretch running round
      // the end of a closed run comes out in one piece.
      var start = run.closed
          ? [for (var i = 0; i < n; i++) i].firstWhere((i) => !picked(i)) + 1
          : 0;
      var piece = <VectorNode>[];
      void finish() {
        if (piece.length >= 2) runs.add(VectorPath(piece, part: run.part));
        piece = [];
      }

      for (var k = 0; k < n; k++) {
        var i = (start + k) % n;
        if (picked(i)) {
          piece.add(run.nodes[i]);
        } else {
          finish();
        }
      }
      finish();
    }
    if (runs.isNotEmpty) {
      out.add(s.copyWith(paths: runs, clearCombine: true));
    }
  }
  return out;
}

/// withPasted is [e] with [shapes] added on top, moved [by] in the drawing's
/// units, and the picks of all their points.
(VectorElement, Set<VectorPick>) withPasted(
    VectorElement e, List<VectorShape> shapes, Offset by) {
  var before = e.shapes ?? const <VectorShape>[];
  var added = [
    for (var s in shapes)
      _strokesMoved(s, by).copyWith(paths: [
        for (var run in s.paths)
          run.copyWith(nodes: [for (var n in run.nodes) n.moved(n.point + by)]),
      ]),
  ];
  var next = e.copyWith(shapes: [...before, ...added]);
  return (
    next,
    {
      for (var (k, s) in added.indexed)
        for (var (p, run) in s.paths.indexed)
          for (var n = 0; n < run.nodes.length; n++)
            VectorPick(before.length + k, p, n),
    }
  );
}

/// withWidths sets each point in [from] to its width there times [factor], kept
/// between nought and twenty times the shape's stroke width.
VectorElement withWidths(
    VectorElement e, Map<VectorPick, double> from, double factor) {
  var next = e;
  for (var MapEntry(key: pick, value: width) in from.entries) {
    var node = vectorNodeAt(next, pick);
    if (node == null) continue;
    next = withVectorNode(
        next, pick, node.copyWith(width: (width * factor).clamp(0.0, 20.0)));
  }
  return next;
}

/// withPenClosed closes the run at [run], the one the pen is drawing.
VectorElement withPenClosed(VectorElement e, VectorPick run) {
  var s = e.shapes![run.shape];
  var paths = [...s.paths];
  paths[run.path] = paths[run.path].copyWith(closed: true);
  return e.withShape(run.shape, s.copyWith(paths: paths));
}
