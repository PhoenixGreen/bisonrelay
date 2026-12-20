import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart'
    show Keyframe;
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart'
    show ElementPlace;
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/model/vector_brush.dart';
import 'package:bruig/plugin_system/canvas/render/vector_painter.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_geometry.dart'
    show steppedTurn;
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart' show MotionKind;

// vector_editing.dart is the arithmetic of editing a drawing point by point:
// canvas and drawing coordinates, what is under the pointer, and the edits
// themselves. Kept out of the stage, which only has to ask.

/// VectorTool is what a press on a drawing being edited does. The tools sit
/// on the panel's shelf in the order they are written here.
enum VectorTool {
  select("Select points", "Points", "V"),
  selectShapes("Select shapes", "Shapes", "G"),
  pen("Pen", "Pen", "P"),
  scale("Line thickness", "Thickness", "S"),
  tint("Tint", "Tint", "I"),

  /// shadow and highlight paint the tint brush's strokes in each shape's
  /// own colour, darker or lighter: cel shading drawn on by hand. They
  /// have no key of their own.
  shadow("Shadow", "Shadow"),
  highlight("Highlight", "Highlight"),
  boolean("Combine shapes", "Combine", "B"),
  align("Align", "Align", "A"),
  corner("Round corners", "Corners", "C"),
  pencil("Pencil", "Pencil", "N"),
  eraser("Eraser", "Eraser", "E"),
  shapes("Shapes", "Add shape", "R"),
  knife("Knife", "Knife", "K"),
  text("Text", "Text", "T"),

  /// bones builds a drawing's skeleton and poses it: see bone_editing.dart.
  bones("Bones", "Bones", "J");

  final String label;

  /// short is its name on the shelf, where there is little room.
  final String short;

  /// key is the letter that takes it up while a drawing is edited, or null.
  final String? key;
  const VectorTool(this.label, this.short, [this.key]);

  /// isBrush is whether the tool paints where the pointer goes, so its
  /// outline follows the pointer over the drawing.
  bool get isBrush => switch (this) {
        tint || shadow || highlight || pencil || eraser => true,
        select ||
        selectShapes ||
        pen ||
        scale ||
        boolean ||
        align ||
        corner ||
        shapes ||
        knife ||
        text ||
        bones =>
          false,
      };

  /// paintsTint is whether the tool paints tint strokes: the tint, and
  /// shadow and highlight, which tint in each shape's own colour.
  bool get paintsTint => switch (this) {
        tint || shadow || highlight => true,
        select ||
        selectShapes ||
        pen ||
        scale ||
        boolean ||
        align ||
        corner ||
        pencil ||
        eraser ||
        shapes ||
        knife ||
        text ||
        bones =>
          false,
      };

  /// showsPoints is whether a drawing's points and their box are shown while
  /// this tool is taken up. Tools that pick no points put them away, so what
  /// they work on (whole shapes, paint, text) can be seen. The pencil shows
  /// them only when set to (CanvasController.vectorPencilPoints), and Align
  /// hides them while it aligns shapes: the stage asks both of those.
  bool get showsPoints => switch (this) {
        select || pen || scale || boolean || align || corner || knife => true,
        selectShapes ||
        tint ||
        shadow ||
        highlight ||
        pencil ||
        eraser ||
        shapes ||
        text ||
        bones =>
          false,
      };
}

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

/// VectorPart is which part of a point is taken hold of.
enum VectorPart { point, inHandle, outHandle }

/// VectorHit is what is under the pointer while a drawing is being edited.
class VectorHit {
  final VectorPick pick;
  final VectorPart part;
  const VectorHit(this.pick, this.part);
}

/// VectorSpace turns the drawing's own units into the canvas's and back, for
/// one element where it is drawn: fitted into its box [box], and the box
/// laid on the page by [place]. On the stage the place is the painter's on
/// the frame shown, so a drawing's points, handles, outlines and every
/// vector tool land where it is drawn however the frame moves, turns,
/// slants, sizes, squashes or spins it; with no frame, [VectorSpace.atRest].
/// Every edit here that takes a point on the canvas takes the space the
/// drawing is drawn in, and without one works where the drawing rests.
class VectorSpace {
  final VectorElement e;

  /// place is where the element's box is laid on the page.
  final ElementPlace place;
  final ({double sx, double sy, double dx, double dy}) _p;
  final Offset _centre;
  final double _cos, _sin;

  // Turned as it rests and no more, the drawing is worked about its middle
  // by that turn alone, so a drawing at rest gives the very same numbers
  // whichever way it is asked; anything else goes through the place.
  final bool _turnedOnly;

  VectorSpace(this.e, this.place, Rect box)
      : _p = e.placement(box, e.viewBox),
        _centre = place.centre,
        _cos = math.cos(place.frame.rotation * math.pi / 180),
        _sin = math.sin(place.frame.rotation * math.pi / 180),
        _turnedOnly = place.turnsAndSlantsOnly && !place.frame.slanted;

  /// atRest is [e] where it rests, turned and slanted as it rests: what asks
  /// with no frame (the model's own tests, the drawing as it is saved).
  VectorSpace.atRest(VectorElement e)
      : this(e, e.placedBy(Keyframe.rest), e.bounds);

  Offset toCanvas(Offset v) {
    var inBox = Offset(v.dx * _p.sx + _p.dx, v.dy * _p.sy + _p.dy);
    if (!_turnedOnly) return place.place(inBox);
    var at = inBox - _centre;
    return _centre +
        Offset(at.dx * _cos - at.dy * _sin, at.dx * _sin + at.dy * _cos);
  }

  Offset toDrawing(Offset c) {
    Offset un;
    if (_turnedOnly) {
      var at = c - _centre;
      un = _centre +
          Offset(at.dx * _cos + at.dy * _sin, -at.dx * _sin + at.dy * _cos);
    } else {
      un = place.unplace(c);
    }
    return Offset((un.dx - _p.dx) / (_p.sx == 0 ? 1 : _p.sx),
        (un.dy - _p.dy) / (_p.sy == 0 ? 1 : _p.sy));
  }

