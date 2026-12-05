import 'dart:io';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/eyes.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/model/stock_eyes.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_settings.dart'
    show spriteShapesSide;
import 'package:bruig/plugin_system/canvas/ui/timeline/sprite_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';

// canvas_sprite_eyes_test.dart is a character's eyes as a part of their own
// (the owner, 2026-12-04): five looks, blinking by themselves, glancing and
// blinking with the lip sync, stock eyes to start from; and mouths and eyes
// seen from the side -- their own side drawings, or the front ones narrowed.

/// _eyes is an eyes part on a sheet of ten frames: each look from the front,
/// then from the side.
SpriteElement _eyes({List<EyeKey> looked = const []}) => SpriteElement(
      const ElementBase(id: "eyes", name: "Eyes"),
      sheet: "e",
      sheetW: 100,
      sheetH: 10,
      columns: 10,
      actions: [
        for (var (i, look) in EyeShape.values.indexed)
          SpriteAction(look.name, frames: {
            SpriteFacing.front: [i],
            SpriteFacing.right: [5 + i],
          }),
      ],
      action: "open",
      eyes: {for (var look in EyeShape.values) look: look.name},
      looked: looked,
    );

SpriteElement _body({List<SpriteElement> layers = const []}) => SpriteElement(
      const ElementBase(id: "body", width: 100, height: 120),
      sheet: "b",
      sheetW: 40,
      sheetH: 10,
      columns: 4,
      directions: true,
      actions: const [
        SpriteAction("idle", frames: {
          SpriteFacing.front: [0],
          SpriteFacing.right: [1]
        }),
      ],
      action: "idle",
      layers: layers,
    );

