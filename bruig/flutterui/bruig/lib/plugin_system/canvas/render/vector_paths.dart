import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/vector_geometry.dart';

// vector_paths.dart turns a Path -- strokes merged, an outline traced -- into
// a vector drawing's own paths: each outline as nodes with smooth handles,
// the points that add nothing left out.

/// vectorPathsOf is [path] as a drawing's paths: each outline run round
/// finely, thinned to the points it turns at (within [tolerance]), each
/// given handles to curve through as smoothly as it ran.
List<VectorPath> vectorPathsOf(Path path, {double tolerance = 0.35}) {
  var out = <VectorPath>[];
  for (var metric in path.computeMetrics()) {
    var length = metric.length;
    if (length < 1e-3) continue;
    var step = math.max(tolerance * 0.6, length / 600);
    var pts = <Offset>[];
    for (var d = 0.0; d < length; d += step) {
      if (metric.getTangentForOffset(d) case var t?) pts.add(t.position);
    }
    var closed = metric.isClosed;
    if (!closed) {
      if (metric.getTangentForOffset(length) case var t?) pts.add(t.position);
    }
    if (pts.length < 2) continue;
    // Three points or fewer have nothing worth thinning.
    var kept = pts.length <= 3
        ? pts
        : [for (var i in simplified(pts, tolerance, closed: closed)) pts[i]];
    if (kept.length < 2) continue;
    out.add(VectorPath(_smoothed(kept, closed), closed: closed));
  }
  return out;
}

/// _smoothed is [pts] as nodes, each with handles along the way the
/// outline runs through it -- except where it turns sharply, a corner.
List<VectorNode> _smoothed(List<Offset> pts, bool closed) {
  var n = pts.length;
  return [
    for (var i = 0; i < n; i++)
      () {
        var p = pts[i];
        var hasPrev = closed || i > 0, hasNext = closed || i < n - 1;
        if (!hasPrev || !hasNext) return VectorNode(p.dx, p.dy);
        var prev = pts[(i - 1 + n) % n], next = pts[(i + 1) % n];
        var a = p - prev, b = next - p;
        var cos = (a.dx * b.dx + a.dy * b.dy) /
            math.max(1e-9, a.distance * b.distance);
        // Turning more than about sixty degrees: a corner, with no handles.
        if (cos < 0.5) return VectorNode(p.dx, p.dy);
        var t = (next - prev) / 6;
        return VectorNode(p.dx, p.dy,
            inX: -t.dx, inY: -t.dy, outX: t.dx, outY: t.dy, smooth: true);
      }(),
  ];
}