  /// applyTo lays [canvas] out so that what is drawn next in the drawing's
  /// units lands where the drawing is drawn: an outline over it.
  void applyTo(Canvas canvas) {
    place.applyTo(canvas);
    canvas.translate(_p.dx, _p.dy);
    canvas.scale(_p.sx, _p.sy);
  }

  /// pageUnit is how long, at the least, one of the drawing's units is drawn
  /// on the page: what a hairline over it is drawn thin by.
  double get pageUnit {
    var grows = place.stretch;
    return math.max(1e-6, math.min(_p.sx, _p.sy)) * (grows <= 0 ? 1 : grows);
  }

  /// unitsPer is how many of the drawing's units one canvas unit is, for
  /// turning a reach on the canvas into one in the drawing: shrunk by what
  /// the frame grows the drawing by, so the reach drawn is the reach asked.
  double get unitsPer {
    var s = math.min(_p.sx.abs(), _p.sy.abs());
    var grows = place.stretch;
    return (s == 0 ? 1 : 1 / s) / (grows == 0 ? 1 : grows);
  }
}

/// hitVector is what is under [canvasPoint] on [e] within [reach] canvas units:
/// a handle of [picked], then any of [picks] whatever shape it is on, then any
/// point of [shape], or null.
VectorHit? hitVector(VectorElement e, Offset canvasPoint, double reach,
    {required int shape,
    VectorPick? picked,
    Set<VectorPick> picks = const {},
    VectorSpace? space}) {
  var shapes = e.shapes;
  if (shapes == null) return null;
  var drawn = space ?? VectorSpace.atRest(e);
  bool near(Offset v) => (drawn.toCanvas(v) - canvasPoint).distance <= reach;
  // Handles first, so one lying on its own point can still be pulled out.
  if (picked != null) {
    var node = _nodeAt(e, picked);
    if (node != null) {
      if (node.hasOut && near(node.outHandle)) {
        return VectorHit(picked, VectorPart.outHandle);
      }
      if (node.hasIn && near(node.inHandle)) {
        return VectorHit(picked, VectorPart.inHandle);
      }
    }
  }
  // Then any point picked, whichever shape it is on.
  for (var pick in picks) {
    if (shapeHeld(e, pick.shape)) continue;
    var node = _nodeAt(e, pick);
    if (node != null && near(node.point)) {
      return VectorHit(pick, VectorPart.point);
    }
  }
  if (shape < 0 || shape >= shapes.length || shapeHeld(e, shape)) return null;
  var paths = shapes[shape].paths;
  for (var p = 0; p < paths.length; p++) {
    for (var n = 0; n < paths[p].nodes.length; n++) {
      if (near(paths[p].nodes[n].point)) {
        return VectorHit(VectorPick(shape, p, n), VectorPart.point);
      }
    }
  }
  return null;
}

/// vectorSoloOf gives, while Solo is on, the first shape of the one layer of
/// [e] that can be worked on, or null. See CanvasController.vectorSolo.
int? Function(VectorElement e)? vectorSoloOf;

/// shapeHeld is whether shape [index] of [e] is out of reach: its layer hidden
/// or locked, or another soloed. A combined shape goes by its run's first.
bool shapeHeld(VectorElement e, int index) {
  var shapes = e.shapes;
  if (shapes == null || index < 0 || index >= shapes.length) return false;
  var group = groupOf(e, index);
  var base = shapes[group];
  if (base.hidden || base.locked) return true;
  var solo = vectorSoloOf?.call(e);
  return solo != null && solo != group;
}

/// shapeAt is the topmost shape of [e] not held, under [canvasPoint] (inside
/// its fill or within [reach] of its stroke), or -1.
int shapeAt(VectorElement e, Offset canvasPoint, double reach,
    {VectorSpace? space}) {
  var shapes = e.shapes;
  if (shapes == null) return -1;
  space ??= VectorSpace.atRest(e);
  var at = space.toDrawing(canvasPoint);
  var slack = reach * space.unitsPer;
  for (var i = shapes.length - 1; i >= 0; i--) {
    if (shapeHeld(e, i)) continue;
    var shape = shapes[i];
    var path = vectorShapePath(shape);
    if (shape.fill != null && path.contains(at)) return i;
    if (_nearOutline(path, at, slack + shape.strokeWidth / 2)) return i;
  }
  return -1;
}

