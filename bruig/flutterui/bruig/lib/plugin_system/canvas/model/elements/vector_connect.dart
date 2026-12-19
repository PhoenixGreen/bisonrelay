import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';

// vector_connect.dart is a connector in a drawing: a line from one shape to
// another that keeps hold of both. Its run of points is not drawn by hand
// but worked out from where its two shapes are (routeConnectors), each time
// the drawing's shapes change, so moving a box brings its arrows with it;
// its label stays centred on it. Its ends name their shapes (a shape
// connected is given a name if it has none), so reordering the Layers
// leaves it attached; a shape deleted leaves it where it last was.

/// ConnectRoute is the way a connector goes between its shapes.
enum ConnectRoute {
  /// straight is the shortest line, edge to edge.
  straight("Straight"),

  /// elbow goes across and up, at right angles, as a flow chart does.
  elbow("Elbow"),

  /// curve leaves one shape and meets the other square on, bending between.
  curve("Curved");

  final String label;
  const ConnectRoute(this.label);

  static ConnectRoute fromName(Object? name) =>
      values.firstWhere((r) => r.name == name, orElse: () => straight);
}

/// VectorConnect is which shapes a connector joins, by name, and how.
class VectorConnect {
  final String from;
  final String to;
  final ConnectRoute route;

  /// gap is how far short of each shape it stops, in the drawing's units.
  final double gap;

  const VectorConnect(
      {required this.from,
      required this.to,
      this.route = ConnectRoute.straight,
      this.gap = 6});

  VectorConnect copyWith(
          {String? from, String? to, ConnectRoute? route, double? gap}) =>
      VectorConnect(
          from: from ?? this.from,
          to: to ?? this.to,
          route: route ?? this.route,
          gap: gap ?? this.gap);

  Map<String, dynamic> toJson() => {
        "from": from,
        "to": to,
        if (route != ConnectRoute.straight) "route": route.name,
        if (gap != 6) "gap": gap,
      };

  static VectorConnect? fromJson(Object? json) {
    if (json is! Map) return null;
    // Each end is a shape's name, which is never longer than a name is read
    // as: a longer one names no shape.
    String name(Object? v) =>
        v is String && v.length <= VectorShape.maxNameLength ? v : "";
    var from = name(json["from"]), to = name(json["to"]);
    if (from.isEmpty || to.isEmpty) return null;
    return VectorConnect(
        from: from,
        to: to,
        route: ConnectRoute.fromName(json["route"]),
        gap: jsonDouble(json["gap"], 6).clamp(0.0, 1000.0));
  }

  @override
  bool operator ==(Object other) =>
      other is VectorConnect &&
      other.from == from &&
      other.to == to &&
      other.route == route &&
      other.gap == gap;

  @override
  int get hashCode => Object.hash(from, to, route, gap);
}

/// renamedInConnectors is [shapes] with every connector that names [was]
/// naming [now] instead; any end left nameless lets go.
List<VectorShape> renamedInConnectors(
    List<VectorShape> shapes, String was, String now) {
  if (!shapes.any((s) => s.connect?.from == was || s.connect?.to == was)) {
    return shapes;
  }
  return [
    for (var s in shapes)
      if (s.connect case var c? when c.from == was || c.to == was)
        now.isEmpty
            ? s.copyWith(clearConnect: true)
            : s.copyWith(
                connect: c.copyWith(
                    from: c.from == was ? now : null,
                    to: c.to == was ? now : null))
      else
        s,
  ];
}

/// connectBoxOf is the box a connector meets [shape] at: its points', or
/// its words' where it has none.
Rect? connectBoxOf(VectorShape shape) {
  var box = shape.path.getBounds();
  if (shape.paths.isNotEmpty && !(box.width == 0 && box.height == 0)) {
    return box;
  }
  return shape.label?.box;
}

final Expando<List<VectorShape>> _routed = Expando<List<VectorShape>>();

