import 'dart:io';
import 'support/canvas_app.dart';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bruig/models/snackbar.dart';
import 'package:bruig/plugin_system/canvas/export/export_media.dart';
import 'package:bruig/plugin_system/canvas/export/mix_render.dart';
import 'package:bruig/plugin_system/canvas/media/mix/mix_graph.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/devices.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/model/mix.dart';
import 'package:bruig/plugin_system/canvas/model/surround.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/mixer/canvas_mixer.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/chain_panel.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:bruig/plugin_system/canvas/ui/mixer/mixer_plugins.dart'
    show DeviceKnob;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:path/path.dart' as path;

import 'support/canvas_audio_fake.dart';

// canvas_scene_bus_test.dart is the Scenes strip: the scenes' own sound --
// the transitions' -- summed through one strip for the whole canvas on its
// way to the master, while every other sound goes through its own channel;
// each sound still heard from where it is. Each scene had a bus of its own,
// over everything in it, so a fader moved on one scene left every other
// transition as it was (one Scenes strip, transitions only).

const int rate = 48000;

/// run is half a second of a tone on "scene" (heard through the bus) and a
/// tone at another pitch on "master" (not), through [bus]. The speakers'
/// blocks, joined.
List<Float32List> run(ChannelMix bus,
    {ChannelMix scene = const ChannelMix(),
    SpeakerLayout layout = SpeakerLayout.stereo,
    Heard? placed,
    bool viaBus = true}) {
  var g = MixGraph()
    ..setSpeakers(layout)
    ..setMaster(const MasterMix(limiter: false))
    ..setReturns(const [])
    ..setChannel("scene", scene)
    ..setChannel("master", const ChannelMix())
    ..setScene(bus, viaBus ? {"scene"} : const {});
  if (placed != null) g.setPlacement("scene", placed);
  var total = rate ~/ 2;
  var out = [for (var c = 0; c < layout.channels; c++) Float32List(total)];
  for (var at = 0; at < total; at += 512) {
    var n = math.min(512, total - at);
    g.begin(n);
    var (sl, sr) = g.input("scene", n);
    var (ml, mr) = g.input("master", n);
    for (var i = 0; i < n; i++) {
      var a = 0.2 * math.sin(2 * math.pi * 330 * (at + i) / rate);
      var b = 0.2 * math.sin(2 * math.pi * 550 * (at + i) / rate);
      sl[i] += a;
      sr[i] += a;
      ml[i] += b;
      mr[i] += b;
    }
    var l = Float32List(n), r = Float32List(n);
    g.finish(l, r, n);
    for (var c = 0; c < layout.channels; c++) {
      out[c].setRange(at, at + n, g.speakers[c]);
    }
  }
  return out;
}

/// at is how strong [x] is at [hz] past the first tenth of a second.
double at(Float32List x, double hz) {
  var from = rate ~/ 10;
  var w = 2 * math.pi * hz / rate, k = 2 * math.cos(w);
  var s1 = 0.0, s2 = 0.0;
  for (var i = from; i < x.length; i++) {
    var s = x[i] + k * s1 - s2;
    s2 = s1;
    s1 = s;
  }
  return math.sqrt(s1 * s1 + s2 * s2 - k * s1 * s2) / (x.length - from);
}

/// unity is a bus that is not at its defaults but changes nothing: a
/// device switched off on it.
const ChannelMix unity =
    ChannelMix(devices: [MixDevice(DeviceKind.gate, on: false)]);