void main() {
  test("the eyes' looks: open, blinking by themselves, turned by their keys",
      () {
    var e = _eyes(looked: const [
      (frame: 100, shape: EyeShape.left),
      (frame: 130, shape: EyeShape.open)
    ]);
    expect(e.isEyes, isTrue);
    // Over twenty seconds they blink now and then, and are open the rest.
    var shut = 0, open = 0;
    for (var f = 0; f < 24 * 20; f++) {
      if (f >= 100 && f < 130) continue;
      var look = e.eyesOn(f, 24)!.shape;
      if (look == EyeShape.shut) shut++;
      if (look == EyeShape.open) open++;
    }
    expect(shut, inInclusiveRange(2, 15),
        reason: "a few blinks, each a frame or two shut");
    expect(open, greaterThan(400),
        reason: "open nearly all of the 450 frames counted");
    // A key holds its look: no blink over it.
    for (var f = 100; f < 130; f++) {
      expect(e.eyesOn(f, 24)!.shape, EyeShape.left);
    }
    // The frame drawn is the look's: left is the fourth frame.
    expect(e.sheetFrameAt(110, 24)!.$1, EyeShape.left.index);
    // Kept and read back.
    var back = SpriteElement.layerFromJson(e.layerJson())!;
    expect(back.eyes, e.eyes);
    expect(back.looked, e.looked);
  });

  test("the lip sync's eyes: a blink at each pause, a glance on a long run",
      () {
    MouthKey k(int f, MouthShape s) => (frame: f, shape: s);
    // At 24 a second: three seconds and more of talk, a pause, more talk.
    var spoken = [
      for (var f = 0; f < 24 * 4; f += 4)
        k(f, f.isEven ? MouthShape.open : MouthShape.closed),
      k(24 * 4, MouthShape.rest),
      k(24 * 5, MouthShape.wide),
      k(24 * 6, MouthShape.rest),
    ];
    var looks = eyesForSpeech(spoken, 24, seed: 1);
    expect(looks.where((l) => l.shape == EyeShape.shut).length,
        greaterThanOrEqualTo(1),
        reason: "a blink at the pause");
    expect(
        looks.any((l) => l.shape == EyeShape.left || l.shape == EyeShape.right),
        isTrue,
        reason: "a glance on the long run");
    expect(looks.last.shape, EyeShape.open, reason: "every look back to open");
    for (var i = 1; i < looks.length; i++) {
      expect(looks[i].frame, greaterThanOrEqualTo(looks[i - 1].frame));
    }
  });

  test("facing sideways: a part's own side drawing, or none and narrowed", () {
    var withSide = _eyes();
    var frontOnly = withSide.copyWith(actions: [
      for (var (i, look) in EyeShape.values.indexed)
        SpriteAction(look.name, frames: {
          SpriteFacing.front: [i]
        }),
    ]);
    expect(sideDrawnAt(withSide, 0, 24, SpriteFacing.right), isTrue);
    expect(sideDrawnAt(frontOnly, 0, 24, SpriteFacing.right), isFalse);
    expect(sideDrawnAt(frontOnly, 0, 24, SpriteFacing.front), isTrue,
        reason: "the front needs none");
    // Facing as the body faces: the side frame of the look.
    var f = withSide.sheetFrameAt(0, 24, asFacing: SpriteFacing.right)!;
    expect(f.$1, 5 + (withSide.eyesOn(0, 24)!.shape.index));
    // Facing left: the right side's, mirrored.
    expect(
        withSide.sheetFrameAt(0, 24, asFacing: SpriteFacing.left)!.$2, isTrue);
    expect(isFacePart(withSide), isTrue);
    expect(isFacePart(const SpriteElement(ElementBase(id: "h", name: "Head"))),
        isFalse);
  });

  group("on disk", () {
    late Directory root;
    setUp(() {
      root = Directory.systemTemp.createTempSync("sprite_eyes");
      CanvasStorage.rootOverride = root.path;
      CanvasLibrary.resetForTest();
    });
    tearDown(() {
      CanvasStorage.rootOverride = null;
      root.deleteSync(recursive: true);
    });

    test(
        "stock eyes: ten drawings that read, an Eyes part above the mouth's spot",
        () async {
      for (var svg in [...stockEyes.values, ...stockEyesSide.values]) {
        expect(importSvg(svg)?.shapes, isNotEmpty);
      }
      var c = CanvasController(CanvasDocument(frames: 24, elements: [
        const SpriteElement(ElementBase(id: "s", width: 200, height: 400),
            vectorFrames: ["x"], sheetW: 200, sheetH: 400),
      ]));
      addTearDown(c.dispose);
      expect(await c.addStockEyes("s"), isNull);
      var e = c.document.elementById("s") as SpriteElement;
      var y = e.eyesLayer!;
      expect(y.vectorFrames.length, 10);
      expect(y.eyes.length, EyeShape.values.length);
      expect(y.actionNamed("shut")!.frames[SpriteFacing.right],
          [5 + EyeShape.shut.index]);
      expect(y.place!.bottom, lessThan(0.42),
          reason: "above where a mouth starts");
      expect(c.spriteLayerShown("s"), y.id);
    });

    test("the lip sync writes the eyes' looks too", () async {
      var c = CanvasController(CanvasDocument(frames: 240, elements: [
        _body(layers: [
          _eyes(),
          SpriteElement(const ElementBase(id: "mouth", name: "Mouth"),
              sheet: "m",
              sheetW: 90,
              sheetH: 10,
              columns: 9,
              actions: [
                for (var (i, m) in MouthShape.values.indexed)
                  SpriteAction(m.name, frames: {
                    SpriteFacing.front: [i]
                  })
              ],
              action: "rest",
              mouths: {for (var m in MouthShape.values) m: m.name}),
        ]),
      ]));
      addTearDown(c.dispose);
      // As the sync writes it: the mouths, then the eyes from them.
      var spoken = <MouthKey>[
        for (var f = 0; f < 96; f += 4)
          (frame: f, shape: f.isEven ? MouthShape.open : MouthShape.wide),
        (frame: 96, shape: MouthShape.rest),
        (frame: 130, shape: MouthShape.open),
        (frame: 140, shape: MouthShape.rest),
      ];
      var e =
          (c.document.elementById("body") as SpriteElement).withSpoken(spoken);
      e = e.withLooked(eyesForSpeech(spoken, 24));
      c.replaceElement(e);
      expect(
          (c.document.elementById("body") as SpriteElement).eyesLayer!.looked,
          isNotEmpty);
      // Moved with its voice: the looks move too.
      var was =
          (c.document.elementById("body") as SpriteElement).eyesLayer!.looked;
      c.moveMouthsBy([("body", spoken, was)], 10);
      var now =
          (c.document.elementById("body") as SpriteElement).eyesLayer!.looked;
      expect(now.first.frame, was.first.frame + 10);
      // An Eyes lane in its row.
      expect(partLanesOf(c.document.elementById("body")!).map((l) => l.kind),
          contains("eyes"));
    });

    test("a part's first frame keeps all of what is drawn, placed where it was",
        () async {
      var c = CanvasController(CanvasDocument(frames: 24, elements: [
        const SpriteElement(
            ElementBase(
                id: "s", name: "Bodie", x: 10, y: 20, width: 300, height: 400),
            layers: [SpriteElement(ElementBase(id: "head", name: "Head"))]),
      ]));
      addTearDown(c.dispose);
      await c.drawNewSpriteFrame("s", "head");
      var v =
          c.document.elementById(c.spriteFrameEditing!.vector) as VectorElement;
      expect((v.width, v.height), (300, 400),
          reason: "a head is drawn over the body, not in a mouth's spot");
      // A big head, drawn in the top half.
      c.replaceElement(v.copyWith(shapes: [
        VectorShape(fill: const Color(0xFF00AA00), paths: const [
          VectorPath([
            VectorNode(40, 20),
            VectorNode(260, 20),
            VectorNode(260, 200),
            VectorNode(40, 200)
          ], closed: true)
        ])
      ]));
      await c.finishSpriteFrameEdit();
      var head =
          (c.document.elementById("s") as SpriteElement).layerById("head")!;
      expect(head.sheetW, greaterThan(200),
          reason: "all of the head kept, not a sliver");
      expect(head.place, isNotNull);
      expect(head.place!.top, lessThan(0.1));
      expect(head.place!.height, closeTo(0.45 * 1.06, 0.05),
          reason: "where it was drawn");
    });
  });

  testWidgets(
      "the +: a mouth, eyes or a part; the Eyes card's looks, front and side",
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);
    // The cards' Front or Side is the panel's, kept for the session: put
    // back, or the next test's cards open on the side.
    addTearDown(() => spriteShapesSide.value = false);
    var c = CanvasController(CanvasDocument(frames: 96).addElement(_body()));
    addTearDown(c.dispose);
    c.selectOnly("body");
    setTestScreen(tester, const Size(900, 5000));
    await tester
        .pumpWidget(canvasApp(SizedBox(width: 420, child: designSidebar(c))));
    await tester.pumpAndSettle();
    SpriteElement get() => c.document.elementById("body") as SpriteElement;
    // A "+" only, asking which.
    expect(find.text("Part"), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey("spriteLayerAdd")));
    await tester.tap(find.byKey(const ValueKey("spriteLayerAdd")));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey("spriteLayerAdd-eyes")));
    await tester.pumpAndSettle();
    expect(get().layers.single.name, "Eyes");
    // Given looks, its card shows them, front then side.
    c.replaceElement(get()
        .withLayer(_eyes().rebase(get().layers.single.base) as SpriteElement));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("spriteEyesGroup")), findsOneWidget);
    expect(find.byKey(const ValueKey("spriteEyesTile-shut")), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey("spriteEyesSide")));
    await tester.tap(find.text("Side").first);
    await tester.pumpAndSettle();
    // The side's shut, given the first frame: from the side, shut is that.
    await tester
        .ensureVisible(find.byKey(const ValueKey("spriteEyesTile-shut")));
    await tester.tap(find.byKey(const ValueKey("spriteEyesTile-shut")));
    await tester.pumpAndSettle();
    expect(find.text("Pick the frame for the side shut look."), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey("spriteFrameTile-0")));
    await tester.tap(find.byKey(const ValueKey("spriteFrameTile-0")));
    await tester.pumpAndSettle();
    expect(get().layers.single.actionNamed("shut")!.frames[SpriteFacing.right],
        [0]);
    expect(get().layers.single.actionNamed("shut")!.frames[SpriteFacing.front],
        [EyeShape.shut.index],
        reason: "its front kept");
    expect(tester.takeException(), isNull);
  });
}
