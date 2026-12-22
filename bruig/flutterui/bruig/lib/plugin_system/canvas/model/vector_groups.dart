import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_place.dart'
    show freshLayer;
import 'package:bruig/plugin_system/canvas/model/vector_drawn.dart';
import 'package:bruig/plugin_system/canvas/model/vector_geometry.dart';

// vector_groups.dart is a drawing's shapes taken a group at a time (a shape
// and those combined into it): their order, the Layers panel's rows and the
// layers merged among them, combining and separating, and a group's box
// moved and stretched by the shapes tool's eight handles.

/// groupStarts is where each group of [e] (a shape and those combined into it)
/// starts among its shapes: what the playlist lists and moves.
List<int> groupStarts(VectorElement e) {
  var out = <int>[];
  var i = 0;
  for (var d in vectorDrawn(e.shapes ?? const <VectorShape>[])) {
    out.add(i);
    i += d.members.length;
  }
  return out;
}

/// VectorRow is one row of the Layers panel: [e]'s shapes from [start] up to
/// [end], drawn as [drawn] -- one group (a shape and those combined into
/// it), or several merged into a layer (VectorShape.layer), each in its own
/// fill and line.
typedef VectorRow = ({int start, int end, List<VectorDrawn> drawn});

/// layerRows is [e]'s Layers rows, back first: groups side by side sharing
/// a layer make one row.
List<VectorRow> layerRows(VectorElement e) {
  var shapes = e.shapes ?? const <VectorShape>[];
  var out = <VectorRow>[];
  var i = 0;
  for (var d in vectorDrawn(shapes)) {
    var end = i + d.members.length;
    var layer = d.style.layer;
    if (layer.isNotEmpty &&
        out.isNotEmpty &&
        shapes[out.last.start].layer == layer) {
      var last = out.removeLast();
      out.add((start: last.start, end: end, drawn: [...last.drawn, d]));
    } else {
      out.add((start: i, end: end, drawn: [d]));
    }
    i = end;
  }
  return out;
}

/// rowOf is the row of [e] holding shape [index], or null.
VectorRow? rowOf(VectorElement e, int index) {
  for (var r in layerRows(e)) {
    if (index >= r.start && index < r.end) return r;
  }
  return null;
}

/// rowGroups is where each group in [row] starts: what the select shapes
/// tool picks for it.
List<int> rowGroups(VectorRow row) {
  var out = <int>[];
  var i = row.start;
  for (var d in row.drawn) {
    out.add(i);
    i += d.members.length;
  }
  return out;
}

/// withRowMoved moves row [from] to [to], all its shapes together.
VectorElement withRowMoved(VectorElement e, int from, int to) {
  var rows = layerRows(e);
  if (from < 0 || from >= rows.length || to < 0 || to >= rows.length) {
    return e;
  }
  if (from == to) return e;
  var shapes = e.shapes!;
  var runs = [for (var r in rows) shapes.sublist(r.start, r.end)];
  runs.insert(to, runs.removeAt(from));
  return e.copyWith(shapes: [for (var r in runs) ...r]);
}

/// withRowsMerged makes the rows holding [picked] (shape indices) one layer
/// called [name]: their shapes moved together, in order, to where the
/// frontmost of them was, each keeping its own fill, line and everything
/// else. Returns the drawing and where the layer starts, or null with fewer
/// than two rows picked.
(VectorElement, int)? withRowsMerged(
    VectorElement e, Iterable<int> picked, String name) {
  var shapes = e.shapes ?? const <VectorShape>[];
  var rows = layerRows(e);
  var chosen = [
    for (var r in rows)
      if (picked.any((i) => i >= r.start && i < r.end)) r
  ];
  if (chosen.length < 2) return null;
  var id = freshLayer(shapes);
  var merged = <VectorShape>[
    for (var r in chosen)
      for (var i = r.start; i < r.end; i++) shapes[i].copyWith(layer: id),
  ];
  var trimmed = name.trim();
  merged[0] = merged[0]
      .copyWith(name: trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed);
  var out = <VectorShape>[];
  var at = 0;
  var starts = {for (var r in chosen) r.start};
  for (var r in rows) {
    if (!starts.contains(r.start)) {
      out.addAll(shapes.sublist(r.start, r.end));
    } else if (r.start == chosen.last.start) {
      at = out.length;
      out.addAll(merged);
    }
  }
  return (e.copyWith(shapes: out), at);
}

