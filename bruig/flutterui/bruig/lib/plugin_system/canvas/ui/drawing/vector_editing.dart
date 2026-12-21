import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart'
    show Keyframe;
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart'
    show ElementPlace;
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/model/vector_brush.dart';
import 'package:bruig/plugin_system/canvas/model/vector_drawn.dart';
import 'package:bruig/plugin_system/canvas/model/vector_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/vector_groups.dart';
import 'package:bruig/plugin_system/canvas/model/vector_points.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_geometry.dart'
    show steppedTurn;

// vector_editing.dart is a drawing edited on the page: where its units lie
// on the canvas (VectorSpace), what is under the pointer, and the edits that
// start from a point on the canvas -- a point or handle dragged, the pen,
// the pencil, the eraser. Kept out of the stage, which only has to ask. The
// edits worked in the drawing's own units are the model's: vector_points,
// vector_groups, vector_tints and vector_timing.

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
    var node = vectorNodeAt(e, picked);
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
    var node = vectorNodeAt(e, pick);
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
    if (nearOutline(path, at, slack + shape.strokeWidth / 2)) return i;
  }
  return -1;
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
  var node = vectorNodeAt(e, pick);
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
      var seg =
          VectorSegment.between(nodes[i], nodes[(i + 1) % nodes.length]);
      for (var k = 0; k <= 40; k++) {
        var t = k / 40;
        var at = space.toCanvas(seg.at(t));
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
    var node = vectorNodeAt(e, pick);
    if (node == null) continue;
    var at = space.toCanvas(node.point);
    box = box == null
        ? Rect.fromPoints(at, at)
        : box.expandToInclude(Rect.fromPoints(at, at));
  }
  return box;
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
  var keep = simplified(pts, math.max(width * 0.04, 0.25 * space.unitsPer),
      widths: [for (var w in widths) w * width / 2]);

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
  var node = from == null ? null : vectorNodeAt(e, from);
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

/// withPenHandles is the point at [pick] given a smooth pair of handles, the
/// out one pulled to [canvasPoint]: dragging as a point is put down.
VectorElement withPenHandles(
    VectorElement e, VectorPick pick, Offset canvasPoint,
    {VectorSpace? space}) {
  var node = vectorNodeAt(e, pick);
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

/// takeApart reads [e]'s file as shapes, or null where it cannot be read.
Future<SvgImport?> takeApart(VectorElement e) async {
  if (e.assetId.isEmpty) return null;
  var bytes = await CanvasMedia.load(MediaKind.vector, e.assetId);
  if (bytes == null) return null;
  return importSvgAsync(utf8.decode(bytes, allowMalformed: true));
}
