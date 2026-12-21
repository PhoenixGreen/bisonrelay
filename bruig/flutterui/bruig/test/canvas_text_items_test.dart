import 'dart:ui' as ui;

import 'support/canvas_app.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_item.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_parts.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/text_items.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/text_settings.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'support/canvas_panel_helpers.dart';

// canvas_text_items_test.dart is a text element carrying more than one piece
// of writing.
//
// A card is four of them in one rectangle: a number over a title, a line of
// small print under it, a name against the right-hand edge. That was four
// elements and a shape, which had to be moved together, kept in step and
// built again for the next card.

const _blue = Color(0xFF3D94E8);

TextElement _card({List<TextItem>? items}) => TextElement(
      const ElementBase(id: "c", x: 0, y: 0, width: 400, height: 200),
      text: "Spend or burn",
      textSpec: const TextSpec(
        fontSize: 30,
        color: Color(0xFFFFFFFF),
        verticalAlign: VerticalAlignSpec.middle,
      ),
      box: const BoxSpec(padding: 20),
      items: items ??
          const [
            TextItem(
                id: "n",
                text: "01",
                slot: TextSlot.topLeft,
                spec: TextSpec(fontSize: 14, color: _blue)),
            TextItem(
                id: "p",
                text: "Dash",
                slot: TextSlot.middleRight,
                spec: TextSpec(fontSize: 20, color: _blue)),
          ],
    );

