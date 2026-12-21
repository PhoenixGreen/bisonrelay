import 'dart:ui';

import 'package:flutter/material.dart' hide Color, Offset, Rect;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/vector_cut.dart';
import 'package:bruig/plugin_system/canvas/model/vector_shapes.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_items.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';

import 'support/canvas_app.dart';

// canvas_vector_gestures_test.dart is a drag on a drawing being edited, for
// the knife, the select shapes tool (its box, and the shapes it holds) and
// the shapes tool (a shape drawn, and the one drawn moved or sized by its
// box): what each leaves when let go, when Escape cancels it partway
// (nothing: the drawing as it was before the press, no undo step), and when
// the system takes the pointer (what the drag did is kept, no click or pick
// made). Where the others' release is held: canvas_vector_cut_test,
// canvas_vector_select_shapes_test and canvas_vector_editing_test.

/// _drawing is two squares, 100 across at the left and 50 across further
/// right and lower, drawn at (100, 100) on the canvas, a unit a pixel.
VectorElement _drawing() => VectorElement(
        const ElementBase(id: "v", x: 100, y: 100, width: 300, height: 100),
        viewBox: const Rect.fromLTWH(0, 0, 300, 100),
        shapes: [
          shapeOf(VectorShapeKind.box, const Rect.fromLTWH(0, 0, 100, 100),
              fill: const Color(0xFF3366CC)),
          shapeOf(VectorShapeKind.box, const Rect.fromLTWH(200, 25, 50, 50),
              fill: const Color(0xFFCC3366)),
        ]);

/// _Stage is the drawing open for editing on a stage, with what a test
/// reads of it.
class _Stage {
  _Stage(this.tester, this.c, this.view);
  final WidgetTester tester;
  final CanvasController c;
  final CanvasStageState view;

  VectorElement get drawing => c.document.elementById("v") as VectorElement;

  /// at is [doc], a canvas point, on the screen.
  Offset at(Offset doc) {
    var page = view.pageRect;
    return page.topLeft + doc * (page.width / c.document.size.size.width);
  }

  /// pressed presses at [from], on the canvas, and takes the pointer to
  /// [to] in two steps, the button still down.
  Future<TestGesture> pressed(Offset from, Offset to) async {
    var g = await tester.startGesture(at(from));
    await tester.pump();
    await g.moveTo(at(Offset.lerp(from, to, 0.5)!));
    await tester.pump();
    await g.moveTo(at(to));
    await tester.pump();
    return g;
  }

  /// drag drags from [from] to [to] on the canvas and lets go.
  Future<void> drag(Offset from, Offset to) async {
    var g = await pressed(from, to);
    await g.up();
    await tester.pump();
  }

  /// escaped drags from [from] to [to], presses Escape partway, and lets
  /// go: the release is not heard.
  Future<void> escaped(Offset from, Offset to) async {
    var g = await pressed(from, to);
    expect(view.gestureUnderWay, isTrue, reason: "under way before Escape");
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await g.up();
    await tester.pump();
  }

  /// taken drags from [from] to [to] and has the system take the pointer.
  Future<void> taken(Offset from, Offset to) async {
    var g = await pressed(from, to);
    await g.cancel();
    await tester.pump();
  }

  /// settled is that nothing of the press is left: no gesture under way,
  /// no undo step open, no box drawn.
  void settled(String how) {
    expect(view.gestureUnderWay, isFalse, reason: "$how: no gesture left");
    expect(c.interacting, isFalse, reason: "$how: no undo step left open");
    expect(view.marqueeForTest, isNull, reason: "$how: no box left");
  }

  /// untouched is that the drawing is [before] and no undo step was made.
  void untouched(VectorElement before, String how) {
    settled(how);
    expect(identical(drawing, before), isTrue,
        reason: "$how: the drawing as it was before the press");
    expect(c.canUndo, isFalse, reason: "$how: no undo step");
  }
}

/// _open shows the drawing on a stage, open for editing with [tool].
Future<_Stage> _open(WidgetTester tester, VectorTool tool) async {
  var c = CanvasController(const CanvasDocument().addElement(_drawing()));
  addTearDown(c.dispose);
  var key = GlobalKey<CanvasStageState>();
  setTestScreen(tester, const Size(1200, 900));
  await tester.pumpWidget(canvasApp(SizedBox(
      width: 1200, height: 900, child: CanvasStage(key: key, controller: c))));
  c.selectOnly("v");
  c.editVector("v");
  c.vectorTool = tool;
  await tester.pump();
  return _Stage(tester, c, key.currentState!);
}

