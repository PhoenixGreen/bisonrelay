import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/cubic_segment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/outline_points.dart';
import 'package:bruig/plugin_system/canvas/model/vector_geometry.dart';

// vector_shapes.dart is the shape tool's shapes: boxes, circles, polygons,
// stars, lines, arrows, marks. Each is made of ordinary points and handles, so
// once down it is edited like anything else in a drawing.

/// VectorShapeKind is one of the shapes the shape tool draws.
enum VectorShapeKind {
  box("Box"),
  roundedBox("Rounded box"),
  circle("Circle"),
  oval("Oval"),
  polygon("Polygon"),
  star("Star"),
  line("Line"),
  arrow("Arrow"),
  check("Check"),
  cross("Cross"),
  plus("Plus"),
  heart("Heart");

  final String label;
  const VectorShapeKind(this.label);

  /// lined is whether it is a line rather than an area: drawn with a line
  /// and no fill, whatever the fill is set to.
  bool get lined => switch (this) {
        line || arrow || check || cross || plus => true,
        _ => false,
      };

  /// fromEnds is whether it is drawn from where the drag starts to where it
  /// ends, rather than in the box between them.
  bool get fromEnds => this == line || this == arrow;

  /// even is whether its box is kept square: a circle is a round oval.
  bool get even => this == circle;
}

/// shapeOf is [kind] drawn in [box] (or, for a line or an arrow, from [from]
/// to [to]) in the drawing's units. [sides] is a polygon's sides and a star's
/// points, [inner] a star's inner points as a share of its outer ones, and
/// [corner] a rounded box's corner radius.
VectorShape shapeOf(
  VectorShapeKind kind,
  Rect box, {
  Offset? from,
  Offset? to,
  int sides = 5,
  double inner = 0.5,
  double corner = 10,
  Color? fill,
  Color? stroke,
  double strokeWidth = 2,
}) {
  var lined = kind.lined;
  var paths = _paths(kind, box,
      from: from ?? box.topLeft,
      to: to ?? box.bottomRight,
      sides: sides,
      inner: inner,
      corner: corner);
  return VectorShape(
    paths: paths,
    fill: lined ? null : fill,
    // A line with no colour would be nothing at all.
    stroke: lined ? (stroke ?? const Color(0xFF000000)) : stroke,
    strokeWidth: strokeWidth,
    cap: lined ? StrokeCap.round : StrokeCap.butt,
    join: lined ? StrokeJoin.round : StrokeJoin.miter,
  );
}

List<VectorPath> _paths(VectorShapeKind kind, Rect r,
    {required Offset from,
    required Offset to,
    required int sides,
    required double inner,
    required double corner}) {
  VectorNode at(double fx, double fy) =>
      VectorNode(r.left + r.width * fx, r.top + r.height * fy);
  switch (kind) {
    case VectorShapeKind.box:
      return _box(r);
    case VectorShapeKind.roundedBox:
      return _roundedBox(r, corner);
    case VectorShapeKind.circle || VectorShapeKind.oval:
      return _oval(r);
    case VectorShapeKind.polygon:
      return [
        VectorPath(
            _fitted(r, regularPoints(Offset.zero, 1, 1, math.max(3, sides))),
            closed: true)
      ];
    case VectorShapeKind.star:
      var n = math.max(3, sides);
      return [
        VectorPath(
            _fitted(
                r,
                regularPoints(Offset.zero, 1, 1, n * 2,
                    inner: inner.clamp(0.05, 1.0))),
            closed: true)
      ];
    case VectorShapeKind.line:
      return [
        VectorPath([VectorNode(from.dx, from.dy), VectorNode(to.dx, to.dy)])
      ];
    case VectorShapeKind.arrow:
      return _arrow(from, to);
    case VectorShapeKind.check:
      return [
        VectorPath([at(0.08, 0.55), at(0.38, 0.88), at(0.94, 0.12)])
      ];
    case VectorShapeKind.cross:
      return [
        VectorPath([at(0.1, 0.1), at(0.9, 0.9)]),
        VectorPath([at(0.9, 0.1), at(0.1, 0.9)]),
      ];
    case VectorShapeKind.plus:
      return [
        VectorPath([at(0.5, 0.05), at(0.5, 0.95)]),
        VectorPath([at(0.05, 0.5), at(0.95, 0.5)]),
      ];
    case VectorShapeKind.heart:
      return _heart(r);
  }
}

/// _box is a box filling [r].
List<VectorPath> _box(Rect r) => [
      VectorPath([
        VectorNode(r.left, r.top),
        VectorNode(r.right, r.top),
        VectorNode(r.right, r.bottom),
        VectorNode(r.left, r.bottom),
      ], closed: true)
    ];

