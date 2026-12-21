part of 'canvas_stage.dart';

// The drags on a drawing being edited that are gestures of their own: the
// knife's line (_KnifeLine), the select shapes tool's box (_ItemsBox), the
// drags that reshape the drawing from where it was at the press
// (_DrawingDrag: the shapes picked moved, sized or turned by their box, a
// shape drawn with the shapes tool, and the shape drawn moved or sized by
// its box), the brushes (_BrushDrag: a tint, shadow or highlight stroke, the
// eraser's rub-out, and whole lines taken out by the eraser or the pen's
// eraser button), and the pen's and pencil's (_PenDrag: the pen's new point
// with its handles pulled out, and a pencil stroke). The presses that begin
// them are in _pressVector and _stylusPress (stage_vector_tools.dart). Part of CanvasStageState: its fields,
// lifecycle and build are in canvas_stage.dart.

extension StageVectorGestures on CanvasStageState {
  /// _finishKnife cuts the picked shape, or every shape [knife] crossed, as
  /// one undo step.
  void _finishKnife(_KnifeLine knife) {
    var line = knife.line;
    var e = controller.editingVector;
    if (e == null || line.length < 2) return;
    var space = _vectorSpace(e);
    var traced = [for (var p in line) space.toDrawing(p)];
    // Half a screen pixel: the hand's wobble goes, the line's turns stay.
    var drawn = [
      for (var i in simplified(traced, 0.5 / _scale * space.unitsPer)) traced[i]
    ];
    var gap = controller.vectorKnifeGap * space.unitsPer;
    var shapes = e.shapes ?? const <VectorShape>[];
    var only = controller.vectorShape;
    var next = <VectorShape>[];
    var cut = false;
    for (var (i, s) in shapes.indexed) {
      var pieces = only >= 0 && i != only ? null : cutShape(s, drawn, gap);
      cut |= pieces != null;
      next.add(pieces ?? s);
    }
    if (!cut) return;
    controller.replaceElement(e.copyWith(shapes: next));
    // The points are renumbered: none stays picked.
    controller.pickVectorShape(only);
  }

  /// _pickItemsIn picks the shapes [box], let go, touches: added to those
  /// picked with Shift held.
  void _pickItemsIn(_ItemsBox box) {
    var e = controller.editingVector;
    if (e == null) return;
    controller.pickVectorItems(itemsIn(e, box.box, space: _vectorSpace(e)),
        add: _shiftHeld);
  }

  /// _dragItems moves, sizes or turns the picked shapes to follow [doc]: a
  /// handle keeps its opposite side put (Shift keeps a corner's
  /// proportions); the turning handle turns about the middle (Shift in
  /// 15-degree steps); held inside moves the whole.
  void _dragItems(_ItemsDrag drag, Offset doc) {
    var before = drag.before;
    var space = _vectorSpace(before);
    var at = space.toDrawing(doc);
    var from = space.toDrawing(drag.from);
    var box = drag.box;
    var items = controller.vectorItems;
    VectorElement next;
    if (drag.handle case var handle? when handle < 0) {
      var c = box.center;
      var turn = math.atan2(at.dy - c.dy, at.dx - c.dx) -
          math.atan2(from.dy - c.dy, from.dx - c.dx);
      if (_shiftHeld) turn = steppedTurn(turn, radians: true);
      next = withItemsTurned(before, items, c, turn);
    } else {
      var to = switch (drag.handle) {
        var handle? =>
          boxResized(box, handle, at, even: _shiftHeld, least: space.unitsPer),
        null => box.shift(at - from),
      };
      next = withItemsFitted(before, items, box, to);
    }
    controller.replaceElement(next, transient: true);
  }

