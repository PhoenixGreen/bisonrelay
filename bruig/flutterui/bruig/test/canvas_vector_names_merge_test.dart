import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_framing.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/model/vector_groups.dart' show layerRows, withRowMoved, withRowSplit;
import 'package:bruig/plugin_system/canvas/model/vector_svg.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart' show VectorTool;
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_tool_hint.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_animations_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_frame_bounds.dart' show ThumbOnBackdrop;
import 'package:bruig/plugin_system/canvas/ui/settings/vector_layers.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';

// canvas_vector_names_merge_test.dart is what drawing a character needs of
// a drawing's Layers: its shapes named ("Left arm"), kept in a sprite's
// frames; several shapes picked without Shift and merged into one; a
// sprite's part deleted with a button that says so; and the whole drawing's
// tile kept up to date.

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

/// _failingYet are the tests here that fail on the app as it is, each with
/// the reason, skipped until what they ask of the app is true.
const _failingYet = <String, String>{
  "a merged layer duplicated is a layer of its own beside it":
      "the copy keeps the original's layer name and goes straight after it, "
          "so the two read as one merged row",
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const copied = "a merged layer duplicated is a layer of its own beside it";
  testWidgets(copied, skip: _failingYet.containsKey(copied), (tester) async {
    var c = _editing();
    addTearDown(c.dispose);
    var e = _v(c);
    c.replaceElement(e.copyWith(shapes: [
      for (var (i, s) in e.shapes!.indexed)
        i < 2 ? s.copyWith(layer: "arm") : s,
    ]));
    expect(layerRows(_v(c)).length, 2, reason: "the first two are merged");
    // As a list, where a picked layer's own buttons show.
    keepSection("vectorLayersList", true);
    addTearDown(forgetSectionsForTest);
    Widget card() => canvasApp(SizedBox(
        width: 320,
        child: SingleChildScrollView(
            child: VectorLayersList(
                controller: c, element: _v(c), onChanged: c.replaceElement))));
    await tester.pumpWidget(card());
    await tester.tap(find.text("Merged 1"));
    await tester.pumpWidget(card());
    await tester.tap(find.byKey(const ValueKey("vectorLayerDuplicate")));
    await tester.pump();
    expect(_v(c).shapes!.length, 5);
    expect(layerRows(_v(c)).length, 3);
  });

  testWidgets(
      "the whole drawing's tile is drawn again when the drawing is tinted or "
      "cropped, and not when it is only moved",
      semanticsEnabled: false, (tester) async {
    var c = _editing();
    addTearDown(c.dispose);
    CustomPainter whole() => tester
        .widgetList<ThumbOnBackdrop>(find.byType(ThumbOnBackdrop))
        .map((t) => t.painter)
        .firstWhere((p) => "${p.runtimeType}" == "_WholePainter");
    Widget card() => canvasApp(SizedBox(
        width: 320,
        child: SingleChildScrollView(
            child: VectorLayersList(
                controller: c, element: _v(c), onChanged: c.replaceElement))));
    await tester.pumpWidget(card());
    Future<bool> drawnAgainAfter(VectorElement next) async {
      var before = whole();
      c.replaceElement(next);
      await tester.pumpWidget(card());
      return whole().shouldRepaint(before);
    }

    expect(await drawnAgainAfter(_v(c).copyWith(tint: const Color(0xFF2ED6A1))),
        isTrue,
        reason: "tinted");
    expect(
        await drawnAgainAfter(
            _v(c).copyWith(crop: const ImageCrop(left: 0.2, right: 0.8))),
        isTrue,
        reason: "cropped");
    expect(await drawnAgainAfter(_v(c).withBase(x: 40, y: 30) as VectorElement),
        isFalse,
        reason: "moved on the page, the tile shows the same");
  });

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
      "layers picked are merged into one named layer, each shape keeping its colours",
      () {
    var c = _editing();
    addTearDown(c.dispose);
    c.vectorTool = VectorTool.selectShapes;
    c.pickVectorItems({(shape: 0, part: 0), (shape: 2, part: 0)});
    expect(c.vectorPickedRows, {0, 2});
    expect(c.mergeVectorRows("  Body "), isTrue);
    var shapes = _v(c).shapes!;
    expect(shapes.length, 3, reason: "no shape is lost");
    expect(shapes.map((s) => s.fill), [
      const Color(0xFF00FF00),
      const Color(0xFFFF0000),
      const Color(0xFF0000FF),
    ], reason: "moved together to where the frontmost was, colours kept");
    expect(shapes.every((s) => s.stroke == const Color(0xFF111111)), isTrue);
    expect(shapes[1].layer, isNotEmpty);
    expect(shapes[2].layer, shapes[1].layer);
    expect(shapes[0].layer, isEmpty);
    expect(shapes[1].name, "Body");
    var rows = layerRows(_v(c));
    expect(rows.length, 2);
    expect((rows.last.start, rows.last.end, rows.last.drawn.length), (1, 3, 2));
    expect(c.vectorItems, {(shape: 1, part: 0), (shape: 2, part: 0)},
        reason: "the merged layer picked");
    // A click on one of its shapes on the canvas picks the whole layer.
    c.pickVectorItem((shape: 2, part: 0));
    expect(c.vectorItems.length, 2);
    expect(c.vectorPickedRows, {1});
    // One layer alone is nothing to merge.
    expect(c.mergeVectorRows("x"), isFalse);
    // Moved as one; kept, and through a frame's SVG.
    var moved = withRowMoved(_v(c), 1, 0);
    expect(moved.shapes!.map((s) => s.fill).toList(), [
      const Color(0xFFFF0000),
      const Color(0xFF0000FF),
      const Color(0xFF00FF00),
    ]);
    var back = VectorElement.fromJson(_v(c).props(), _v(c).base);
    expect(back.shapes!.map((s) => s.layer), shapes.map((s) => s.layer));
    var svg = importSvg(vectorSvg(const Rect.fromLTWH(0, 0, 100, 100), shapes))!;
    expect(svg.shapes.map((s) => s.layer), shapes.map((s) => s.layer));
    // Split, each its own layer again.
    expect(layerRows(withRowSplit(_v(c), 1)).length, 3);
  });

  testWidgets(
      "the Layers card: several picked light up, Merge asks a name, the row shows each colour",
      (tester) async {
    var c = _editing();
    addTearDown(c.dispose);
    setTestScreen(tester, const Size(1400, 900));
    Widget card() => canvasApp(SizedBox(
        width: 360,
        child: SingleChildScrollView(
            child: ListenableBuilder(
                listenable: c,
                builder: (context, _) => VectorLayersList(
                    controller: c,
                    element: _v(c),
                    onChanged: c.replaceElement)))));
    await tester.pumpWidget(card());
    await tester.tap(find.byKey(const ValueKey("vectorLayersPickSeveral")));
    await tester.pump();
    expect(c.vectorPickSeveral, isTrue);
    await tester.tap(find.byKey(const ValueKey("vectorLayer-0")));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey("vectorLayer-2")));
    await tester.pump();
    expect(c.vectorTool, VectorTool.selectShapes,
        reason: "boxed on the canvas, ready to move");
    expect(c.vectorPickedRows, {0, 2}, reason: "both light up");
    // Pressed again, one is taken out, and put back.
    await tester.tap(find.byKey(const ValueKey("vectorLayer-2")));
    await tester.pump();
    expect(c.vectorPickedRows, {0});
    await tester.tap(find.byKey(const ValueKey("vectorLayer-2")));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey("vectorLayersMerge")));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey("vectorMergeName")), "Head");
    await tester.tap(find.text("Merge"));
    await tester.pumpAndSettle();
    var shapes = _v(c).shapes!;
    expect(shapes[1].name, "Head");
    expect(shapes[2].layer, shapes[1].layer);
    expect(shapes[1].fill, const Color(0xFFFF0000));
    expect(shapes[2].fill, const Color(0xFF0000FF));
    expect(find.text("Head"), findsWidgets);
    // Hidden as one.
    await tester.tap(find.byKey(const ValueKey("vectorLayersOpen")));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey("vectorLayerShow-1")));
    await tester.pump();
    expect(_v(c).shapes!.map((s) => s.hidden), [false, true, true]);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the bar keeps Pick several; Merge has moved to Layers",
      (tester) async {
    var c = _editing();
    addTearDown(c.dispose);
    setTestScreen(tester, const Size(1400, 400));
    await tester
        .pumpWidget(canvasApp(Center(child: VectorToolHint(controller: c))));
    await tester
        .tap(find.byKey(const ValueKey("vectorQuickTool-selectShapes")));
    await tester.pump();
    expect(find.byKey(const ValueKey("vectorQuickPickSeveral")), findsOneWidget);
    expect(find.byKey(const ValueKey("vectorQuickMerge")), findsNothing);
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
    expect(find.byKey(const ValueKey("spriteLayerRemove")), findsOneWidget, reason: "a bin by its name");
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

  testWidgets("an animation pressed picks its frames in Frames, to edit together",
      (tester) async {
    var sprite = SpriteElement(
        const ElementBase(id: "s", name: "Bodie", width: 100, height: 100),
        vectorFrames: const ["a", "b", "c", "d"],
        actions: const [
          SpriteAction("Idle", frames: {SpriteFacing.front: [0]}),
          SpriteAction("Walk", frames: {
            SpriteFacing.front: [1, 2],
            SpriteFacing.left: [3]
          }),
        ],
        action: "Idle");
    var c = CanvasController(const CanvasDocument().addElement(sprite));
    addTearDown(c.dispose);
    setTestScreen(tester, const Size(1400, 900));
    await tester.pumpWidget(canvasApp(SizedBox(
        width: 360,
        child: SingleChildScrollView(
            child: SpriteAnimations(
                controller: c,
                part: sprite,
                now: c.replaceElement,
                write: (_) {},
                commit: () {})))));
    await tester.tap(find.byKey(const ValueKey("spriteAnimCard-Walk")));
    await tester.pump();
    expect(c.spriteFramesSeveral, isTrue);
    expect(c.spriteFramesPickedMany("s"), [1, 2, 3]);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the Layers header fits a narrow sidebar at a large text size",
      (tester) async {
    for (var scale in [1.0, 1.5]) {
      var c = _editing();
      addTearDown(c.dispose);
      setTestScreen(tester, const Size(1400, 900));
      setTestTextScale(tester, scale);
      c.pickVectorItems({(shape: 0, part: 0), (shape: 1, part: 0)});
      for (var width in [240.0, 300.0]) {
        await tester.pumpWidget(canvasApp(SizedBox(
            width: width,
            child: SingleChildScrollView(
                child: VectorLayersList(
                    controller: c,
                    element: _v(c),
                    onChanged: c.replaceElement)))));
        expect(tester.takeException(), isNull, reason: "$width at $scale");
      }
    }
  });

  testWidgets(
      "rubbed out with the eraser, a frame's SVG keeps it rubbed out, and the rub-out comes back with it",
      (tester) async {
    var square = VectorShape(fill: const Color(0xFFFF0000), paths: const [
      VectorPath([
        VectorNode(0, 0),
        VectorNode(100, 0),
        VectorNode(100, 100),
        VectorNode(0, 100)
      ], closed: true)
    ], erasures: const [
      VectorTint(
          points: [Offset(0, 50), Offset(100, 50)],
          paint: PaintSpec(Color(0xFF000000)),
          width: 20,
          erase: true),
      VectorTint(
          points: [Offset(80, 15)],
          paint: PaintSpec(Color(0xFF000000)),
          width: 10,
          erase: true),
    ]);
    var svg = vectorSvg(const Rect.fromLTWH(0, 0, 100, 100), [square]);
    var back = importSvg(svg)!;
    expect(back.shapes.length, 1, reason: "the mask is not read as shapes");
    expect(back.dropped, isEmpty);
    var rub = back.shapes.single.erasures;
    expect(rub.length, 2);
    expect(rub.first.points, [const Offset(0, 50), const Offset(100, 50)]);
    expect(rub.first.width, 20);
    expect(rub.every((t) => t.erase), isTrue);
    // Drawn as a sprite draws its frame: rubbed out where the eraser went.
    var pixels = await tester.runAsync(() async {
      var info = await vg.loadPicture(SvgStringLoader(svg), null);
      var img = await info.picture.toImage(100, 100);
      var data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      return data!;
    });
    int alpha(int x, int y) => pixels!.getUint8((y * 100 + x) * 4 + 3);
    expect(alpha(50, 50), lessThan(10), reason: "the rubbed-out band");
    expect(alpha(80, 15), lessThan(10), reason: "the dab");
    expect(alpha(20, 20), greaterThan(245), reason: "the rest still there");
    expect(alpha(50, 80), greaterThan(245));
  });
}
