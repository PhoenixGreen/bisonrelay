import 'dart:ui';

import 'package:flutter/gestures.dart' show kBackMouseButton, kPrimaryButton;
import 'package:flutter/material.dart' hide Color, Offset, Rect;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/bones.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/vector_brush.dart';
import 'package:bruig/plugin_system/canvas/model/vector_cut.dart';
import 'package:bruig/plugin_system/canvas/model/vector_groups.dart';
import 'package:bruig/plugin_system/canvas/model/vector_points.dart';
import 'package:bruig/plugin_system/canvas/model/vector_shapes.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_items.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';

import 'support/canvas_app.dart';

// canvas_vector_gestures_test.dart is a drag on a drawing being edited, for
// the knife, the select shapes tool (its box, and the shapes it holds), the
// shapes tool (a shape drawn, and the one drawn moved or sized by its box),
// the brushes (tint, shadow and highlight, the eraser, the pen's eraser
// button), the pen and pencil, a point dragged, picked points dragged
// together, the box that picks points, the thickness and corner tools, and a
// bone taken in Pose or Rig: what each leaves when let go, when Escape
// cancels it partway (nothing: the drawing as it was before the press, no
// undo step), and when the system takes the pointer (what the drag did is
// kept, no click, tap or pick made). Where the others' release is held:
// canvas_vector_cut_test, canvas_vector_select_shapes_test and
// canvas_vector_editing_test.

/// _drawing is two squares, 100 across at the left and 50 across further
/// right and lower, drawn at (100, 100) on the canvas, a unit a pixel, with
/// [bones].
VectorElement _drawing({List<VectorBone> bones = const []}) => VectorElement(
    const ElementBase(id: "v", x: 100, y: 100, width: 300, height: 100),
    viewBox: const Rect.fromLTWH(0, 0, 300, 100),
    shapes: [
      shapeOf(VectorShapeKind.box, const Rect.fromLTWH(0, 0, 100, 100),
          fill: const Color(0xFF3366CC)),
      shapeOf(VectorShapeKind.box, const Rect.fromLTWH(200, 25, 50, 50),
          fill: const Color(0xFFCC3366)),
    ],
    bones: bones);

/// _arm is two bones along the drawing's middle, through the gap between
/// the squares: "a" from (50, 50) to (100, 50), and "b" on from it to
/// (150, 50).
const _arm = [
  VectorBone(id: "a", x: 50, y: 50, angle: 0, length: 50),
  VectorBone(id: "b", parent: "a", x: 100, y: 50, angle: 0, length: 50),
];

