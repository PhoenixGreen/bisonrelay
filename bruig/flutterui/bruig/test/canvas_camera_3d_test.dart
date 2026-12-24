import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/camera_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/motion_presets.dart';
import 'package:bruig/plugin_system/canvas/model/stage_camera.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';
import 'package:bruig/plugin_system/canvas/model/stage_spot.dart';
import 'package:bruig/plugin_system/canvas/render/camera_3d.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/render/stage3d/stage3d_staging.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';

import 'support/canvas_app.dart';

// A Camera on a 3D stage lives in the scene: the stage's camera when
// played, exported or looked through, from where it stands -- turned round
// what it looks at by a turn, brought closer by a size, aimed at whoever it
// is on -- and the stage's own while editing.

const view = StageCamera(yaw: 10, pitch: 15, distance: 8, lens: 35);

BackgroundElement stage() => BackgroundElement(
    const ElementBase(id: "st", x: 0, y: 0, width: 1280, height: 720),
    backdrop: BackdropKind.stage,
    stage: StageSet(camera: const StageCamera(yaw: -30, distance: 12)));

CanvasController make() {
  var c = CanvasController(CanvasDocument(frames: 96, frameRate: 24, elements: [
    stage(),
    ShapeElement(const ElementBase(
        id: "hero",
        x: 900,
        y: 200,
        width: 100,
        height: 300,
        spot: StageSpot("st", x: 3, z: -2))),
    const CameraElement(ElementBase(id: "cam", width: 1280, height: 720),
        view: view),
  ]));
  addTearDown(c.dispose);
  return c;
}

Carried<StageSet> staged(CanvasController c) =>
    (c.document.elementById("st") as BackgroundElement).staged;

/// seenThrough is where [id] stands on the stage as the document's Camera
/// shows it on [frame].
Staged seenThrough(CanvasDocument doc, String id, {int frame = 0}) =>
    Staging.of(doc, frame, camera: cameraDirecting(doc))
        .of(doc.elementById(id)!)!;

/// filmed is what [cam] makes of the stage's camera on [frame].
StageCamera filmed(CanvasController c, CameraElement cam, int frame) {
  var s = staged(c);
  return camera3dAt(cam, s.cameraAt(frame), s.box, frame, c.document);
}

