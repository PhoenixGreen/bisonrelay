import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/cubic_segment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';

// vector_geometry.dart is the arithmetic a drawing's runs are worked with,
// whichever tool or painter asks: the stretch from one point to the next
// (VectorSegment), how far a shape's outline truly reaches (shapeExtent),
// and a run of points thinned to those its line needs (simplified). The
// knife, the editing tools, the pencil and the outline tracer share these.

/// VectorSegment is one stretch of a drawing's run, from a point to the
/// next. Where neither end pulls a handle out it is [straight], and as far
/// along it as its parameter says, which a cubic with its handles folded
/// onto its ends is not: such a cubic dawdles at each end. Otherwise it is
/// the cubic the two handles make.
class VectorSegment extends CubicSegment {
  final bool straight;

  const VectorSegment(super.p0, super.c1, super.c2, super.p3)
      : straight = false;

  const VectorSegment.straight(Offset a, Offset b)
      : straight = true,
        super(a, a, b, b);

  const VectorSegment._(super.p0, super.c1, super.c2, super.p3,
      {required this.straight});

  /// between is the stretch from point [a] to point [b] of a run.
  factory VectorSegment.between(VectorNode a, VectorNode b) =>
      !a.hasOut && !b.hasIn
          ? VectorSegment.straight(a.point, b.point)
          : VectorSegment(a.point, a.outHandle, b.inHandle, b.point);

  @override
  Offset at(double t) => straight ? Offset.lerp(p0, p3, t)! : super.at(t);

  @override
  Offset tangent(double t) => straight ? p3 - p0 : super.tangent(t);

  @override
  (VectorSegment, VectorSegment) split(double t) {
    if (straight) {
      var m = at(t);
      return (VectorSegment.straight(p0, m), VectorSegment.straight(m, p3));
    }
    var (a, b) = super.split(t);
    return (
      VectorSegment(a.p0, a.c1, a.c2, a.p3),
      VectorSegment(b.p0, b.c1, b.c2, b.p3)
    );
  }

  @override
  List<double> turns() => straight ? const [] : super.turns();

  /// between is the stretch from [t0] to [t1].
  VectorSegment between(double t0, double t1) {
    if (t0 <= 0 && t1 >= 1) return this;
    var tail = t0 <= 0 ? this : split(t0).$2;
    if (t1 >= 1) return tail;
    var local = t0 <= 0 ? t1 : (t1 - t0) / (1 - t0);
    return tail.split(local.clamp(0.0, 1.0)).$1;
  }

  /// reversed is it run the other way.
  VectorSegment get reversed =>
      VectorSegment._(p3, c2, c1, p0, straight: straight);

  /// moved is it with its start (and the handle leaving it) moved by
  /// [start], and its end (and the handle arriving) by [end].
  VectorSegment moved({Offset start = Offset.zero, Offset end = Offset.zero}) =>
      VectorSegment._(p0 + start, c1 + start, c2 + end, p3 + end,
          straight: straight);
}

/// segmentsOf is [run]'s stretches, the closing one too where it is closed.
List<VectorSegment> segmentsOf(VectorPath run) {
  var nodes = run.nodes;
  return [
    for (var i = 1; i < nodes.length; i++)
      VectorSegment.between(nodes[i - 1], nodes[i]),
    if (run.closed && nodes.length > 1)
      VectorSegment.between(nodes.last, nodes.first),
  ];
}

/// shapeExtent is how far [shape]'s outline actually reaches, in drawing
/// units, half its line's width round it where it has a line: through its
/// curves, not out to their handles as a path's bounds go.
Rect? shapeExtent(VectorShape shape) {
  Rect? box;
  void add(Offset p) => box = box == null
      ? Rect.fromPoints(p, p)
      : box!.expandToInclude(Rect.fromPoints(p, p));
  for (var run in shape.paths) {
    for (var n in run.nodes) {
      add(n.point);
    }
    for (var s in segmentsOf(run)) {
      for (var t in s.turns()) {
        add(s.at(t));
      }
    }
  }
  if (box != null && shape.stroke != null) {
    box = box!.inflate(shape.strokeWidth / 2);
  }
  return box;
}

/// simplified is which of [pts] a line through them needs, by index, in
/// order: every point left out lies within [tolerance] of the straight line
/// between the kept points either side of it (Douglas-Peucker). The first
/// and last are kept. Where [closed], the run goes on from its last point
/// back to its first, and it is thinned as two open runs that meet at the
/// first point and at the one furthest from it.
///
/// [widths], one to a point, is how far a stroke's edge stands from each:
/// a point whose width strays more than [tolerance] from what the kept
/// points either side give it, by its share of the way between them, is
/// kept too, so a line swelling on a straight stretch keeps where it swells.
List<int> simplified(List<Offset> pts, double tolerance,
    {bool closed = false, List<double>? widths}) {
  var n = pts.length;
  if (n < 3) return [for (var i = 0; i < n; i++) i];
  // A closed run's second half ends back at its first point, as index n.
  Offset at(int i) => pts[i == n ? 0 : i];
  var keep = List<bool>.filled(n, false);
  void thin(int from, int to) {
    var stack = [(from, to)];
    while (stack.isNotEmpty) {
      var (a, b) = stack.removeLast();
      var far = -1;
      var most = tolerance;
      var line = at(b) - at(a);
      var len = line.distance;
      for (var i = a + 1; i < b; i++) {
        var v = at(i) - at(a);
        // Points all but on top of each other have no line between them to
        // measure from: how far from the first is what is left.
        var d = len < 1e-9
            ? v.distance
            : (v.dx * line.dy - v.dy * line.dx).abs() / len;
        if (widths != null) {
          double w(int j) => widths[j == n ? 0 : j];
          var t = (i - a) / (b - a);
          var off = (w(i) - (w(a) + (w(b) - w(a)) * t)).abs();
          if (off > d) d = off;
        }
        if (d > most) {
          most = d;
          far = i;
        }
      }
      if (far >= 0) {
        keep[far] = true;
        stack
          ..add((a, far))
          ..add((far, b));
      }
    }
  }

  keep[0] = true;
  if (closed) {
    var far = 0;
    var best = -1.0;
    for (var i = 0; i < n; i++) {
      var d = (pts[i] - pts[0]).distanceSquared;
      if (d > best) {
        best = d;
        far = i;
      }
    }
    keep[far] = true;
    thin(0, far);
    thin(far, n);
  } else {
    keep[n - 1] = true;
    thin(0, n - 1);
  }
  return [
    for (var i = 0; i < n; i++)
      if (keep[i]) i
  ];
}