/// _other is a second drawing on the page, below the first, at (100, 400)
/// to (200, 500).
VectorElement _other() => VectorElement(
        const ElementBase(id: "w", x: 100, y: 400, width: 100, height: 100),
        viewBox: const Rect.fromLTWH(0, 0, 100, 100),
        shapes: [
          shapeOf(VectorShapeKind.box, const Rect.fromLTWH(0, 0, 100, 100),
              fill: const Color(0xFF33CC66)),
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

  /// pressed presses at [from], on the canvas, with [buttons], and takes
  /// the pointer to [to] in [steps] steps, the button still down.
  Future<TestGesture> pressed(Offset from, Offset to,
      {int steps = 2, int buttons = kPrimaryButton}) async {
    var g = await tester.startGesture(at(from), buttons: buttons);
    await tester.pump();
    for (var k = 1; k <= steps; k++) {
      await g.moveTo(at(Offset.lerp(from, to, k / steps)!));
      await tester.pump();
    }
    return g;
  }

  /// drag drags from [from] to [to] on the canvas and lets go.
  Future<void> drag(Offset from, Offset to,
      {int steps = 2, int buttons = kPrimaryButton}) async {
    var g = await pressed(from, to, steps: steps, buttons: buttons);
    await g.up();
    await tester.pump();
  }

  /// escaped drags from [from] to [to], presses Escape partway, and lets
  /// go: the release is not heard.
  Future<void> escaped(Offset from, Offset to,
      {int steps = 2, int buttons = kPrimaryButton}) async {
    var g = await pressed(from, to, steps: steps, buttons: buttons);
    expect(view.gestureUnderWay, isTrue, reason: "under way before Escape");
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await g.up();
    await tester.pump();
  }

  /// taken drags from [from] to [to] and has the system take the pointer.
  Future<void> taken(Offset from, Offset to,
      {int steps = 2, int buttons = kPrimaryButton}) async {
    var g = await pressed(from, to, steps: steps, buttons: buttons);
    await g.cancel();
    await tester.pump();
  }

  /// tapped presses at [doc] without moving and ends the press as [how]
  /// says: Escape pressed, the pointer taken by the system, or let go.
  Future<void> tapped(Offset doc, String how) async {
    var g = await tester.startGesture(at(doc));
    await tester.pump();
    expect(view.gestureUnderWay, isTrue, reason: "$how: under way");
    switch (how) {
      case "Escape":
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await g.up();
      case "taken away":
        await g.cancel();
      default:
        await g.up();
    }
    await tester.pump();
  }

  /// later lets the double-click's time go by, so the next press is a
  /// click of its own: the clock is the test's.
  Future<void> later() => tester.pump(const Duration(milliseconds: 600));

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

/// _open shows the drawing on a stage, open for editing with [tool]: with
/// [bones], and with [other] beside it if asked.
Future<_Stage> _open(WidgetTester tester, VectorTool tool,
    {List<VectorBone> bones = const [], bool other = false}) async {
  var doc = const CanvasDocument().addElement(_drawing(bones: bones));
  if (other) doc = doc.addElement(_other());
  var c = CanvasController(doc);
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

  group("the brushes", () {
    // Across the big square's middle, near none of its points.
    const from = Offset(120, 150), to = Offset(180, 150);

    testWidgets(
        "a tint stroke: one step; Escape takes it back, the system "
        "taking the pointer keeps it",
        semanticsEnabled: false, (tester) async {
      for (var tool in [VectorTool.tint, VectorTool.shadow]) {
        var s = await _open(tester, tool);
        var before = s.drawing;
        await s.drag(from, to);
        s.settled("$tool let go");
        expect(s.drawing.shapes![0].tints, hasLength(1), reason: "$tool");
        expect(s.drawing.shapes![1].tints, isEmpty, reason: "not crossed");
        s.c.undo();
        expect(identical(s.drawing, before), isTrue, reason: "one undo step");
        s.c.redo();
        var painted = s.drawing;

        await s.later();
        await s.escaped(from, to);
        s.settled("Escape");
        expect(identical(s.drawing, painted), isTrue,
            reason: "$tool, Escape: as before the press");
        s.c.undo();
        expect(identical(s.drawing, before), isTrue,
            reason: "Escape made no step");

        await s.later();
        await s.taken(from, to);
        s.settled("taken away");
        expect(s.drawing.shapes![0].tints, hasLength(1),
            reason: "$tool, taken away: the stroke as far as it went");
        s.c.undo();
        expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        "a still tint press off the drawing ends the editing, unless "
        "it is cancelled",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.tint);
      var before = s.drawing;
      const off = Offset(50, 50);
      for (var escape in [true, false]) {
        var g = await tester.startGesture(s.at(off));
        await tester.pump();
        expect(s.view.gestureUnderWay, isTrue);
        if (escape) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump();
          await g.up();
        } else {
          await g.cancel();
        }
        await tester.pump();
        s.untouched(before, escape ? "Escape" : "taken away");
        expect(s.c.vectorEditing, "v", reason: "cancelled: still editing");
        await s.later();
      }
      // From off it onto it: a stroke, and still editing.
      await s.drag(off, to, steps: 4);
      s.settled("let go");
      expect(s.drawing.shapes![0].tints, hasLength(1));
      expect(s.c.vectorEditing, "v");
      var painted = s.drawing;
      await s.later();
      await tester.tapAt(s.at(off));
      await tester.pump();
      expect(s.c.vectorEditing, isNull, reason: "a still click off it ends it");
      // The drawing's box fitted to it as the editing ends is a step of its
      // own, after the stroke's.
      s.c.undo();
      expect(identical(s.drawing, painted), isTrue, reason: "the box fitted");
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "the stroke");
      expect(tester.takeException(), isNull);
    });

    testWidgets("the eraser's rub-out: one step; cancelled as the tint is",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.eraser);
      s.c.vectorEraseWhole = false;
      var before = s.drawing;
      await s.escaped(from, to);
      s.untouched(before, "Escape");
      await s.later();
      await s.taken(from, to);
      s.settled("taken away");
      expect(s.drawing.shapes![0].erasures, hasLength(1),
          reason: "taken away: rubbed out as far as it went");
      expect(s.drawing.shapes, hasLength(2));
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      await s.later();
      await s.drag(from, to);
      s.settled("let go");
      expect(
          s.drawing.shapes![0].erasures.single.points.length, greaterThan(1));
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        "whole lines taken out, by the eraser or the pen's button: "
        "one step; Escape puts them back",
        semanticsEnabled: false, (tester) async {
      for (var button in [false, true]) {
        var s =
            await _open(tester, button ? VectorTool.pencil : VectorTool.eraser);
        s.c.vectorEraseWhole = true;
        if (button) s.c.setStylusButton(2, StylusAction.erase);
        var buttons = button ? kBackMouseButton : kPrimaryButton;
        var before = s.drawing;
        // From the big square to the small one.
        const a = Offset(150, 150), b = Offset(320, 150);
        await s.escaped(a, b, steps: 4, buttons: buttons);
        s.untouched(before, "Escape");
        await s.later();
        await s.taken(a, b, steps: 4, buttons: buttons);
        s.settled("taken away");
        expect(s.drawing.shapes, isEmpty,
            reason: "taken away: what it went over is out");
        s.c.undo();
        expect(identical(s.drawing, before), isTrue, reason: "one undo step");
        await s.later();
        await s.drag(a, a + const Offset(10, 0), buttons: buttons);
        s.settled("let go");
        expect(s.drawing.shapes, hasLength(1), reason: "the one pressed");
        s.c.undo();
        expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      }
      expect(tester.takeException(), isNull);
    });
  });

  group("the pen and pencil", () {
    testWidgets("the pen's point, its handles pulled: one step; cancelled",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.pen);
      var before = s.drawing;
      // Between the squares, on neither.
      const from = Offset(270, 150), to = Offset(300, 170);
      await s.escaped(from, to);
      s.untouched(before, "Escape");
      await s.later();
      await s.drag(from, to);
      s.settled("let go");
      var node = s.drawing.shapes!.last.paths.single.nodes.single;
      expect(s.drawing.shapes, hasLength(3), reason: "a shape of its own");
      expect(
          (Offset(node.outX, node.outY) - node.point).distance, greaterThan(10),
          reason: "its handles pulled out by the drag");
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");

      s.c.finishPenShape();
      await s.later();
      await s.taken(from, to);
      s.settled("taken away");
      expect(s.drawing.shapes, hasLength(3),
          reason: "taken away: the point and its handles kept");
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      expect(tester.takeException(), isNull);
    });

    testWidgets("a pencil stroke: one step; cancelled", semanticsEnabled: false,
        (tester) async {
      var s = await _open(tester, VectorTool.pencil);
      s.c.vectorPencilColour = const Color(0xFF00AA00);
      var before = s.drawing;
      const from = Offset(120, 130), to = Offset(180, 160);
      await s.escaped(from, to, steps: 8);
      s.untouched(before, "Escape");
      await s.later();
      await s.drag(from, to, steps: 8);
      s.settled("let go");
      expect(s.drawing.shapes, hasLength(3), reason: "a stroke of its own");
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      await s.later();
      await s.taken(from, to, steps: 8);
      s.settled("taken away");
      expect(s.drawing.shapes, hasLength(3),
          reason: "taken away: the stroke as far as it went");
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        "a pencil stroke into the filled shape picked joins it, let "
        "go or taken away",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.pencil);
      s.c.pickVectorShape(0);
      s.c.vectorPencilColour = const Color(0xFF3366CC);
      var before = s.drawing;
      // From inside it out past its right side.
      const from = Offset(170, 150), to = Offset(240, 150);
      await s.escaped(from, to, steps: 8);
      s.untouched(before, "Escape");
      for (var taken in [false, true]) {
        await s.later();
        if (taken) {
          await s.taken(from, to, steps: 8);
        } else {
          await s.drag(from, to, steps: 8);
        }
        s.settled(taken ? "taken away" : "let go");
        expect(s.drawing.shapes, hasLength(2),
            reason: "drawn into it, not a shape of its own");
        expect(groupExtent(s.drawing, 0)!.right, greaterThan(120),
            reason: "grown where drawn");
        s.c.undo();
        expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      }
      expect(tester.takeException(), isNull);
    });
  });

  /// placed is where [pick]'s point is on the canvas: the drawing is a unit
  /// a pixel at (100, 100).
  Offset placed(_Stage s, VectorPick pick) =>
      vectorNodeAt(s.drawing, pick)!.point + const Offset(100, 100);

  group("points and their box", () {
    // The big square's first point is its top-left corner, at (100, 100).
    const corner = VectorPick(0, 0, 0);

    testWidgets(
        "a point dragged: one step; Escape puts it back, taken away "
        "keeps it",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.select);
      s.c.pickVectorShape(0);
      var before = s.drawing;
      var from = placed(s, corner);
      await s.escaped(from, from + const Offset(20, 30));
      s.untouched(before, "Escape");
      expect(s.c.vectorPick, corner, reason: "the press picked it");

      await s.later();
      await s.drag(from, from + const Offset(20, 30));
      s.settled("let go");
      expect(placed(s, corner), from + const Offset(20, 30));
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");

      await s.later();
      await s.taken(from, from + const Offset(20, 30));
      s.settled("taken away");
      expect(placed(s, corner), from + const Offset(20, 30),
          reason: "taken away: as far as it went");
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      expect(tester.takeException(), isNull);
    });

    testWidgets("picked points dragged together: one step; cancelled",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.select);
      const other = VectorPick(0, 0, 1);
      s.c.pickVectorPoints({corner, other});
      var before = s.drawing;
      var from = placed(s, corner), was = placed(s, other);
      const by = Offset(0, 20);
      await s.escaped(from, from + by);
      s.untouched(before, "Escape");
      expect(s.c.vectorPicks, {corner, other}, reason: "still picked");

      await s.later();
      await s.drag(from, from + by);
      s.settled("let go");
      expect(placed(s, corner), from + by);
      expect(placed(s, other), was + by, reason: "both moved");
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");

      await s.later();
      await s.taken(from, from + by);
      s.settled("taken away");
      expect(placed(s, other), was + by, reason: "taken away: kept");
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      expect(tester.takeException(), isNull);
    });

    testWidgets("a box picks the points in it; cancelled, it picks nothing",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.select);
      var before = s.drawing;
      // From the gap between the squares, over the big one's top side.
      const from = Offset(240, 110), to = Offset(90, 90);
      for (var escape in [true, false]) {
        if (escape) {
          await s.escaped(from, to);
        } else {
          await s.taken(from, to);
        }
        s.untouched(before, escape ? "Escape" : "taken away");
        expect(s.c.vectorPicks, isEmpty, reason: "nothing picked");
        expect(s.c.vectorEditing, "v", reason: "still editing");
        await s.later();
      }
      await s.drag(from, to);
      s.settled("let go");
      expect(s.c.vectorPicks, {corner, const VectorPick(0, 0, 1)});
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        "a still click off the drawing ends the editing and selects what it "
        "lands on, unless it is cancelled",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.select, other: true);
      // On the drawing below.
      const off = Offset(150, 450);
      for (var escape in [true, false]) {
        var g = await tester.startGesture(s.at(off));
        await tester.pump();
        expect(s.view.gestureUnderWay, isTrue);
        if (escape) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump();
          await g.up();
        } else {
          await g.cancel();
        }
        await tester.pump();
        s.settled(escape ? "Escape" : "taken away");
        expect(s.c.vectorEditing, "v", reason: "cancelled: still editing");
        expect(s.c.selection, {"v"});
        await s.later();
      }
      await tester.tapAt(s.at(off));
      await tester.pump();
      s.settled("let go");
      expect(s.c.vectorEditing, isNull, reason: "the editing ends");
      expect(s.c.selection, {"w"}, reason: "what it landed on is selected");
      expect(tester.takeException(), isNull);
    });
  });

  group("the thickness and corner tools", () {
    const corner = VectorPick(0, 0, 0);

    testWidgets(
        "a point's thickness dragged: one step; Escape puts it back, taken "
        "away keeps it",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.scale);
      var before = s.drawing;
      var from = placed(s, corner);
      double width() => vectorNodeAt(s.drawing, corner)!.width;
      // Right along the top side: thicker.
      var to = from + const Offset(60, 0);
      await s.escaped(from, to);
      s.untouched(before, "Escape");
      expect(s.c.vectorPicks, {corner}, reason: "the press picked it");

      await s.later();
      await s.drag(from, to);
      s.settled("let go");
      expect(width(), greaterThan(1));
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");

      await s.later();
      await s.taken(from, to);
      s.settled("taken away");
      expect(width(), greaterThan(1), reason: "taken away: kept");
      s.c.undo();
      expect(identical(s.drawing, before), isTrue, reason: "one undo step");
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        "with the thickness tool, a still click off every point unpicks "
        "them, unless it is cancelled",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.scale);
      var before = s.drawing;
      s.c.pickVectorPoints({corner});
      // Inside the big square, far from its points.
      const off = Offset(150, 150);
      for (var escape in [true, false]) {
        var g = await tester.startGesture(s.at(off));
        await tester.pump();
        if (escape) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump();
          await g.up();
        } else {
          await g.cancel();
        }
        await tester.pump();
        s.untouched(before, escape ? "Escape" : "taken away");
        expect(s.c.vectorPicks, {corner}, reason: "cancelled: still picked");
        await s.later();
      }
      await tester.tapAt(s.at(off));
      await tester.pump();
      s.untouched(before, "let go");
      expect(s.c.vectorPicks, isEmpty, reason: "a still click unpicks");
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        "a corner rounded and dragged: one step; Escape takes it back, "
        "taken away keeps it",
        semanticsEnabled: false, (tester) async {
      for (var how in ["Escape", "taken away", "let go"]) {
        var s = await _open(tester, VectorTool.corner);
        s.c.vectorCornerSize = 10;
        var before = s.drawing;
        var from = placed(s, corner);
        // Out along the top side: a wider corner.
        var to = from + const Offset(30, 0);
        switch (how) {
          case "Escape":
            await s.escaped(from, to);
          case "taken away":
            await s.taken(from, to);
          default:
            await s.drag(from, to);
        }
        if (how == "Escape") {
          s.untouched(before, how);
          continue;
        }
        s.settled(how);
        expect(s.drawing.shapes![0].paths.single.nodes, hasLength(5),
            reason: "$how: rounded");
        expect(s.c.vectorCornerSize, closeTo(30, 1),
            reason: "$how: as dragged");
        s.c.undo();
        expect(identical(s.drawing, before), isTrue,
            reason: "$how: one undo step");
      }
      expect(tester.takeException(), isNull);
    });
  });

  group("bones", () {
    testWidgets(
        "a bone turned in Pose: one step; Escape puts it back, taken away "
        "keeps it",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.bones, bones: _arm);
      s.c.vectorBoneRig = false;
      var before = s.drawing;
      // The second bone's middle, turned down.
      const from = Offset(225, 150), to = Offset(225, 190);
      await s.escaped(from, to);
      s.untouched(before, "Escape");
      expect(s.c.vectorBonePicked, "b", reason: "the press picked it");

      for (var taken in [false, true]) {
        await s.later();
        if (taken) {
          await s.taken(from, to);
        } else {
          await s.drag(from, to);
        }
        var how = taken ? "taken away" : "let go";
        s.settled(how);
        expect(identical(s.drawing.pose, before.pose), isFalse,
            reason: "$how: turned");
        s.c.undo();
        expect(identical(s.drawing, before), isTrue,
            reason: "$how: one undo step");
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        "a joint dragged in Rig: one step; Escape puts it back, taken away "
        "keeps it",
        semanticsEnabled: false, (tester) async {
      var s = await _open(tester, VectorTool.bones, bones: _arm);
      var before = s.drawing;
      // The elbow, dragged down.
      const from = Offset(200, 150), to = Offset(200, 180);
      await s.escaped(from, to);
      s.untouched(before, "Escape");

      for (var taken in [false, true]) {
        await s.later();
        if (taken) {
          await s.taken(from, to);
        } else {
          await s.drag(from, to);
        }
        var how = taken ? "taken away" : "let go";
        s.settled(how);
        expect(s.drawing.bones[0].end.dy, closeTo(80, 0.6), reason: how);
        expect(s.c.vectorBonePending, isNull, reason: "$how: no chain");
        s.c.undo();
        expect(identical(s.drawing, before), isTrue,
            reason: "$how: one undo step");
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        "a still press let go in Rig on a joint starts a chain from it, and "
        "in Paint on a bone picks it; cancelled, it does neither",
        semanticsEnabled: false, (tester) async {
      for (var paint in [false, true]) {
        for (var how in ["Escape", "taken away", "let go"]) {
          var s = await _open(tester, VectorTool.bones, bones: _arm);
          if (paint) s.c.vectorBonePaint = true;
          var before = s.drawing;
          // The hand in Rig; the second bone's middle in Paint.
          var at = paint ? const Offset(225, 150) : const Offset(250, 150);
          await s.tapped(at, how);
          s.untouched(before, how);
          var made = how == "let go";
          if (paint) {
            expect(s.c.vectorBonePicked, made ? "b" : isNull,
                reason: "$how: ${made ? "picked" : "not picked"}");
          } else {
            expect(s.c.vectorBonePending, made ? isNotNull : isNull,
                reason: "$how: ${made ? "a chain" : "no chain"}");
          }
        }
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        "a still press in Paint off a bone dabs its weight when let go, and "
        "cancelled leaves nothing",
        semanticsEnabled: false, (tester) async {
      for (var how in ["Escape", "taken away", "let go"]) {
        var s = await _open(tester, VectorTool.bones, bones: _arm);
        s.c.vectorBonePaint = true;
        s.c.pickBone("b");
        var before = s.drawing;
        // Beside the big square's top left corner, well away from the bones.
        await s.tapped(const Offset(105, 105), how);
        if (how == "let go") {
          s.settled(how);
          expect(identical(s.drawing, before), isFalse, reason: "dabbed");
          s.c.undo();
          expect(identical(s.drawing, before), isTrue, reason: "one undo step");
        } else {
          s.untouched(before, how);
        }
      }
      expect(tester.takeException(), isNull);
    });
  });
}
