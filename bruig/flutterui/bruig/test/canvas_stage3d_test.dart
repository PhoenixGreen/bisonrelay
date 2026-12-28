import 'dart:convert';
import 'dart:ui';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character3d_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_design.dart';
import 'package:bruig/plugin_system/canvas/model/elements/object3d_element.dart';
import 'package:bruig/plugin_system/canvas/model/parallax_scenery.dart';
import 'package:bruig/plugin_system/canvas/model/stage_camera.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';
import 'package:bruig/plugin_system/canvas/model/stage_spot.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/stage3d/stage3d_staging.dart';
import 'package:bruig/plugin_system/canvas/render/stage3d/stage3d_view.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/elements_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// canvas_stage3d_test.dart is the 3D stage: its camera, characters standing
// on it -- placed, sorted, turned, dragged and posed as the camera sees
// them -- camera moves on the timeline, and a character on a flat page
// with its shadow and depth.
//
// A stage is a kind of background: a Background element showing one, or
// the canvas's own background. [stage] is the first.

const page = Rect.fromLTWH(0, 0, 1280, 720);

BackgroundElement stage(
        {StageCamera camera = const StageCamera(), ElementTrack? track}) =>
    BackgroundElement(
        ElementBase(
            id: "st", x: 0, y: 0, width: 1280, height: 720, track: track),
        backdrop: BackdropKind.stage,
        stage: StageSet(camera: camera));

/// stageIn is the stage "st" in [c]'s document, as it is drawn.
Carried<StageSet> stageIn(CanvasController c) =>
    (c.document.elementById("st")! as BackgroundElement).staged;

Character3dElement who(String id,
        {double x = 0, double z = 0, double facing = 0, String on = "st"}) =>
    Character3dElement(
        ElementBase(
            id: id,
            name: id,
            width: 200,
            height: 420,
            spot: on.isEmpty
                ? null
                : StageSpot(on, x: x, z: z, facing: facing)),
        design: CharacterDesign(
            id: "d", name: id, body: "Vivi", updated: DateTime(2026)));

void near(Offset a, Offset b, [double within = 0.01]) =>
    expect((a - b).distance, lessThan(within), reason: "$a is not $b");

