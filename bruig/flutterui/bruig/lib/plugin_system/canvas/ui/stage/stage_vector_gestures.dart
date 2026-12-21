part of 'canvas_stage.dart';

// The drags on a drawing being edited that are gestures of their own: the
// knife's line (_KnifeLine), the select shapes tool's box (_ItemsBox), and
// the drags that reshape the drawing from where it was at the press
// (_DrawingDrag: the shapes picked moved, sized or turned by their box, a
// shape drawn with the shapes tool, and the shape drawn moved or sized by
// its box). The presses that begin them are in _pressVector
// (stage_vector_tools.dart). Part of CanvasStageState: its fields,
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