  /// _fitShape moves or resizes the held shape to follow [doc]: a handle
  /// keeps its opposite side put (Shift keeps a corner's proportions); held
  /// inside moves the whole.
  void _fitShape(_ShapeFit fit, Offset doc) {
    var before = fit.before;
    var space = _vectorSpace(before);
    var at = space.toDrawing(doc);
    var box = fit.box;
    var next = switch (fit.handle) {
      var handle? =>
        boxResized(box, handle, at, even: _shiftHeld, least: space.unitsPer),
      null => box.shift(at - space.toDrawing(fit.from)),
    };
    controller.replaceElement(withGroupFitted(before, fit.group, box, next),
        transient: true);
  }

  /// _drawShape draws the shapes tool's shape from the drag's start to
  /// [doc]: in the box between, or end to end for a line or arrow. Shift
  /// keeps a box square and a line to 45-degree steps; Alt draws from the
  /// middle. [clicked] draws one of a good size round a click that never
  /// dragged.
  void _drawShape(_ShapeDraw draw, Offset doc, {bool clicked = false}) {
    var before = draw.before;
    var kind = controller.vectorShapeKind;
    var shift = _shiftHeld, alt = HardwareKeyboard.instance.isAltPressed;
    var a = draw.from, b = doc;
    if (clicked) {
      var half = 40 / _scale;
      a = draw.from - Offset(half, kind.fromEnds ? 0 : half);
      b = draw.from + Offset(half, kind.fromEnds ? 0 : half);
    } else if (kind.fromEnds) {
      var d = b - a;
      if (shift && d.distance > 0) {
        const step = math.pi / 4;
        var angle = (math.atan2(d.dy, d.dx) / step).round() * step;
        d = Offset(math.cos(angle), math.sin(angle)) * d.distance;
      }
      b = a + d;
      if (alt) a = a - d;
    } else {
      var d = b - a;
      if (kind.even || shift) {
        var m = math.max(d.dx.abs(), d.dy.abs());
        d = Offset(d.dx < 0 ? -m : m, d.dy < 0 ? -m : m);
      }
      b = a + d;
      if (alt) a = a - d;
    }
    var space = _vectorSpace(before);
    var from = space.toDrawing(a), to = space.toDrawing(b);
    var box = Rect.fromPoints(from, to);
    var shape = shapeOf(kind, box,
        from: from,
        to: to,
        sides: controller.vectorShapeSides,
        inner: controller.vectorStarInner,
        corner: controller.vectorShapeCorner * math.min(box.width, box.height),
        fill: controller.vectorShapeFill,
        stroke: controller.vectorShapeLine,
        strokeWidth: controller.vectorShapeWidth / _scale * space.unitsPer);
    controller.replaceElement(
        before.copyWith(shapes: [...?before.shapes, shape]),
        transient: true);
  }

  /// _shapeDrawn finishes [draw] let go: a click that never dragged draws
  /// one of a good size, and the new shape is picked as the one made, for
  /// its box to move or size.
  void _shapeDrawn(_ShapeDraw draw, {required bool travelled}) {
    if (!travelled) _drawShape(draw, draw.from, clicked: true);
    if (draw.before.shapes case var was?) {
      controller.vectorShapeMade = was.length;
      controller.pickVectorShape(was.length);
    }
  }

  /// _startTint begins a tint, shadow or highlight stroke at [doc] (an
  /// eraser's, with Alt), laid on [e] at once.
  _BrushLine _startTint(VectorElement e, Offset doc) {
    var unit = _vectorSpace(e).unitsPer;
    return _startStroke(
        e,
        doc,
        VectorTint(
          points: const [],
          paint: controller.vectorTint,
          width: controller.vectorBrushSize / _scale * unit,
          // Drawn-on shading is cel shading: hard-edged unless softened.
          soft: _shade != 0
              ? controller.vectorBrushSoft * 0.5
              : controller.vectorBrushSoft,
          line: controller.vectorTintLine,
          fill: controller.vectorTintFill,
          erase: HardwareKeyboard.instance.isAltPressed,
        ));
  }