void main() {
  group("the camera", () {
    test("it looks at the middle, and further is smaller", () {
      var view = StageView(page, const StageCamera());
      near(view.see(0, 1, 0).page, page.center);
      var close = view.see(0, 0, 2), far = view.see(0, 0, -2);
      expect(far.depth, greaterThan(close.depth));
      expect(view.scaleAt(far.depth), lessThan(view.scaleAt(close.depth)));
      expect(far.page.dy, lessThan(close.page.dy), reason: "the far floor is higher");
    });

    test("a spot on the floor goes to the page and back", () {
      for (var cam in [for (var s in cameraShots) s.camera]) {
        var view = StageView(page, cam);
        for (var (x, z) in [(0.0, 0.0), (1.5, -2.0), (-2.0, 1.0)]) {
          var seen = view.see(x, 0, z);
          if (seen.depth <= StageView.nearest) continue;
          var back = view.toFloor(seen.page)!;
          near(back, Offset(x, z), 1e-6);
        }
      }
      expect(StageView(page, const StageCamera()).toFloor(const Offset(640, 10)),
          isNull, reason: "above the horizon there is no floor");
    });

    test("what is behind the lens is cut off", () {
      var view = StageView(page, const StageCamera(distance: 2));
      var floor = view.polygon([
        (x: -6, y: 0, z: -6),
        (x: 6, y: 0, z: -6),
        (x: 6, y: 0, z: 6),
        (x: -6, y: 0, z: 6)
      ]);
      expect(floor.length, greaterThanOrEqualTo(3));
      for (var p in floor) {
        expect(p.dy.isFinite, isTrue);
      }
    });

    // Read back whole: canvas_element_reading_test.dart, on the filled
    // stage (element_samples' fullStage).
    test("a stage added goes in at the back", () {
      var c = CanvasController(const CanvasDocument().addElement(who("a", on: "")));
      addTearDown(c.dispose);
      c.addElement((newElement(ElementKind.background, c.document)
              as BackgroundElement)
          .withBackdrop(BackdropKind.stage));
      expect(c.document.elements.first,
          isA<BackgroundElement>().having((b) => b.isStage, "isStage", true));
    });
  });

  group("standing on a stage", () {
    test("it stands where the camera sees its spot, sized by distance", () {
      var els = [stage(), who("near", z: 2), who("far", z: -3)];
      var staging = Staging(els, 0);
      var n = staging.of(els[1])!;
      var f = staging.of(els[2])!;
      var view = StageView(page, const StageCamera());
      near(n.foot, view.see(0, 0, 2).page);
      expect(f.box.height, lessThan(n.box.height));
      expect(staging.inOrder.map((e) => e.id), ["st", "far", "near"],
          reason: "the far one first, so the near one is in front");
      expect(staging.of(who("lost", on: "gone")), isNull);
    });

    test("a camera move is keyed and eased, the rule a pose follows", () {
      var c = CanvasController(CanvasDocument(frames: 48).addElement(stage()));
      addTearDown(c.dispose);
      Carried<StageSet> get() => stageIn(c);
      c.putStage(c.stageFilmed(get(), const StageCamera(distance: 5)));
      expect(get().value.camera.distance, 5, reason: "not keyed yet: the setting");
      c.frame = 24;
      c.keyCamera(get());
      expect(c.document.elementById("st"), isA<BackgroundElement>(),
          reason: "keyed where it lives, on the Background element");
      c.putStage(c.stageFilmed(get(), const StageCamera(distance: 15)));
      expect(get().track!.keys.map((k) => k.frame), [0, 24]);
      expect(get().cameraAt(0).distance, 5);
      expect(get().cameraAt(24).distance, 15);
      expect(get().cameraAt(12).distance, closeTo(10, 1e-9));
      expect(c.hasCameraKey(get()), isTrue);
    });

    test("dragged, it moves across the floor", () {
      var c = CanvasController(const CanvasDocument().addElement(stage()).addElement(who("a")));
      addTearDown(c.dispose);
      var e = c.document.elementById("a")!;
      var box = Staging(c.document.elements, 0).of(e)!.box;
      var moved = c.movedTo(e, box.topLeft + const Offset(80, 30));
      expect(moved.base.spot!.x, greaterThan(0), reason: "to the right");
      expect(moved.base.spot!.z, greaterThan(0), reason: "down the page is nearer");
      var after = Staging([c.document.elementById("st")!, moved], 0).of(moved)!;
      expect(c.document.elementById("st"), isA<BackgroundElement>());
      var before = Staging(c.document.elements, 0).of(e)!.foot;
      near(after.foot, before + const Offset(80, 30), 0.5);
      expect(visualBoundsOf(moved, c.document.withElement(moved), 0), after.box);
      expect(hasOwnGeometry(moved, c.document.withElement(moved), 0), isFalse);
    });

    test("a new character stands on the stage, a step from the last", () {
      var doc = const CanvasDocument().addElement(stage());
      var first = newElement(ElementKind.character3d, doc);
      expect(first.base.spot?.stage, "st");
      var second = newElement(ElementKind.character3d, doc.addElement(first));
      expect(second.base.spot!.x, isNot(first.base.spot!.x));
    });
  });

  group("the panels", () {
    setUpAll(() => CanvasSection.openAll = true);
    tearDownAll(() => CanvasSection.openAll = false);

    Widget host(CanvasController c) => canvasApp(SizedBox(width: 420, child: designSidebar(c)));

    Future<void> tap(WidgetTester tester, String key) async {
      var f = find.byKey(ValueKey(key));
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets("the stage's camera, set and light", (tester) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(CanvasDocument(frames: 48).addElement(stage()));
      addTearDown(c.dispose);
      c.selectOnly("st");
      setTestScreen(tester, const Size(900, 3000));
      await tester.pumpWidget(host(c));
      await tester.pumpAndSettle();
      StageSet get() => stageIn(c).value;
      await tap(tester, "stageShot-Close-up");
      expect(get().camera.lens, cameraShots[2].camera.lens);
      await tap(tester, "stageYaw-more");
      expect(get().camera.yaw, 15);
      // What it looks at, moved across: and the shot is no longer the
      // shot it was.
      await tap(tester, "stageAimX-more");
      expect(get().camera.tx, 0.25);
      await tap(tester, "stageFloor-tiles");
      expect(get().pattern, FloorPattern.tiles);
      await tap(tester, "stageLight-goldenHour");
      expect(get().light, StageLight.goldenHour);
      c.frame = 10;
      await tester.pumpAndSettle();
      await tap(tester, "stageKey");
      expect(c.hasCameraKey(stageIn(c)), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets("a stage's globe orbits its camera", (tester) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(CanvasDocument(frames: 48).addElement(stage()));
      addTearDown(c.dispose);
      c.selectOnly("st");
      setTestScreen(tester, const Size(900, 3000));
      await tester.pumpWidget(host(c));
      await tester.pumpAndSettle();
      var pad = find.byKey(const ValueKey("stageOrbitPad"));
      await tester.ensureVisible(pad);
      await tester.pumpAndSettle();
      await tester.drag(pad, const Offset(60, 20));
      await tester.pumpAndSettle();
      expect(stageIn(c).value.camera.yaw, greaterThan(10));
      expect(stageIn(c).value.camera.pitch, greaterThan(const StageCamera().pitch));
    });

    testWidgets("an orbit step draws again the floors and lights, not the "
        "shots", semanticsEnabled: false, (tester) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(CanvasDocument(frames: 48).addElement(stage()));
      addTearDown(c.dispose);
      c.selectOnly("st");
      setTestScreen(tester, const Size(900, 3000));
      await tester.pumpWidget(host(c));
      await tester.pumpAndSettle();
      // Each tile's picture by its slot: a new id is a new picture.
      Map<String, String> pictures() => {
            for (var t in tester.widgetList<TileSnapshot>(
                find.byType(TileSnapshot, skipOffstage: false)))
              t.slot!: t.id,
          };
      var before = pictures();
      await tap(tester, "stageYaw-more");
      var after = pictures();
      var redrawn = {
        for (var slot in before.keys)
          if (after[slot] != before[slot]) slot.split("|").last.split(":").first,
      };
      expect(redrawn, {"FloorPattern", "StageLight"},
          reason: "the shots do not show the camera they are seen from");
    });

    const floorTiles = "the Floor tiles each draw their own floor";
    testWidgets(floorTiles, semanticsEnabled: false, (tester) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(CanvasDocument(frames: 48).addElement(stage()));
      addTearDown(c.dispose);
      c.selectOnly("st");
      setTestScreen(tester, const Size(900, 3000));
      await tester.pumpWidget(host(c));
      await tester.pumpAndSettle();
      var floors = tester.widget<CanvasTiles<FloorPattern>>(
          find.byWidgetPredicate((w) => w is CanvasTiles<FloorPattern>));
      var drawn = <String>{};
      await tester.runAsync(() async {
        for (var tile in floors.tiles) {
          var rec = PictureRecorder();
          tile.paint!(Canvas(rec), const Size(64, 40));
          var image = await rec.endRecording().toImage(64, 40);
          drawn.add((await image.toByteData())!.buffer.asUint8List().join(","));
          image.dispose();
        }
      });
      expect(drawn, hasLength(FloorPattern.values.length));
    });

  });

  group("the canvas background as a stage", () {
    CanvasDocument staged({StageCamera camera = const StageCamera()}) =>
        CanvasDocument(
            frames: 48,
            background: CanvasBackground(
                backdrop: BackdropKind.stage,
                stage: const CanvasBackground()
                    .withBackdrop(BackdropKind.stage)
                    .stage!
                    .copyWith(camera: camera)));

    test("it is saved, and what stands on it is drawn first", () {
      var doc = staged(camera: const StageCamera(yaw: 20))
          .addElement(const BackgroundElement(ElementBase(id: "panel")))
          .addElement(who("far", z: -3, on: backgroundStageId))
          .addElement(who("near", z: 2, on: backgroundStageId));
      var back = CanvasDocument.fromJson(doc.toJson());
      expect(back.background.isStage, isTrue);
      expect(back.background.toJson(), doc.background.toJson());
      var near = back.elementById("near")!;
      var at = stagedIn(back, near, 0)!;
      var view = StageView(page, const StageCamera(yaw: 20));
      expect((at.foot - view.see(0, 0, 2).page).distance, lessThan(0.01));
      expect(
          Staging.of(back, 0).inOrder.map((e) => e.id),
          ["far", "near", "panel"],
          reason: "behind everything, as the background is");
    });

    test("shown flat, it keeps its stage and nobody stands on it", () {
      var doc = staged(camera: const StageCamera(lens: 85));
      var flat = doc.copyWith(
          background: doc.background.copyWith(backdrop: BackdropKind.flat));
      expect(flat.background.stage!.camera.lens, 85);
      var a = who("a", on: backgroundStageId);
      expect(stagedIn(flat.addElement(a), a, 0), isNull);
      expect(stagedIn(doc.addElement(a), a, 0), isNotNull);
    });

    test("its camera is keyed on the background, and a drag walks", () {
      var c = CanvasController(
          staged().addElement(who("a", on: backgroundStageId)));
      addTearDown(c.dispose);
      Carried<StageSet> get() => c.stageOf(backgroundStageId)!;
      c.putStage(c.stageFilmed(get(), const StageCamera(distance: 5)));
      c.frame = 24;
      c.keyCamera(get());
      c.putStage(c.stageFilmed(get(), const StageCamera(distance: 15)));
      expect(c.document.background.stageTrack!.keys.map((k) => k.frame),
          [0, 24]);
      expect(get().cameraAt(12).distance, closeTo(10, 1e-9));
      c.frame = 0;
      var e = c.document.elementById("a")!;
      var box = stagedIn(c.document, e, 0)!.box;
      var moved = c.movedTo(e, box.topLeft + const Offset(60, 0));
      expect(moved.base.spot!.x, greaterThan(0));
    });

    // A background as an older file holds it: its stage and its scenery
    // each written as a whole element, its camera's keys on its own track.
    Map<String, dynamic> oldForm() => {
          "spec": {"style": "plain", "seed": 1},
          "backdrop": "parallax",
          "stage": {
            "kind": "stage",
            "id": "backgroundStage",
            "name": "3D stage",
            "x": 0.0,
            "y": 0.0,
            "w": 200.0,
            "h": 100.0,
            "aspect": false,
            "track": {
              "keys": [
                {
                  "f": 0,
                  "v": const StageCamera(distance: 5).channels,
                },
                {
                  "f": 24,
                  "v": const StageCamera(distance: 15).channels,
                },
              ]
            },
            "camera": {"yaw": 20.0, "pitch": 12.0, "distance": 7.0, "lens": 50.0},
            "floor": 4291408785,
            "pattern": "tiles",
            "size": 6.0,
            "wall": true,
            "wallColor": 4293516486,
            "sky": 4290765044,
            "light": "night"
          },
          "parallax": {
            "kind": "parallax",
            "id": "backgroundParallax",
            "name": "",
            "x": 0.0,
            "y": 0.0,
            "w": 200.0,
            "h": 100.0,
            "aspect": false,
            "track": {
              "keys": [
                {
                  "f": 0,
                  "v": {"cam.x": 0.0, "cam.y": 0.0, "cam.zoom": 1.0}
                },
                {
                  "f": 24,
                  "v": {"cam.x": 400.0, "cam.y": 0.0, "cam.zoom": 1.0}
                },
              ]
            },
            "camera": {"x": 0.0, "y": 0.0, "zoom": 1.0},
            "layers": [
              {
                "kind": "sky",
                "color": 4286561515,
                "color2": 4293063675,
                "scrollX": 0.0,
                "scrollY": 0.0,
                "anchor": "fill"
              },
              {
                "kind": "clouds",
                "color": 4294967295,
                "color2": 4292667375,
                "amount": 0.4,
                "scrollX": 0.08,
                "scrollY": 0.05,
                "autoX": -6.0,
                "anchor": "fill"
              },
              {"kind": "picture", "asset": "pic-1", "anchor": "bottom"}
            ]
          }
        };

    Future<List<int>> drawn(CanvasBackground bg, int frame) async {
      var rec = PictureRecorder();
      paintCanvasDocument(
          Canvas(rec), CanvasDocument(frames: 48, background: bg),
          frame: frame);
      var img = await rec.endRecording().toImage(320, 180);
      return (await img.toByteData())!.buffer.asUint8List();
    }

    test("an old file's whole-element stage and scenery open the same",
        () async {
      var bg = CanvasBackground.fromJson(oldForm());
      var stage = bg.stageOn(page), scenery = bg.parallaxOn(page);
      expect(bg.isParallax, isTrue);
      expect(stage.value.camera.yaw, 20);
      expect(stage.value.pattern, FloorPattern.tiles);
      expect(stage.value.light, StageLight.night);
      expect(stage.cameraAt(12).distance, closeTo(10, 1e-9),
          reason: "its camera's keys kept");
      expect(scenery.value.layers.map((l) => l.kind), [
        SceneryKind.sky,
        SceneryKind.clouds,
        SceneryKind.picture,
      ]);
      expect(bg.assetIds, {"pic-1"});
      expect(scenery.cameraAt(12).x, closeTo(200, 1e-9));
      // Saved again in today's form, and read back, it draws the same.
      var again = CanvasBackground.fromJson(
          jsonDecode(jsonEncode(bg.toJson())) as Map<String, dynamic>);
      expect(again.toJson(), bg.toJson());
      for (var shown in [bg, bg.withBackdrop(BackdropKind.stage)]) {
        var back = shown == bg ? again : again.withBackdrop(BackdropKind.stage);
        for (var frame in [0, 12]) {
          expect(await drawn(back, frame), await drawn(shown, frame),
              reason: "${shown.backdrop.name} on frame $frame");
        }
      }
    });

    test("it saves its stage and scenery as a Background element does",
        () {
      var bg = CanvasBackground.fromJson(oldForm());
      var json = bg.toJson();
      var element = BackgroundElement(const ElementBase(id: "b"),
          stage: bg.stage, parallax: bg.parallax);
      expect(json["stage"], element.props()["stage"]);
      expect(json["parallax"], element.props()["parallax"]);
      expect((json["stageTrack"]["keys"] as List).length, 2);
      expect((json["sceneryTrack"]["keys"] as List).length, 2);
    });

    test("a new character stands on it", () {
      var first = newElement(ElementKind.character3d, staged());
      expect(first.base.spot?.stage, backgroundStageId);
    });

    test("it is drawn in the pattern's place", () async {
      Future<List<int>> draw(CanvasDocument doc) async {
        var rec = PictureRecorder();
        paintCanvasDocument(Canvas(rec), doc);
        var img = await rec.endRecording().toImage(320, 180);
        return (await img.toByteData())!.buffer.asUint8List();
      }

      var doc = staged();
      var flat = doc.copyWith(
          background: doc.background.copyWith(backdrop: BackdropKind.flat));
      expect(await draw(doc), isNot(await draw(flat)));
      expect(await draw(flat), await draw(const CanvasDocument(frames: 48)),
          reason: "a stage kept but not shown changes nothing");
      expect(await draw(staged(camera: const StageCamera(yaw: 60))),
          isNot(await draw(doc)));
    });
  });

  group("choosing a stage", () {
    setUpAll(() => CanvasSection.openAll = true);
    tearDownAll(() => CanvasSection.openAll = false);

    Widget host(Widget child) => canvasApp(SizedBox(width: 420, child: child));

    Future<void> tap(WidgetTester tester, String key) async {
      var f = find.byKey(ValueKey(key));
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    void tall(WidgetTester tester) {
      setTestScreen(tester, const Size(900, 4000));
    }

    testWidgets("the canvas background turns into a stage and back",
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(const CanvasDocument(frames: 48));
      addTearDown(c.dispose);
      tall(tester);
      await tester.pumpWidget(host(designSidebar(c)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("addLayer")), findsOneWidget,
          reason: "a 2D background has its pattern layers");
      await tap(tester, "backdropKind-stage");
      expect(c.document.background.isStage, isTrue);
      expect(find.byKey(const ValueKey("addLayer")), findsNothing);
      expect(
          tester
              .widget<CanvasSection>(
                  find.byKey(const ValueKey("backgroundSection-layers")))
              .title,
          "3D stage",
          reason: "the top section is named by what the background is");
      await tap(tester, "stageShot-Close-up");
      expect(c.document.background.stage!.camera.lens,
          cameraShots[2].camera.lens);
      await tap(tester, "stageFloor-tiles");
      expect(c.document.background.stage!.pattern, FloorPattern.tiles);
      c.frame = 10;
      await tester.pumpAndSettle();
      await tap(tester, "stageKey");
      expect(c.hasCameraKey(c.stageOf(backgroundStageId)!), isTrue);
      await tap(tester, "backdropKind-flat");
      expect(c.document.background.isStage, isFalse);
      expect(c.document.background.stage!.pattern, FloorPattern.tiles,
          reason: "kept for coming back to");
      expect(find.byKey(const ValueKey("addLayer")), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("Add offers a 3D character and a 3D object", (tester) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(const CanvasDocument());
      addTearDown(c.dispose);
      tall(tester);
      await tester.pumpWidget(host(CanvasElementsPanel(controller: c)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(ElementKind.character3d.label));
      await tester.pump();
      expect(c.document.elements.last, isA<Character3dElement>());
      await tester.tap(find.text(ElementKind.object3d.label));
      await tester.pump();
      var object = c.document.elements.last as Object3dElement;
      expect(object.assetId, isEmpty,
          reason: "its model is chosen in its settings, from the library");
      expect(tester.takeException(), isNull);
    });
  });
}
