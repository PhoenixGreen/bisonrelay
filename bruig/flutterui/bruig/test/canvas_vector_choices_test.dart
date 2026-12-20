import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_connect.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/storage/font_files.dart';
import 'package:bruig/plugin_system/canvas/storage/saved_preset_store.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'support/element_samples.dart';

// canvas_vector_choices_test.dart is what a drawing's choices carry with
// them: each tool its own short name, place on the shelf and whether it is a
// brush; each kind of dash, line end and corner its name; the weights type
// is offered in; a repeat's and a data bind's fields kept through a change;
// which shapes a fill colour reaches with none picked; the tint brush
// measured as every other brush is on a drawing drawn squashed; a type
// setting dragged on the text picked kept as one undo step; and the
// pencil's saved brushes asked for once.

VectorPath _run(List<Offset> points, {bool closed = false}) =>
    VectorPath([for (var p in points) VectorNode(p.dx, p.dy)], closed: closed);

void main() {
  test("every tool has a short name, the shelf holds each once, in order", () {
    for (var t in VectorTool.values) {
      expect(t.short, isNotEmpty, reason: t.name);
    }
    expect(VectorTool.values.first, VectorTool.select);
    expect(VectorTool.values.map((t) => t.short).toSet(),
        hasLength(VectorTool.values.length));
  });

  test("the brushes are the tint, shadow, highlight, pencil and eraser", () {
    expect({
      for (var t in VectorTool.values)
        if (t.isBrush) t
    }, {
      VectorTool.tint,
      VectorTool.shadow,
      VectorTool.highlight,
      VectorTool.pencil,
      VectorTool.eraser,
    });
    expect({
      for (var t in VectorTool.values)
        if (t.paintsTint) t
    }, {
      VectorTool.tint,
      VectorTool.shadow,
      VectorTool.highlight
    });
  });

  test("each kind of dash is known again from the dash it makes", () {
    for (var width in [0.5, 1.0, 4.0, 30.0]) {
      var line = VectorShape(paths: [
        _run(const [Offset(0, 0), Offset(100, 0)])
      ], stroke: const Color(0xFF000000), strokeWidth: width);
      for (var k in DashKind.values) {
        expect(DashKind.of(k.on(line)), k, reason: "$k at width $width");
      }
    }
    var dotted = DashKind.dotted.on(const VectorShape(paths: []));
    expect(dotted.cap, StrokeCap.round, reason: "dots are round");
  });

  test("line ends and corners are named as the panel names them", () {
    expect(
        [for (var c in StrokeCap.values) c.label], ["Flat", "Round", "Square"]);
    expect(
        [for (var j in StrokeJoin.values) j.label], ["Sharp", "Round", "Cut"]);
  });

  test("every weight offered is drawn as its own weight", () {
    expect([for (var (w, _) in fontWeights) w],
        [for (var i = 1; i <= 9; i++) i * 100]);
    for (var (w, _) in fontWeights) {
      expect(fontWeightOf(w), FontWeight.values[w ~/ 100 - 1]);
    }
    expect(fontWeightOf(450), FontWeight.w400, reason: "the hundred below");
    expect(fontWeightOf(-5), FontWeight.w100);
    expect(fontWeightOf(5000), FontWeight.w900);
    expect(
        fontWeightsAmong({800, 400}), [(400, "Regular"), (800, "Extra bold")]);
  });

  test("a repeat and a data bind keep every other field through a change", () {
    const r = VectorRepeat(
        count: 4,
        columns: 2,
        step: Offset(3, 4),
        rowStep: 5,
        colours: [Color(0xFFFF0000)],
        each: 6);
    expect(r.copyWith(rowStep: 9).toJson(), {...r.toJson(), "row": 9.0});
    expect(r.copyWith(clearEach: true).each, isNull);
    const b =
        VectorBind(sheet: "s", cell: "B2", max: 50, vertical: true, value: 20);
    expect(b.copyWith(cell: "C3").toJson(), {...b.toJson(), "cell": "C3"});
  });

  test("a text set in another's type keeps its own words and place", () {
    var mine = const VectorText(
        text: "Hi",
        origin: Offset(1, 2),
        fromFirst: Offset(3, 4),
        signature: 7);
    const type = VectorText(
        text: "other",
        family: "Oswald",
        weight: 700,
        italic: true,
        size: 30,
        spacing: 0.2,
        leading: 1.5,
        align: VectorTextAlign.right,
        signature: 99);
    var set = mine.withTypeOf(type, size: 12);
    expect(set.toJson(), {
      ...type.toJson(),
      "t": "Hi",
      "size": 12.0,
      "at": [1.0, 2.0],
      "from": [3.0, 4.0],
      "sig": 7,
    });
  });

  test("a fill reaches closed shapes and words, not open lines or connectors",
      () {
    var open = VectorShape(paths: [
      _run(const [Offset(0, 0), Offset(10, 0)])
    ]);
    var closed = VectorShape(paths: [
      _run(const [Offset(0, 0), Offset(10, 0), Offset(5, 5)], closed: true)
    ]);
    expect(open.holdsFill, isFalse);
    expect(closed.holdsFill, isTrue);
    expect(open.copyWith(text: const VectorText(text: "a")).holdsFill, isTrue);
    expect(
        const VectorShape(paths: [], label: VectorLabel(text: "a")).holdsFill,
        isTrue,
        reason: "words alone are coloured by the fill");
    expect(
        closed
            .copyWith(
                connect: const VectorConnect(from: "a", to: "b"),
                label: const VectorLabel(text: "a"))
            .holdsFill,
        isFalse,
        reason: "a connector is a line");
  });

  testWidgets("a type setting dragged on the text picked is one undo step",
      semanticsEnabled: false, (tester) async {
    addTearDown(FontFiles.forgetForTest);
    // The faces it is set in, read first: a face read under the test's
    // clock never arrives.
    for (var italic in [false, true]) {
      await tester
          .runAsync(() => FontFiles.instance.load("Inter", 700, italic));
    }
    var e = fullDrawing(const CanvasDocument());
    var c = CanvasController(const CanvasDocument().addElement(e));
    addTearDown(c.dispose);
    c.selectOnly(e.id);
    c.editVector(e.id);
    c.vectorTool = VectorTool.text;
    c.pickVectorShape(2);
    VectorText text() =>
        (c.document.elementById(e.id) as VectorElement).shapes![2].liveText!;
    var was = text();
    var style = c.typedText!;
    for (var size in [30.0, 34.0, 38.0]) {
      c.setVectorTextStyle(style.copyWith(size: size), live: true);
    }
    c.endVectorTextStyle();
    expect(text().size, isNot(was.size));
    expect(c.canUndo, isTrue);
    c.undo();
    expect(text().toJson(), was.toJson(), reason: "one undo puts it back");
    expect(c.canUndo, isFalse, reason: "the drag was one step");
    c.setVectorTextStyle(style.copyWith(italic: false));
    expect(text().italic, isFalse);
    c.undo();
    expect(text().italic, isTrue, reason: "a press is a step of its own");
    expect(c.canUndo, isFalse);
  });

  testWidgets(
      "the tint brush is as wide on a drawing drawn squashed as the other "
      "brushes", (tester) async {
    // 200 by 100 units stretched into 400 by 50: twice as wide, half as
    // tall, so a unit across is not a unit down.
    var e = VectorElement(
        const ElementBase(id: "v", x: 100, y: 100, width: 400, height: 50),
        viewBox: const Rect.fromLTWH(0, 0, 200, 100),
        fit: VectorFit.stretch,
        shapes: [
          VectorShape(paths: [
            _run(const [
              Offset(0, 0),
              Offset(200, 0),
              Offset(200, 100),
              Offset(0, 100)
            ], closed: true)
          ], fill: const Color(0xFFFF0000)),
        ]);
    var c = CanvasController(const CanvasDocument().addElement(e));
    addTearDown(c.dispose);
    const viewport = Size(1200, 900);
    setTestScreen(tester, viewport);
    var key = GlobalKey<CanvasStageState>();
    await tester.pumpWidget(canvasApp(SizedBox(
        width: viewport.width,
        height: viewport.height,
        child: CanvasStage(key: key, controller: c))));
    await tester.pump();
    c.selectOnly("v");
    c.editVector("v");
    c.vectorTool = VectorTool.tint;
    c.vectorTint = const PaintSpec(Color(0xFF00FF00));
    c.vectorBrushSize = 30;
    await tester.pump(const Duration(milliseconds: 450));
    var page = key.currentState!.pageRect;
    var scale = page.width / c.document.size.size.width;
    Offset at(Offset p) => page.topLeft + p * scale;
    await tester.dragFrom(at(const Offset(200, 125)), Offset(100 * scale, 0));
    await tester.pump(const Duration(milliseconds: 450));
    var now = c.document.elementById("v") as VectorElement;
    var tint = now.shapes!.single.tints.single;
    expect(
        tint.width, closeTo(30 / scale * c.vectorSpaceOf(now).unitsPer, 1e-6));
    expect(tester.takeException(), isNull);
  });

  testWidgets("the pencil's settings ask for the saved brushes once",
      semanticsEnabled: false, (tester) async {
    var store = SavedPresetStore.brushes;
    var e = VectorElement(const ElementBase(id: "v", width: 100, height: 100),
        viewBox: const Rect.fromLTWH(0, 0, 100, 100),
        shapes: [
          VectorShape(paths: [
            _run(const [Offset(10, 10), Offset(90, 90)])
          ], stroke: const Color(0xFF000000)),
        ]);
    var c = CanvasController(const CanvasDocument().addElement(e));
    addTearDown(c.dispose);
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);
    setTestScreen(tester, const Size(1400, 1200));
    c.selectOnly("v");
    c.editVector("v");
    c.vectorTool = VectorTool.pencil;
    await tester.pumpWidget(canvasApp(designSidebar(c)));
    await tester.pump();
    expect(find.byKey(const ValueKey("vectorBrush")), findsOneWidget);
    var asked = store.loadsAsked;
    for (var i = 0; i < 3; i++) {
      c.vectorBrushSize = 10.0 + i;
      await tester.pump();
    }
    expect(store.loadsAsked, asked, reason: "built again, not asked again");
    expect(tester.takeException(), isNull);
  });
}