  /// _paintTint carries [tint] on to [doc]: begun where it was pressed, off
  /// the drawing, once the brush moves.
  void _paintTint(_TintStroke tint, Offset doc) {
    var e = controller.editingVector;
    if (e == null) return;
    if (tint.waiting case var from?) {
      tint.waiting = null;
      tint.line = _startTint(e, from);
    }
    if (tint.line case var line?) _carryStroke(line, doc);
  }

  /// _startStroke begins a stroke like [like] at [doc], on the shapes under
  /// it (the picked ones, if any), and lays it on [e]: a rub-out if
  /// [rubOut].
  _BrushLine _startStroke(VectorElement e, Offset doc, VectorTint like,
      {bool rubOut = false}) {
    var at = _vectorSpace(e).toDrawing(doc);
    var line = _BrushLine(
        e,
        VectorTint(
            points: [at],
            paint: like.paint,
            width: like.width,
            soft: like.soft,
            line: like.line,
            fill: like.fill,
            erase: like.erase),
        _onPicked(shapesUnder(e, at, like.width / 2)),
        rubs: rubOut);
    controller.replaceElement(
        withStrokeOn(e, line.on, line.tint,
            rubOut: rubOut, shade: rubOut ? 0 : _shade),
        transient: true);
    return line;
  }

  /// _onPicked keeps [under] to the picked shapes, if any.
  Set<int> _onPicked(Set<int> under) {
    var picked = controller.vectorSelectedShapes;
    return picked.isEmpty ? under : under.intersection(picked);
  }

  /// _carryStroke grows [line] to [doc], once it is a tenth of the brush's
  /// width on, taking in the shapes it crosses there.
  void _carryStroke(_BrushLine line, Offset doc) {
    var before = line.before, stroke = line.tint;
    var at = _vectorSpace(before).toDrawing(doc);
    if ((at - stroke.points.last).distance < stroke.width / 10) return;
    line.tint = stroke.withPoint(at);
    line.on = {
      ...line.on,
      ..._onPicked(shapesUnder(before, at, stroke.width / 2))
    };
    controller.replaceElement(
        withStrokeOn(before, line.on, line.tint,
            rubOut: line.rubs, shade: line.rubs ? 0 : _shade),
        transient: true);
  }

  /// _eraseWhole takes out each line and shape within [reach] of [doc], and
  /// goes on doing so where the drag goes.
  _WholeErase _eraseWhole(VectorElement e, Offset doc, double reach) {
    controller.replaceElement(
        withoutShapesAt(e, doc, reach, space: _vectorSpace(e)),
        transient: true);
    return _WholeErase(reach);
  }

  /// _eraseWholeAt takes out what is within [erase]'s reach of [doc], from
  /// the drawing as it is now.
  void _eraseWholeAt(_WholeErase erase, Offset doc) {
    if (controller.editingVector case var e?) {
      var next = withoutShapesAt(e, doc, erase.reach, space: _vectorSpace(e));
      if (!identical(next, e)) {
        controller.replaceElement(next, transient: true);
      }
    }
  }

  /// _pullPen pulls the handles of the point [pull] put down out to [doc].
  void _pullPen(_PenPull pull, Offset doc) {
    var e = controller.editingVector, pick = controller.vectorPick;
    if (e == null || pick == null) return;
    // A hand that shifts a little as it clicks puts a corner down: handles
    // a few pixels long would round it off.
    var pulled =
        (doc - pull.from).distance * _scale >= CanvasStageState._penPullMin;
    controller.replaceElement(
        withPenHandles(e, pick, pulled ? doc : pull.from,
            space: _vectorSpace(e)),
        transient: true);
  }

  /// _carryPencil takes [stroke] on to [doc], a screen pixel on at least.
  void _carryPencil(_PencilStroke stroke, Offset doc) {
    if (!_onPage(doc)) {
      // Off the page the stretch ends; back on, another starts.
      stroke.samples = [];
      return;
    }
    var last = stroke.samples.lastOrNull;
    if (last != null && (doc - last.at).distance * _scale < 1) return;
    if (stroke.samples.isEmpty) stroke.runs.add(stroke.samples);
    stroke.samples.add(_penSample(doc));
    _drawPencil(stroke);
  }

