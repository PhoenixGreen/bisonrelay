import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart'
    show VectorTool;
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_tool_hint.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/canvas_app.dart';

// canvas_vector_quick_bar_test.dart is the pill and the row of tools and
// quick settings over a drawing being edited (on a pen display the settings
// panel is a reach away from the drawing), and Delete with the shapes tool,
// which takes every shape picked, not only the last.

VectorShape _square(double at, Color fill) =>
    VectorShape(fill: fill, stroke: const Color(0xFF111111), paths: [
      VectorPath([
        VectorNode(at, 0),
        VectorNode(at + 10, 0),
        VectorNode(at + 10, 10),
        VectorNode(at, 10)
      ], closed: true)
    ]);

CanvasController _editing() {
  var c = CanvasController(const CanvasDocument().addElement(VectorElement(
      const ElementBase(id: "v", width: 100, height: 100),
      viewBox: const Rect.fromLTWH(0, 0, 100, 100),
      shapes: [
        _square(0, const Color(0xFFFF0000)),
        _square(20, const Color(0xFF00FF00)),
        _square(40, const Color(0xFF0000FF)),
        _square(60, const Color(0xFFFFFF00)),
      ])));
  c.selectOnly("v");
  c.editVector("v");
  return c;
}

List<Color?> _fills(CanvasController c) => [
      for (var s in (c.document.elementById("v") as VectorElement).shapes!)
        s.fill
    ];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test("Delete takes every shape the shapes tool picked, and lets them go", () {
    var c = _editing();
    addTearDown(c.dispose);
    c.vectorTool = VectorTool.selectShapes;
    c.pickVectorItems({(shape: 0, part: 0), (shape: 2, part: 0)});
    expect(c.deleteVectorPoint(), isTrue);
    expect(_fills(c), [const Color(0xFF00FF00), const Color(0xFFFFFF00)],
        reason: "the two picked, gone");
    expect(c.vectorItems, isEmpty, reason: "nothing left looking picked");
    expect(c.vectorShape, -1);
    expect(c.deleteVectorPoint(), isFalse,
        reason: "nothing picked, nothing taken");
    expect(_fills(c).length, 2);
  });

  testWidgets("the bar's tools, the pencil's size, and Delete", (tester) async {
    var c = _editing();
    addTearDown(c.dispose);
    await tester
        .pumpWidget(canvasApp(Center(child: VectorToolHint(controller: c))));
    expect(find.byKey(const ValueKey("vectorQuickBar")), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey("vectorQuickTool-pencil")));
    await tester.pump();
    expect(c.vectorTool, VectorTool.pencil);
    var size = c.vectorBrush.size;
    await tester.tap(find.byKey(const ValueKey("vectorQuickPencilSize-up")));
    await tester.pump();
    expect(c.vectorBrush.size, greaterThan(size));
    await tester.tap(find.byKey(const ValueKey("vectorQuickPencilFill")));
    await tester.pump();
    expect(c.vectorBrush.fill || c.vectorBrush.line, isTrue,
        reason: "never neither");

    // Points, with nothing picked: Delete waits.
    await tester.tap(find.byKey(const ValueKey("vectorQuickTool-select")));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey("vectorQuickDelete")));
    await tester.tap(find.byKey(const ValueKey("vectorQuickDelete")));
    await tester.pump();
    expect(_fills(c).length, 4);
    // A shape picked: its line's width stepped, then Delete takes it.
    c.pickVectorShape(1);
    await tester.pump();
    var width =
        (c.document.elementById("v") as VectorElement).shapes![1].strokeWidth;
    await tester.ensureVisible(
        find.byKey(const ValueKey("vectorQuickShapeOwnWidth-up")));
    await tester.tap(find.byKey(const ValueKey("vectorQuickShapeOwnWidth-up")));
    await tester.pump();
    expect(
        (c.document.elementById("v") as VectorElement).shapes![1].strokeWidth,
        greaterThan(width));
    await tester.ensureVisible(find.byKey(const ValueKey("vectorQuickDelete")));
    await tester.tap(find.byKey(const ValueKey("vectorQuickDelete")));
    await tester.pump();
    expect(_fills(c), [
      const Color(0xFFFF0000),
      const Color(0xFF0000FF),
      const Color(0xFFFFFF00)
    ]);

    // The eraser's size.
    await tester.tap(find.byKey(const ValueKey("vectorQuickTool-eraser")));
    await tester.pump();
    var erase = c.vectorEraseSize;
    await tester.tap(find.byKey(const ValueKey("vectorQuickEraseSize-up")));
    await tester.pump();
    expect(c.vectorEraseSize, greaterThan(erase));

    // Done with the drawing: no bar.
    c.editVector(null);
    await tester.pump();
    expect(find.byKey(const ValueKey("vectorQuickBar")), findsNothing);
    expect(find.byKey(const ValueKey("vectorToolHint")), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the bar fits a narrow window and larger text, scrolling",
      (tester) async {
    var c = _editing();
    addTearDown(c.dispose);
    c.vectorTool = VectorTool.pencil;
    for (var scale in [1.0, 1.4]) {
      await tester.pumpWidget(canvasApp(MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Center(
              child: SizedBox(
                  width: 380, child: VectorToolHint(controller: c))))));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: "text x$scale");
    }
  });

  testWidgets(
      "the pill over a drawing being edited is one bar: the tools, the "
      "tool's line, then Done", (tester) async {
    var c = CanvasController(const CanvasDocument().addElement(VectorElement(
        const ElementBase(id: "v", width: 100, height: 100),
        viewBox: const Rect.fromLTWH(0, 0, 100, 100),
        shapes: const [])));
    addTearDown(c.dispose);
    await tester
        .pumpWidget(canvasApp(Center(child: VectorToolHint(controller: c))));
    expect(find.byKey(const ValueKey("vectorToolHint")), findsNothing,
        reason: "nothing being edited");

    c.selectOnly("v");
    c.editVector("v");
    c.vectorTool = VectorTool.pen;
    await tester.pumpAndSettle();
    expect(find.text(vectorToolLine(VectorTool.pen)), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey("vectorToolHint")),
            matching: find.byKey(const ValueKey("vectorQuickTool-select"))),
        findsOneWidget,
        reason: "the tools are in the same bar");
    await tester.tap(find.byKey(const ValueKey("vectorQuickTool-select")));
    await tester.pumpAndSettle();
    expect(c.vectorTool, VectorTool.select);
    expect(find.text("Done · Esc"), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey("vectorToolDone")));
    await tester.pumpAndSettle();
    expect(c.vectorEditing, isNull);
    expect(find.byKey(const ValueKey("vectorToolHint")), findsNothing);
  });
}