void main() {
  // What the controls do, not where they are folded: every section open.
  setUpAll(() => CanvasSection.openAll = true);
  tearDownAll(() => CanvasSection.openAll = false);
  TestWidgetsFlutterBinding.ensureInitialized();

  group("where the pieces go", () {
    test("a slot holds a piece to its own corner of the box", () {
      var e = _card();
      var rects = textItemRects(e, e.bounds);
      var inner = e.box.inner(e.bounds);

      expect(rects[0].left, closeTo(inner.left, 0.01), reason: "top left");
      expect(rects[0].top, closeTo(inner.top, 0.01));
      expect(rects[1].right, closeTo(inner.right, 0.01),
          reason: "and the right-hand edge for the other");
      expect(rects[1].center.dy, closeTo(inner.center.dy, 1.5),
          reason: "middle, down the box");
    });

    test("two pieces in one slot stack rather than overlap", () {
      var e = _card(items: const [
        TextItem(id: "a", text: "One", slot: TextSlot.topLeft),
        TextItem(id: "b", text: "Two", slot: TextSlot.topLeft),
      ]);
      var rects = textItemRects(e, e.bounds);
      expect(rects[0].bottom, closeTo(rects[1].top, 0.01),
          reason: "the second sits under the first, not on it");
      expect(rects[0].top, closeTo(e.box.inner(e.bounds).top, 0.01));
    });

    test("a gap keeps the space between two pieces constant", () {
      // Reported: pieces in different slots are held to different corners,
      // so a taller box pulls them apart and a short one runs them into each
      // other. A stack in one slot is the answer, and the gap is what sets
      // the distance.
      var items = const [
        TextItem(id: "a", text: "01", slot: TextSlot.middleLeft),
        TextItem(id: "b", text: "Spend", slot: TextSlot.middleLeft, gap: 12),
      ];
      var small = _card(items: items);
      var large = small.withBase(width: 1200, height: 900) as TextElement;

      var one = textItemRects(small, small.bounds);
      var two = textItemRects(large, large.bounds);
      expect(one[1].top - one[0].bottom, closeTo(12, 0.01));
      expect(two[1].top - two[0].bottom, closeTo(12, 0.01),
          reason: "three times the box, the same twelve between them");
    });

    test("the first piece's gap is the room to the edge it is held to", () {
      // Reported: the gap only worked on the second piece. It was "the room
      // above" in every slot, and room above the top of a stack that is
      // pinned by its *bottom* moves nothing at all.
      var inner = _card().box.inner(_card().bounds);

      var top = _card(items: const [
        TextItem(id: "a", text: "One", slot: TextSlot.topLeft, gap: 10),
        TextItem(id: "b", text: "Two", slot: TextSlot.topLeft, gap: 4),
      ]);
      var up = textItemRects(top, top.bounds);
      expect(up[0].top, closeTo(inner.top + 10, 0.01),
          reason: "ten down from the top of the box");
      expect(up[1].top - up[0].bottom, closeTo(4, 0.01));

      var bottom = _card(items: const [
        TextItem(id: "a", text: "One", slot: TextSlot.bottomLeft, gap: 10),
        TextItem(id: "b", text: "Two", slot: TextSlot.bottomLeft, gap: 4),
      ]);
      var down = textItemRects(bottom, bottom.bounds);
      expect(down[1].bottom, closeTo(inner.bottom - 10, 0.01),
          reason: "and ten up from the bottom of it");
      expect(down[1].top - down[0].bottom, closeTo(4, 0.01));
    });

    test("and the side number moves it away from the edge it is held to", () {
      var e = _card(items: const [
        TextItem(id: "a", text: "One", slot: TextSlot.topLeft, side: 24),
        TextItem(id: "b", text: "Two", slot: TextSlot.middleRight, side: 18),
      ]);
      var inner = e.box.inner(e.bounds);
      var rects = textItemRects(e, e.bounds);

      expect(rects[0].left, closeTo(inner.left + 24, 0.01),
          reason: "held to the left, so away from it is rightwards");
      expect(rects[1].right, closeTo(inner.right - 18, 0.01),
          reason: "and held to the right, the other way");

      // One number doing both jobs: below zero it goes back past the edge.
      var back = _card(items: const [
        TextItem(id: "a", text: "One", slot: TextSlot.topLeft, side: -10),
      ]);
      expect(textItemRects(back, back.bounds).single.left,
          closeTo(inner.left - 10, 0.01));
    });

    test("a background takes its own room around the words", () {
      var plain = _card(items: const [
        TextItem(id: "a", text: "01", slot: TextSlot.topLeft),
      ]);
      var chipped = _card(items: [
        const TextItem(id: "a", text: "01", slot: TextSlot.topLeft)
            .copyWith(box: const BoxSpec(padding: 10, fill: Color(0xFF223344))),
      ]);

      var bare = textItemRects(plain, plain.bounds).single;
      var chip = textItemRects(chipped, chipped.bounds).single;
      expect(chip.width, closeTo(bare.width + 20, 0.01));
      expect(chip.height, closeTo(bare.height + 20, 0.01));
      expect(chip.topLeft, bare.topLeft,
          reason: "held to the same corner, and grown inwards from it");
    });

    test("and a stack in a bottom slot ends at the bottom", () {
      var e = _card(items: const [
        TextItem(id: "a", text: "One", slot: TextSlot.bottomLeft),
        TextItem(id: "b", text: "Two", slot: TextSlot.bottomLeft),
      ]);
      var rects = textItemRects(e, e.bounds);
      expect(rects[1].bottom, closeTo(e.box.inner(e.bounds).bottom, 0.01));
      expect(rects[0].bottom, closeTo(rects[1].top, 0.01));
    });

    test("they survive being saved, and cost nothing unused", () {
      var plain = TextElement(const ElementBase(id: "t"), text: "Words");
      expect(plain.toJson().containsKey("items"), isFalse);

      var back =
          CanvasDocument.decode(CanvasDocument(elements: [_card()]).encode())!
              .elements
              .single as TextElement;
      expect(back.items.length, 2);
      expect(back.items.first.text, "01");
      expect(back.items.first.slot, TextSlot.topLeft);
      expect(back.items.last.spec.fontSize, 20);
      expect(back.items.last.id, "p", reason: "its own id, kept");
    });
  });

  group("the element's own words", () {
    test("fill the box unless they are given a slot", () {
      var plain = _card();
      expect(plain.slot, isNull);
      expect(textBodyRect(plain, plain.bounds), isNull,
          reason: "the paragraph is the box, as it always was");
    });

    test("and stack with the pieces when they are", () {
      // Reported with a screenshot: a title and the paragraph under it were
      // drawn over each other. The paragraph was a piece held to the top of
      // the box and the title filled the box, so nothing made them a stack.
      var card = _card(items: const [
        TextItem(
            id: "note",
            text: "Master Block Vote. What is not spent is never minted.",
            slot: TextSlot.topLeft,
            gap: 0,
            spec: TextSpec(fontSize: 12)),
      ]).copyWith(slot: TextSlot.topLeft);

      var body = textBodyRect(card, card.bounds)!;
      var note = textItemRects(card, card.bounds).single;
      var inner = card.box.inner(card.bounds);

      expect(body.top, closeTo(inner.top, 0.01), reason: "the title first");
      expect(note.top, closeTo(body.bottom, 0.01),
          reason: "and the paragraph directly under it, at a gap of nought");
      expect(body.height, lessThan(inner.height),
          reason: "as tall as the words, not as tall as the box");
    });

    test("but not while they are columns or a chain", () {
      // Those are arrangements of the whole box; a slot is a corner of it.
      var slotted = _card().copyWith(slot: TextSlot.middleLeft);
      expect(bodyIsBlock(slotted), isTrue);
      expect(
          bodyIsBlock(slotted.copyWith(columns: const TextColumns(count: 2))),
          isFalse);
      expect(bodyIsBlock(slotted.copyWith(flowTo: "next")), isFalse);
      expect(bodyIsBlock(slotted.copyWith(text: "")), isFalse);
    });

    test("and a slot is as tall as its words are drawn, parts and all", () {
      // The block was measured as plain words and drawn with the parts in
      // it: a word at twice the size was cut off at the block's foot.
      var card = _card(items: const [])
          .copyWith(slot: TextSlot.topLeft, text: "Big and small", parts: [
        const TextPart(from: 1, to: 1, scale: 2),
      ]);
      var body = textBodyRect(card, card.bounds)!;
      var drawn = layOutWords(
          card.displayText, drawnTextSpec(card, card.bounds),
          maxWidth: card.box.inner(card.bounds).width, parts: card.drawnParts);
      expect(body.height, closeTo(drawn.height, 0.5));
    });

    test("and the slot survives being saved", () {
      var card = _card().copyWith(slot: TextSlot.bottomRight);
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [card]).encode())!
              .elements
              .single as TextElement;
      expect(back.slot, TextSlot.bottomRight);
      expect(_card().toJson().containsKey("slot"), isFalse);
    });
  });

  group("moving and resizing", () {
    test("keeps every piece, and everything else about the element", () {
      // Reported: resizing the box took the items away. An element rebuilt on
      // a new base is rebuilt field by field -- see TextElement.rebase -- and
      // a field left off that list is a field a drag silently drops. So this
      // asks the whole of it rather than the items alone: whatever is added
      // next is covered too.
      var e = _card().copyWith(
        autoSize: true,
        flowTo: "other",
      );
      var before = e.props();

      var wider = e.withBase(width: 900, height: 480, x: 22, y: 33);
      expect(wider.props(), before,
          reason: "a resize is about the box, not about what is in it");
      expect((wider as TextElement).items.length, 2);
      expect(wider.width, 900);
    });
  });

  group("holding the proportions", () {
    test("scales the type, the spacing and the pieces with the box", () {
      // Reported: the lock moved the pieces about and left them the size they
      // were, so a card dragged to half the size was a small box with
      // full-sized writing in it. "The proportions are held" has to mean of
      // what is inside as well, or it is not worth a switch.
      var card = _card(items: const [
        TextItem(
            id: "a",
            text: "01",
            slot: TextSlot.topLeft,
            gap: 10,
            side: 6,
            spec: TextSpec(fontSize: 20)),
      ]).copyWith(box: const BoxSpec(padding: 12, borderRadius: 4));

      var half = card.scaledBy(0.5) as TextElement;
      expect(half.textSpec.fontSize, card.textSpec.fontSize / 2);
      expect(half.box.pad.left, 6);
      expect(half.box.corners.topLeft, 2);

      var piece = half.items.single;
      expect(piece.spec.fontSize, 10);
      expect(piece.gap, 5);
      expect(piece.side, 3);
      expect(piece.slot, TextSlot.topLeft, reason: "a corner is a corner");
      expect(piece.text, "01", reason: "and the words are the words");
    });

    test("and a picture piece with them", () {
      var card = _card(items: [
        TextItem(id: "p", icon: const TextIcon(assetId: "a", size: 40)),
      ]);
      expect((card.scaledBy(2) as TextElement).items.single.icon!.size, 80);
    });

    test("and the marks, the wrap's gap and the spacing on a line", () {
      // A design laid out on another page shape scales its sizes: whatever
      // is measured in design units has to scale with them, or a highlight
      // is a fat band round small words.
      var card = _card(items: [
        TextItem(
            id: "p",
            icon: const TextIcon(
                assetId: "a",
                box: BoxSpec(padding: 4),
                underline: PartUnderline(width: 2, away: 3))),
      ]).copyWith(
        highlight: const PartHighlight(padLeft: 10, radius: 4),
        underline: const PartUnderline(width: 3, away: 2),
        wrap: const TextWrap(on: true, gap: 12),
        curve: const TextOnCurve(elementId: "l", spacing: 5),
        parts: const [
          TextPart(
              outlineWidth: 2,
              highlight: PartHighlight(padTop: 6),
              underline: PartUnderline(width: 4)),
        ],
      );
      var twice = card.scaledBy(2) as TextElement;
      expect(twice.highlight!.padLeft, 20);
      expect(twice.highlight!.radius, 8);
      expect(twice.underline!.width, 6);
      expect(twice.underline!.away, 4);
      expect(twice.wrap.gap, 24);
      expect(twice.curve!.spacing, 10);
      expect(twice.curve!.elementId, "l", reason: "the same line");
      var part = twice.parts.single;
      expect(part.outlineWidth, 4);
      expect(part.highlight!.padTop, 12);
      expect(part.underline!.width, 8);
      var icon = twice.items.single.icon!;
      expect(icon.box.pad.left, 8);
      expect(icon.underline!.width, 4);
      expect(icon.underline!.away, 6);
    });

    test("and a drawn mark's room and corners, the text's and a part's", () {
      // A highlight drawn on as the words arrive is a band in design units,
      // like the marks above.
      const drawn = TextDrawSpec(padLeft: 10, padTop: 3, radius: 4);
      var card = _card(items: const []).copyWith(
        animation: const TextAnimation(
            preset: TextAnimationPreset.highlight, draw: drawn),
        parts: const [
          TextPart(
              animation: TextPartAnimation(
                  arrival: TextAnimation(
                      preset: TextAnimationPreset.highlight, draw: drawn))),
        ],
      );
      var twice = card.scaledBy(2) as TextElement;
      expect(twice.animation.draw.padLeft, 20);
      expect(twice.animation.draw.padTop, 6);
      expect(twice.animation.draw.radius, 8);
      var part = twice.parts.single.animation.arrival.draw;
      expect(part.padLeft, 20);
      expect(part.radius, 8);
    });

    test("but an element that is fractions of its box is left alone", () {
      // A chart, a table, a picture: what is inside them is already measured
      // against the box, so scaling it again would scale it twice.
      var chart = ChartElement(
          const ElementBase(id: "c", width: 200, height: 100),
          data: ChartData.parse("Cat\tA\nx\t1"));
      expect(identical(chart.scaledBy(0.5), chart), isTrue);
    });
  });

  group("what is drawn", () {
    /// _ink is where the blue pixels are: the pieces are blue and the
    /// element's own words are white, so this finds the pieces alone.
    Future<List<Offset>> ink(TextElement e) async {
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 400, 200),
          Paint()..color = const Color(0xFF000000));
      paintElement(canvas, e, 0);
      var image = await recorder.endRecording().toImage(400, 200);
      var bytes = (await image.toByteData())!;
      image.dispose();
      return [
        for (var y = 0; y < 200; y++)
          for (var x = 0; x < 400; x++)
            if (((bytes.getUint32((y * 400 + x) * 4) >> 8) & 0xFF) > 0x90 &&
                ((bytes.getUint32((y * 400 + x) * 4) >> 24) & 0xFF) < 0x90)
              Offset(x.toDouble(), y.toDouble()),
      ];
    }

    testWidgets("a piece is drawn in its slot", semanticsEnabled: false,
        (tester) async {
      late List<Offset> drawn;
      await tester.runAsync(() async => drawn = await ink(_card()));
      expect(drawn, isNotEmpty, reason: "the pieces are there at all");

      var topLeft = drawn.where((p) => p.dx < 120 && p.dy < 60).length;
      var middleRight = drawn.where((p) => p.dx > 280 && p.dy > 70).length;
      expect(topLeft, greaterThan(10), reason: "the number, top left");
      expect(middleRight, greaterThan(10), reason: "the name, on the right");
      expect(
          drawn.where((p) => p.dx > 150 && p.dx < 250 && p.dy < 60).length, 0,
          reason: "and nothing in the middle of the top");
    });

    testWidgets("moving it to another slot moves what is drawn",
        semanticsEnabled: false, (tester) async {
      late List<Offset> before;
      late List<Offset> after;
      var e = _card();
      await tester.runAsync(() async {
        before = await ink(e);
        after = await ink(e.copyWith(items: [
          e.items.first.copyWith(slot: TextSlot.bottomRight),
          e.items.last,
        ]));
      });
      expect(before.where((p) => p.dx < 120 && p.dy < 60), isNotEmpty);
      expect(after.where((p) => p.dx < 120 && p.dy < 60), isEmpty,
          reason: "it left the top left corner");
      expect(after.where((p) => p.dx > 280 && p.dy > 140), isNotEmpty,
          reason: "and arrived in the bottom right");
    });
  });

  testWidgets("a piece's settings fit a narrow sidebar",
      semanticsEnabled: false, (tester) async {
    // 300 is about the narrowest anybody leaves the panel. A piece picked in
    // the Layers has the element's own type controls -- face, size, weight
    // -- and none of them may run off the side.
    setTestScreen(tester, const Size(700, 1200));

    var controller = CanvasController(const CanvasDocument().addElement(_card(
        items: const [TextItem(id: "n", text: "01", slot: TextSlot.topLeft)])));
    addTearDown(controller.dispose);
    controller.pickTextLayer("c", "n");
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);

    await tester.pumpWidget(MaterialApp(
      home: ChangeNotifierProvider(
        create: (_) => ThemeNotifier(doLoad: false),
        child: Scaffold(
          body: SingleChildScrollView(
            child: CanvasControlScope(
              maxWidth: 300,
              child: SizedBox(
                width: 300,
                child: Builder(
                  builder: (context) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      textPanel(
                          context,
                          controller,
                          controller.document.elementById("c") as TextElement,
                          (next) => controller.replaceElement(next),
                          () {},
                          () {}),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Its face and size in the quick strip, its weight in its Look.
    var face = tester.getRect(find.byKey(const ValueKey("typeFont")));
    var size = tester.getRect(find.byKey(const ValueKey("typeSize")));
    var weight = tester.getRect(find.byKey(const ValueKey("typeWeight")));

    // None of them runs off the side.
    expect(size.top, greaterThanOrEqualTo(face.top));
    expect(weight.top, greaterThan(face.bottom));
    expect(face.right, lessThanOrEqualTo(300));
    expect(size.right, lessThanOrEqualTo(300));
    expect(weight.right, lessThanOrEqualTo(300));
  });

  group("typing into one", () {
    Future<CanvasStageState> pump(
        WidgetTester tester, CanvasController controller) async {
      var key = GlobalKey<CanvasStageState>();
      setTestScreen(tester, const Size(900, 700));
      await tester.pumpWidget(canvasApp(SizedBox(
          width: 900,
          height: 700,
          child: CanvasStage(key: key, controller: controller))));
      await tester.pumpAndSettle();
      return key.currentState!;
    }

    testWidgets("a second click on a piece types into that piece",
        semanticsEnabled: false, (tester) async {
      // The words of an item are typed where they are drawn, like every other
      // words on the canvas. A field in the settings panel would be a second
      // place to type, at a size and a face that are not the ones it will be
      // read at.
      var card = _card();
      var controller = CanvasController(CanvasDocument(
        size: const CanvasSize(width: 800, ratio: CanvasRatio.wide),
      ).addElement(card));
      addTearDown(controller.dispose);
      controller.selectOnly("c");
      var stage = await pump(tester, controller);

      var rects = textItemRects(card, card.bounds);
      var at = stage.toStagePoint(rects[1].center);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(at);
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget,
          reason: "an editor opened over the piece");
      await enterValue(tester, find.byType(TextField), "Decred");
      await tester.pumpAndSettle();

      var after = controller.document.elementById("c") as TextElement;
      expect(after.items.last.text, "Decred");
      expect(after.text, "Spend or burn",
          reason: "the element's own words are untouched");
    });

    testWidgets("a piece outside the box can still be reached",
        semanticsEnabled: false, (tester) async {
      // A gap or a side can put a piece outside the box it belongs to.
      // Nothing clips it, so it is plainly there on the canvas -- and the
      // ordinary hit test asks the box, so it could be seen and not touched.
      var card = _card(items: const [
        TextItem(
            id: "p",
            text: "Dash",
            slot: TextSlot.middleRight,
            side: -120,
            spec: TextSpec(fontSize: 20)),
      ]);
      var controller = CanvasController(CanvasDocument(
        size: const CanvasSize(width: 800, ratio: CanvasRatio.wide),
      ).addElement(card));
      addTearDown(controller.dispose);
      controller.selectOnly("c");
      var stage = await pump(tester, controller);

      var rect = textItemRects(card, card.bounds).single;
      expect(card.bounds.contains(rect.center), isFalse,
          reason: "the piece is outside its own element");

      var at = stage.toStagePoint(rect.center);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(at);
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget,
          reason: "the second click opened it for typing");
      await enterValue(tester, find.byType(TextField), "Decred");
      await tester.pumpAndSettle();
      expect(
          (controller.document.elementById("c") as TextElement)
              .items
              .single
              .text,
          "Decred");
    });

    testWidgets("and reached without finding the box first",
        semanticsEnabled: false, (tester) async {
      // The first click out there has to select the element, or there is no
      // second click to open it with. Asking only the *selected* element
      // meant a piece outside its box could be reached only by clicking the
      // box first -- and on a card whose writing is all outside the box
      // there is nothing else to click.
      var card = _card(items: const [
        TextItem(
            id: "p",
            text: "Dash",
            slot: TextSlot.middleRight,
            side: -120,
            spec: TextSpec(fontSize: 20)),
      ]);
      var controller = CanvasController(CanvasDocument(
        size: const CanvasSize(width: 800, ratio: CanvasRatio.wide),
      ).addElement(card));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      expect(controller.selection, isEmpty, reason: "nothing chosen yet");

      var at =
          stage.toStagePoint(textItemRects(card, card.bounds).single.center);
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(controller.selection, {"c"},
          reason: "the piece is the element, wherever it is drawn");

      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      await enterValue(tester, find.byType(TextField), "Decred");
      await tester.pumpAndSettle();
      expect(
          (controller.document.elementById("c") as TextElement)
              .items
              .single
              .text,
          "Decred");
    });

    testWidgets("even where it sits against the element's own edge",
        semanticsEnabled: false, (tester) async {
      // The resize handles are on that outline and answer anything within
      // their reach of it, so the second click -- the one that opens the
      // piece for typing -- started a resize instead. Whether it did came
      // down to how far out the piece happened to sit, which is a piece that
      // can be typed into only sometimes.
      for (var x in [402.0, 406.0, 412.0, 440.0]) {
        var card = _card(items: const [
          TextItem(
              id: "p",
              text: "Dash",
              slot: TextSlot.middleRight,
              side: -80,
              spec: TextSpec(fontSize: 20)),
        ]);
        var controller = CanvasController(CanvasDocument(
          size: const CanvasSize(width: 800, ratio: CanvasRatio.wide),
        ).addElement(card));
        var stage = await pump(tester, controller);
        expect(card.bounds.contains(Offset(x, 100)), isFalse,
            reason: "$x is outside the box, on the piece");

        var at = stage.toStagePoint(Offset(x, 100));
        await tester.tapAt(at);
        await tester.pumpAndSettle();
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 40));
        await tester.tapAt(at);
        await tester.pumpAndSettle();

        expect(find.byType(TextField), findsOneWidget, reason: "at $x");
        expect((controller.document.elementById("c") as TextElement).width, 400,
            reason: "and nothing was resized on the way, at $x");
        controller.dispose();
      }
    });

    testWidgets("even with something else drawn behind it",
        semanticsEnabled: false, (tester) async {
      // A piece hanging over a photograph is on top of the photograph, so
      // the press should land on it. Asking the boxes first, it could only
      // be reached by locking whatever was behind it.
      var card = _card(items: const [
        TextItem(
            id: "p",
            text: "Dash",
            slot: TextSlot.middleRight,
            side: -120,
            spec: TextSpec(fontSize: 20)),
      ]);
      var behind = ShapeElement(
          const ElementBase(id: "back", x: 0, y: 0, width: 800, height: 400));
      var controller = CanvasController(CanvasDocument(
        size: const CanvasSize(width: 800, ratio: CanvasRatio.wide),
        // The shape first, so the card and its piece are drawn over it.
      ).addElement(behind).addElement(card));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      var rect = textItemRects(card, card.bounds).single;
      expect(behind.bounds.contains(rect.center), isTrue,
          reason: "otherwise this test is not asking anything");

      var at = stage.toStagePoint(rect.center);
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(controller.selection, {"c"},
          reason: "the piece, not the shape under it");

      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets("and a second click anywhere else types into the element",
        semanticsEnabled: false, (tester) async {
      var card = _card();
      var controller = CanvasController(CanvasDocument(
        size: const CanvasSize(width: 800, ratio: CanvasRatio.wide),
      ).addElement(card));
      addTearDown(controller.dispose);
      controller.selectOnly("c");
      var stage = await pump(tester, controller);

      var at = stage.toStagePoint(const Offset(200, 100));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(at);
      await tester.pumpAndSettle();

      await enterValue(tester, find.byType(TextField), "Burn it");
      await tester.pumpAndSettle();

      var after = controller.document.elementById("c") as TextElement;
      expect(after.text, "Burn it");
      expect(after.items.last.text, "Dash");
    });
  });

  group("what the library keeps", () {
    test("a picture only a piece's letters are painted with", () {
      // A new piece takes the element's type, picture fill and all; once the
      // element's own letters go back to a colour, the piece is the only
      // thing still using the picture, and the sweep must not take it.
      const picture = TextFill(kind: TextFillKind.image, assetId: "p");
      var e = _card(items: const [])
          .copyWith(textSpec: const TextSpec(fontSize: 30, fill: picture));
      e = e.copyWith(items: [TextItem.fresh(TextSlot.topLeft, e.textSpec)]);
      e = e.copyWith(textSpec: e.textSpec.copyWith(fill: const TextFill()));
      expect(e.assetIds, contains("p"));
    });
  });
}