  /// _drawPencil lays [stroke] on the drawing as the press found it: each
  /// stretch, and its mirror images, a line of its own.
  void _drawPencil(_PencilStroke stroke) {
    var before = stroke.before;
    var space = _vectorSpace(before);
    var drawn = [
      for (var run in stroke.runs)
        for (var (samples, brush) in mirroredStrokes(
            before, run, controller.vectorBrush,
            across: controller.vectorMirrorAcross,
            down: controller.vectorMirrorDown,
            space: space))
          if (pencilShape(before, samples, brush, controller.vectorPencilColour,
                  stroke.width,
                  fillColour: controller.vectorPencilFill, space: space)
              case var shape?)
            shape,
    ];
    if (drawn.isEmpty) return;
    controller.replaceElement(
        before.copyWith(shapes: [...?before.shapes, ...drawn]),
        transient: true);
  }

  /// _mergePencil adds [stroke], finished, to the one picked filled shape
  /// where it touches it, as a blob brush does.
  void _mergePencil(_PencilStroke stroke) {
    var before = stroke.before, e = controller.editingVector;
    if (e == null || stroke.into.length != 1) return;
    var was = before.shapes ?? const <VectorShape>[];
    var now = e.shapes ?? const <VectorShape>[];
    var base = stroke.into.first;
    if (now.length <= was.length || base >= was.length) return;
    if (groupMembers(before, base).length != 1) return;
    var target = was[base];
    // Only in its own colour: a line in another (an eye on a face) is a
    // shape of its own.
    var fill = target.fill, ink = controller.vectorPencilColour;
    if (fill == null ||
        (fill.r - ink.r).abs() > 0.01 ||
        (fill.g - ink.g).abs() > 0.01 ||
        (fill.b - ink.b).abs() > 0.01) {
      return;
    }
    Path area(VectorShape s) {
      var out = Path();
      if (s.fill != null) {
        out = Path.combine(PathOperation.union, out, vectorShapePath(s));
      }
      if (s.stroke != null) {
        out = Path.combine(PathOperation.union, out, vectorLinePath(s));
      }
      return out;
    }

    var added = now.sublist(was.length);
    if (added.isEmpty) return;
    var into = vectorShapePath(target);
    var drawn = added
        .map(area)
        .reduce((a, b) => Path.combine(PathOperation.union, a, b));
    if (Path.combine(PathOperation.intersect, into, drawn)
        .getBounds()
        .isEmpty) {
      return;
    }
    var merged = Path.combine(PathOperation.union, into, drawn);
    var paths =
        vectorPathsOf(merged, tolerance: 0.35 * _vectorSpace(before).unitsPer);
    if (paths.isEmpty) return;
    controller.replaceElement(
        before.copyWith(shapes: [
          for (var (i, s) in was.indexed)
            i == base ? s.copyWith(paths: paths) : s,
        ]),
        transient: true);
  }
}

/// _KnifeLine is the knife drawn through the drawing being edited, cutting
/// as it is let go (see vector_cut.dart). It changes nothing as it is
/// drawn, so a cancel has nothing to put back.
class _KnifeLine extends StageGesture {
  _KnifeLine(Offset at) : line = [at];

  /// line is the line drawn so far, in document space: shown as it grows.
  List<Offset> line;

  @override
  bool get opensUndoStep => false;

  @override
  bool get waitsToTravel => true;

  /// move adds [doc] once the pointer is two screen pixels on from the
  /// last point, so a slow hand does not pile up points.
  @override
  void move(CanvasStageState stage, Offset at, Offset doc) {
    if ((doc - line.last).distance * stage._scale >= 2) {
      stage.setState(() => line = [...line, doc]);
    }
  }

