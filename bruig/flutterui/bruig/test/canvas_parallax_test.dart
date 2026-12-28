import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';
import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_removal.dart';
import 'package:bruig/plugin_system/canvas/model/parallax_scenery.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/stage_camera.dart';
import 'package:bruig/plugin_system/canvas/presets/parallax_looks.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/generators.dart'
    show paintProcedural, proceduralPaints;
import 'package:bruig/plugin_system/canvas/render/parallax_painter.dart';
import 'package:bruig/plugin_system/canvas/render/raster_cache.dart'
    show pixelCanvas;
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// _failingYet are tests of what is still wrong, by name, each with what
/// is: skipped until it is put right.
const _failingYet = <String, String>{};

/// _apart is how many pixels differ between two pictures of one size.
int _apart(Uint8List a, Uint8List b) {
  var n = 0;
  for (var i = 0; i + 3 < a.length; i += 4) {
    if (a[i] != b[i] ||
        a[i + 1] != b[i + 1] ||
        a[i + 2] != b[i + 2] ||
        a[i + 3] != b[i + 3]) {
      n++;
    }
  }
  return n;
}

// canvas_parallax_test.dart is the parallax background: layers of scenery
// moving by their share of the camera's move, drifting by themselves, going
// on for ever without a seam, and a camera keyed on the timeline -- on the
// canvas's own background and on a Background element.

const page = Rect.fromLTWH(0, 0, 640, 360);

ParallaxScenery scenery(List<ParallaxLayer> layers,
        {ParallaxCamera camera = const ParallaxCamera()}) =>
    ParallaxScenery(camera: camera, layers: layers);

Future<Uint8List> draw(ParallaxScenery p, {int frame = 0}) async {
  var rec = PictureRecorder();
  paintParallax(Canvas(rec), page, p, frame);
  var img = await rec.endRecording().toImage(640, 360);
  return (await img.toByteData())!.buffer.asUint8List();
}

/// alpha is the coverage of the pixel at (x, y) in [rgba].
int alpha(Uint8List rgba, int x, int y) => rgba[(y * 640 + x) * 4 + 3];

