import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/components/color_picker.dart';
import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/model/vector_drawn.dart';
import 'package:bruig/plugin_system/canvas/model/vector_shapes.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/generators.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/colour_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';

import 'support/canvas_app.dart';

// canvas_colour_panel_test.dart is the Design sidebar's Colour section: the
// selected element's colours as a pair of swatches, the picker for the one
// in front, None, Swap, and the eyedropper that takes a colour off the
// canvas.

VectorElement drawing() => VectorElement(
        const ElementBase(id: "v", x: 100, y: 100, width: 200, height: 100),
        viewBox: const Rect.fromLTWH(0, 0, 200, 100),
        shapes: [
          shapeOf(VectorShapeKind.box, const Rect.fromLTWH(0, 0, 100, 100),
              fill: const Color(0xFFE53935), stroke: const Color(0xFF1E88E5)),
          shapeOf(VectorShapeKind.box, const Rect.fromLTWH(100, 0, 100, 100),
              fill: const Color(0xFF43A047)),
        ]);

Widget host(CanvasController c, {bool stage = false}) =>
    canvasApp(Row(children: [
      SizedBox(
          width: 320,
          child: SingleChildScrollView(child: ColourPanel(controller: c))),
      if (stage)
        Expanded(
            child: CanvasStage(key: const ValueKey("stage"), controller: c))
    ]));