  @override
  void release(CanvasStageState stage, Offset at,
          {required bool travelled, required bool clicked}) =>
      stage._finishKnife(this);

  @override
  void cancel(CanvasStageState stage) {}
}

/// _ItemsBox is a box dragged with the select shapes tool from where no
/// shape is, picking the shapes it touches when let go.
class _ItemsBox extends StageGesture {
  _ItemsBox(this.start) : box = Rect.fromPoints(start, start);

  /// start is where the press landed, in document space: one corner.
  final Offset start;

  /// box is the box as far as it has been dragged, in document space.
  Rect box;

  @override
  bool get opensUndoStep => false;

  @override
  bool get waitsToTravel => true;

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) =>
      stage.setState(() => box = Rect.fromPoints(start, doc));

  /// release picks what the box touches, if it was dragged at all: a still
  /// click on empty space has already let go of what was picked.
  @override
  void release(CanvasStageState stage, Offset at,
      {required bool travelled, required bool clicked}) {
    if (travelled) stage._pickItemsIn(this);
  }

  @override
  void cancel(CanvasStageState stage) {}
}

/// _DrawingDrag is a drag that reshapes the drawing being edited, each step
/// worked from the drawing as the press found it, [before], and the press,
/// [from]. One undo step, opened by the press.
sealed class _DrawingDrag extends StageGesture {
  _DrawingDrag(this.before, this.from);

  /// before is the drawing as it was when pressed.
  final VectorElement before;

  /// from is where the press was, in document space.
  final Offset from;

  @override
  bool get opensUndoStep => true;

  @override
  bool get waitsToTravel => true;

  @override
  void release(CanvasStageState stage, Offset at,
      {required bool travelled, required bool clicked}) {}

  @override
  void cancel(CanvasStageState stage) {}
}

/// _ItemsDrag is the shapes the select shapes tool has picked moved, sized
/// or turned by their box.
class _ItemsDrag extends _DrawingDrag {
  _ItemsDrag(super.before, super.from, {required this.box, this.handle});

  /// box is the box round the picked shapes when pressed, in the drawing's
  /// units.
  final Rect box;

  /// handle is the box's handle held (see boxHandles), -1 for the turning
  /// handle, or null to move the whole.
  final int? handle;

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) =>
      stage._dragItems(this, doc);
}

/// _ShapeDraw is a new shape dragged out with the shapes tool, or, let go
/// where it was pressed, drawn round the click.
class _ShapeDraw extends _DrawingDrag {
  _ShapeDraw(super.before, super.from);

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) =>
      stage._drawShape(this, doc);

  @override
  void release(CanvasStageState stage, Offset at,
          {required bool travelled, required bool clicked}) =>
      stage._shapeDrawn(this, travelled: travelled);
}

/// _ShapeFit is the shape the shapes tool last drew (or the one picked)
/// moved or resized by its box.
class _ShapeFit extends _DrawingDrag {
  _ShapeFit(super.before, super.from,
      {required this.group, required this.box, this.handle});

  /// group is the shape's group, by its place among the drawing's groups.
  final int group;

  /// box is the group's box when pressed, in the drawing's units.
  final Rect box;

  /// handle is the box's handle held (see boxHandles), or null to move the
  /// whole.
  final int? handle;

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) =>
      stage._fitShape(this, doc);
}

/// _BrushLine is a tint stroke or rub-out as it is painted: each growth is
/// laid afresh on the drawing as the press found it (see withStrokeOn).
class _BrushLine {
  _BrushLine(this.before, this.tint, this.on, {required this.rubs});

  /// before is the drawing as it was when the stroke began.
  final VectorElement before;

  /// tint is the stroke so far, in the drawing's units.
  VectorTint tint;

  /// on is the shapes it has crossed.
  Set<int> on;

  /// rubs is whether it rubs out rather than tints.
  final bool rubs;
}

