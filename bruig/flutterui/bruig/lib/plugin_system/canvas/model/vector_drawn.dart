import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/vector_geometry.dart';

// vector_drawn.dart is what a drawing draws, worked out from its shapes and
// kept while they stay the same: each shape's outline, its repeats laid out
// and bound sizes applied (vectorShown), each run of combined shapes as one
// outline (vectorDrawn), and how far it all reaches. The painter draws
// these, and the editing tools, the timing and the timeline count by them,
// so they are the model's, where all of those can reach them.

/// _paths remembers each shape's outline. Shapes are never changed in place,
/// so an outline is worked out once, not every frame.
final Expando<Path> _paths = Expando<Path>();

/// vectorShapePath is [shape]'s outline, or its label's box where it has
/// no points.
Path vectorShapePath(VectorShape shape) =>
    _paths[shape] ??= vectorHasPoints(shape) || shape.label == null
        ? shape.path
        : (Path()..addRect(shape.label!.box));

/// vectorHasPoints is whether [shape] has an outline, not only a label.
bool vectorHasPoints(VectorShape shape) =>
    shape.paths.any((run) => run.nodes.isNotEmpty);

final Expando<List<VectorShape>> _shown = Expando<List<VectorShape>>();

/// vectorShown is what [shapes] draw once their repeats are laid out and
/// their bound sizes applied: each repeated shape as its copies, in turn,
/// each bound shape stretched to its value. Editing works on [shapes]
/// themselves; what is painted, when each piece comes in and how far the
/// drawing reaches (boxedToDrawing) go by this. Worked out once per list
/// -- shapes are never changed in place.
List<VectorShape> vectorShown(List<VectorShape> shapes) {
  if (!shapes.any((s) => s.repeat != null || s.bind?.share != null)) {
    return shapes;
  }
  return _shown[shapes] ??= [
    for (var s in shapes) ..._copiesOf(_bound(s)),
  ];
}

/// _bound is [shape] stretched by its bound value, from its left edge (or
/// its foot), its label and points alike.
VectorShape _bound(VectorShape shape) {
  var k = shape.bind?.share;
  if (k == null) return shape;
  var box = shape.path.getBounds();
  // No size at all (no points, or every one on the same spot): nothing to
  // stretch from.
  if (box.size == Size.zero) return shape;
  var vertical = shape.bind!.vertical;
  VectorNode stretch(VectorNode n) => vertical
      ? n.copyWith(
          y: box.bottom - (box.bottom - n.y) * k,
          inY: n.inY * k,
          outY: n.outY * k)
      : n.copyWith(
          x: box.left + (n.x - box.left) * k, inX: n.inX * k, outX: n.outX * k);
  return shape.copyWith(paths: [
    for (var run in shape.paths)
      run.copyWith(nodes: [for (var n in run.nodes) stretch(n)]),
  ]);
}

/// _copiesOf is [shape]'s repeat laid out: the shape itself, then each copy
/// moved on and coming in after the one before.
List<VectorShape> _copiesOf(VectorShape shape) {
  var r = shape.repeat;
  if (r == null || r.count <= 1) return [shape];
  var each = r.each ?? shape.cueLength;
  return [
    for (var i = 0; i < r.count; i++) _copy(shape, r, i, each),
  ];
}

VectorShape _copy(VectorShape shape, VectorRepeat r, int i, int? each) {
  var by = r.offsetOf(i);
  var colour = r.colours.isEmpty ? null : r.colours[i % r.colours.length];
  var timed = shape.cue == VectorCue.at;
  return shape.copyWith(
    paths: by == Offset.zero
        ? null
        : [
            for (var run in shape.paths)
              run.copyWith(
                  nodes: [for (var n in run.nodes) n.moved(n.point + by)]),
          ],
    label: shape.label?.moved(by),
    fill: colour != null && shape.fill != null ? colour : null,
    stroke: colour != null && shape.stroke != null ? colour : null,
    // The first keeps the shape's own cue; each copy follows the one before
    // (or, set in time, [each] frames after it).
    cue: i == 0 ? null : (timed ? VectorCue.at : VectorCue.after),
    cueAt: timed ? shape.cueAt + i * (each ?? 1) : null,
    cueLength: each,
    clearRepeat: true,
  );
}

/// VectorDrawn is one thing a drawing draws: a shape, or a run of shapes
/// combined -- see VectorCombine -- the first one's colours on the outline
/// they make together.
typedef VectorDrawn = ({
  VectorShape style,
  Path outline,
  bool combined,
  List<VectorShape> members
});

final Expando<(List<VectorShape>, Path)> _combined =
    Expando<(List<VectorShape>, Path)>();