void main() {
  test("added on a stage, it stands where the stage's camera is", () {
    var doc = CanvasDocument(elements: [stage()]);
    var cam = newElement(ElementKind.camera, doc) as CameraElement;
    expect(cam.view?.yaw, -30);
    expect(cam.view?.distance, 12);
    var back = elementFromJson(cam.toJson()) as CameraElement;
    expect(back.view?.distance, 12, reason: "kept");
  });

  test("on a stage it is not a frame on the page", () {
    var c = make();
    expect(isStageScene(c.document), isTrue);
    expect(sceneFraming(c.document, 0), isNull);
  });

  test("drawn through it, the stage sees through it; not otherwise", () {
    var c = make();
    var s = staged(c);
    expect(s.cameraAt(0).yaw, -30, reason: "editing: its own");
    var seen = cameraDirecting(c.document)(s, 0);
    expect((seen.yaw, seen.distance, seen.pitch, seen.lens), (10, 8, 15, 35),
        reason: "its own view, whole");
    var alone = c.document.removeElement("cam");
    expect(cameraDirecting(alone)(s, 0).yaw, -30, reason: "no Camera");
  });

  test("a turn orbits; a size brings it closer", () {
    var c = make();
    var clip = MotionClip.ofKind("m", MotionKind.camera, name: "m")
        .copyWith(length: 1, keys: {
      MotionProp.turn: const [
        MotionKey(0, MotionNumber(0)),
        MotionKey(1, MotionNumber(90)),
      ],
      MotionProp.scale: const [
        MotionKey(0, MotionNumber(1)),
        MotionKey(1, MotionNumber(2)),
      ],
    });
    c.setMotion("cam", ElementMotion(clips: [clip]));
    c.placeClip("cam", "m", seconds: 0);
    var cam = c.document.elementById("cam") as CameraElement;
    var at = filmed(c, cam, 24);
    expect(at.yaw, closeTo(100, 1e-6));
    expect(at.distance, closeTo(4, 1e-6));
  });

  test("pushed in on someone, it ends aimed at where they stand", () {
    var c = make();
    var id =
        c.newClip("cam", preset: presetNamed("Push in on…"), target: "hero");
    c.placeClip("cam", id, seconds: 0);
    var cam = c.document.elementById("cam") as CameraElement;
    var start = filmed(c, cam, 0);
    expect((start.tx, start.tz), (0, 0), reason: "where it stood");
    var end = filmed(c, cam, 48);
    expect(end.tx, closeTo(3, 1e-6));
    expect(end.tz, closeTo(-2, 1e-6));
    expect(end.distance, closeTo(8 / 1.7, 1e-6), reason: "and closer");
    var half = filmed(c, cam, 18);
    expect(half.tx, inExclusiveRange(0.1, 2.9), reason: "on its way");
  });

  test("shaken, it pans and comes back", () {
    var c = make();
    var id = c.newClip("cam", preset: presetNamed("Camera shake"));
    c.placeClip("cam", id, seconds: 0);
    var cam = c.document.elementById("cam") as CameraElement;
    var mid = filmed(c, cam, 2);
    expect(mid.tx != 0 || mid.tz != 0, isTrue);
    var after = filmed(c, cam, 30);
    expect((after.tx, after.tz), (0, 0));
  });

  testWidgets("played, a press finds what stands on it where it is seen",
      semanticsEnabled: false, (tester) async {
    var c = make();
    var seen = seenThrough(c.document, "hero").box;
    var own = stagedIn(c.document, c.document.elementById("hero")!, 0)!.box;
    expect(seen.overlaps(own), isFalse, reason: "the Camera moves it");
    var key = GlobalKey<CanvasStageState>();
    setTestScreen(tester, const Size(1280, 800));
    await tester.pumpWidget(canvasApp(SizedBox(
        width: 1280,
        height: 800,
        child: CanvasStage(key: key, controller: c))));
    await tester.pumpAndSettle();
    c.play();
    await tester.pump();
    await tester.tapAt(key.currentState!.toStagePoint(seen.center));
    await tester.pump();
    c.pause();
    expect(c.selection, {"hero"});
    await tester.pumpWidget(const SizedBox());
  });

  test("exported, what stands on it is drawn where the Camera sees it",
      () async {
    var c = make();
    var hero = c.document.elementById("hero") as ShapeElement;
    var doc =
        c.document.withElement(hero.copyWith(fill: const Color(0xFFFF0000)));
    var seen = seenThrough(doc, "hero").box.center;
    var own = stagedIn(doc, hero, 0)!.box.center;
    var image = await renderFrame(doc, scale: 0.25);
    var bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    bool red(Offset p) {
      var i = ((p.dy / 4).round() * image.width + (p.dx / 4).round()) * 4;
      var px = bytes.buffer.asUint8List();
      return px[i] > 200 && px[i + 1] < 60 && px[i + 2] < 60;
    }

    expect(red(seen), isTrue);
    expect(red(own), isFalse);
    image.dispose();
  });

  test("in a run of scenes, one with no Camera is seen through its own stage's",
      () async {
    var hero = ShapeElement(
        const ElementBase(
            id: "hero",
            x: 900,
            y: 200,
            width: 100,
            height: 300,
            spot: StageSpot("st", x: 3, z: -2)),
        fill: const Color(0xFFFF0000));
    var doc = CanvasDocument(frameRate: 24, scenes: [
      CanvasScene(id: "a", frames: 24, elements: [
        stage(),
        const CameraElement(ElementBase(id: "cam", width: 1280, height: 720),
            view: view),
      ]),
      CanvasScene(id: "b", frames: 24, elements: [stage(), hero]),
    ]);
    var own = stagedIn(doc.goToScene(1), hero, 0)!.box.center;
    var image = await renderFrame(doc, frame: 36, scale: 0.25);
    var bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    var i = ((own.dy / 4).round() * image.width + (own.dx / 4).round()) * 4;
    var px = bytes.buffer.asUint8List();
    expect((px[i] > 200, px[i + 1] < 60), (true, true),
        reason: "not through the other scene's Camera");
    image.dispose();
  });

  test("exported, the stage is drawn through it", () async {
    var c = make();
    var looked = c.document.withElement(
        (c.document.elementById("cam") as CameraElement)
            .withView(view.copyWith(pitch: 70, yaw: 90, distance: 4)));
    var without = c.document.removeElement("cam");
    Future<List<int>> pixels(CanvasDocument d) async {
      var image = await renderFrame(d, scale: 0.25);
      var bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return bytes!.buffer.asUint8List();
    }

    var a = await pixels(looked), b = await pixels(without);
    var differ = 0;
    for (var i = 0; i < a.length; i += 4) {
      if ((a[i] - b[i]).abs() + (a[i + 1] - b[i + 1]).abs() > 30) differ++;
    }
    expect(differ, greaterThan(a.length ~/ 4 ~/ 20),
        reason: "a stage seen from above, not from its own camera");
  });
}