/// _roundedBox is a box filling [r] with its corners rounded [corner] in.
List<VectorPath> _roundedBox(Rect r, double corner) {
  var c = corner.clamp(0.0, math.min(r.width, r.height) / 2).toDouble();
  if (c <= 0) {
    return _box(r);
  }
  var h = c * kappa;
  return [
    VectorPath([
      VectorNode(r.left + c, r.top, inX: -h),
      VectorNode(r.right - c, r.top, outX: h),
      VectorNode(r.right, r.top + c, inY: -h),
      VectorNode(r.right, r.bottom - c, outY: h),
      VectorNode(r.right - c, r.bottom, inX: h),
      VectorNode(r.left + c, r.bottom, outX: -h),
      VectorNode(r.left, r.bottom - c, inY: h),
      VectorNode(r.left, r.top + c, outY: -h),
    ], closed: true)
  ];
}

/// _oval is a circle or oval filling [r], four smooth points round it.
List<VectorPath> _oval(Rect r) {
  var rx = r.width / 2, ry = r.height / 2, c = r.center;
  VectorNode round(double x, double y, double dx, double dy) => VectorNode(x, y,
      inX: -dx, inY: -dy, outX: dx, outY: dy, smooth: true, mirrored: true);
  return [
    VectorPath([
      round(c.dx, r.top, rx * kappa, 0),
      round(r.right, c.dy, 0, ry * kappa),
      round(c.dx, r.bottom, -rx * kappa, 0),
      round(r.left, c.dy, 0, -ry * kappa),
    ], closed: true)
  ];
}

/// _arrow is a line from [from] to [to] with a head at [to]; a line of no
/// length has none.
List<VectorPath> _arrow(Offset from, Offset to) {
  var d = to - from;
  var len = d.distance;
  if (len == 0) {
    return [
      VectorPath([VectorNode(from.dx, from.dy), VectorNode(to.dx, to.dy)])
    ];
  }
  var u = d / len;
  var head = math.min(len * 0.35, math.max(len * 0.2, 8.0));
  var (right, left) =
      arrowBarbs(to, math.atan2(-u.dy, -u.dx), head, math.pi / 6);
  return [
    VectorPath([VectorNode(from.dx, from.dy), VectorNode(to.dx, to.dy)]),
    VectorPath([
      VectorNode(left.dx, left.dy),
      VectorNode(to.dx, to.dy),
      VectorNode(right.dx, right.dy),
    ]),
  ];
}

/// _heart is two lobes and a point, drawn in a unit box and stretched so the
/// curves (not the points inside them) fill [r].
List<VectorPath> _heart(Rect r) {
  VectorNode n(double x, double y,
          {double ix = 0, double iy = 0, double ox = 0, double oy = 0}) =>
      VectorNode(x, y, inX: ix, inY: iy, outX: ox, outY: oy);
  var unit = VectorShape(paths: [
    VectorPath([
      n(0.5, 0.26, ix: 0.12, iy: -0.24, ox: -0.12, oy: -0.24),
      n(0.0, 0.33, ix: 0.0, iy: -0.3, ox: 0.0, oy: 0.26),
      n(0.5, 1.0, ix: -0.28, iy: -0.22, ox: 0.28, oy: -0.22),
      n(1.0, 0.33, ix: 0.0, iy: 0.26, ox: 0.0, oy: -0.3),
    ], closed: true)
  ]);
  var ext = shapeExtent(unit)!;
  var sx = r.width / ext.width, sy = r.height / ext.height;
  return [
    VectorPath([
      for (var v in unit.paths.single.nodes)
        VectorNode(r.left + (v.x - ext.left) * sx, r.top + (v.y - ext.top) * sy,
            inX: v.inX * sx,
            inY: v.inY * sy,
            outX: v.outX * sx,
            outY: v.outY * sy),
    ], closed: true)
  ];
}

/// _fitted is [points] stretched to fill [box] exactly (a pentagon is not as
/// tall as it is wide). A polygon or star has a point at the top.
List<VectorNode> _fitted(Rect box, List<Offset> points) {
  var b = Rect.fromPoints(points.first, points.first);
  for (var p in points) {
    b = b.expandToInclude(Rect.fromPoints(p, p));
  }
  double sx(double x) => b.width == 0
      ? box.center.dx
      : box.left + (x - b.left) / b.width * box.width;
  double sy(double y) => b.height == 0
      ? box.center.dy
      : box.top + (y - b.top) / b.height * box.height;
  return [for (var p in points) VectorNode(sx(p.dx), sy(p.dy))];
}