void main() {
  group("the model", () {
    test("both kinds of background carry it, and own its pictures", () {
      var p = scenery([
        const ParallaxLayer(kind: SceneryKind.picture, assetId: "pic2"),
      ]);
      var el = const BackgroundElement(ElementBase(id: "bg")).withParallax(p);
      var elBack = elementFromJson(el.toJson()) as BackgroundElement;
      expect(elBack.isParallax, isTrue);
      expect(elBack.toJson(), el.toJson());
      expect(elBack.assetIds, {"pic2"},
          reason: "or the picture store sweeps it away");

      var doc = CanvasDocument(
          background: CanvasBackground(
              backdrop: BackdropKind.parallax,
              parallax: p));
      var docBack = CanvasDocument.fromJson(doc.toJson());
      expect(docBack.background.isParallax, isTrue);
      expect(docBack.background.toJson(), doc.background.toJson());
      expect(docBack.background.assetIds, contains("pic2"));
    });

    test("a ridge ends where it begins, so its tiles join", () {
      for (var kind in [SceneryKind.mountains, SceneryKind.hills]) {
        for (var seed in [1, 7, 42]) {
          var l = ParallaxLayer(kind: kind, seed: seed, amount: 0.8);
          expect(ridge(l, 0), closeTo(ridge(l, 1), 1e-9),
              reason: "${kind.name} seed $seed");
        }
      }
    });

    test("it moves by its share of the camera, and drifts by itself", () {
      const cam = ParallaxCamera(x: 200, y: 40);
      expect(layerShift(const ParallaxLayer(scrollX: 0, scrollY: 0), cam, 0),
          Offset.zero);
      expect(
          layerShift(const ParallaxLayer(scrollX: 0.5, scrollY: 0.25), cam, 0),
          const Offset(-100, -10));
      expect(
          layerShift(
              const ParallaxLayer(scrollX: 0, scrollY: 0, autoX: 10), cam, 3),
          const Offset(30, 0));
      expect(layerZoom(const ParallaxLayer(scrollX: 0, scrollY: 0),
              const ParallaxCamera(zoom: 2)),
          1, reason: "the sky does not come nearer");
    });

    test("a layer and its camera are held to the panel's ranges", () {
      var layer = const ParallaxLayer().copyWith(
          autoX: 1e9, autoY: -1e9, offset: const Offset(1e9, -1e9));
      expect([layer.autoX, layer.autoY], [ParallaxAmounts.drift.most,
          ParallaxAmounts.drift.least]);
      expect(layer.offset, Offset(ParallaxAmounts.offset.most,
          ParallaxAmounts.offset.least));
      var camera = const ParallaxCamera().copyWith(x: 1e9, y: -1e9);
      expect([camera.x, camera.y], [ParallaxAmounts.camera.most,
          ParallaxAmounts.camera.least]);
      // A nudge the panel offers comes back as it was set.
      var nudged = const ParallaxLayer().copyWith(offset: const Offset(9000, -9000));
      expect(ParallaxLayer.fromJson(nudged.toJson()).offset, nudged.offset);
    });

    test("two layers are the same exactly when every setting is", () {
      const base = ParallaxLayer(
          name: "Back", kind: SceneryKind.pattern, assetId: "pic1");
      var again = ParallaxLayer.fromJson(base.toJson());
      expect(again, base);
      expect(again.hashCode, base.hashCode);
      var changed = <ParallaxLayer>[
        base.copyWith(name: "Front"),
        base.copyWith(kind: SceneryKind.hills),
        base.copyWith(color: const Color(0xFF000001)),
        base.copyWith(color2: const Color(0xFF000001)),
        base.copyWith(height: 0.5),
        base.copyWith(amount: 0.25),
        base.copyWith(seed: 2),
        base.copyWith(assetId: "pic2"),
        base.copyWith(spec: base.spec.shuffled()),
        base.copyWith(scrollX: 0.75),
        base.copyWith(scrollY: 0.75),
        base.copyWith(repeatX: false),
        base.copyWith(repeatY: true),
        base.copyWith(autoX: 3),
        base.copyWith(autoY: 3),
        base.copyWith(loopDrift: false),
        base.copyWith(offset: const Offset(1, 0)),
        base.copyWith(size: 2),
        base.copyWith(anchor: LayerAnchor.top),
        base.copyWith(opacity: 0.5),
        base.copyWith(visible: false),
      ];
      for (var (i, other) in changed.indexed) {
        expect(other, isNot(base), reason: "change $i");
      }
    });

    test("a layer whose place is endless draws nothing of itself", () {
      var p = scenery(const [
        ParallaxLayer(kind: SceneryKind.hills, offset: Offset(double.infinity, 0)),
      ]);
      var rec = PictureRecorder();
      paintParallax(Canvas(rec), page, p, 0);
      rec.endRecording().dispose();
    });

    test("only a keyed camera, a drift or a moving pattern moves it", () {
      expect(parallaxLooks[1].scenery.moves(null), isFalse);
      expect(parallaxLooks[0].scenery.moves(null), isTrue,
          reason: "its clouds drift");
      var keyed = ElementTrack([
        Keyframe(frame: 0).withValue(cameraChannel("x"), 0),
      ]);
      expect(parallaxLooks[1].scenery.moves(keyed), isTrue);
    });
  });

  group("drawing it", () {
    test("a sky stays put and the ground moves with the camera", () async {
      const sky = ParallaxLayer(
          kind: SceneryKind.sky,
          scrollX: 0,
          scrollY: 0,
          anchor: LayerAnchor.fill);
      const hills = ParallaxLayer(kind: SceneryKind.hills, scrollX: 1);
      expect(
          await draw(scenery([sky], camera: const ParallaxCamera(x: 333))),
          await draw(scenery([sky])));
      expect(
          await draw(scenery([hills], camera: const ParallaxCamera(x: 333))),
          isNot(await draw(scenery([hills]))));
    });

    test("repeated, it goes on for ever; not, the camera passes it",
        () async {
      const ground = ParallaxLayer(
          kind: SceneryKind.ground, height: 0.2, scrollX: 1, amount: 0);
      var far = await draw(
          scenery([ground], camera: const ParallaxCamera(x: 7777)));
      for (var x = 0; x < 640; x += 7) {
        expect(alpha(far, x, 355), 255, reason: "no gap at x $x");
      }
      var gone = await draw(scenery([ground.copyWith(repeatX: false)],
          camera: const ParallaxCamera(x: 7777)));
      expect(alpha(gone, 320, 355), 0);
    });

    test("clouds drift from frame to frame", () async {
      const clouds = ParallaxLayer(
          kind: SceneryKind.clouds,
          scrollX: 0,
          autoX: 40,
          anchor: LayerAnchor.fill);
      expect(await draw(scenery([clouds]), frame: 30),
          isNot(await draw(scenery([clouds]))));
    });

    test("a hidden layer is not drawn", () async {
      const hills = ParallaxLayer(kind: SceneryKind.hills);
      expect(await draw(scenery([hills.copyWith(visible: false)])),
          await draw(scenery(const [])));
    });

    test("the canvas background draws it, behind everything", () async {
      Future<Uint8List> doc(CanvasBackground bg) async {
        var rec = PictureRecorder();
        paintCanvasDocument(
            Canvas(rec), CanvasDocument(frames: 48, background: bg));
        var img = await rec.endRecording().toImage(320, 180);
        return (await img.toByteData())!.buffer.asUint8List();
      }

      var p = parallaxLooks[2].scenery;
      var shown = CanvasBackground(backdrop: BackdropKind.parallax, parallax: p);
      var kept = CanvasBackground(parallax: p);
      expect(await doc(shown), isNot(await doc(kept)));
      expect(await doc(kept), await doc(const CanvasBackground()),
          reason: "kept but not shown changes nothing");
    });
  });

  // the owner: the clouds jumped each time the timeline went back to its start.
  group("drift round the loop", () {
    test("evened out to whole tiles in the loop, never to none", () {
      // 300 frames at 30 is ten seconds; a 1280 tile at 100 a second would
      // be 1000 -- the nearest whole tile is one: 128 a second.
      expect(loopedDrift(100, 1280, 300, 30), closeTo(128, 1e-9));
      expect(loopedDrift(-300, 1280, 300, 30), closeTo(-256, 1e-9));
      expect(loopedDrift(5, 1280, 300, 30), closeTo(128, 1e-9),
          reason: "slow, but still drifting");
      expect(loopedDrift(0, 1280, 300, 30), 0);
    });

    test("the loop is from a Loop back's target, or the whole timeline", () {
      expect(parallaxLoopFrames(const CanvasDocument(frames: 300)), 300);
      expect(
          parallaxLoopFrames(const CanvasDocument(frames: 300, actions: [
            TimelineAction(frame: 10, kind: TimelineActionKind.stop),
            TimelineAction(
                frame: 299, kind: TimelineActionKind.loop, target: 60),
          ])),
          239);
    });

    test("where it loops from, it is where it loops to", () {
      const layer = ParallaxLayer(kind: SceneryKind.clouds, autoX: 90);
      const camera = ParallaxCamera();
      var tile = 1280.0;
      var speed = loopedDrift(layer.autoX, tile, 239, 30);
      var at = layer.copyWith(autoX: speed);
      var from = layerShift(at, camera, 299 / 30).dx;
      var to = layerShift(at, camera, 60 / 30).dx;
      var tiles = (from - to) / tile;
      expect(tiles, closeTo(tiles.roundToDouble(), 1e-9));
      // And kept, or let go.
      expect(ParallaxLayer.fromJson(layer.toJson()).loopDrift, isTrue);
      expect(
          ParallaxLayer.fromJson(layer.copyWith(loopDrift: false).toJson())
              .loopDrift,
          isFalse);
    });
  });

  group("its camera", () {
    test("is keyed on the canvas background, and pans across in one press",
        () {
      var c = CanvasController(CanvasDocument(
          frames: 48,
          background: CanvasBackground(
              backdrop: BackdropKind.parallax,
              parallax: parallaxLooks[1].scenery)));
      addTearDown(c.dispose);
      Carried<ParallaxScenery> get() => c.parallaxOf(backgroundParallaxId)!;
      c.putBackdrop(c.parallaxFilmed(get(), const ParallaxCamera(x: 50)));
      expect(get().value.camera.x, 50, reason: "not keyed yet: the setting");
      c.panAcross(get(), 900);
      expect(c.document.background.sceneryTrack!.keys.map((k) => k.frame),
          [0, 47]);
      expect(get().cameraAt(0).x, 50);
      expect(get().cameraAt(47).x, 950);
      c.frame = 20;
      c.putBackdrop(c.parallaxFilmed(get(), const ParallaxCamera(x: 0)));
      expect(get().track!.keys.map((k) => k.frame), [0, 20, 47],
          reason: "once keyed, a change is made on the frame looked at");
      expect(c.hasCameraKey(get()), isTrue);
      c.clearCameraKey(get());
      expect(c.hasCameraKey(get()), isFalse);
    });

    test("on a Background element, its keys are on the element's track", () {
      var bg = const BackgroundElement(
              ElementBase(id: "bg", width: 640, height: 360))
          .withParallax(parallaxLooks[3].scenery);
      var c = CanvasController(CanvasDocument(frames: 48).addElement(bg));
      addTearDown(c.dispose);
      c.frame = 12;
      c.keyCamera(c.parallaxOf("bg")!);
      var after = c.document.elementById("bg")!;
      expect(after, isA<BackgroundElement>());
      expect(after.track!.keys.map((k) => k.frame), [0, 12]);
    });
  });

  group("the panel", () {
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

    testWidgets("the background becomes scenery, edited layer by layer",
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(const CanvasDocument(frames: 48));
      addTearDown(c.dispose);
      setTestScreen(tester, const Size(900, 5000));
      await tester.pumpWidget(host(c));
      await tester.pumpAndSettle();
      ParallaxScenery get() => c.document.background.parallax!;

      String topTitle() => tester
          .widget<CanvasSection>(
              find.byKey(const ValueKey("backgroundSection-layers")))
          .title;
      expect(topTitle(), "Pattern layers");
      await tap(tester, "backdropKind-parallax");
      expect(c.document.background.isParallax, isTrue);
      expect(get().layers, parallaxLooks.first.layers,
          reason: "a whole scene to start from");
      expect(c.document.background.stage, isNull,
          reason: "no stage was asked for");
      expect(topTitle(), "Scenery layers");
      expect(find.byKey(const ValueKey("addLayer")), findsNothing,
          reason: "the pattern's layers are not offered");

      await tap(tester, "parallaxLook-Night city");
      expect(get().layers, parallaxLooks[2].layers);

      // The front layer is the one picked; take it nearer than nothing,
      // then further, hide it, and add one.
      var n = get().layers.length;
      await tap(tester, "parallaxDown-${n - 1}");
      expect(get().layers[n - 2], parallaxLooks[2].layers[n - 1]);
      await tap(tester, "parallaxUp-${n - 2}");
      expect(get().layers, parallaxLooks[2].layers);
      await tap(tester, "parallaxEye-0");
      expect(get().layers[0].visible, isFalse);
      var add = find.byKey(const ValueKey("parallaxAdd"));
      await tester.ensureVisible(add);
      tester
          .widget<CanvasDropdown<SceneryKind?>>(add)
          .onChanged(SceneryKind.clouds);
      await tester.pumpAndSettle();
      expect(get().layers.last.kind, SceneryKind.clouds);

      await tap(tester, "parallax-scrollX-more");
      expect(get().layers.last.scrollX, closeTo(0.15, 1e-9));
      await tap(tester, "parallaxRepeatX");
      expect(get().layers.last.repeatX, isFalse);

      await tap(tester, "parallaxCamX-more");
      expect(get().camera.x, 50);
      await tap(tester, "parallaxPanAcross");
      expect(c.document.background.sceneryTrack!.keys.length, 2);

      await tap(tester, "backdropKind-flat");
      expect(c.document.background.isParallax, isFalse);
      expect(get().layers.last.kind, SceneryKind.clouds,
          reason: "kept for coming back to");
      expect(tester.takeException(), isNull);
    });

    testWidgets("a Background element becomes scenery", (tester) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(const CanvasDocument(frames: 48).addElement(
          const BackgroundElement(
              ElementBase(id: "bg", width: 640, height: 360))));
      addTearDown(c.dispose);
      c.selectOnly("bg");
      setTestScreen(tester, const Size(900, 5000));
      await tester.pumpWidget(host(c));
      await tester.pumpAndSettle();
      BackgroundElement get() =>
          c.document.elementById("bg")! as BackgroundElement;
      await tap(tester, "backdropKind-parallax");
      expect(get().isParallax, isTrue);
      expect(get().stage, isNull, reason: "no stage was asked for");
      c.frame = 10;
      await tester.pumpAndSettle();
      await tap(tester, "parallaxKey");
      expect(get(), isA<BackgroundElement>());
      expect(get().track!.keys.map((k) => k.frame), [0, 10]);
      expect(tester.takeException(), isNull);
    });

    // The picture is written into the layer as it is when the dialog
    // answers, not as it was when the button was pressed.
    testWidgets("a picture picked for a layer keeps what changed while it "
        "was being chosen", semanticsEnabled: false, (tester) async {
      SharedPreferences.setMockInitialValues({});
      var root = Directory.systemTemp.createTempSync("canvas_parallax_pick");
      CanvasStorage.rootOverride = root.path;
      addTearDown(() {
        CanvasStorage.rootOverride = null;
        root.deleteSync(recursive: true);
      });
      var c = CanvasController(CanvasDocument(
          frames: 48,
          background: CanvasBackground(
              backdrop: BackdropKind.parallax,
              parallax: ParallaxScenery(layers: const [ParallaxLayer(kind: SceneryKind.picture)]))));
      addTearDown(c.dispose);
      setTestScreen(tester, const Size(900, 5000));
      await tester.pumpWidget(host(c));
      await tester.pumpAndSettle();
      var pick = find.byKey(const ValueKey("parallaxFromPictures"));
      await tester.ensureVisible(pick);
      await tester.pumpAndSettle();
      await tester.tap(pick);
      await tester.pump(const Duration(milliseconds: 300));

      var bg = c.document.background;
      c.setBackground(bg.copyWith(
          parallax: bg.parallax!
              .withLayer(0, bg.parallax!.layers[0].copyWith(scrollX: 2))));
      await tester.pump();
      Navigator.of(tester.element(find.byType(AlertDialog))).pop("pic1");
      await tester.pump(const Duration(milliseconds: 300));

      var layer = c.document.background.parallax!.layers[0];
      expect(layer.assetId, "pic1");
      expect(layer.scrollX, 2, reason: "set while the dialog was open");
    });
  });

  // Received scenery is drawn whatever it holds: one bad number must not
  // make every paint of the canvas throw.
  group("received scenery", () {
    /// received is a Background element read from a file whose scenery
    /// has one hills layer with [layer]'s fields and a camera of [camera],
    /// a number written there as 1e999 arriving as Infinity.
    BackgroundElement received(Map<String, Object> layer,
        {Map<String, Object> camera = const {}}) {
      var text = jsonEncode({
        "kind": ElementKind.background.name,
        "id": "bg",
        "w": 320,
        "h": 180,
        "backdrop": "parallax",
        "parallax": {
          "camera": camera,
          "layers": [
            {"kind": "hills", ...layer}
          ],
        },
      }).replaceAll('"1e999"', "1e999");
      return elementFromJson(jsonDecode(text) as Map<String, dynamic>)
          as BackgroundElement;
    }

    for (var (what, layer, camera) in <(String, Map<String, Object>,
        Map<String, Object>)>[
      ("an offset of 1e999", {"offset": ["1e999", 0]}, {}),
      ("a camera at 1e308 moving it four times over", {"scrollX": 4},
          {"x": 1e308}),
      ("a drift of 1e308", {"autoX": 1e308}, {}),
    ]) {
      var name = "a layer received with $what is drawn without throwing";
      test(name, () async {
        var e = received(layer, camera: camera);
        var doc = CanvasDocument(frames: 48).addElement(e);
        for (var frame in const [0, 24]) {
          var rec = PictureRecorder();
          paintCanvasDocument(Canvas(rec), doc, frame: frame);
          rec.endRecording().dispose();
        }
      }, skip: _failingYet[name]);
    }
  });

  group("still pattern tiles", () {
    /// patterns are [count] still pattern layers, each its own.
    List<ParallaxLayer> patterns(int count) => [
          for (var i = 0; i < count; i++)
            ParallaxLayer(
                kind: SceneryKind.pattern,
                spec: ProceduralSpec(style: ProceduralStyle.dotGrid, seed: i),
                anchor: LayerAnchor.fill,
                scrollX: 0.2 * i),
        ];

    setUp(clearParallaxPatterns);
    tearDown(clearParallaxPatterns);

    {
      const count = maxParallaxLayers;
      var name = "$count still pattern layers, with their panel open, are "
          "made once and not again on the next frame";
      testWidgets(name, semanticsEnabled: false, (tester) async {
        SharedPreferences.setMockInitialValues({});
        CanvasSection.openAll = true;
        addTearDown(() => CanvasSection.openAll = false);
        var e = BackgroundElement(
            const ElementBase(id: "bg", width: 640, height: 360),
            backdrop: BackdropKind.parallax,
            parallax: ParallaxScenery(layers: patterns(count)));
        var c = CanvasController(
            const CanvasDocument(frames: 48).addElement(e));
        addTearDown(c.dispose);
        c.selectOnly("bg");
        setTestScreen(tester, const Size(420, 5000));
        await tester.pumpWidget(
            canvasApp(SizedBox(width: 420, child: designSidebar(c))));
        await tester.pumpAndSettle();
        // What one frame makes as it plays, the panel built again for it
        // and the page drawn, less the page's own pattern behind.
        int paints(CanvasDocument doc, int at) {
          var before = proceduralPaints;
          var rec = PictureRecorder();
          paintCanvasDocument(Canvas(rec), doc, frame: at);
          rec.endRecording().dispose();
          return proceduralPaints - before;
        }

        Future<int> frame(int at) async {
          var before = proceduralPaints;
          c.frame = at;
          await tester.pump();
          paints(c.document, at);
          return proceduralPaints -
              before -
              paints(const CanvasDocument(frames: 48), at);
        }

        await frame(1);
        expect(await frame(2), 0,
            reason: "every tile was made on the frame before");
      }, skip: _failingYet[name] != null);
    }

    test("a pattern layer seen at twice the size is as sharp as the pattern",
        () async {
      const box = Rect.fromLTWH(0, 0, 160, 90);
      var spec = const ProceduralSpec(style: ProceduralStyle.dotGrid, seed: 3);
      var e = BackgroundElement(
          const ElementBase(id: "bg", width: 160, height: 90),
          backdrop: BackdropKind.parallax,
          parallax: ParallaxScenery(layers: [
            ParallaxLayer(
                kind: SceneryKind.pattern,
                spec: spec,
                anchor: LayerAnchor.fill,
                scrollX: 0,
                scrollY: 0,
                repeatX: false),
          ]));
      // Made into a picture of its own pixels, as a frame on the screen is.
      Future<Uint8List> twice(void Function(Canvas) paint) async {
        var rec = PictureRecorder();
        paint(pixelCanvas(rec)..scale(2));
        var img = await rec.endRecording().toImage(320, 180);
        return (await img.toByteData())!.buffer.asUint8List();
      }

      var layer = await twice((canvas) => paintCanvasDocument(
          canvas, const CanvasDocument(frames: 48).addElement(e)));
      var pattern = await twice((canvas) => paintProcedural(canvas, box, spec));
      expect(_apart(layer, pattern), 0,
          reason: "pixels apart from the pattern drawn at that size");
    }, skip: _failingYet["a pattern layer seen at twice the size is as "
        "sharp as the pattern"]);

    testWidgets(
        "an export draws a pattern layer at its own detail, whatever the "
        "editor drew", semanticsEnabled: false, (tester) async {
      // Wider than the editor works a lit surface out across, so its
      // detail and an export's differ.
      var doc = CanvasDocument(
          frames: 48,
          background: CanvasBackground(
              backdrop: BackdropKind.parallax,
              parallax: ParallaxScenery(layers: [
                    const ParallaxLayer(
                        kind: SceneryKind.pattern,
                        spec: ProceduralSpec(style: ProceduralStyle.metal),
                        anchor: LayerAnchor.fill,
                        scrollX: 0,
                        scrollY: 0),
                  ])));
      late List<int> afterEditor, fresh;
      await tester.runAsync(() async {
        Future<List<int>> export() async {
          var img = await renderFrame(doc);
          var bytes = (await img.toByteData())!.buffer.asUint8List();
          img.dispose();
          return bytes;
        }

        var rec = PictureRecorder();
        paintCanvasDocument(Canvas(rec), doc);
        rec.endRecording().dispose();
        afterEditor = await export();
        clearParallaxPatterns();
        fresh = await export();
      });
      expect(_apart(Uint8List.fromList(afterEditor), Uint8List.fromList(fresh)),
          0,
          reason: "pixels apart from an export with nothing drawn before");
    }, skip: _failingYet["an export draws a pattern layer at its own detail, "
        "whatever the editor drew"] != null);
    /// tiled is [layer] alone on a white page of 161 by 91, drawn [zoom]
    /// times over into a picture of its own pixels.
    Future<Uint8List> tiled(ParallaxLayer layer,
        {double zoom = 1, CanvasImageSource? images}) async {
      var doc = CanvasDocument(
          frames: 48,
          background: CanvasBackground(
              backdrop: BackdropKind.parallax,
              parallax: ParallaxScenery(layers: [layer])));
      var rec = PictureRecorder();
      var canvas = pixelCanvas(rec)..scale(zoom);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 161, 91),
          Paint()..color = const Color(0xFFFFFFFF));
      paintCanvasDocument(canvas, doc, images: images);
      var img = await rec
          .endRecording()
          .toImage((161 * zoom).round(), (91 * zoom).round());
      var bytes = (await img.toByteData())!.buffer.asUint8List();
      img.dispose();
      return bytes;
    }

    /// _farthest is how far apart in any channel the most different pixel
    /// of [rgba] is from its first.
    int farthest(Uint8List rgba) {
      var most = 0;
      for (var i = 0; i + 3 < rgba.length; i++) {
        most = math.max(most, (rgba[i] - rgba[i % 4]).abs());
      }
      return most;
    }

    // Tiles a third of a pixel off the grid: one of a single colour shows no
    // line where two tiles meet.
    for (var zoom in const [1.0, 2.0]) {
      test("a plain pattern layer tiled off the pixel grid shows no join at "
          "zoom $zoom", () async {
        var bytes = await tiled(
            const ParallaxLayer(
                kind: SceneryKind.pattern,
                spec: ProceduralSpec(
                    background: Color(0xFF203040), vignette: 0),
                anchor: LayerAnchor.fill,
                size: 0.37,
                repeatY: true,
                offset: Offset(0.33, 0.33)),
            zoom: zoom);
        expect(farthest(bytes), lessThanOrEqualTo(2),
            reason: "a tile's edge differs from its middle");
      });
    }

    test("a picture layer tiled off the pixel grid shows no join", () async {
      var rec = PictureRecorder();
      Canvas(rec).drawRect(const Rect.fromLTWH(0, 0, 8, 8),
          Paint()..color = const Color(0xFF203040));
      var picture = await rec.endRecording().toImage(8, 8);
      addTearDown(picture.dispose);
      var bytes = await tiled(
          const ParallaxLayer(
              kind: SceneryKind.picture,
              assetId: "plain",
              anchor: LayerAnchor.fill,
              size: 0.37,
              repeatY: true,
              offset: Offset(0.33, 0.33)),
          images: _OnePicture(picture));
      expect(farthest(bytes), lessThanOrEqualTo(2),
          reason: "a tile's edge differs from its middle");
    });

    test("a moving pattern layer is drawn once a frame, however many tiles "
        "it shows", () {
      var e = BackgroundElement(
          const ElementBase(id: "bg", width: 320, height: 180),
          backdrop: BackdropKind.parallax,
          parallax: const ParallaxScenery(layers: [
            ParallaxLayer(
                kind: SceneryKind.pattern,
                spec: ProceduralSpec(
                    style: ProceduralStyle.dotGrid, animated: true),
                size: 0.1,
                repeatY: true),
          ]));
      expect(e.parallax!.layers.single.spec.isMoving, isTrue);
      var doc = const CanvasDocument(frames: 48).addElement(e);
      int made(CanvasDocument d) {
        var before = proceduralPaints;
        var rec = PictureRecorder();
        paintCanvasDocument(Canvas(rec), d, frame: 5);
        rec.endRecording().dispose();
        return proceduralPaints - before;
      }

      expect(made(doc) - made(const CanvasDocument(frames: 48)), 1,
          reason: "a hundred tiles are seen");
    });

    test("a pattern layer zoomed in slowly is made again only now and then",
        () {
      var doc = CanvasDocument(
          frames: 48,
          background: CanvasBackground(
              backdrop: BackdropKind.parallax,
              parallax: ParallaxScenery(layers: patterns(1))));
      var before = proceduralPaints;
      for (var step = 0; step <= 10; step++) {
        var rec = PictureRecorder();
        paintCanvasDocument(pixelCanvas(rec)..scale(1 + step / 100), doc);
        rec.endRecording().dispose();
      }
      // The page's own pattern is not under the scenery.
      expect(proceduralPaints - before, lessThanOrEqualTo(2),
          reason: "eleven frames between 1 and 1.1 times");
    });
  });

  // A faded-out layer is not drawn, so its drift changes nothing: the
  // export draws the background once, as for any still one.
  testWidgets("scenery whose only drifting layer is faded out is still",
      semanticsEnabled: false, (tester) async {
    var doc = CanvasDocument(
        frames: 48,
        background: CanvasBackground(
            backdrop: BackdropKind.parallax,
            parallax: ParallaxScenery(layers: [
                  ...parallaxLooks[1].layers,
                  const ParallaxLayer(
                      kind: SceneryKind.clouds, autoX: 40, opacity: 0),
                ])));
    expect(parallaxLooks[1].scenery.moves(null), isFalse,
        reason: "the scene under it is still");
    ExportBackdrop? kept;
    await tester.runAsync(() async {
      kept = await ExportBackdrop.prepare(doc);
    });
    expect(kept, isNotNull, reason: "drawn once for the whole run");
    kept?.dispose();
  }, skip: _failingYet["scenery whose only drifting layer is faded out is "
      "still"] != null);
}

/// _OnePicture hands every picture layer the one picture it was made with.
class _OnePicture extends CanvasImageSource {
  final ui.Image picture;
  _OnePicture(this.picture);

  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) => picture;
}