/// withRowDuplicated copies the row starting at [start] in front of it.
/// A merged row's copy is a layer of its own, named as a copy; it would
/// otherwise join the original, side by side under the same key. Returns
/// the drawing and where the copy starts.
(VectorElement, int) withRowDuplicated(VectorElement e, int start) {
  var shapes = [...?e.shapes];
  var end = rowOf(e, start)?.end ?? start + 1;
  var copy = shapes.sublist(start, end);
  if (copy.first.layer.isNotEmpty) {
    var id = freshLayer(shapes);
    copy = [for (var s in copy) s.copyWith(layer: id)];
    var name = copy.first.name.trim();
    if (name.isNotEmpty) copy[0] = copy[0].copyWith(name: "$name copy");
  }
  shapes.insertAll(end, copy);
  return (e.copyWith(shapes: shapes), end);
}

/// withRowSplit gives each group of the merged row starting at [start] a
/// row of its own again.
VectorElement withRowSplit(VectorElement e, int start) {
  var row = rowOf(e, start);
  if (row == null || row.drawn.length < 2) return e;
  var shapes = [...e.shapes!];
  for (var i = row.start; i < row.end; i++) {
    shapes[i] = shapes[i].copyWith(layer: "");
  }
  return e.copyWith(shapes: shapes);
}

/// groupOf is the shape the run of combining shapes that shape [index] is
/// in starts from: itself, for a shape of its own.
int groupOf(VectorElement e, int index) {
  var shapes = e.shapes ?? const <VectorShape>[];
  if (index < 0 || index >= shapes.length) return index;
  var i = index;
  while (i > 0 && shapes[i].combine != null) {
    i--;
  }
  return i;
}

/// groupMembers is every shape in the run of combining shapes starting at
/// [base]: it, and those combining into it.
List<int> groupMembers(VectorElement e, int base) {
  var shapes = e.shapes ?? const <VectorShape>[];
  if (base < 0 || base >= shapes.length) return const [];
  return [
    base,
    for (var i = base + 1; i < shapes.length && shapes[i].combine != null; i++)
      i,
  ];
}

/// withCombined combines the shapes in [picked] by [op] into the lowest of
/// them, moving the others (each with the shapes already combined into it) up
/// to just after it, in order. Returns the drawing and where the result starts.
(VectorElement, int) withCombined(
    VectorElement e, Set<int> picked, VectorCombine op) {
  var shapes = e.shapes ?? const <VectorShape>[];
  var bases = {for (var i in picked) groupOf(e, i)}.toList()..sort();
  if (bases.length < 2) return (e, bases.firstOrNull ?? -1);
  var base = bases.first;
  var joining = [
    for (var b in bases.skip(1))
      for (var (k, i) in groupMembers(e, b).indexed)
        k == 0 ? shapes[i].copyWith(combine: op) : shapes[i],
  ];
  var moved = {for (var b in bases.skip(1)) ...groupMembers(e, b)};
  var baseGroup = groupMembers(e, base);
  var next = <VectorShape>[];
  var at = -1;
  for (var i = 0; i < shapes.length; i++) {
    if (moved.contains(i)) continue;
    if (i == base) at = next.length;
    next.add(shapes[i]);
    if (i == baseGroup.last) next.addAll(joining);
  }
  return (e.copyWith(shapes: next), at);
}

/// withSeparated undoes the combining of the run starting at [base]: every
/// shape in it is a shape of its own again, in its own colours.
VectorElement withSeparated(VectorElement e, int base) {
  var shapes = [...?e.shapes];
  for (var i in groupMembers(e, base).skip(1)) {
    shapes[i] = shapes[i].copyWith(clearCombine: true);
  }
  return e.copyWith(shapes: shapes);
}