/// _BrushDrag is a brush drawn over the drawing being edited, changing it as
/// it goes. One undo step, opened by the press. The system taking the
/// pointer keeps what it has painted, as a release does.
sealed class _BrushDrag extends StageGesture {
  @override
  bool get opensUndoStep => true;

  @override
  bool get waitsToTravel => true;

  @override
  void release(CanvasStageState stage, Offset at,
      {required bool travelled, required bool clicked}) {}

  @override
  void cancel(CanvasStageState stage) {}
}

/// _TintStroke is a tint, shadow or highlight stroke. Pressed off the
/// drawing, it paints nothing until the brush moves, and a release before
/// then is a click off the drawing, which ends its editing.
final class _TintStroke extends _BrushDrag {
  _TintStroke({this.waiting, this.line});

  /// waiting is where a press off the drawing was, until the brush moves.
  Offset? waiting;

  /// line is the stroke, once begun.
  _BrushLine? line;

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) =>
      stage._paintTint(this, doc);

  /// release ends the editing on a still click off the drawing: after the
  /// press's undo step is closed, so the drawing's box fitted as the editing
  /// ends is a step of its own.
  @override
  void release(CanvasStageState stage, Offset at,
      {required bool travelled, required bool clicked}) {
    if (waiting == null) return;
    stage.controller.endInteraction();
    stage.controller.editVector(null);
  }
}

/// _RubStroke is the eraser rubbing out lines, fills or both, as set: on
/// the page only, as the pencil is.
final class _RubStroke extends _BrushDrag {
  _RubStroke(this.line);

  /// line is the rub-out so far.
  final _BrushLine line;

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) {
    if (stage._onPage(doc)) stage._carryStroke(line, doc);
  }
}

/// _WholeErase is the eraser, or the pen's eraser button, taking out each
/// line and shape it touches.
final class _WholeErase extends _BrushDrag {
  _WholeErase(this.reach);

  /// reach is how near the pointer a line must come to go, in document
  /// units.
  final double reach;

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) =>
      stage._eraseWholeAt(this, doc);
}

/// _PenDrag is the pen or pencil drawing on the drawing being edited. One
/// undo step, opened by the press.
sealed class _PenDrag extends StageGesture {
  @override
  bool get opensUndoStep => true;

  @override
  bool get waitsToTravel => true;
}

/// _PenPull is the pen's new point, put down at the press, its handles
/// pulled out by the drag. The system taking the pointer keeps them where
/// they were pulled to.
final class _PenPull extends _PenDrag {
  _PenPull(this.from);

  /// from is where the point was put down, in document space.
  final Offset from;

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) =>
      stage._pullPen(this, doc);

  @override
  void release(CanvasStageState stage, Offset at,
      {required bool travelled, required bool clicked}) {}

  @override
  void cancel(CanvasStageState stage) {}
}

/// _PencilStroke is a pencil stroke, laid on the drawing as the press found
/// it at each step. Let go, it joins the filled shape picked where it
/// touches it in that shape's colour; the system taking the pointer keeps
/// the stroke, joined the same.
final class _PencilStroke extends _PenDrag {
  _PencilStroke(this.before, PenSample first,
      {required this.into, required this.width})
      : samples = [first] {
    runs.add(samples);
  }

  /// before is the drawing as it was when pressed.
  final VectorElement before;

  /// into is the shapes picked as the pencil went down: if one filled
  /// shape, a stroke in its colour is added to it (see _mergePencil).
  final Set<int> into;

  /// width is the stroke's full width, in the drawing's units.
  final double width;

  /// samples is the pen's readings along the stretch being drawn, and runs
  /// every stretch on the page, each its own line: off the page one ends,
  /// and back on another starts.
  List<PenSample> samples;
  final List<List<PenSample>> runs = [];

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) =>
      stage._carryPencil(this, doc);

  @override
  void release(CanvasStageState stage, Offset at,
          {required bool travelled, required bool clicked}) =>
      stage._mergePencil(this);

  @override
  void cancel(CanvasStageState stage) => stage._mergePencil(this);
}