void main() {
  // What the controls do, not where they are folded: every section open.
  setUpAll(() => CanvasSection.openAll = true);
  tearDownAll(() => CanvasSection.openAll = false);
  test("each element's colours: a drawing's shape, a shape, none", () {
    var c = CanvasController(const CanvasDocument().addElement(drawing()));
    addTearDown(c.dispose);
    c.selectOnly("v");
    VectorElement v() => c.document.elementById("v") as VectorElement;
    var slots = colourSlotsFor(c);
    expect([for (var s in slots) s.label], ["Fill", "Line"]);
    // No shape picked: every shape takes it.
    slots.first.setColour(const Color(0xFF000000), transient: false);
    expect(v().shapes!.every((s) => s.fill == const Color(0xFF000000)), isTrue);
    c.undo();
    // A shape picked: that one alone.
    c.editVector("v");
    c.pickVectorShape(1);
    colourSlotsFor(c)
        .first
        .setColour(const Color(0xFF000000), transient: false);
    expect(v().shapes![1].fill, const Color(0xFF000000));
    expect(v().shapes![0].fill, const Color(0xFFE53935));
    // And a fade, which a drawing's shape takes now as well.
    colourSlotsFor(c).first.setGradient!(
        const GradientSpec(to: Color(0xFFFFFFFF)),
        transient: false);
    expect(v().shapes![1].fillFade, isNotNull);

    var shapes = CanvasController(const CanvasDocument().addElement(
        ShapeElement(const ElementBase(id: "s"),
            fill: const Color(0xFF0000FF), strokeWidth: 0)));
    addTearDown(shapes.dispose);
    shapes.selectOnly("s");
    ShapeElement s() => shapes.document.elementById("s") as ShapeElement;
    var slots2 = colourSlotsFor(shapes);
    expect([for (var x in slots2) x.label], ["Fill", "Outline"]);
    expect(slots2[1].color, isNull, reason: "no line yet: none");
    slots2[1].setColour(const Color(0xFFFF0000), transient: false);
    expect(s().strokeWidth, greaterThan(0), reason: "given one to be seen");
    colourSlotsFor(shapes)[0].setColour(null, transient: false);
    expect(s().fill.a, 0);
  });

  test("nothing selected: the background's three, each with a fade", () {
    var c = CanvasController(const CanvasDocument().addElement(drawing()));
    addTearDown(c.dispose);
    var slots = colourSlotsFor(c);
    expect([for (var s in slots) s.label], ["Base", "Main", "Accent"]);
    slots[2].setColour(const Color(0xFF00FF00), transient: false);
    colourSlotsFor(c)[1].setGradient!(const GradientSpec(to: Color(0xFFFF00FF)),
        transient: false);
    var spec = c.document.editedBackground.spec;
    expect(spec.accent, const Color(0xFF00FF00));
    expect(spec.foregroundFade, isNotNull);
    expect(ProceduralSpec.fromJson(spec.toJson()).foregroundFade, isNotNull,
        reason: "kept");
    // None: the colour gone clear.
    colourSlotsFor(c)[0].setColour(null, transient: false);
    expect(c.document.editedBackground.spec.background.a, 0);
    expect(colourSlotsFor(c)[0].color, isNull, reason: "shown as none");
  });

  testWidgets("a swatch picked is the one the picker sets; none; swap",
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var c = CanvasController(const CanvasDocument().addElement(drawing()));
    addTearDown(c.dispose);
    c.selectOnly("v");
    setTestScreen(tester, const Size(900, 1600));
    await tester.pumpWidget(host(c));
    await tester.pumpAndSettle();
    VectorShape first() =>
        (c.document.elementById("v") as VectorElement).shapes!.first;

    var fillAt =
        tester.getTopLeft(find.byKey(const ValueKey("colourSlot-fill")));
    var lineAt =
        tester.getTopLeft(find.byKey(const ValueKey("colourSlot-line")));
    await tester.tap(find.byKey(const ValueKey("colourSlot-line")));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const ValueKey("colourSlot-fill"))),
        fillAt,
        reason: "picked, a swatch comes to the front where it is");
    expect(tester.getTopLeft(find.byKey(const ValueKey("colourSlot-line"))),
        lineAt);
    expect(tester.widget<AppColorPicker>(find.byType(AppColorPicker)).color,
        const Color(0xFF1E88E5),
        reason: "the line is the colour being chosen");
    tester
        .widget<AppColorPicker>(find.byType(AppColorPicker))
        .onChanged(const Color(0xFFFFEB3B));
    await tester.pump(const Duration(seconds: 1));
    expect(first().stroke, const Color(0xFFFFEB3B));
    expect(first().fill, const Color(0xFFE53935), reason: "the line alone");

    await tester.tap(find.byKey(const ValueKey("colourNone")));
    await tester.pumpAndSettle();
    expect(first().stroke, isNull, reason: "none");
    c.undo();
    expect(first().stroke, const Color(0xFFFFEB3B), reason: "one undo step");
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey("colourSwap")));
    await tester.pumpAndSettle();
    expect(first().fill, const Color(0xFFFFEB3B));
    expect(first().stroke, const Color(0xFFE53935));
    expect(tester.takeException(), isNull);
  });

  testWidgets("the eyedropper takes a colour off the canvas", (tester) async {
    SharedPreferences.setMockInitialValues({});
    var c = CanvasController(const CanvasDocument().addElement(drawing()));
    addTearDown(c.dispose);
    c.selectOnly("v");
    setTestScreen(tester, const Size(1600, 1200));
    await tester.pumpWidget(host(c, stage: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey("colourSlot-line")));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey("colourDropper")));
    await tester.pumpAndSettle();
    expect(c.sampling, isTrue);

    // On the green square, at (250, 150) on the canvas.
    var view =
        tester.state<CanvasStageState>(find.byKey(const ValueKey("stage")));
    var page = view.pageRect;
    var at = tester.getTopLeft(find.byKey(const ValueKey("stage"))) +
        page.topLeft +
        const Offset(250, 150) * (page.width / c.document.size.size.width);
    await tester.tapAt(at);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(c.sampling, isFalse, reason: "one colour, then put away");
    expect(c.sampled, const Color(0xFF43A047));
    var first = (c.document.elementById("v") as VectorElement).shapes!.first;
    expect(first.stroke, const Color(0xFF43A047),
        reason: "given to the colour being chosen");
    expect(c.selection, {"v"}, reason: "the press picked nothing else");
    expect(tester.takeException(), isNull);
  });

  test("a background's Main fades where the pattern draws it, and only there",
      () async {
    Future<List<int>> draw(ProceduralSpec spec) async {
      var rec = ui.PictureRecorder();
      paintProcedural(Canvas(rec), const Rect.fromLTWH(0, 0, 200, 120), spec);
      var img = await rec.endRecording().toImage(200, 120);
      return (await img.toByteData())!.buffer.asUint8List();
    }

    const flat = ProceduralSpec(
        style: ProceduralStyle.dotGrid,
        background: Color(0xFF000000),
        foreground: Color(0xFFFF0000),
        accent: Color(0xFFFF0000));
    var faded = flat.copyWith(
        foregroundFade: const GradientSpec(to: Color(0xFF0000FF)));
    var a = await draw(flat), b = await draw(faded);
    var blueDots = 0, baseChanged = 0;
    for (var i = 0; i < a.length; i += 4) {
      var wasBase = a[i] < 8 && a[i + 1] < 8 && a[i + 2] < 8;
      if (wasBase && (b[i] > 8 || b[i + 2] > 8)) baseChanged++;
      // Bluer than it was: the far end of the fade.
      if (b[i + 2] > a[i + 2] + 20) blueDots++;
    }
    expect(blueDots, greaterThan(0), reason: "the fade reached the dots");
    expect(baseChanged, lessThan(a.length ~/ 4 ~/ 200),
        reason: "and not the base between them");
  });

  testWidgets("a channel's number is dragged, held a moment first",
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var c = CanvasController(const CanvasDocument().addElement(drawing()));
    addTearDown(c.dispose);
    c.selectOnly("v");
    setTestScreen(tester, const Size(900, 1600));
    await tester.pumpWidget(host(c));
    await tester.pumpAndSettle();
    VectorShape first() =>
        (c.document.elementById("v") as VectorElement).shapes!.first;
    // The R box, under its letter.
    var box = tester.getCenter(find.byKey(const ValueKey("channelR"))) +
        const Offset(0, 22);
    var g = await tester.startGesture(box);
    await tester.pump(const Duration(milliseconds: 400));
    await g.moveBy(const Offset(-30, 0));
    await tester.pump();
    await g.up();
    await tester.pump(const Duration(seconds: 1));
    expect((first().fill!.r * 255).round(), 0xE5 - 30,
        reason: "thirty to the left, thirty less red");
    expect(tester.takeException(), isNull);
  });

  testWidgets("the ways of choosing are one icon that opens to them all",
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var c = CanvasController(const CanvasDocument().addElement(drawing()));
    addTearDown(c.dispose);
    c.selectOnly("v");
    setTestScreen(tester, const Size(900, 1600));
    await tester.pumpWidget(host(c));
    await tester.pumpAndSettle();
    var menu = find.byKey(const ValueKey("colorModeMenu"));
    expect(menu, findsOneWidget);
    expect(find.text("Wheel"), findsNothing, reason: "shut: the icon alone");
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text("Wheel"), findsWidgets, reason: "open: each by name");
    expect(find.text("Reset"), findsWidgets);
    await tester.tap(find.text("Wheel").last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("colorShade")), findsNothing,
        reason: "the wheel in place of the sliders' field");
    // The notation and its value on one row.
    var format = tester.getRect(find.byKey(const ValueKey("colorFormat")));
    var value = tester.getRect(find.byKey(const ValueKey("colorPickerHex")));
    expect((format.center.dy - value.center.dy).abs(), lessThan(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      "at 320, 260 and 230 wide: Greyscale on one line, the value "
      "ending with A, nothing over", (tester) async {
    SharedPreferences.setMockInitialValues({});
    var c = CanvasController(const CanvasDocument().addElement(drawing()));
    addTearDown(c.dispose);
    // The panel as wide as the screen, so the sweep narrows it in place.
    setTestScreen(tester, const Size(320, 1600));
    await tester.pumpWidget(canvasApp(Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
            width: double.infinity,
            height: 800,
            child: ColourPanel(controller: c)))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey("colorFormat")));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Greyscale").last);
    await tester.pumpAndSettle();
    await sweepSizes(tester,
        sizes: const [Size(320, 1600), Size(260, 1600), Size(230, 1600)],
        scales: const [1.0], check: (at) {
      var format = tester.getRect(find.byKey(const ValueKey("colorFormat")));
      expect(format.height, lessThan(26), reason: "one line, $at");
      var value = tester.getRect(find.byKey(const ValueKey("colorPickerHex")));
      var alpha = tester.getRect(find.byKey(const ValueKey("channelA")));
      expect(value.right, closeTo(alpha.right, 1),
          reason: "the value ends where the channels do, $at");
    });
  });

  testWidgets("squeezed very narrow, nothing in it overflows", (tester) async {
    SharedPreferences.setMockInitialValues({});
    var c = CanvasController(const CanvasDocument().addElement(drawing()));
    addTearDown(c.dispose);
    c.selectOnly("v");
    // The panel as wide as the screen, so the sweep narrows it in place.
    setTestScreen(tester, const Size(100, 1600));
    await tester.pumpWidget(canvasApp(Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
            width: double.infinity,
            height: 800,
            child: ColourPanel(controller: c)))));
    await tester.pumpAndSettle();
    await sweepSizes(tester, sizes: [
      for (var width in [100.0, 150.0, 180.0, 200.0, 240.0]) Size(width, 1600)
    ], scales: const [
      1.0
    ]);
  });

  test("a new, empty drawing: the colours its shapes will be drawn in", () {
    var e = VectorElement(
        const ElementBase(id: "n", x: 100, y: 100, width: 200, height: 200));
    var c = CanvasController(const CanvasDocument().addElement(e));
    addTearDown(c.dispose);
    c.selectOnly("n");
    var slots = colourSlotsFor(c);
    expect([for (var s in slots) s.label], ["Fill", "Line"]);
    slots[0].setColour(const Color(0xFF00FF00), transient: false);
    slots[1].setColour(const Color(0xFFFF00FF), transient: false);
    expect(c.vectorShapeFill, const Color(0xFF00FF00));
    expect(c.vectorPencilFill, const Color(0xFF00FF00));
    expect(c.vectorShapeLine, const Color(0xFFFF00FF));
    expect(c.vectorPencilColour, const Color(0xFFFF00FF));
    expect(colourSlotsFor(c)[1].color, const Color(0xFFFF00FF),
        reason: "shown as set");
  });

  testWidgets("the pen's first line is drawn in the Line colour set",
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var c = CanvasController(const CanvasDocument().addElement(VectorElement(
        const ElementBase(id: "n", x: 100, y: 100, width: 300, height: 300))));
    addTearDown(c.dispose);
    c.selectOnly("n");
    setTestScreen(tester, const Size(1600, 1200));
    await tester.pumpWidget(host(c, stage: true));
    await tester.pumpAndSettle();
    colourSlotsFor(c)[1].setColour(const Color(0xFFFF6D00), transient: false);
    // As Edit points opens an empty drawing: blank, for the pen.
    c.replaceElement(
        blankDrawing(c.document.elementById("n") as VectorElement));
    c.editVector("n");
    c.vectorTool = VectorTool.pen;
    await tester.pumpAndSettle();
    var view =
        tester.state<CanvasStageState>(find.byKey(const ValueKey("stage")));
    Offset at(Offset doc) =>
        tester.getTopLeft(find.byKey(const ValueKey("stage"))) +
        view.pageRect.topLeft +
        doc * (view.pageRect.width / c.document.size.size.width);
    await tester.tapAt(at(const Offset(150, 150)));
    await tester.pumpAndSettle();
    var shapes = (c.document.elementById("n") as VectorElement).shapes!;
    expect(shapes.single.stroke, const Color(0xFFFF6D00));
    expect(tester.takeException(), isNull);
  });

  test("several selected: no colours, and never the background's", () {
    // "The one selected element" is null for several as it is for none,
    // and the background's colours were offered, and changed, in their
    // place.
    var c = CanvasController(const CanvasDocument()
        .addElement(const ShapeElement(ElementBase(id: "a")))
        .addElement(const ShapeElement(ElementBase(id: "b"))));
    addTearDown(c.dispose);
    c.selectMany({"a", "b"});
    expect(colourSlotsFor(c), isEmpty);
    c.clearSelection();
    expect([for (var s in colourSlotsFor(c)) s.id], ["base", "main", "accent"]);
  });

  testWidgets("a fade is offered only for a colour that can fade",
      (tester) async {
    var document = const CanvasDocument();
    var table = newElement(ElementKind.table, document);
    var c = CanvasController(document
        .addElement(table)
        .addElement(const ShapeElement(ElementBase(id: "s"))));
    addTearDown(c.dispose);
    AppColorPicker picker() =>
        tester.widget<AppColorPicker>(find.byType(AppColorPicker));

    c.selectOnly(table.id);
    await tester.pumpWidget(host(c));
    await tester.pump();
    expect(picker().onGradientChanged, isNull,
        reason: "a table's heading is one colour");
    c.selectOnly("s");
    await tester.pump();
    expect(picker().onGradientChanged, isNotNull,
        reason: "a shape's fill fades");
  });

  testWidgets("no swap between no colour and a colour that must be one",
      (tester) async {
    // A text with no box: swapping gave the box the words' colour and left
    // the words as they were, since words cannot be "none".
    var c = CanvasController(const CanvasDocument()
        .addElement(const TextElement(ElementBase(id: "t"), text: "Hi")));
    addTearDown(c.dispose);
    c.selectOnly("t");
    await tester.pumpWidget(host(c));
    await tester.pump();
    var before = c.document.elementById("t")!.toJson();
    await tester.tap(find.byKey(const ValueKey("colourSwap")));
    await tester.pump();
    expect(c.document.elementById("t")!.toJson(), before);

    // With a box, the two change places.
    colourSlotsFor(c)
        .first
        .setColour(const Color(0xFF112233), transient: false);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey("colourSwap")));
    await tester.pump();
    var text = c.document.elementById("t") as TextElement;
    expect(text.textSpec.color, const Color(0xFF112233));
    expect(text.box.fill, const Color(0xFFFFFFFF));
  });
}