/// vectorDrawn is what [shapes] draw, in order: each shape alone, and each
/// run of combining shapes as one outline, worked out once while none of
/// its shapes changes.
List<VectorDrawn> vectorDrawn(List<VectorShape> shapes) {
  var out = <VectorDrawn>[];
  var i = 0;
  while (i < shapes.length) {
    var base = shapes[i];
    var j = i + 1;
    while (j < shapes.length && shapes[j].combine != null) {
      j++;
    }
    if (j == i + 1) {
      out.add((
        style: base,
        outline: vectorShapePath(base),
        combined: false,
        members: [base]
      ));
    } else {
      var members = shapes.sublist(i, j);
      var kept = _combined[base];
      Path outline;
      if (kept != null &&
          kept.$1.length == members.length &&
          [for (var k = 0; k < members.length; k++) k]
              .every((k) => identical(kept.$1[k], members[k]))) {
        outline = kept.$2;
      } else {
        outline = vectorShapePath(base);
        for (var m in members.skip(1)) {
          outline =
              Path.combine(m.combine!.operation, outline, vectorShapePath(m));
        }
        _combined[base] = (members, outline);
      }
      out.add(
          (style: base, outline: outline, combined: true, members: members));
    }
    i = j;
  }
  return out;
}

/// nearOutline is whether [at] lies within [within] of [path]'s line,
/// walked in steps of half that reach (never under one unit).
bool nearOutline(Path path, Offset at, double within) {
  if (!path.getBounds().inflate(within).contains(at)) return false;
  for (var m in path.computeMetrics()) {
    var step = math.max(1.0, within / 2);
    for (var d = 0.0; d <= m.length; d += step) {
      var t = m.getTangentForOffset(d);
      if (t != null && (t.position - at).distance <= within) return true;
    }
  }
  return false;
}

/// _drawnExtent is how far [shape] reaches as drawn: its outline, its
/// words' box, and the heads its line ends in.
Rect? _drawnExtent(VectorShape shape) {
  var b = shapeExtent(shape);
  if (b != null &&
      (shape.headStart != VectorHead.none ||
          shape.headEnd != VectorHead.none)) {
    b = b.inflate(shape.headSize * shape.strokeWidth * 0.6);
  }
  if (shape.label case var label? when label.text.isNotEmpty) {
    b = b == null ? label.box : b.expandToInclude(label.box);
  }
  return b;
}

/// boxedToDrawing fits [e]'s box to what is drawn (every shape plus half its
/// stroke). The drawing stays put on the page: box and drawing space change
/// together, and a turned element is shifted to turn about the right point.
VectorElement boxedToDrawing(VectorElement e) {
  var shapes = e.shapes;
  if (shapes == null || shapes.isEmpty) return e;
  var view = e.viewBox;
  if (view.width <= 0 || view.height <= 0) return e;
  Rect? reach;
  // What is drawn: a repeat's copies and a bound shape's size too.
  for (var shape in vectorShown(shapes)) {
    // A shape cutting another, or keeping only its overlap, draws nothing
    // outside the shape it is combined into.
    if (shape.combine == VectorCombine.subtract ||
        shape.combine == VectorCombine.intersect) {
      continue;
    }
    var b = _drawnExtent(shape);
    if (b == null) continue;
    reach = reach == null ? b : reach.expandToInclude(b);
  }
  if (reach == null || reach.width <= 0 || reach.height <= 0) return e;
  bool same(double a, double b) => (a - b).abs() < 1e-6;
  if (same(reach.left, view.left) &&
      same(reach.top, view.top) &&
      same(reach.right, view.right) &&
      same(reach.bottom, view.bottom)) {
    return e;
  }

  var p = e.placement(e.bounds, view);
  var box = Rect.fromLTRB(reach.left * p.sx + p.dx, reach.top * p.sy + p.dy,
      reach.right * p.sx + p.dx, reach.bottom * p.sy + p.dy);
  // Turned about a new centre, the drawing would land somewhere else; the
  // box is moved by whatever puts it back.
  var c = e.bounds.center, c2 = box.center;
  var a = e.rotation * math.pi / 180;
  var d = c2 - c;
  var turned = Offset(d.dx * math.cos(a) - d.dy * math.sin(a),
      d.dx * math.sin(a) + d.dy * math.cos(a));
  var shift = c - c2 + turned;
  return e.copyWith(viewBox: reach).withBase(
      x: box.left + shift.dx,
      y: box.top + shift.dy,
      width: box.width,
      height: box.height) as VectorElement;
}

/// blankDrawing is [e] ready to be drawn on from nothing: no shapes yet, in
/// a space the size of its own box.
VectorElement blankDrawing(VectorElement e) => e.copyWith(
    viewBox: Rect.fromLTWH(0, 0, math.max(1, e.width), math.max(1, e.height)),
    shapes: const []);