void main() {
  group("the sound", () {
    test("a bus at its defaults changes nothing", () {
      var plain = run(const ChannelMix(), viaBus: false);
      var bussed = run(const ChannelMix());
      for (var c = 0; c < 2; c++) {
        for (var i = 0; i < plain[c].length; i += 97) {
          expect(bussed[c][i], closeTo(plain[c][i], 1e-6));
        }
      }
    });

    test("at its defaults, the Scenes strip still carries the sound", () {
      // The transitions were heard but nothing reached the
      // Scenes strip: at its defaults it was passed by, straight to the
      // master, and its meter never moved.
      var g = MixGraph()
        ..setSpeakers(SpeakerLayout.stereo)
        ..setMaster(const MasterMix(limiter: false))
        ..setReturns(const [])
        ..setChannel("scene", const ChannelMix())
        ..setScene(const ChannelMix(), {"scene"});
      for (var block = 0; block < 4; block++) {
        g.begin(512);
        var (l, r) = g.input("scene", 512);
        for (var i = 0; i < 512; i++) {
          l[i] = r[i] = 0.2 * math.sin(2 * math.pi * 330 * i / rate);
        }
        g.finish(Float32List(512), Float32List(512), 512);
      }
      expect(g.levels(sceneBusKey).$1, greaterThan(0.1));
    });

    test("a bus that changes nothing, though in use, changes nothing", () {
      var plain = run(const ChannelMix(), viaBus: false);
      var bussed = run(unity);
      for (var c = 0; c < 2; c++) {
        for (var i = 0; i < plain[c].length; i += 97) {
          expect(bussed[c][i], closeTo(plain[c][i], 1e-6));
        }
      }
    });

    test("its fader turns the scene down, and not the master's sounds", () {
      var plain = run(unity);
      var down = run(const ChannelMix(gainDb: -6));
      expect(at(down[0], 330) / at(plain[0], 330), closeTo(0.5, 0.01));
      expect(at(down[0], 550) / at(plain[0], 550), closeTo(1, 0.001));
    });

    test("muted, the scene is silent and the master still heard", () {
      var out = run(const ChannelMix(mute: true));
      expect(at(out[0], 330), lessThan(1e-6));
      expect(at(out[0], 550), greaterThan(0.05));
    });

    test("a sound panned in the scene stays where it was", () {
      var out = run(const ChannelMix(gainDb: -3),
          scene: const ChannelMix(balance: -1));
      expect(at(out[0], 330), greaterThan(0.03));
      expect(at(out[1], 330), lessThan(1e-6), reason: "nothing on the right");
    });

    test("in surround, a placed sound comes from the same speakers", () {
      var plain = run(const ChannelMix(),
          layout: SpeakerLayout.surround51,
          placed: const Heard(-110),
          viaBus: false);
      var bussed = run(unity,
          layout: SpeakerLayout.surround51, placed: const Heard(-110));
      for (var c = 0; c < plain.length; c++) {
        expect(at(bussed[c], 330), closeTo(at(plain[c], 330), 1e-6),
            reason: "speaker $c");
      }
      expect(at(bussed[4], 330), greaterThan(0.03), reason: "the left rear");
    });

    test("its fader moved, its strip is kept and ramps", () {
      var g = MixGraph()
        ..setMaster(const MasterMix(limiter: false))
        ..setReturns(const [])
        ..setChannel("s", const ChannelMix())
        ..setScene(unity, {"s"});
      void block() {
        g.begin(256);
        var (l, r) = g.input("s", 256);
        l.fillRange(0, 256, 0.5);
        r.fillRange(0, 256, 0.5);
        g.finish(Float32List(256), Float32List(256), 256);
      }

      block();
      g.setScene(
          const ChannelMix(
              gainDb: -6, devices: [MixDevice(DeviceKind.gate, on: false)]),
          {"s"});
      block();
      // Ramped down over the block from where it was, not stepped.
      expect(g.speakers[0][0], closeTo(0.5, 0.01));
      expect(g.speakers[0][255], closeTo(0.5 * dbToGain(-6), 0.01));
    });
  });

  group("the model", () {
    const two = [
      CanvasScene(id: "a", frames: 20),
      CanvasScene(id: "b", frames: 30),
    ];

    test("the Scenes strip is the canvas's, kept, and left out at defaults",
        () {
      var doc = const CanvasDocument(scenes: two)
          .copyWith(scenesBus: const ChannelMix(gainDb: -4));
      var back = CanvasDocument.fromJson(doc.toJson());
      expect(back.scenesBus.gainDb, -4);
      expect(const CanvasDocument(scenes: two).toJson(),
          isNot(contains("scenesBus")));
      expect(
          CanvasDocument.fromJson(const CanvasDocument(scenes: two).toJson())
              .scenesBus
              .isDefault,
          isTrue);
    });

    test("an older file's strip on each scene is read as the one strip", () {
      // As an older file has it: the fader set scene by scene.
      var json = const CanvasDocument(scenes: two).toJson();
      (json["scenes"] as List)[1] = {
        ...(json["scenes"] as List)[1] as Map<String, dynamic>,
        "bus": {"gain": -21.0},
      };
      var back = CanvasDocument.fromJson(json);
      expect(back.scenesBus.gainDb, -21);
      expect(back.toJson()["scenes"].toString(), isNot(contains("bus")),
          reason: "no longer kept on a scene");
    });

    test("the Scenes strip covers the whole run", () {
      var doc = CanvasDocument(frameRate: 10, scenes: two)
          .copyWith(scenesBus: const ChannelMix(gainDb: -1));
      var buses = sceneBuses(doc);
      expect(buses.length, 1);
      expect(buses.single.bus.gainDb, -1);
      expect(buses.single.from, 0);
      expect(buses.single.until, closeTo(doc.playFrames / 10, 1e-9));
    });
  });

  test("an export turns each scene's sounds by its own bus, at its time",
      () async {
    var which = await Process.run("which", ["ffmpeg"]);
    if (which.exitCode != 0) {
      markTestSkipped("ffmpeg is not installed");
      return;
    }
    var dir = await Directory.systemTemp.createTemp("canvas-scene-bus");
    addTearDown(() => dir.delete(recursive: true));
    var tone = path.join(dir.path, "tone.wav");
    await Process.run("ffmpeg", [
      "-y", "-f", "lavfi", "-i", "sine=frequency=440:duration=2", tone //
    ]);
    var out = path.join(dir.path, "mix.wav");
    // One sound across two scenes' worth of run, the second scene's bus
    // six decibels down; and one the master's, across both.
    expect(
        await renderMixWav(
            [
              ExportSound(
                  path: tone,
                  at: 0,
                  from: 0,
                  length: 2,
                  channel: "rain",
                  inScene: true),
            ],
            const MasterMix(limiter: false),
            seconds: 2,
            ffmpeg: "ffmpeg",
            out: out,
            scenes: const [
              (from: 0.0, until: 1.0, bus: ChannelMix()),
              (from: 1.0, until: 2.0, bus: ChannelMix(gainDb: -6)),
            ]),
        isTrue);
    var pcm = (await File(out).readAsBytes()).buffer.asFloat32List(44);
    var left = Float32List.fromList(
        [for (var i = 0; i < pcm.length ~/ 2; i++) pcm[i * 2]]);
    double level(int from, int to) {
      var sum = 0.0;
      for (var i = from; i < to; i++) {
        sum += left[i] * left[i];
      }
      return math.sqrt(sum / (to - from));
    }

    var first = level(rate ~/ 5, rate * 4 ~/ 5);
    var second = level(rate * 6 ~/ 5, rate * 9 ~/ 5);
    expect(second / first, closeTo(0.5, 0.02));
  });

  group("playing", () {
    AudioElement sound(String id, {String channel = ""}) =>
        AudioElement(ElementBase(id: id, name: id),
            clip: MediaClip(
                playlist: const [MediaSource(assetId: "t", length: 2)],
                timed: true,
                channel: channel));

    test("the transitions go through the Scenes strip; nothing else does",
        () async {
      var engine = FakeEngine({"t": 2});
      var c = CanvasController(
          CanvasDocument(
            frameRate: 10,
            masterOn: true,
            master: CanvasScene(id: "m", elements: [sound("music")]),
            scenes: [
              CanvasScene(
                  id: "a",
                  frames: 20,
                  transition: const SceneTransition(
                      kind: SceneTransitionKind.fade,
                      sound: "t",
                      soundLength: 2),
                  elements: [sound("rain")]),
              const CanvasScene(id: "b", frames: 20),
            ],
          ).copyWith(scenesBus: const ChannelMix(gainDb: -5)),
          audioEngine: engine);
      addTearDown(c.dispose);
      c.togglePlay();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(engine.sceneChannels, contains("transitions"));
      expect(engine.sceneChannels, isNot(contains("rain")),
          reason: "a sound in a scene goes through its own channel");
      expect(engine.sceneChannels, isNot(contains("music")));
      expect(engine.sceneBus.gainDb, -5);
      c.togglePlay();
    });

    test("the Scenes strip is every scene's, changed as one undo step", () {
      var c = CanvasController(
          CanvasDocument(scenes: const [
            CanvasScene(id: "a"),
            CanvasScene(id: "b"),
          ]),
          audioEngine: FakeEngine(const {}));
      addTearDown(c.dispose);
      c.setSceneBus(const ChannelMix(gainDb: -3));
      expect(c.document.scenesBus.gainDb, -3);
      c.goToScene(1);
      expect(c.sceneBus.gainDb, -3, reason: "the same strip on every scene");
      c.goToScene(0);
      c.setDevicesOf(sceneBusKey, [const MixDevice(DeviceKind.reverb)]);
      expect(c.devicesOf(sceneBusKey).single.kind, DeviceKind.reverb);
      expect(c.chainOf(sceneBusKey).first, isNot(chainEq),
          reason: "a device added goes before the EQ and compressor");
      c.undo();
      expect(c.devicesOf(sceneBusKey), isEmpty);
      expect(c.sceneBus.gainDb, -3);
    });
  });

  group("the strip", () {
    CanvasDocument doc() => CanvasDocument(frameRate: 10, scenes: [
          CanvasScene(id: "a", name: "Rain", frames: 20, elements: [
            AudioElement(ElementBase(id: "rain", name: "Rain sound"),
                clip: const MediaClip(
                    playlist: [MediaSource(assetId: "t", length: 2)],
                    timed: true)),
          ]),
          const CanvasScene(id: "b", frames: 20),
        ]);

    // Without a scale the text size is the platform's, for a test to change.
    Future<CanvasController> pump(WidgetTester tester,
        {bool effects = false, double? scale = 1}) async {
      var c = CanvasController(doc(), audioEngine: FakeEngine({"t": 2}));
      addTearDown(c.dispose);
      if (effects) c.openEffects(sceneBusKey);
      setTestScreen(tester, const Size(1800, 900));
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeNotifier>(
              create: (c) => ThemeNotifier(doLoad: false)),
          ChangeNotifierProvider<SnackBarModel>(create: (c) => SnackBarModel()),
        ],
        child: MaterialApp(
            builder: scale == null
                ? null
                : (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!),
            home: Scaffold(
                body: ListenableBuilder(
                    listenable: c,
                    builder: (context, _) => Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              effects
                                  ? CanvasMixer.effects(
                                      controller: c,
                                      height: 380,
                                      onResize: (_) {},
                                      onClose: () {})
                                  : CanvasMixer(
                                      controller: c,
                                      height: 560,
                                      onResize: (_) {},
                                      onClose: () {}),
                            ])))),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      return c;
    }

    // One strip picked at a time -- an element's own sound
    // with its element the one exception -- and its chain brought up.
    test("picking a strip picks it alone, and brings its chain up", () {
      var c = CanvasController(doc(), audioEngine: FakeEngine({"t": 2}));
      addTearDown(c.dispose);
      c.selectOnly("rain");
      c.animationOpen = true;
      c.pickStrip(sceneBusKey);
      expect(c.selection, isEmpty, reason: "the element let go");
      expect(c.selectedChannel, sceneBusKey);
      // The Chain on motion: the scene's own motion chain, as a click on
      // the scene on the timeline opens.
      expect(c.animationOpen, isTrue);
      expect(c.pickedScene, c.document.at);
      // On sound, its bus.
      c.effectsOpen = true;
      c.pickStrip(mixerMasterKey);
      c.pickStrip(sceneBusKey);
      expect((c.effectsOpen, c.animationOpen), (true, false),
          reason: "the Chain on the scene bus's sound");
      expect(c.effectsOf, sceneBusKey);
      c.pickStrip(mixerMasterKey);
      expect(c.effectsOf, mixerMasterKey, reason: "the master's chain");
    });

    // The prototype's who menu lists the scene's bus among the buses.
    testWidgets("the Chain's who menu opens the scene's bus",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(doc(), audioEngine: FakeEngine({"t": 2}));
      addTearDown(c.dispose);
      c.openEffects(c.timelineChannels.first.key);
      setTestScreen(tester, const Size(1800, 900));
      await tester.pumpWidget(canvasApp(Align(
          alignment: Alignment.bottomCenter,
          child: ListenableBuilder(
              listenable: c,
              builder: (context, _) =>
                  ChainPanel(controller: c, height: 360, onResize: (_) {})))));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey("chainWho")));
      await tester.pump(const Duration(milliseconds: 300));
      var scene = find.byKey(const ValueKey("chainWho-scene"));
      expect(scene, findsOneWidget);
      expect(find.text("Rain bus"), findsOneWidget);
      await tester.tap(scene);
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.effectsOf ?? c.effectsChannel, sceneBusKey);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 600));
    });

    // The prototype's scene chain -- a Source of everything
    // heard in it, and an Output.
    // One chain at each text size in turn: the level turned is undone, so
    // each size starts as the first did.
    testWidgets("its chain starts with what it sums and ends at its Output",
        semanticsEnabled: false, (tester) async {
      var c = await pump(tester, effects: true, scale: null);
      for (var scale in [1.0, 1.5]) {
        setTestTextScale(tester, scale);
        await tester.pump(const Duration(milliseconds: 400));
        var at = "at ${scale}x";
        expect(find.byKey(const ValueKey("device-sceneSound")), findsOneWidget,
            reason: at);
        expect(find.byKey(const ValueKey("sceneSoundScreen")), findsOneWidget,
            reason: at);
        expect(find.byKey(const ValueKey("device-busOutput")), findsOneWidget,
            reason: at);
        expect(find.byKey(const ValueKey("device-masterMeter")), findsNothing,
            reason: "the master's meter is the master's, $at");
        expect(find.byKey(const ValueKey("junction-0")), findsOneWidget,
            reason: "measured between its devices, as a channel is, $at");
        expect(find.text("Master"), findsWidgets, reason: at);
        // Its Output's level is the bus's fader, one step a turn.
        await tester
            .ensureVisible(find.byKey(const ValueKey("busOutput-level")));
        tester
            .widget<DeviceKnob>(find.byKey(const ValueKey("busOutput-level")))
            .onChanged(-6);
        await tester.pump();
        expect(c.sceneBus.gainDb, -6, reason: at);
        c.undo();
        expect(c.sceneBus.gainDb, 0, reason: at);
        expect(tester.takeException(), isNull, reason: at);
      }
    });

    for (var scale in [1.0, 1.5]) {
      testWidgets("the scene's strip sits before the master, at $scale",
          semanticsEnabled: false, (tester) async {
        var c = await pump(tester, scale: scale);
        expect(tester.takeException(), isNull);
        var strip = find.byKey(const ValueKey("strip-scene"));
        expect(strip, findsOneWidget);
        expect(find.descendant(of: strip, matching: find.text("Scenes")),
            findsOneWidget,
            reason: "named for every scene, not the one shown");
        expect(
            tester.getCenter(strip).dx,
            lessThan(tester
                .getCenter(find.byKey(const ValueKey("strip-master")))
                .dx));
        await tester.tap(find.byKey(const ValueKey("sceneMute")).first);
        await tester.pump(const Duration(milliseconds: 100));
        expect(c.document.scenesBus.mute, isTrue);
        await tester.tap(find.byKey(const ValueKey("sceneEq")));
        await tester.pump(const Duration(milliseconds: 300));
        expect(c.effectsOf, sceneBusKey, reason: "its chain, opened");
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }

    // Decision 2 of the approved design: the transitions are the Scenes
    // strip's slots, one per join, outside the cue rows.
    testWidgets("the Scenes strip has a slot for each join, which plays it",
        semanticsEnabled: false, (tester) async {
      var c = await pump(tester);
      var strip = find.byKey(const ValueKey("strip-scene"));
      expect(
          find.descendant(
              of: strip, matching: find.byKey(const ValueKey("join-0"))),
          findsOneWidget);
      expect(find.byKey(const ValueKey("join-1")), findsNothing,
          reason: "two scenes, one join");
      expect(c.previewAt, isNull);
      // Its triangle, as every slot's.
      await tester.tap(find.byKey(const ValueKey("joinLaunch-0")));
      await tester.pump();
      expect(c.previewAt, isNotNull, reason: "the join plays");
      c.stopPreview();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    // Clicking or double-clicking it did not bring up the
    // transition's chain.
    testWidgets("a join's slot clicked opens its transition in the Chain",
        semanticsEnabled: false, (tester) async {
      var c = await pump(tester);
      expect(c.animationOpen, isFalse);
      await tester.tap(find.byKey(const ValueKey("joinOpen-0")));
      await tester.pump();
      expect(c.pickedScene, 0);
      expect(c.animationOpen, isTrue, reason: "the Chain, on its motion");
      expect(c.previewAt, isNull, reason: "the name opens; the triangle plays");
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    // The transition's slot had no label, nor a way to
    // give it one.
    testWidgets("a join's slot is named for what it does, and can be named",
        semanticsEnabled: false, (tester) async {
      var c = await pump(tester);
      var name = find.byKey(const ValueKey("joinName-0"));
      expect(tester.widget<Text>(name).data, startsWith("→ "));
      await tester.tap(find.byKey(const ValueKey("join-0")),
          buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("joinRename")));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey("joinNameField-0")), "Into the woods");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(c.document.transitionAfter(0).label, "Into the woods");
      expect(tester.widget<Text>(name).data, "Into the woods");
      // Kept with the canvas.
      expect(
          SceneTransition.fromJson(c.document.transitionAfter(0).toJson())
              .label,
          "Into the woods");
      await tester.tap(find.byKey(const ValueKey("join-0")),
          buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("joinUnname")));
      await tester.pumpAndSettle();
      expect(c.document.transitionAfter(0).label, "");
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets("a single canvas with no master has no scene strip",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(
          CanvasDocument(frames: 20, elements: [
            AudioElement(ElementBase(id: "v", name: "V"),
                clip: const MediaClip(
                    playlist: [MediaSource(assetId: "t", length: 2)],
                    timed: true)),
          ]),
          audioEngine: FakeEngine({"t": 2}));
      addTearDown(c.dispose);
      setTestScreen(tester, const Size(1400, 900));
      await tester.pumpWidget(canvasApp(Align(
          alignment: Alignment.bottomCenter,
          child: CanvasMixer(
              controller: c, height: 560, onResize: (_) {}, onClose: () {}))));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey("strip-scene")), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    for (var scale in [1.0, 1.5]) {
      testWidgets("the scene's chain is edited as a channel's, at $scale",
          semanticsEnabled: false, (tester) async {
        var c = await pump(tester, effects: true, scale: scale);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey("eqOn")), findsOneWidget);
        expect(find.byKey(const ValueKey("compOn")), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey("compOn")));
        await tester.pump(const Duration(milliseconds: 100));
        expect(c.sceneBus.comp.on, isTrue);
        // A device put on it, and moved past the EQ.
        c.setDevicesOf(sceneBusKey, [const MixDevice(DeviceKind.chorus)]);
        await tester.pump(const Duration(milliseconds: 100));
        var id = c.chainOf(sceneBusKey).first;
        c.moveDevice(sceneBusKey, id, 1);
        await tester.pump(const Duration(milliseconds: 100));
        expect(c.chainOf(sceneBusKey), [chainEq, id, chainComp]);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}