/// routeConnectors is [shapes] with every connector's run laid between
/// the shapes it names, and its label centred on it. The same list where
/// none changes.
List<VectorShape> routeConnectors(List<VectorShape> shapes) {
  if (!shapes.any((s) => s.connect != null)) return shapes;
  if (_routed[shapes] case var known?) return known;
  Rect? boxNamed(String name) {
    for (var s in shapes) {
      if (s.name == name && s.connect == null) return connectBoxOf(s);
    }
    return null;
  }

  var changed = false;
  var out = [
    for (var s in shapes)
      if (s.connect case var c?)
        () {
          var a = boxNamed(c.from), b = boxNamed(c.to);
          if (a == null || b == null) return s;
          var run = connectorRun(a, b, c.route, gap: c.gap);
          var routed = s.copyWith(paths: [VectorPath(run)]);
          if (s.label case var l?) {
            var mid = connectorMiddle(run);
            routed = routed.copyWith(
                label: l.copyWith(
                    align: TextAlign.center,
                    at: mid - Offset(l.width / 2, l.box.height / 2)));
          }
          changed = true;
          return routed;
        }()
      else
        s,
  ];
  var result = changed ? out : shapes;
  _routed[shapes] = result;
  return result;
}

/// _edgeToward is where a line from [box]'s middle toward [p] leaves it.
Offset _edgeToward(Rect box, Offset p) {
  var c = box.center;
  var d = p - c;
  if (d.dx == 0 && d.dy == 0) return c;
  var hw = box.width / 2, hh = box.height / 2;
  var sx = d.dx == 0 ? double.infinity : hw / d.dx.abs();
  var sy = d.dy == 0 ? double.infinity : hh / d.dy.abs();
  return c + d * math.min(sx, sy);
}

/// _back is [p] moved [by] toward [toward]: a gap left at an end.
Offset _back(Offset p, Offset toward, double by) {
  var d = toward - p;
  var l = d.distance;
  if (l <= by || l == 0) return p;
  return p + d / l * by;
}

/// connectorRun is the points a connector takes from box [a] to box [b].
List<VectorNode> connectorRun(Rect a, Rect b, ConnectRoute route,
    {double gap = 6}) {
  // Which way it mostly goes: across, or up and down.
  var d = b.center - a.center;
  var across = d.dx.abs() >= d.dy.abs();
  switch (route) {
    case ConnectRoute.straight:
      var s = _edgeToward(a, b.center), e = _edgeToward(b, a.center);
      s = _back(s, e, gap);
      e = _back(e, s, gap);
      return [VectorNode(s.dx, s.dy), VectorNode(e.dx, e.dy)];
    case ConnectRoute.elbow:
      if (across) {
        var sx = d.dx >= 0 ? a.right + gap : a.left - gap;
        var ex = d.dx >= 0 ? b.left - gap : b.right + gap;
        var mx = (sx + ex) / 2;
        return [
          VectorNode(sx, a.center.dy),
          VectorNode(mx, a.center.dy),
          VectorNode(mx, b.center.dy),
          VectorNode(ex, b.center.dy),
        ];
      }
      var sy = d.dy >= 0 ? a.bottom + gap : a.top - gap;
      var ey = d.dy >= 0 ? b.top - gap : b.bottom + gap;
      var my = (sy + ey) / 2;
      return [
        VectorNode(a.center.dx, sy),
        VectorNode(a.center.dx, my),
        VectorNode(b.center.dx, my),
        VectorNode(b.center.dx, ey),
      ];
    case ConnectRoute.curve:
      // Out of one side square, into the facing side square.
      Offset s, e, out;
      if (across) {
        var sign = d.dx >= 0 ? 1.0 : -1.0;
        s = Offset(sign > 0 ? a.right + gap : a.left - gap, a.center.dy);
        e = Offset(sign > 0 ? b.left - gap : b.right + gap, b.center.dy);
        out = Offset((e.dx - s.dx) / 2, 0);
      } else {
        var sign = d.dy >= 0 ? 1.0 : -1.0;
        s = Offset(a.center.dx, sign > 0 ? a.bottom + gap : a.top - gap);
        e = Offset(b.center.dx, sign > 0 ? b.top - gap : b.bottom + gap);
        out = Offset(0, (e.dy - s.dy) / 2);
      }
      return [
        VectorNode(s.dx, s.dy, outX: out.dx, outY: out.dy),
        VectorNode(e.dx, e.dy, inX: -out.dx, inY: -out.dy),
      ];
  }
}

/// connectorMiddle is half way along [run], as drawn.
Offset connectorMiddle(List<VectorNode> run) {
  if (run.isEmpty) return Offset.zero;
  var p = VectorShape(paths: [VectorPath(run)]).path;
  for (var m in p.computeMetrics()) {
    if (m.getTangentForOffset(m.length / 2) case var t?) return t.position;
  }
  return run.first.point;
}