void main() {
  group("the knife", () {
    // Straight down through both squares' middles is a line across the
    // drawing; down x 150 crosses only the big one.
    const top = Offset(150, 60), bottom = Offset(150, 240);

    testWidgets("cuts what it crosses, or only the shape picked",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.knife);
      s.c.pickVectorShape(1);
      await s.drag(top, bottom);
      s.settled("let go");
      expect(partsOf(s.drawing.shapes![0]), hasLength(1),
          reason: "only the shape picked is cut");
      expect(s.c.canUndo, isFalse, reason: "nothing cut, no step");

      s.c.pickVectorShape(-1);
      await s.drag(top, bottom);
      s.settled("let go");
      expect(partsOf(s.drawing.shapes![0]), hasLength(2));
      s.c.undo();
      expect(partsOf(s.drawing.shapes![0]), hasLength(1),
          reason: "one undo step");
      expect(tester.takeException(), isNull);
    });

    testWidgets("cancelled, cuts nothing", semanticsEnabled: false,
        (tester) async {
      var s = await _open(tester, VectorTool.knife);
      var before = s.drawing;
      await s.escaped(top, bottom);
      s.untouched(before, "Escape");
      await s.taken(top, bottom);
      s.untouched(before, "taken away");
      expect(tester.takeException(), isNull);
    });
  });

  group("the select shapes tool", () {
    testWidgets("a shape's drag cancelled", semanticsEnabled: false,
        (tester) async {
      var s = await _open(tester, VectorTool.selectShapes);
      var before = s.drawing;
      await s.escaped(const Offset(150, 150), const Offset(190, 170));
      s.untouched(before, "Escape");
      expect(s.c.vectorItems, {(shape: 0, part: 0)},
          reason: "the press picked it");

      // Taken away: moved as far as it went, as one step.
      await s.taken(const Offset(150, 150), const Offset(190, 150));
      s.settled("taken away");
      expect(
          itemExtent(s.drawing, (shape: 0, part: 0))!.left, closeTo(40, 0.5));
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      expect(tester.takeException(), isNull);
    });

    testWidgets("a box: Shift adds; cancelled, it picks nothing",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.selectShapes);
      var before = s.drawing;
      // From the empty space between them, over the small one.
      await s.drag(const Offset(250, 110), const Offset(400, 190));
      s.settled("let go");
      expect(s.c.vectorItems, {(shape: 1, part: 0)});
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await s.drag(const Offset(90, 90), const Offset(120, 120));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(s.c.vectorItems, {(shape: 0, part: 0), (shape: 1, part: 0)},
          reason: "Shift adds what the box touches");

      s.c.pickVectorItem(null);
      await s.escaped(const Offset(250, 110), const Offset(400, 190));
      s.untouched(before, "Escape");
      expect(s.c.vectorItems, isEmpty, reason: "Escape: nothing picked");
      await s.taken(const Offset(250, 110), const Offset(400, 190));
      s.untouched(before, "taken away");
      expect(s.c.vectorItems, isEmpty, reason: "taken: nothing picked");
      expect(tester.takeException(), isNull);
    });
  });

  group("the shapes tool", () {
    testWidgets("a shape drawn, cancelled", semanticsEnabled: false,
        (tester) async {
      var s = await _open(tester, VectorTool.shapes);
      var before = s.drawing;
      await s.escaped(const Offset(120, 130), const Offset(180, 160));
      s.untouched(before, "Escape");
      expect(s.c.vectorShapeMade, -1, reason: "Escape: none made");

      // Taken away: drawn as far as it went, one step, but not taken up as
      // the shape made.
      await s.taken(const Offset(120, 130), const Offset(180, 160));
      s.settled("taken away");
      expect(s.drawing.shapes, hasLength(3));
      expect(s.c.vectorShapeMade, -1);
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      expect(tester.takeException(), isNull);
    });

    testWidgets("the shape drawn, moved: one step; cancelled, left be",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.shapes);
      s.c.vectorShapeKind = VectorShapeKind.box;
      await s.drag(const Offset(120, 120), const Offset(140, 140));
      expect(s.c.vectorShapeMade, 2);
      var drawn = s.drawing;
      Rect made() => groupExtent(s.drawing, 2)!;
      expect(made().topLeft, const Offset(20, 20));

      await tester.pump(const Duration(milliseconds: 600));
      await s.escaped(const Offset(130, 130), const Offset(160, 135));
      s.settled("Escape");
      expect(identical(s.drawing, drawn), isTrue,
          reason: "Escape: where it was drawn");
      s.c.undo();
      expect(s.drawing.shapes, hasLength(2),
          reason: "the drawing's step is the last: Escape made none");
      s.c.redo();

      await s.drag(const Offset(130, 130), const Offset(160, 135));
      s.settled("let go");
      expect(made().left, closeTo(50, 0.6));
      s.c.undo();
      expect(identical(s.drawing, drawn), isTrue, reason: "one undo step");
      expect(tester.takeException(), isNull);
    });
  });
}