/// groupExtent is the box round group [group]'s outlines, without line widths,
/// in drawing units: what the shapes tool moves and resizes it by.
Rect? groupExtent(VectorElement e, int group) {
  var starts = groupStarts(e);
  if (group < 0 || group >= starts.length) return null;
  var members = groupMembers(e, starts[group]);
  Rect? box;
  for (var i in members) {
    var b = shapeExtent(e.shapes![i].copyWith(clearStroke: true));
    if (b == null) continue;
    box = box == null ? b : box.expandToInclude(b);
  }
  return box;
}

/// withGroupFitted moves and stretches group [group] from box [from] to [to]:
/// points, handles, tints and rub-outs, as a picture is stretched.
VectorElement withGroupFitted(VectorElement e, int group, Rect from, Rect to) {
  var starts = groupStarts(e);
  if (group < 0 || group >= starts.length) return e;
  var sx = from.width == 0 ? 1.0 : to.width / from.width;
  var sy = from.height == 0 ? 1.0 : to.height / from.height;
  Offset map(Offset p) => Offset(
      to.left + (p.dx - from.left) * sx, to.top + (p.dy - from.top) * sy);
  var shapes = [...?e.shapes];
  for (var i in groupMembers(e, starts[group])) {
    var s = shapes[i];
    shapes[i] = s.copyWith(
      paths: [
        for (var run in s.paths)
          run.copyWith(nodes: [
            for (var n in run.nodes)
              n.copyWith(
                  x: map(n.point).dx,
                  y: map(n.point).dy,
                  inX: n.inX * sx,
                  inY: n.inY * sy,
                  outX: n.outX * sx,
                  outY: n.outY * sy),
          ]),
      ],
      tints: [for (var t in s.tints) t.mapped(map)],
      erasures: [for (var t in s.erasures) t.mapped(map)],
    );
  }
  return e.copyWith(shapes: shapes);
}

/// boxHandles is the eight handles round [box]: its corners, top-left
/// first and on round, then the middles of its top, right, bottom and left.
List<Offset> boxHandles(Rect box) => [
      box.topLeft,
      box.topRight,
      box.bottomRight,
      box.bottomLeft,
      box.topCenter,
      box.centerRight,
      box.bottomCenter,
      box.centerLeft,
    ];

/// boxResized is [box] with handle [handle] (see boxHandles) dragged to [to],
/// the opposite side staying put; with [even], a corner keeps the box's
/// proportions. Never less than [least] across.
Rect boxResized(Rect box, int handle, Offset to,
    {bool even = false, double least = 0.5}) {
  double l = box.left, t = box.top, r = box.right, b = box.bottom;
  switch (handle) {
    case 0:
      l = to.dx;
      t = to.dy;
    case 1:
      r = to.dx;
      t = to.dy;
    case 2:
      r = to.dx;
      b = to.dy;
    case 3:
      l = to.dx;
      b = to.dy;
    case 4:
      t = to.dy;
    case 5:
      r = to.dx;
    case 6:
      b = to.dy;
    case 7:
      l = to.dx;
  }
  var next = Rect.fromLTRB(
      math.min(l, r), math.min(t, b), math.max(l, r), math.max(t, b));
  if (even && handle < 4 && box.width > 0 && box.height > 0) {
    // As far as the drag went along the box's longer way, both ways alike,
    // from the corner that stays.
    var k = math.max(next.width / box.width, next.height / box.height);
    var w = box.width * k, h = box.height * k;
    var anchor = boxHandles(box)[(handle + 2) % 4];
    next = Rect.fromPoints(
        anchor,
        Offset(anchor.dx + (to.dx >= anchor.dx ? w : -w),
            anchor.dy + (to.dy >= anchor.dy ? h : -h)));
  }
  if (next.width < least) {
    next = Rect.fromLTWH(next.left, next.top, least, next.height);
  }
  if (next.height < least) {
    next = Rect.fromLTWH(next.left, next.top, next.width, least);
  }
  return next;
}
