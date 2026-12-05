import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/model/vector_svg.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart'
    show VectorTool;
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_tool_hint.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/vector_layers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';

// canvas_vector_names_merge_test.dart is the owner's 2026-12-05 asks for drawing a
// character: a drawing's shapes named in its Layers ("Left arm"), kept in a
// sprite's frames; several shapes picked without Shift and merged into one;
// and a sprite's part deleted with a button that says so.

VectorShape _square(double at, Color fill, {String name = ""}) => VectorShape(
        fill: fill,
        stroke: const Color(0xFF111111),
        name: name,
        paths: [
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
      ])));
  c.selectOnly("v");
  c.editVector("v");
  return c;
}

VectorElement _v(CanvasController c) =>
    c.document.elementById("v") as VectorElement;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test("a shape's name is kept, and through a saved frame's SVG", () {
    var s = _square(0, const Color(0xFFFF0000), name: "Left \"arm\" & <hand>");
    expect(VectorShape.fromJson(s.toJson())!.name, s.name);
    var svg = vectorSvg(const Rect.fromLTWH(0, 0, 100, 100),
        [s, _square(20, const Color(0xFF00FF00))]);
    var back = importSvg(svg)!.shapes;
    expect(back.first.name, s.name);
    expect(back.last.name, isEmpty);
  });

  test(
      "shapes picked are merged into one, in the first one's place and colours",
      () {
    var c = _editing();
    addTearDown(c.dispose);
    c.vectorTool = VectorTool.selectShapes;
    c.pickVectorItems({(shape: 0, part: 0), (shape: 2, part: 0)});
    expect(c.mergeVectorItems(), isTrue);
    var shapes = _v(c).shapes!;
    expect(shapes.length, 2);
    expect(shapes.first.paths.length, 2, reason: "both outlines in one shape");
    expect(shapes.first.fill, const Color(0xFFFF0000));
    expect(shapes.last.fill, const Color(0xFF00FF00),
        reason: "the one not picked stays");
    expect(c.vectorItems.length, 1, reason: "the merged shape picked");
    c.pickVectorItems({(shape: 0, part: 0)});
    expect(c.mergeVectorItems(), isFalse,
        reason: "one alone is nothing to merge");
  });

  testWidgets("the bar: pick several, then merge", (tester) async {
    var c = _editing();
    addTearDown(c.dispose);
    setTestScreen(tester, const Size(1400, 400));
    await tester
        .pumpWidget(canvasApp(Center(child: VectorToolHint(controller: c))));
    await tester
        .tap(find.byKey(const ValueKey("vectorQuickTool-selectShapes")));
    await tester.pump();
    await tester
        .ensureVisible(find.byKey(const ValueKey("vectorQuickPickSeveral")));
    await tester.tap(find.byKey(const ValueKey("vectorQuickPickSeveral")));
    await tester.pump();
    expect(c.vectorPickSeveral, isTrue);
    c.pickVectorItem((shape: 1, part: 0), toggle: true);
    c.pickVectorItem((shape: 2, part: 0), toggle: true);
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey("vectorQuickMerge")));
    await tester.tap(find.byKey(const ValueKey("vectorQuickMerge")));
    await tester.pump();
    expect(_v(c).shapes!.length, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets("a layer named in the Layers card shows by its name",
      (tester) async {
    var c = _editing();
    addTearDown(c.dispose);
    c.pickVectorShape(1);
    Widget card() => canvasApp(SizedBox(
        width: 320,
        child: SingleChildScrollView(
            child: VectorLayersList(
                controller: c, element: _v(c), onChanged: c.replaceElement))));
    await tester.pumpWidget(card());
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey("vectorLayerName-1")),
            matching: find.byType(EditableText)),
        "Left arm");
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(_v(c).shapes![1].name, "Left arm");
    await tester.pumpWidget(card());
    expect(find.text("Left arm"), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets("a part is deleted by a button that says so, asking first",
      (tester) async {
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);
    var body = SpriteElement(
        const ElementBase(id: "b", name: "Bodie", width: 100, height: 120),
        sheet: "x",
        sheetW: 40,
        sheetH: 10,
        columns: 4,
        actions: const [
          SpriteAction("idle", frames: {
            SpriteFacing.front: [0]
          })
        ],
        action: "idle",
        layers: [
          const SpriteElement(ElementBase(id: "h", name: "Head"),
              sheet: "y",
              sheetW: 10,
              sheetH: 10,
              columns: 1,
              actions: [
                SpriteAction("idle", frames: {
                  SpriteFacing.front: [0]
                })
              ]),
        ]);
    var c = CanvasController(CanvasDocument(frames: 96).addElement(body));
    addTearDown(c.dispose);
    c.selectOnly("b");
    c.showSpriteLayer("b", "h");
    setTestScreen(tester, const Size(900, 5000));
    await tester
        .pumpWidget(canvasApp(SizedBox(width: 420, child: designSidebar(c))));
    await tester.pumpAndSettle();
    expect(find.text("Delete the Head part"), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey("spriteLayerRemove")));
    await tester.tap(find.byKey(const ValueKey("spriteLayerRemove")));
    await tester.pumpAndSettle();
    expect(find.text("Delete Head?"), findsOneWidget,
        reason: "it has a frame: asked first");
    await tester.tap(find.text("Delete"));
    await tester.pumpAndSettle();
    expect((c.document.elementById("b") as SpriteElement).layers, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
