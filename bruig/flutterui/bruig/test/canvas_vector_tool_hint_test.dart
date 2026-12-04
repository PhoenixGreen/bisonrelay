import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'support/canvas_app.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_tool_hint.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// The pill over the canvas while a drawing is edited: the tool in hand, and
// the way back to the points tool or out of the drawing.

void main() {
  testWidgets("one bar: the tools, the tool's line, then Done", (tester) async {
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
    // The tools are in the same bar (the owner: one bar, not two).
    expect(
        find.descendant(
            of: find.byKey(const ValueKey("vectorToolHint")),
            matching: find.byKey(const ValueKey("vectorQuickTool-select"))),
        findsOneWidget);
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