bool _nearOutline(Path path, Offset at, double within) {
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

VectorNode? _nodeAt(VectorElement e, VectorPick pick) {
  var shapes = e.shapes;
  if (shapes == null || pick.shape >= shapes.length) return null;
  var paths = shapes[pick.shape].paths;
  if (pick.path >= paths.length) return null;
  var nodes = paths[pick.path].nodes;
  return pick.node < nodes.length ? nodes[pick.node] : null;
}

VectorNode? vectorNodeAt(VectorElement e, VectorPick pick) => _nodeAt(e, pick);

/// withVectorNode is [e] with the point at [pick] replaced.
VectorElement withVectorNode(VectorElement e, VectorPick pick, VectorNode n) {
  var shape = e.shapes![pick.shape];
  var paths = [...shape.paths];
  var nodes = [...paths[pick.path].nodes];
  nodes[pick.node] = n;
  paths[pick.path] = paths[pick.path].copyWith(nodes: nodes);
  return e.withShape(pick.shape, shape.copyWith(paths: paths));
}

/// movedVector is [e] with [part] of the point at [pick] moved to
/// [canvasPoint]. A smooth point's other handle swings round with it, keeping
/// its length; [breakHandles] moves one alone, making the point a corner.
VectorElement movedVector(
    VectorElement e, VectorPick pick, VectorPart part, Offset canvasPoint,
    {bool breakHandles = false,
    VectorHandleDrag drag = VectorHandleDrag.any,
    bool snap = false,
    VectorSpace? space}) {
  var node = _nodeAt(e, pick);
  if (node == null) return e;
  var to = (space ?? VectorSpace.atRest(e)).toDrawing(canvasPoint);
  switch (part) {
    case VectorPart.point:
      return withPointsMoved(e, {pick}, to - node.point);
    case VectorPart.inHandle || VectorPart.outHandle:
      var out = part == VectorPart.outHandle;
      var was = out ? Offset(node.outX, node.outY) : Offset(node.inX, node.inY);
      var d = to - node.point;
      // Snapped, it turns in steps of fifteen degrees.
      if (snap && d.distance > 0) {
        var angle = steppedTurn(math.atan2(d.dy, d.dx), radians: true);
        d = Offset(math.cos(angle), math.sin(angle)) * d.distance;
      }
      // Turned only, it keeps its length; stretched only, its line.
      if (was.distance > 0) {
        var along = was / was.distance;
        switch (drag) {
          case VectorHandleDrag.any:
            break;
          case VectorHandleDrag.turn:
            if (d.distance > 0) d = d / d.distance * was.distance;
          case VectorHandleDrag.stretch:
            d = along * math.max(0.0, d.dx * along.dx + d.dy * along.dy);
        }
      }
      var next = out
          ? node.copyWith(outX: d.dx, outY: d.dy)
          : node.copyWith(inX: d.dx, inY: d.dy);
      if (node.smooth && !breakHandles) {
        var other =
            out ? Offset(node.inX, node.inY) : Offset(node.outX, node.outY);
        var dir = d.distance == 0 ? Offset.zero : d / d.distance;
        // Mirrored, the other is this one turned round; aligned, it swings
        // round to stay in line, keeping its own length.
        var opposite = node.mirrored ? -d : -dir * other.distance;
        next = out
            ? next.copyWith(inX: opposite.dx, inY: opposite.dy)
            : next.copyWith(outX: opposite.dx, outY: opposite.dy);
      }
      if (breakHandles) next = next.copyWith(smooth: false, mirrored: false);
      return withVectorNode(e, pick, next);
  }
}

/// VectorHandleDrag is what dragging a handle may change.
enum VectorHandleDrag {
  any("Any way"),
  turn("Turn only"),
  stretch("Stretch only");

  final String label;
  const VectorHandleDrag(this.label);
}

/// withHandles sets how the handles of [picks] move. Free leaves them; aligned
/// and mirrored line them up (a point with none gets a pair along its
/// neighbours' line), and mirrored evens their lengths.
VectorElement withHandles(
    VectorElement e, Set<VectorPick> picks, VectorHandles mode) {
  var next = e;
  for (var pick in picks) {
    var node = _nodeAt(next, pick);
    if (node == null) continue;
    if (mode == VectorHandles.free) {
      next = withVectorNode(
          next, pick, node.copyWith(smooth: false, mirrored: false));
      continue;
    }
    if (!node.hasIn && !node.hasOut) {
      next = withSmoothToggled(next, pick);
      node = _nodeAt(next, pick)!;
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
    var node = _nodeAt(next, pick);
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
    var node = _nodeAt(next, pick);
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
      if (_nodeAt(e, p) case var n?) n.point,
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
    var node = _nodeAt(e, pick);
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
      if (_nodeAt(e, p) case var n?) n.point,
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

/// nearestSegment is the segment of [shape] nearest [canvasPoint] within
/// [reach], as its run, starting point and how far along; or null.
(int path, int from, double t)? nearestSegment(
    VectorElement e, int shape, Offset canvasPoint, double reach,
    {VectorSpace? space}) {
  var shapes = e.shapes;
  if (shapes == null || shape < 0 || shape >= shapes.length) return null;
  space ??= VectorSpace.atRest(e);
  (int, int, double)? best;
  var bestDistance = reach;
  var paths = shapes[shape].paths;
  for (var p = 0; p < paths.length; p++) {
    var nodes = paths[p].nodes;
    var count = paths[p].closed ? nodes.length : nodes.length - 1;
    for (var i = 0; i < count; i++) {
      var a = nodes[i], b = nodes[(i + 1) % nodes.length];
      for (var k = 0; k <= 40; k++) {
        var t = k / 40;
        var at = space.toCanvas(_bezier(a, b, t));
        var d = (at - canvasPoint).distance;
        if (d < bestDistance) {
          bestDistance = d;
          best = (p, i, t);
        }
      }
    }
  }
  return best;
}

Offset _bezier(VectorNode a, VectorNode b, double t) {
  var p0 = a.point, p1 = a.outHandle, p2 = b.inHandle, p3 = b.point;
  // A straight segment is straight in t too: as far along as t says.
  if (!a.hasOut && !b.hasIn) return p0 + (p3 - p0) * t;
  var u = 1 - t;
  return p0 * (u * u * u) +
      p1 * (3 * u * u * t) +
      p2 * (3 * u * t * t) +
      p3 * (t * t * t);
}

/// _split splits the segment [a]-[b] at [t] without changing its shape: [a] and
/// [b] with shortened handles, and the new point between, as thick as the line
/// is there.
(VectorNode, VectorNode, VectorNode) _split(
    VectorNode a, VectorNode b, double t) {
  // de Casteljau: the curve split in two at t, through the same points.
  var p0 = a.point, p1 = a.outHandle, p2 = b.inHandle, p3 = b.point;
  Offset lerp(Offset x, Offset y) => x + (y - x) * t;
  var q0 = lerp(p0, p1), q1 = lerp(p1, p2), q2 = lerp(p2, p3);
  var r0 = lerp(q0, q1), r1 = lerp(q1, q2);
  var m = lerp(r0, r1);
  var width = a.width + (b.width - a.width) * t * t * (3 - 2 * t);
  if (!a.hasOut && !b.hasIn) {
    var on = p0 + (p3 - p0) * t;
    return (a, VectorNode(on.dx, on.dy, width: width), b);
  }
  return (
    a.copyWith(outX: q0.dx - p0.dx, outY: q0.dy - p0.dy),
    VectorNode(m.dx, m.dy,
        inX: r0.dx - m.dx,
        inY: r0.dy - m.dy,
        outX: r1.dx - m.dx,
        outY: r1.dy - m.dy,
        smooth: true,
        width: width),
    b.copyWith(inX: q2.dx - p3.dx, inY: q2.dy - p3.dy),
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
  Offset unit(Offset v) => v.distance == 0 ? Offset.zero : v / v.distance;
  // The pair: this point and the next, or the one before and this.
  for (var j in [pick.node, pick.node - 1]) {
    if (!run.closed && (j < 1 || j + 2 > n)) continue;
    var ai = (j + n) % n, bi = (j + 1) % n;
    var a = nodes[ai], b = nodes[bi];
    if (!a.hasOut || !b.hasIn || a.smooth || b.smooth) continue;
    var prev = nodes[(ai - 1 + n) % n], next = nodes[(bi + 1) % n];
    // The way the line runs into the first point, and out of the second.
    var into = unit(a.hasIn ? -Offset(a.inX, a.inY) : a.point - prev.point);
    var outOf = unit(b.hasOut ? Offset(b.outX, b.outY) : next.point - b.point);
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
  Offset unit(Offset v) => v.distance == 0 ? Offset.zero : v / v.distance;
  var u1 =
      m1.hasOut ? unit(Offset(m1.outX, m1.outY)) : unit(p.point - m1.point);
  var u2 =
      m2.hasOut ? unit(Offset(m2.outX, m2.outY)) : unit(m2.point - p.point);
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
  var node = _nodeAt(e, pick);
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

/// picksIn is every point of [e] inside the dragged box [canvasRect].
Set<VectorPick> picksIn(VectorElement e, Rect canvasRect,
    {VectorSpace? space}) {
  space ??= VectorSpace.atRest(e);
  return {
    for (var (s, shape) in (e.shapes ?? const <VectorShape>[]).indexed)
      if (!shapeHeld(e, s))
        for (var (p, path) in shape.paths.indexed)
          for (var (n, node) in path.nodes.indexed)
            if (canvasRect.contains(space.toCanvas(node.point)))
              VectorPick(s, p, n),
  };
}

/// picksBox is the canvas box round the points in [picks], or null for fewer
/// than two: the box a press in its middle drags them all by.
Rect? picksBox(VectorElement e, Set<VectorPick> picks, {VectorSpace? space}) {
  if (picks.length < 2) return null;
  space ??= VectorSpace.atRest(e);
  Rect? box;
  for (var pick in picks) {
    var node = _nodeAt(e, pick);
    if (node == null) continue;
    var at = space.toCanvas(node.point);
    box = box == null
        ? Rect.fromPoints(at, at)
        : box.expandToInclude(Rect.fromPoints(at, at));
  }
  return box;
}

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
    if (_nodeAt(e, pick) case var n? when (count[n.point] ?? 0) > 1) {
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

/// allPicks is every point of [e] not on a held shape.
Set<VectorPick> allPicks(VectorElement e) => {
      for (var (s, shape) in (e.shapes ?? const <VectorShape>[]).indexed)
        if (!shapeHeld(e, s))
          for (var (p, run) in shape.paths.indexed)
            for (var n = 0; n < run.nodes.length; n++) VectorPick(s, p, n),
    };

/// pencilShape is a pencil stroke as a shape: [samples] drawn with [brush] in
/// [colour], [width] wide at full pressure (drawing units); null with no
/// samples.
///
/// The wobble is smoothed as the brush says. Each point's width comes from
/// pressure (or speed, slow being heavy), tilt, and direction for a broad nib;
/// the ends taper. Thinned to the points the line needs, with smooth handles,
/// so hundreds of readings become a few dozen points.
VectorShape? pencilShape(VectorElement e, List<PenSample> samples,
    VectorBrush brush, Color colour, double width,
    {Color? fillColour, VectorSpace? space}) {
  if (samples.isEmpty) return null;
  space ??= VectorSpace.atRest(e);
  var pts = [for (var s in samples) space.toDrawing(s.at)];

  // Steadied: each point eased towards where the pen is, the last left
  // where the pen let go so the line reaches it.
  var follow = 1 - brush.smoothing.clamp(0.0, 1.0) * 0.85;
  for (var i = 1; i < pts.length - 1; i++) {
    pts[i] = pts[i - 1] + (pts[i] - pts[i - 1]) * follow;
  }

  // Pressure: the pen's own, or made up from its speed.
  var weight = <double>[];
  var eased = 0.6;
  for (var (i, s) in samples.indexed) {
    double p;
    if (s.pressure case var given?) {
      p = given.clamp(0.0, 1.0);
    } else if (i == 0) {
      p = eased;
    } else {
      var gap = (s.time - samples[i - 1].time).inMicroseconds / 1000;
      var moved = (s.at - samples[i - 1].at).distance;
      var speed = gap > 0 ? moved / gap : 0.0;
      // Two pixels a millisecond is a quick flick: lightest.
      var target = (1 - speed / 2).clamp(0.15, 1.0);
      eased += (target - eased) * 0.3;
      p = eased;
    }
    weight.add(p);
  }

  var tiltMax = math.pi / 2;
  var nibAngle = brush.nibAngle * math.pi / 180;
  double widthAt(int i) {
    var f = brush.pressure
        ? brush.thinnest +
            (1 - brush.thinnest) * math.pow(weight[i], brush.curve).toDouble()
        : 1.0;
    if (samples[i].tilt case var t?) {
      f *= 1 + brush.tilt * (t / tiltMax).clamp(0.0, 1.0);
    }
    if (brush.nib > 0 && pts.length > 1) {
      var a = pts[math.max(0, i - 1)], b = pts[math.min(pts.length - 1, i + 1)];
      var d = b - a;
      if (d.distance > 0) {
        var across = (math.sin(math.atan2(d.dy, d.dx) - nibAngle)).abs();
        f *= math.max(0.12, 1 - brush.nib + brush.nib * across);
      }
    }
    return f;
  }

  var widths = [for (var i = 0; i < pts.length; i++) widthAt(i)];

  // Only the points the line needs: where it bends, and where it swells or
  // thins, to within a small share of its width.
  var keep = _simplified(pts, [for (var w in widths) w * width / 2],
      math.max(width * 0.04, 0.25 * space.unitsPer));

  // Tapered in and out, by distance along the stroke.
  var along = <double>[0];
  for (var i = 1; i < pts.length; i++) {
    along.add(along.last + (pts[i] - pts[i - 1]).distance);
  }
  var total = along.last;
  double taper(int i) {
    var f = 1.0;
    if (brush.taperIn > 0 && total > 0) {
      var t =
          (along[i] / (total * brush.taperIn.clamp(0.0, 0.5))).clamp(0.0, 1.0);
      f *= math.max(0.05, math.sin(t * math.pi / 2));
    }
    if (brush.taperOut > 0 && total > 0) {
      var t = ((total - along[i]) / (total * brush.taperOut.clamp(0.0, 0.5)))
          .clamp(0.0, 1.0);
      f *= math.max(0.05, math.sin(t * math.pi / 2));
    }
    return f;
  }

  var kept = [for (var i in keep) pts[i]];
  var nodes = <VectorNode>[];
  for (var (k, i) in keep.indexed) {
    // Each handle along the line from the point before to the one after, a
    // third of its own side: thinned points are uneven, one length kinks.
    var inside = k > 0 && k < kept.length - 1;
    var dir = inside ? kept[k + 1] - kept[k - 1] : Offset.zero;
    dir = dir.distance == 0 ? Offset.zero : dir / dir.distance;
    var outLen = inside ? (kept[k + 1] - kept[k]).distance / 3 : 0.0;
    var inLen = inside ? (kept[k] - kept[k - 1]).distance / 3 : 0.0;
    nodes.add(VectorNode(pts[i].dx, pts[i].dy,
        outX: dir.dx * outLen,
        outY: dir.dy * outLen,
        inX: -dir.dx * inLen,
        inY: -dir.dy * inLen,
        smooth: inside,
        width: double.parse((widths[i] * taper(i)).toStringAsFixed(3))));
  }
  var opacity = brush.opacity.clamp(0.0, 1.0);
  // A fill brush closes the stroke round on itself and fills it.
  var filled = brush.fill && nodes.length > 2;
  var fill = fillColour ?? colour;
  return VectorShape(
    paths: [VectorPath(nodes, closed: filled)],
    fill: filled ? fill.withValues(alpha: fill.a * opacity) : null,
    stroke: brush.line || !filled
        ? colour.withValues(alpha: colour.a * opacity)
        : null,
    strokeWidth: width,
    cap: brush.cap,
    join: StrokeJoin.round,
  );
}

/// mirroredStrokes is a pencil stroke and its mirror images: across the
/// drawing's upright middle where [across], its level middle where [down], or
/// both, each with its brush, a broad nib's angle mirrored too.
List<(List<PenSample>, VectorBrush)> mirroredStrokes(
    VectorElement e, List<PenSample> samples, VectorBrush brush,
    {bool across = false, bool down = false, VectorSpace? space}) {
  var drawn = space ?? VectorSpace.atRest(e);
  var c = e.viewBox.center;
  List<PenSample> reflect(bool x, bool y) => [
        for (var s in samples)
          (() {
            var d = drawn.toDrawing(s.at);
            var m =
                Offset(x ? 2 * c.dx - d.dx : d.dx, y ? 2 * c.dy - d.dy : d.dy);
            return PenSample(drawn.toCanvas(m),
                pressure: s.pressure, tilt: s.tilt, time: s.time);
          })(),
      ];
  VectorBrush nib(bool x, bool y) {
    var a = brush.nibAngle;
    if (x) a = 180 - a;
    if (y) a = -a;
    return brush.copyWith(nibAngle: a);
  }

  return [
    (samples, brush),
    if (across) (reflect(true, false), nib(true, false)),
    if (down) (reflect(false, true), nib(false, true)),
    if (across && down) (reflect(true, true), nib(true, true)),
  ];
}

/// _simplified is which of [pts] a line needs to within [tolerance]:
/// Douglas-Peucker, keeping first and last. Half-widths in [halves] count too,
/// so a stroke swelling on a straight stretch keeps the points it swells at.
List<int> _simplified(List<Offset> pts, List<double> halves, double tolerance) {
  if (pts.length < 3) return [for (var i = 0; i < pts.length; i++) i];
  var keep = List<bool>.filled(pts.length, false);
  keep[0] = keep[pts.length - 1] = true;
  var stack = [(0, pts.length - 1)];
  while (stack.isNotEmpty) {
    var (a, b) = stack.removeLast();
    var far = -1;
    var most = tolerance;
    var line = pts[b] - pts[a];
    var len = line.distance;
    for (var i = a + 1; i < b; i++) {
      var v = pts[i] - pts[a];
      var d =
          len == 0 ? v.distance : (v.dx * line.dy - v.dy * line.dx).abs() / len;
      var t = (i - a) / (b - a);
      var w = (halves[i] - (halves[a] + (halves[b] - halves[a]) * t)).abs();
      if (w > d) d = w;
      if (d > most) {
        most = d;
        far = i;
      }
    }
    if (far >= 0) {
      keep[far] = true;
      stack.add((a, far));
      stack.add((far, b));
    }
  }
  return [
    for (var i = 0; i < pts.length; i++)
      if (keep[i]) i
  ];
}

/// withoutShapesAt is [e] without every shape under [canvasPoint]: the eraser.
VectorElement withoutShapesAt(VectorElement e, Offset canvasPoint, double reach,
    {VectorSpace? space}) {
  var next = e;
  while (true) {
    var hit = shapeAt(next, canvasPoint, reach, space: space);
    if (hit < 0) return next;
    var shapes = [...next.shapes!]..removeAt(hit);
    // One combined into it is a shape of its own now.
    if (hit < shapes.length && shapes[hit].combine != null) {
      shapes[hit] = shapes[hit].copyWith(clearCombine: true);
    }
    next = next.copyWith(shapes: shapes);
  }
}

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

/// withGroupMoved moves group [from] to [to], a shape and those combined into
/// it together. Playlist order is drawing order.
VectorElement withGroupMoved(VectorElement e, int from, int to) {
  var groups = [
    for (var d in vectorDrawn(e.shapes ?? const <VectorShape>[])) d.members
  ];
  if (from < 0 || from >= groups.length || to < 0 || to >= groups.length) {
    return e;
  }
  if (from == to) return e;
  var moving = groups.removeAt(from);
  groups.insert(to, moving);
  return e.copyWith(shapes: [for (var g in groups) ...g]);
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
  var used = {for (var s in shapes) s.layer};
  var n = 1;
  while (used.contains("m$n")) {
    n++;
  }
  var id = "m$n";
  var merged = <VectorShape>[
    for (var r in chosen)
      for (var i = r.start; i < r.end; i++) shapes[i].copyWith(layer: id),
  ];
  var trimmed = name.trim();
  merged[0] = merged[0].copyWith(name: trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed);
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

/// withCue is [e] with group [group]'s cue and gap set.
VectorElement withCue(VectorElement e, int group,
    {VectorCue? cue, int? gap, int? at}) {
  var starts = groupStarts(e);
  if (group < 0 || group >= starts.length) return e;
  var i = starts[group];
  var s = e.shapes![i];
  return e.withShape(i, s.copyWith(cue: cue, cueGap: gap, cueAt: at));
}

/// withStagger brings [e]'s shapes in one after another, each starting a third
/// of the way before the one ahead ends and taking [span] of its own frames,
/// the whole fitted into the arrival (see cueTimes).
VectorElement withStagger(VectorElement e, int span) {
  var overlap = -(span / 3).round();
  var next = e;
  for (var (g, i) in groupStarts(e).indexed) {
    var s = next.shapes![i];
    next = next.withShape(
        i,
        g == 0
            ? s.copyWith(clearCueLength: true)
            : s.copyWith(
                cue: VectorCue.gap, cueGap: overlap, clearCueLength: true));
  }
  return next;
}

/// withCueLength is [e] with group [group] taking [length] frames to come in,
/// or, null, as long as the drawing's arrival.
VectorElement withCueLength(VectorElement e, int group, int? length) {
  var starts = groupStarts(e);
  if (group < 0 || group >= starts.length) return e;
  var i = starts[group];
  var s = e.shapes![i];
  return e.withShape(
      i,
      length == null
          ? s.copyWith(clearCueLength: true)
          : s.copyWith(cueLength: math.max(1, length)));
}

/// withStartAt starts group [group] (not the first) [start] frames into the
/// arrival, in the shapes' own frames, as the cue that puts it there: with the
/// one before, after it, or after a gap (negative to overlap), never before the
/// one before starts. [span] is the arrival. See withTimingBaked.
VectorElement withStartAt(VectorElement e, int group, int start, int span) {
  if (group <= 0) return e;
  var times = naturalTimes(e.shapes ?? const <VectorShape>[], span);
  if (group >= times.length) return e;
  var (before, took) = times[group - 1];
  var end = (before + took).round();
  if (start <= before.round()) {
    return withCue(e, group, cue: VectorCue.together);
  }
  if (start == end) return withCue(e, group, cue: VectorCue.after);
  return withCue(e, group, cue: VectorCue.gap, gap: start - end);
}

/// withTimingBaked writes [e]'s shape timing out in timeline frames as it
/// plays: each shape's length set and every gap scaled by how far the arrival
/// is stretched round them. Done before a shape's own timing changes, so the
/// change is in timeline frames.
VectorElement withTimingBaked(VectorElement e, int rate) {
  var shapes = e.shapes;
  var span = vectorArrivalSpan(e, rate)?.$2;
  if (shapes == null || shapes.isEmpty || span == null) return e;
  var whole = naturalLength(shapes, span);
  var k = whole <= 0 ? 1.0 : span / whole;
  var next = [...shapes];
  for (var start in groupStarts(e)) {
    var s = next[start];
    var length = (s.cueLength ?? span) * k;
    next[start] = s.copyWith(
        cueLength: math.max(1, length.round()), cueGap: (s.cueGap * k).round());
  }
  return e.copyWith(shapes: next);
}

/// withSpanFitted fits [e]'s arrival exactly to its shapes' coming in, so
/// their own frames are the timeline's. See withTimingBaked.
VectorElement withSpanFitted(VectorElement e, int rate) {
  var shapes = e.shapes;
  var arrival = vectorArrivalSpan(e, rate);
  if (shapes == null || arrival == null) return e;
  var (at, span) = arrival;
  var whole = naturalLength(shapes, span).round();
  if (whole == span || whole < 1) return e;
  return withOwnSpan(e, MotionKind.arrive, at, at + whole, rate)
      as VectorElement;
}

/// VectorLanes is how much of a drawing's shapes the timeline shows: none
/// (the default), the shape picked, or every one.
enum VectorLanes {
  none("Drawing only"),
  picked("Shape picked"),
  all("Every shape");

  final String label;
  const VectorLanes(this.label);

  /// next is the one after, round again: the toggle steps through them.
  VectorLanes get next => values[(index + 1) % values.length];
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

/// blankDrawing is [e] ready to be drawn on from nothing: no shapes yet, in
/// a space the size of its own box.
VectorElement blankDrawing(VectorElement e) => e.copyWith(
    viewBox: Rect.fromLTWH(0, 0, math.max(1, e.width), math.max(1, e.height)),
    shapes: const []);

/// withPenPoint puts a pen point at [canvasPoint], joined on from [from], or,
/// with none, as the first point of a new shape painted like [like] or plainly.
/// Returns the new point's pick, which the next point joins on from.
///
/// From an open run's end the run goes on; from its first point it is reversed
/// and goes on. From anywhere else a new run starts there in the same shape: a
/// branch.
(VectorElement, VectorPick) withPenPoint(
    VectorElement e, VectorPick? from, Offset canvasPoint,
    {VectorShape? like, VectorSpace? space}) {
  var at = (space ?? VectorSpace.atRest(e)).toDrawing(canvasPoint);
  var shapes = [...?e.shapes];
  var node = from == null ? null : _nodeAt(e, from);
  if (from != null && node != null) {
    var s = shapes[from.shape];
    var paths = [...s.paths];
    var run = paths[from.path];
    var nodes = run.nodes;
    var added = VectorNode(at.dx, at.dy, width: node.width);
    if (!run.closed && from.node == nodes.length - 1) {
      paths[from.path] = run.copyWith(nodes: [...nodes, added]);
      shapes[from.shape] = s.copyWith(paths: paths);
      return (
        e.copyWith(shapes: shapes),
        VectorPick(from.shape, from.path, nodes.length)
      );
    }
    if (!run.closed && from.node == 0 && nodes.length > 1) {
      paths[from.path] = run.copyWith(nodes: [
        for (var n in nodes.reversed) n.reversed,
        added,
      ]);
      shapes[from.shape] = s.copyWith(paths: paths);
      return (
        e.copyWith(shapes: shapes),
        VectorPick(from.shape, from.path, nodes.length)
      );
    }
    paths.add(
        VectorPath([VectorNode(node.x, node.y, width: node.width), added]));
    shapes[from.shape] = s.copyWith(paths: paths);
    return (
      e.copyWith(shapes: shapes),
      VectorPick(from.shape, paths.length - 1, 1)
    );
  }
  // A line a hundredth of the drawing across, so it can be seen whatever
  // size the drawing's own units are.
  var view = e.viewBox;
  var width = math.max(1.0, math.min(view.width, view.height) / 100);
  shapes.add(VectorShape(
    paths: [
      VectorPath([VectorNode(at.dx, at.dy)])
    ],
    fill: like?.fill,
    stroke: like?.stroke ?? const Color(0xFF000000),
    strokeWidth: like?.strokeWidth ?? width,
    cap: like?.cap ?? StrokeCap.round,
    join: like?.join ?? StrokeJoin.round,
  ));
  return (e.copyWith(shapes: shapes), VectorPick(shapes.length - 1, 0, 0));
}

/// withWidths sets each point in [from] to its width there times [factor], kept
/// between nought and twenty times the shape's stroke width.
VectorElement withWidths(
    VectorElement e, Map<VectorPick, double> from, double factor) {
  var next = e;
  for (var MapEntry(key: pick, value: width) in from.entries) {
    var node = _nodeAt(next, pick);
    if (node == null) continue;
    next = withVectorNode(
        next, pick, node.copyWith(width: (width * factor).clamp(0.0, 20.0)));
  }
  return next;
}

/// shapesUnder is the shapes of [e] that a brush [radius] wide at [at]
/// (drawing units) lies over, by fill or line, each as the first of its run
/// of combined shapes, which carries the run's tints and rub-outs.
Set<int> shapesUnder(VectorElement e, Offset at, double radius) {
  var shapes = e.shapes ?? const <VectorShape>[];
  var out = <int>{};
  var i = 0;
  for (var d in vectorDrawn(shapes)) {
    var s = d.style;
    if (s.hidden || s.locked) {
      i += d.members.length;
      continue;
    }
    var reach = radius + (s.stroke == null ? 0 : s.strokeWidth / 2);
    var outline = d.outline;
    if (outline.getBounds().inflate(reach).contains(at) &&
        ((s.fill != null && outline.contains(at)) ||
            _nearOutline(outline, at, reach))) {
      out.add(i);
    }
    i += d.members.length;
  }
  return out;
}

/// withStrokeOn is [e] with [stroke] laid on each shape in [on], as a rub-out
/// where [rubOut], a tint otherwise. See VectorShape.tints.
VectorElement withStrokeOn(VectorElement e, Set<int> on, VectorTint stroke,
    {bool rubOut = false, int shade = 0}) {
  if (on.isEmpty) return e;
  var shapes = [...?e.shapes];
  for (var i in on) {
    if (i < 0 || i >= shapes.length) continue;
    var s = shapes[i];
    var mine = shade == 0 ? stroke : _shadedFor(s, stroke, shade);
    shapes[i] = rubOut
        ? s.copyWith(erasures: [...s.erasures, mine])
        : s.copyWith(tints: [...s.tints, mine]);
  }
  return e.copyWith(shapes: shapes);
}

/// shadeOf is [colour] shadowed ([shade] below nought), deeper and cooler, or
/// highlighted, lighter and warmer, as cel shading does.
Color shadeOf(Color colour, int shade) => shade < 0
    ? Color.lerp(colour, const Color(0xFF2A2140), 0.3)!
    : Color.lerp(colour, const Color(0xFFFFF6E8), 0.38)!;

/// _shadedFor is [stroke] in [s]'s own colour, shaded as [shade] says.
VectorTint _shadedFor(VectorShape s, VectorTint stroke, int shade) {
  var base = s.fill ?? s.stroke ?? const Color(0xFF808080);
  return VectorTint(
      points: stroke.points,
      paint: PaintSpec(shadeOf(base, shade)),
      width: stroke.width,
      soft: stroke.soft,
      line: stroke.line,
      fill: stroke.fill,
      erase: false);
}

/// hasTints and hasErasures are whether any shape of [e] carries a tint, or
/// a rub-out.
bool hasTints(VectorElement e) =>
    (e.shapes ?? const <VectorShape>[]).any((s) => s.tints.isNotEmpty);
bool hasErasures(VectorElement e) =>
    (e.shapes ?? const <VectorShape>[]).any((s) => s.erasures.isNotEmpty);

/// withoutTints and withoutErasures are [e] with every tint, or every
/// rub-out, taken off.
VectorElement withoutTints(VectorElement e) => e.copyWith(shapes: [
      for (var s in e.shapes ?? const <VectorShape>[])
        s.tints.isEmpty ? s : s.copyWith(tints: const []),
    ]);
VectorElement withoutErasures(VectorElement e) => e.copyWith(shapes: [
      for (var s in e.shapes ?? const <VectorShape>[])
        s.erasures.isEmpty ? s : s.copyWith(erasures: const []),
    ]);

/// withPenHandles is the point at [pick] given a smooth pair of handles, the
/// out one pulled to [canvasPoint]: dragging as a point is put down.
VectorElement withPenHandles(
    VectorElement e, VectorPick pick, Offset canvasPoint,
    {VectorSpace? space}) {
  var node = _nodeAt(e, pick);
  if (node == null) return e;
  var d = (space ?? VectorSpace.atRest(e)).toDrawing(canvasPoint) - node.point;
  return withVectorNode(
      e,
      pick,
      node.copyWith(
          outX: d.dx,
          outY: d.dy,
          inX: -d.dx,
          inY: -d.dy,
          smooth: d != Offset.zero,
          // Pulled out by the pen, the pair is each other's mirror.
          mirrored: d != Offset.zero));
}

/// withPenClosed closes the run at [run], the one the pen is drawing.
VectorElement withPenClosed(VectorElement e, VectorPick run) {
  var s = e.shapes![run.shape];
  var paths = [...s.paths];
  paths[run.path] = paths[run.path].copyWith(closed: true);
  return e.withShape(run.shape, s.copyWith(paths: paths));
}

/// pointsNear is every point of [e] not on a held shape within [reach] of
/// [canvasPoint].
Set<VectorPick> pointsNear(VectorElement e, Offset canvasPoint, double reach,
    {VectorSpace? space}) {
  space ??= VectorSpace.atRest(e);
  return {
    for (var (s, shape) in (e.shapes ?? const <VectorShape>[]).indexed)
      if (!shapeHeld(e, s))
        for (var (p, path) in shape.paths.indexed)
          for (var (n, node) in path.nodes.indexed)
            if ((space.toCanvas(node.point) - canvasPoint).distance <= reach)
              VectorPick(s, p, n),
  };
}

/// anyPointAt is the nearest point of any shape of [e] within [reach] of
/// [canvasPoint], or null.
VectorPick? anyPointAt(VectorElement e, Offset canvasPoint, double reach,
    {VectorSpace? space}) {
  space ??= VectorSpace.atRest(e);
  VectorPick? best;
  var nearest = reach;
  for (var (s, shape) in (e.shapes ?? const <VectorShape>[]).indexed) {
    if (shapeHeld(e, s)) continue;
    for (var (p, path) in shape.paths.indexed) {
      for (var (n, node) in path.nodes.indexed) {
        var d = (space.toCanvas(node.point) - canvasPoint).distance;
        if (d <= nearest) {
          nearest = d;
          best = VectorPick(s, p, n);
        }
      }
    }
  }
  return best;
}

/// drawnExtent is how far [shape] reaches as drawn: its outline, its
/// words' box, and the heads its line ends in.
Rect? drawnExtent(VectorShape shape) {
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

/// shapeExtent is how far [shape]'s outline actually reaches, in drawing
/// units: through its curves, not out to their handles as a path's bounds go.
Rect? shapeExtent(VectorShape shape) {
  Rect? box;
  void add(Offset p) => box = box == null
      ? Rect.fromPoints(p, p)
      : box!.expandToInclude(Rect.fromPoints(p, p));
  for (var run in shape.paths) {
    var nodes = run.nodes;
    for (var n in nodes) {
      add(n.point);
    }
    var count = run.closed ? nodes.length : nodes.length - 1;
    for (var i = 0; i < count && nodes.length > 1; i++) {
      var a = nodes[i], b = nodes[(i + 1) % nodes.length];
      if (!a.hasOut && !b.hasIn) continue;
      // Where the curve turns back on itself along each axis: the roots of
      // its derivative, a quadratic.
      var p0 = a.point, p1 = a.outHandle, p2 = b.inHandle, p3 = b.point;
      for (var axis = 0; axis < 2; axis++) {
        double c(Offset o) => axis == 0 ? o.dx : o.dy;
        var qa = -c(p0) + 3 * c(p1) - 3 * c(p2) + c(p3);
        var qb = 2 * (c(p0) - 2 * c(p1) + c(p2));
        var qc = c(p1) - c(p0);
        var roots = <double>[];
        if (qa.abs() < 1e-12) {
          if (qb.abs() > 1e-12) roots.add(-qc / qb);
        } else {
          var disc = qb * qb - 4 * qa * qc;
          if (disc >= 0) {
            var r = math.sqrt(disc);
            roots.add((-qb + r) / (2 * qa));
            roots.add((-qb - r) / (2 * qa));
          }
        }
        for (var t in roots) {
          if (t > 0 && t < 1) add(_bezier(a, b, t));
        }
      }
    }
  }
  if (box != null && shape.stroke != null) {
    box = box!.inflate(shape.strokeWidth / 2);
  }
  return box;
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
    var b = drawnExtent(shape);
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

/// takeApart reads [e]'s file as shapes, or null where it cannot be read.
Future<SvgImport?> takeApart(VectorElement e) async {
  if (e.assetId.isEmpty) return null;
  var bytes = await CanvasMedia.load(MediaKind.vector, e.assetId);
  if (bytes == null) return null;
  return importSvgAsync(utf8.decode(bytes, allowMalformed: true));
}
