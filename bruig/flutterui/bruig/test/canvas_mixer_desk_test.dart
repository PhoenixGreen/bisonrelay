import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bruig/models/snackbar.dart';
import 'package:bruig/plugin_system/canvas/model/audio_settings.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/devices.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/video_element.dart';
import 'package:bruig/plugin_system/canvas/model/instrument.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/model/mix.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/mixer/canvas_mixer.dart';
import 'package:bruig/theming_system/theme_manager.dart';

import 'canvas_video_element_test.dart' show FakeFrames;
import 'support/canvas_app.dart';
import 'support/canvas_audio_fake.dart';

// canvas_mixer_desk_test.dart is the mixer's desk laid out: at every text
// size and height, its three bands in every combination, narrow, and the
// line between the effects and the mixer dragged. What its settings mean
// and the panel that sets them are canvas_mixer_test.dart's.

/// chooseBand picks [state] for band [name] from the mixer's rail: its
/// button, then the choice (the approved design: Show, Minimise or Hide).
Future<void> chooseBand(
    WidgetTester tester, String name, BandState state) async {
  await tester.tap(find.byKey(ValueKey("section-$name")));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.tap(find.byKey(ValueKey("section-$name-${state.name}")));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  // the owner's log: at the app's larger text sizes (Settings > Appearance) the
  // strips' and devices' labels ran out of them -- twelve pixels at Large.
  // The desk is zoomed to the text size instead; tried here at each size,
  // folded, short and tall, with the effects open and shut.
  testWidgets("the desk fits at every text size and height",
      semanticsEnabled: false, (tester) async {
    var failures = <String>[];
    // Sounds on the timeline, each a channel of its own. (Timed videos
    // once stood in for them; a video is now one row with its motion, its
    // strip a motion half over its sound -- see canvas_rows_test.)
    AudioElement timed(String id, String name) =>
        AudioElement(ElementBase(id: id, name: name, visible: false),
            clip: const MediaClip(
                playlist: [MediaSource(assetId: "x", length: 4)], timed: true));
    // The desk is laid out at the ordinary text size and zoomed as a whole
    // (see CanvasMixer.build): a larger text at a height is the ordinary one
    // at a lower, so one sweep at 1x, down past what 200 is at 1.5x and up
    // past what 440 is at 0.85x, stands for every size -- and a few heights
    // zoomed, for the zoom itself.
    var every = [56.0, for (var k = 130.0; k <= 520; k += 10) k];
    const some = <double>[56, 200, 320, 440];
    for (var (scale, speakers, heights) in [
      (1.0, SpeakerLayout.stereo, every),
      (1.5, SpeakerLayout.stereo, some),
      // The surround pad, its width and its LFE, in each strip.
      (1.0, SpeakerLayout.surround51, every),
      (1.25, SpeakerLayout.surround71, some),
    ]) {
      for (var effects in [false, true]) {
        // Every height a desk is dragged to, in tens: strips came out a
        // few pixels too tall at heights between coarser steps. One desk,
        // resized, as a drag resizes it.
        var height = ValueNotifier(56.0);
        {
          var c = CanvasController(
              CanvasDocument(
                  frames: 100,
                  frameRate: 25,
                  audio: AudioSettings(speakers: speakers),
                  elements: [
                    timed("v", "Speaker"),
                    timed("w", "Backdrop"),
                  ]),
              audioEngine: FakeEngine({}),
              frameSource: FakeFrames(4));
          if (effects) c.openEffects("v");
          tester.view.physicalSize = const Size(1400, 900);
          tester.view.devicePixelRatio = 1;
          await tester.pumpWidget(MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeNotifier>(
                  create: (c) => ThemeNotifier(doLoad: false)),
              ChangeNotifierProvider<SnackBarModel>(
                  create: (c) => SnackBarModel()),
            ],
            child: MaterialApp(
                builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!),
                home: Scaffold(
                    body: ListenableBuilder(
                        listenable: Listenable.merge([c, height]),
                        builder: (context, _) => Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (c.effectsOpen)
                                    CanvasMixer.effects(
                                        controller: c,
                                        height: math.max(
                                            height.value, effectsMinHeight),
                                        onResize: (_) {},
                                        onClose: () {}),
                                  CanvasMixer(
                                      controller: c,
                                      height: height.value,
                                      onResize: (_) {},
                                      onClose: () {}),
                                ])))),
          ));
          for (var h in heights) {
            // Two panels of it in a window 900 high.
            if (effects && h > 440) continue;
            height.value = h;
            await tester.pump();
            if (tester.takeException() case var e?) {
              failures.add("${speakers.label}, effects $effects, $h tall, "
                  "${scale}x: "
                  "${e.toString().split("\n").first}");
            }
          }
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pumpWidget(const SizedBox());
          c.dispose();
        }
      }
    }
    tester.view.reset();
    expect(failures, isEmpty);
  });

  // the owner: dragging the mixer or the effects to resize them glitched, the
  // grip needing taking hold of again. With the canvas put away the effects
  // sit over the mixer pinned to the top, and their own grip moved the line
  // between the two the other way from the pointer: it is gone there, and
  // the mixer's grip -- that line -- follows the pointer the whole way,
  // through its fold to one line, at any text size.
  for (var scale in [1.0, 1.15]) {
    testWidgets(
        "the line between the effects and the mixer follows a drag "
        "(${scale}x)",
        semanticsEnabled: false, (tester) async {
      setTestScreen(tester, const Size(1400, 900));
      var c = CanvasController(
          CanvasDocument(frames: 50, elements: [
            VideoElement(const ElementBase(id: "v", name: "v"),
                clip: const MediaClip(
                    playlist: [MediaSource(assetId: "x", length: 4)],
                    timed: true)),
          ]),
          audioEngine: FakeEngine({}),
          frameSource: FakeFrames(4));
      c.openEffects("v");
      var mixerHeight = 300.0;
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeNotifier>(
              create: (c) => ThemeNotifier(doLoad: false)),
          ChangeNotifierProvider<SnackBarModel>(create: (c) => SnackBarModel()),
        ],
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: Scaffold(
                body: StatefulBuilder(
                    builder: (context, setState) => LayoutBuilder(
                        builder: (context, box) => Column(children: [
                              CanvasMixer.effects(
                                  controller: c,
                                  resizable: false,
                                  height: box.maxHeight - mixerHeight,
                                  onResize: (_) {},
                                  onClose: () {}),
                              CanvasMixer(
                                  controller: c,
                                  height: mixerHeight,
                                  onResize: (h) => setState(
                                      () => mixerHeight = h.clamp(56.0, 600.0)),
                                  onClose: () {}),
                            ]))))),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey("effectsGrip")), findsNothing);
      var g = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey("mixerGrip"))));
      var seen = <double>[];
      for (var i = 0; i < 30; i++) {
        await g.moveBy(const Offset(0, 9));
        await tester.pump();
        seen.add(mixerHeight);
      }
      await g.up();
      await tester.pump(const Duration(milliseconds: 600));
      // Nine pixels a move, every move, down to the least it may be.
      for (var i = 1; i < seen.length; i++) {
        expect(seen[i - 1] - seen[i],
            seen[i] <= 56 ? lessThanOrEqualTo(9) : closeTo(9, 0.01),
            reason: "step $i: $seen");
      }
      expect(seen.last, 56);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  }

  group("the three bands", () {
    // Sounds on the timeline, each a channel of its own. (Timed videos
    // once stood in for them; a video is now one row with its motion, its
    // strip a motion half over its sound -- see canvas_rows_test.)
    AudioElement timed(String id, String name) =>
        AudioElement(ElementBase(id: id, name: name, visible: false),
            clip: const MediaClip(
                playlist: [MediaSource(assetId: "x", length: 4)], timed: true));

    CanvasController make({SpeakerLayout speakers = SpeakerLayout.stereo}) =>
        CanvasController(
            CanvasDocument(
                frames: 100,
                frameRate: 25,
                audio: AudioSettings(speakers: speakers),
                elements: [
                  timed("v", "Speaker"),
                  const AudioElement(ElementBase(id: "keys", name: "Keys"),
                      clip: MediaClip(timed: true),
                      instrument: InstrumentPart()),
                  // An animated element: its strip, slots and sound band
                  // fit at every size too.
                  ShapeElement(const ElementBase(
                      id: "title",
                      name: "Title",
                      motion: ElementMotion(
                          clips: [MotionClip(id: "c", name: "Bounce")],
                          slots: ["c"]))),
                  // And a sound of its own, under its strip.
                  const AudioElement(ElementBase(id: "titleSound"),
                      clip: MediaClip(
                          timed: true,
                          channel: "snd-title",
                          playlist: [MediaSource(assetId: "x", length: 4)])),
                ]),
            audioEngine: FakeEngine({}),
            frameSource: FakeFrames(4));

    Future<void> show(WidgetTester tester, CanvasController c,
        {Object height = 460.0, double? scale = 1}) async {
      // A number, or a ValueListenable of one that the sweep moves. Without
      // a scale the text size is the platform's, for a sweep to set.
      ValueListenable<double> heights = height is ValueListenable<double>
          ? height
          : ValueNotifier((height as num).toDouble());
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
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
                body: Align(
                    alignment: Alignment.bottomCenter,
                    child: ValueListenableBuilder(
                        valueListenable: heights,
                        builder: (context, h, _) => CanvasMixer(
                            controller: c,
                            height: h,
                            onResize: (_) {},
                            onClose: () {}))))),
      ));
      await tester.pump();
    }

    Future<void> done(WidgetTester tester, CanvasController c) async {
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      tester.view.reset();
    }

    Rect faderIn(WidgetTester tester, String strip) =>
        tester.getRect(find.descendant(
            of: find.byKey(ValueKey(strip)),
            matching: find.byKey(const ValueKey("fader"))));

    // the owner: the returns and the master start their faders on the channels'
    // line and are as tall; their devices take the room sends take.
    testWidgets("every column's fader starts on one line and is as tall",
        semanticsEnabled: false, (tester) async {
      var c = make();
      // Tall enough for the devices to show whole: minimised, they are a
      // count (the approved design).
      await show(tester, c, height: 600.0);
      var strips = [
        "strip-v",
        "strip-keys",
        for (var r in c.document.returns) "strip-${r.id}",
      ];
      expect(c.document.returns, isNotEmpty);
      var first = faderIn(tester, strips.first);
      for (var s in strips.skip(1)) {
        var f = faderIn(tester, s);
        expect(f.top, closeTo(first.top, 0.5), reason: s);
        expect(f.height, closeTo(first.height, 0.5), reason: s);
      }
      // The master's is as tall, from the same line, a little wider.
      var m = faderIn(tester, "strip-master");
      expect(m.top, closeTo(first.top, 0.5));
      expect(m.height, closeTo(first.height, 0.5));
      // And the devices band of a return holds its slots where a
      // channel's holds EQ: on the same line.
      var eq = tester.getRect(find.descendant(
          of: find.byKey(const ValueKey("strip-v")),
          matching: find.byKey(const ValueKey("eqSlot"))));
      var ret = tester.getRect(find.descendant(
          of: find.byKey(ValueKey("strip-${c.document.returns.first.id}")),
          matching: find.byKey(const ValueKey("returnDevice-0"))));
      expect(ret.top, closeTo(eq.top, 0.5));
      await done(tester, c);
    });

    // the owner: each band's button goes shown, minimised, hidden -- and the
    // devices show three slots before they scroll, unless the clips or the
    // mixer are minimised or hidden.
    testWidgets("the rail shows, minimises and hides each band, never the last",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(
          CanvasDocument(frames: 100, elements: [
            // A sound alone: a video's strip has a motion half too.
            AudioElement(
                const ElementBase(id: "v", name: "Speaker", visible: false),
                clip: MediaClip(
                    playlist: const [MediaSource(assetId: "x", length: 4)],
                    timed: true,
                    mix: ChannelMix(devices: [
                      for (var k in DeviceKind.values.take(5)) MixDevice(k)
                    ]))),
          ]),
          audioEngine: FakeEngine({}),
          frameSource: FakeFrames(4));
      await show(tester, c, height: 560);
      Finder inStrip(String key) => find.descendant(
          of: find.byKey(const ValueKey("strip-v")),
          matching: find.byKey(ValueKey(key)));
      Rect devicesBand() {
        var top = tester.getRect(inStrip("chanDevice-0")).top;
        var bottom = tester.getRect(inStrip("soundHalf")).top;
        return Rect.fromLTRB(0, top, 1, bottom);
      }

      // All shown: the devices three slots high, and scrolling.
      var three = devicesBand().height;
      expect(three, lessThan(150), reason: "three slots, the sends, gaps");

      // The mixer minimised: its row, and the devices have more room.
      await chooseBand(tester, "mixer", BandState.minimised);
      expect(c.bandState(MixerSection.mixer), BandState.minimised);
      expect(inStrip("fader"), findsNothing);
      expect(inStrip("miniFader"), findsOneWidget);
      expect(inStrip("mute"), findsOneWidget, reason: "its buttons too");
      var deviceBottom = tester.getRect(inStrip("chanDevice-4")).bottom;
      expect(deviceBottom, lessThan(tester.getRect(inStrip("miniFader")).top),
          reason: "all five of its devices in view, unscrolled");
      // The minimised fader is dragged sideways.
      var mini = tester.getRect(inStrip("miniFader"));
      await tester.dragFrom(
          mini.centerRight - const Offset(4, 0), Offset(-mini.width * 0.5, 0));
      await tester.pump();
      expect(c.timelineChannels.single.mix.gainDb, lessThan(-3));

      // Then hidden; then shown again.
      await chooseBand(tester, "mixer", BandState.hidden);
      expect(c.bandState(MixerSection.mixer), BandState.hidden);
      expect(inStrip("miniFader"), findsNothing);
      await chooseBand(tester, "mixer", BandState.shown);
      expect(c.bandState(MixerSection.mixer), BandState.shown);
      expect(inStrip("fader"), findsOneWidget);

      // The clips minimised: one slot and its stop.
      await chooseBand(tester, "clips", BandState.minimised);
      expect(c.bandState(MixerSection.clips), BandState.minimised);
      expect(inStrip("clipStop-v"), findsOneWidget);

      // Never the last band hidden: with the others hidden, the mixer's
      // button goes back to shown rather than hiding it.
      await chooseBand(tester, "clips", BandState.hidden);
      await chooseBand(tester, "devices", BandState.hidden);
      expect({
        for (var s in MixerSection.values)
          if (c.bandState(s) != BandState.hidden) s
      }, {
        MixerSection.mixer,
        MixerSection.sends
      },
          reason: "the sends showing do not count: a mixer of dials alone "
              "is no mixer");
      await chooseBand(tester, "mixer", BandState.minimised);
      expect(c.bandState(MixerSection.mixer), BandState.minimised);
      await chooseBand(tester, "mixer", BandState.hidden);
      expect(c.bandState(MixerSection.mixer), BandState.minimised,
          reason: "the last band showing stays");

      // the owner: the sends, a band of their own under S -- shown and hidden.
      expect(inStrip("sendsBand"), findsOneWidget);
      await chooseBand(tester, "sends", BandState.hidden);
      expect(c.bandState(MixerSection.sends), BandState.hidden);
      expect(inStrip("sendsBand"), findsNothing);
      await chooseBand(tester, "sends", BandState.shown);
      expect(c.bandState(MixerSection.sends), BandState.shown);
      await tester.tap(find.byKey(const ValueKey("section-sends")));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
          find.byKey(const ValueKey("section-sends-minimised")), findsNothing,
          reason: "never minimised");
      await tester.tapAt(Offset.zero);
      await tester.pump();
      expect(inStrip("sendsBand"), findsOneWidget);
      // Over the mixer's button on the rail, as the band is over the
      // mixer in every strip.
      expect(
          tester.getRect(find.byKey(const ValueKey("section-sends"))).top,
          lessThan(
              tester.getRect(find.byKey(const ValueKey("section-mixer"))).top));
      expect(tester.takeException(), isNull);
      await done(tester, c);
    });

    testWidgets("a MIDI channel is armed from its strip, and plays the keys",
        semanticsEnabled: false, (tester) async {
      var c = make();
      // Tall enough for the devices to show whole: minimised, they are a
      // count (the approved design).
      await show(tester, c, height: 600.0);
      expect(
          find.descendant(
              of: find.byKey(const ValueKey("strip-v")),
              matching: find.byKey(const ValueKey("arm"))),
          findsNothing,
          reason: "an audio channel has nothing to arm");
      var arm = find.descendant(
          of: find.byKey(const ValueKey("strip-keys")),
          matching: find.byKey(const ValueKey("arm")));
      await tester.tap(arm);
      await tester.pump();
      expect(c.armed, {"keys"});
      await tester.tap(arm);
      await tester.pump();
      expect(c.armed, isEmpty);
      // Its mute is M (the approved design), and mutes it.
      var on = find.descendant(
          of: find.byKey(const ValueKey("strip-keys")),
          matching: find.byKey(const ValueKey("mute")));
      expect(find.descendant(of: on, matching: find.text("M")), findsOneWidget);
      await tester.tap(on);
      await tester.pump();
      expect(c.timelineChannels.firstWhere((l) => l.key == "keys").mix.mute,
          isTrue);
      // Its In is a slot, before its EQ, that opens it in the effects.
      var inSlot = find.descendant(
          of: find.byKey(const ValueKey("strip-keys")),
          matching: find.byKey(const ValueKey("midiInSlot")));
      expect(find.descendant(of: inSlot, matching: find.text("Auto")),
          findsOneWidget);
      await tester.tap(inSlot);
      await tester.pump();
      expect(c.effectsOf, "keys");
      expect(c.effectsFocus, "midiIn");
      expect(
          find.descendant(
              of: find.byKey(const ValueKey("strip-v")),
              matching: find.byKey(const ValueKey("midiInSlot"))),
          findsNothing);
      await done(tester, c);
    });

    testWidgets("a column is made narrow by itself, or every one together",
        semanticsEnabled: false, (tester) async {
      var c = make();
      await show(tester, c);
      double width(String strip) =>
          tester.getRect(find.byKey(ValueKey(strip))).width;
      var wide = width("strip-v");
      await tester.tap(find.byKey(const ValueKey("narrow-v")));
      await tester.pump();
      expect(width("strip-v"), lessThan(wide * 0.6));
      expect(width("strip-keys"), wide, reason: "the others as they were");
      // Narrow, still a fader, a meter and the buttons.
      expect(
          find.descendant(
              of: find.byKey(const ValueKey("strip-v")),
              matching: find.byKey(const ValueKey("fader"))),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey("narrowAll")));
      await tester.pump();
      for (var k in ["strip-v", "strip-keys", "strip-master"]) {
        expect(width(k), lessThan(wide * 0.6), reason: k);
      }
      await tester.tap(find.byKey(const ValueKey("narrowAll")));
      await tester.pump();
      expect(width("strip-v"), wide, reason: "and all wide again");
      expect(tester.takeException(), isNull);
      await done(tester, c);
    });

    // the owner: the returns pinned to the left of the master, and a button to
    // put them away for the channels' room.
    testWidgets("the returns are pinned beside the master, and hide",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(
          CanvasDocument(frames: 100, frameRate: 25, elements: [
            for (var i = 0; i < 14; i++) timed("v$i", "Channel $i"),
          ]),
          audioEngine: FakeEngine({}),
          frameSource: FakeFrames(4));
      await show(tester, c);
      var ret = "strip-${c.document.returns.first.id}";
      Rect at(String k) => tester.getRect(find.byKey(ValueKey(k)));
      var master = at("strip-master");
      expect(at(ret).right, lessThan(master.left));
      // The channels scrolled a long way: the returns have not moved.
      var was = at(ret);
      await tester.drag(
          find.byKey(const ValueKey("strip-v1")), const Offset(-600, 0));
      await tester.pump();
      expect(at(ret), was);
      // Put away: the channels have their room.
      // The channels' row of strips, the one ListView that runs across.
      var row = find.byWidgetPredicate(
          (w) => w is ListView && w.scrollDirection == Axis.horizontal);
      var channels = tester.getRect(row.first).width;
      await tester.tap(find.byKey(const ValueKey("showReturns")));
      await tester.pump();
      expect(c.returnsShown, isFalse);
      expect(find.byKey(ValueKey(ret)), findsNothing);
      expect(tester.getRect(row.first).width, greaterThan(channels));
      expect(find.byKey(ValueKey("send-${c.document.returns.first.id}")),
          findsWidgets,
          reason: "the channels still send to them");
      await tester.tap(find.byKey(const ValueKey("showReturns")));
      await tester.pump();
      expect(find.byKey(ValueKey(ret)), findsOneWidget);
      await done(tester, c);
    });

    testWidgets("the switches are chips on one line under the pan",
        semanticsEnabled: false, (tester) async {
      var c = make();
      await show(tester, c);
      Rect inStrip(String k) => tester.getRect(find.descendant(
          of: find.byKey(const ValueKey("strip-keys")),
          matching: find.byKey(ValueKey(k))));
      expect(inStrip("mute").height, lessThanOrEqualTo(14));
      expect(inStrip("arm").height, lessThanOrEqualTo(14));
      // The fader a well (the owner, 2026-11-09): the meter in it, the cap over
      // it, the decibels beside it on a wide strip.
      expect(inStrip("fader").width, lessThanOrEqualTo(80));
      // On, solo and arm in a row, as the layer chips are over them.
      expect(
          inStrip("solo").center.dy, closeTo(inStrip("mute").center.dy, 0.5));
      expect(inStrip("arm").center.dy, closeTo(inStrip("mute").center.dy, 0.5));
      expect(inStrip("solo").left, greaterThan(inStrip("mute").right));
      expect(
          inStrip("mute").top, greaterThanOrEqualTo(inStrip("balance").bottom),
          reason: "under the pan");
      await done(tester, c);
    });

    // The approved design: short of room, the bands step down a band at a
    // time -- the devices to a line, the sends hidden, the mixer minimised
    // on its side (the owner) -- each lit amber on the rail, and grow back.
    testWidgets("short of room, the bands step down, lit amber, and grow back",
        semanticsEnabled: false, (tester) async {
      var c = make();
      var height = ValueNotifier(700.0);
      await show(tester, c, height: height);
      Finder inStrip(String key) => find.descendant(
          of: find.byKey(const ValueKey("strip-v")),
          matching: find.byKey(ValueKey(key)));
      expect(find.byKey(const ValueKey("railAuto-sends")), findsNothing);
      expect(inStrip("sendsBand"), findsOneWidget);
      expect(inStrip("balance"), findsOneWidget);

      height.value = 380;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(c.bandState(MixerSection.sends), BandState.shown,
          reason: "what was chosen is kept");
      expect(inStrip("sendsBand"), findsNothing, reason: "hidden for room");
      expect(find.byKey(const ValueKey("railAuto-sends")), findsOneWidget);
      expect(find.byKey(const ValueKey("railAuto-devices")), findsOneWidget);

      height.value = 280;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey("railAuto-mixer")), findsOneWidget);
      expect(inStrip("balance"), findsNothing,
          reason: "minimised, on its side: no pan row");
      expect(inStrip("miniFader"), findsOneWidget,
          reason: "the minimised mixer, its meter on its side");

      height.value = 700;
      await tester.pump();
      expect(inStrip("sendsBand"), findsOneWidget, reason: "grown back");
      expect(inStrip("balance"), findsOneWidget);
      expect(find.byKey(const ValueKey("railAuto-mixer")), findsNothing);
      await done(tester, c);
    });

    // the owner, 2026-11-08: the cue launchers in a column on the left, not in
    // the master strip; widened by its edge; narrowed, the arrows alone.
    testWidgets("the cues are a column on the left, dragged wider or narrower",
        semanticsEnabled: false, (tester) async {
      var c = make();
      await show(tester, c, height: 560.0);
      var column = find.byKey(const ValueKey("cueColumn"));
      expect(column, findsOneWidget);
      expect(
          find.descendant(
              of: column, matching: find.byKey(const ValueKey("scene-0"))),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const ValueKey("strip-master")),
              matching: find.byKey(const ValueKey("scene-0"))),
          findsNothing,
          reason: "not in the master strip");
      expect(
          tester.getRect(column).right,
          lessThanOrEqualTo(
              tester.getRect(find.byKey(const ValueKey("strip-v"))).left));
      // Level with the strips' slot rows: a cue the whole row, ending with
      // its sound part.
      expect(
          tester.getRect(find.byKey(const ValueKey("scene-0"))).bottom,
          closeTo(tester.getRect(find.byKey(const ValueKey("clip-v-0"))).bottom,
              1));

      var wide = tester.getRect(column).width;
      await tester.drag(
          find.byKey(const ValueKey("cueColumnGrip")), const Offset(60, 0));
      await tester.pump();
      expect(tester.getRect(column).width, greaterThan(wide));
      await tester.drag(
          find.byKey(const ValueKey("cueColumnGrip")), const Offset(-400, 0));
      await tester.pump();
      expect(c.cueColumnWidth, MixerLayout.cueColumnLeast);
      expect(
          find.descendant(
              of: find.byKey(const ValueKey("scene-0")),
              matching: find.byType(Text)),
          findsNothing,
          reason: "narrowed, the arrow alone");
      expect(tester.takeException(), isNull);
      await done(tester, c);
    });

    // The approved design: the rail on the left, a button per band in the
    // strips' order, and folded away to a thin strip.
    testWidgets("the rail is on the left, in the bands' order, and folds",
        semanticsEnabled: false, (tester) async {
      var c = make();
      await show(tester, c);
      var rail = tester.getRect(find.byKey(const ValueKey("mixerRail")));
      expect(
          rail.right,
          lessThanOrEqualTo(
              tester.getRect(find.byKey(const ValueKey("strip-v"))).left));
      double top(String band) =>
          tester.getRect(find.byKey(ValueKey("section-$band"))).top;
      expect(top("clips"), lessThan(top("devices")));
      expect(top("devices"), lessThan(top("sends")));
      expect(top("sends"), lessThan(top("mixer")));
      expect(find.byKey(const ValueKey("help-mixerRail")), findsOneWidget);

      var wide = tester.getRect(find.byKey(const ValueKey("strip-v"))).left;
      await tester.tap(find.byKey(const ValueKey("railFold")));
      await tester.pump();
      expect(c.mixerRailFolded, isTrue);
      expect(find.byKey(const ValueKey("section-mixer")), findsNothing);
      expect(tester.getRect(find.byKey(const ValueKey("strip-v"))).left,
          lessThan(wide),
          reason: "the strips have the room");
      await tester.tap(find.byKey(const ValueKey("railFold")));
      await tester.pump();
      expect(find.byKey(const ValueKey("section-mixer")), findsOneWidget);
      await done(tester, c);
    });

    // the owner's log: a channel with a long chain of devices left its clips band
    // fifteen pixels, and the stop under its slots ran out of it.
    testWidgets("a long chain of devices leaves the clips their room",
        semanticsEnabled: false, (tester) async {
      var failures = <String>[];
      var c = CanvasController(
          CanvasDocument(frames: 100, elements: [
            VideoElement(const ElementBase(id: "v", name: "Speaker"),
                clip: MediaClip(
                    playlist: const [MediaSource(assetId: "x", length: 4)],
                    timed: true,
                    mix: ChannelMix(devices: [
                      for (var k in DeviceKind.values.take(10)) MixDevice(k)
                    ]))),
          ]),
          audioEngine: FakeEngine({}),
          frameSource: FakeFrames(4));
      // One desk, resized at each text size as a drag resizes it.
      var height = ValueNotifier(260.0);
      await show(tester, c, height: height, scale: null);
      for (var scale in [1.0, 1.15, 1.25]) {
        setTestTextScale(tester, scale);
        for (var h = 260.0; h <= 460; h += 20) {
          height.value = h;
          await tester.pump();
          if (tester.takeException() case var e?) {
            failures.add("$h ${scale}x: ${e.toString().split("\n").first}");
          }
          // Its stop button too, wherever the desk -- as tall as it is
          // laid out, before the text size zooms it -- has the room.
          var clips = find.byKey(const ValueKey("clipStop-v"));
          if (h / scale >= 280 && clips.evaluate().isEmpty) {
            failures.add("$h ${scale}x: no stop");
          }
        }
      }
      await done(tester, c);
      expect(failures, isEmpty);
    });

    testWidgets("every combination of bands fits, at every size",
        semanticsEnabled: false, (tester) async {
      var failures = <String>[];
      // Every way the clips, devices and mixer can be -- each shown,
      // minimised or hidden, all but every one hidden -- with the sends
      // shown or hidden.
      const main = [
        MixerSection.clips,
        MixerSection.devices,
        MixerSection.mixer,
      ];
      var combos = [
        for (var sends in [BandState.shown, BandState.hidden])
          for (var m = 0; m < 27; m++)
            {
              for (var (i, s) in main.indexed)
                s: BandState.values[(m ~/ math.pow(3, i)) % 3],
              MixerSection.sends: sends,
            }
      ].where((c) => main.any((s) => c[s] != BandState.hidden)).toList();
      // One desk, its bands set to each combination in turn. The desk is laid
      // out at the ordinary text size and zoomed as a whole (see
      // CanvasMixer.build), so a larger text at a height is the ordinary one
      // at a lower: the heights run down to what 260 is at 1.25x.
      var c = make(speakers: SpeakerLayout.surround51);
      var columns = [
        "v",
        "keys",
        mixerMasterKey,
        for (var r in c.document.returns) r.id
      ];
      var height = ValueNotifier(260.0);
      await show(tester, c, height: height);
      const heights = <double>[208, 248, 288, 328, 368, 408, 448, 460];
      for (var shown in combos) {
        for (var s in MixerSection.values) {
          c.setMixerSection(s, shown[s]!);
        }
        for (var (i, h) in heights.indexed) {
          // Every other height, every column narrow.
          c.setAllNarrow(columns, i.isOdd);
          height.value = h;
          await tester.pump();
          if (tester.takeException() case var e?) {
            failures.add("${shown.values.map((v) => v.name[0]).join()}, "
                "$h tall: ${e.toString().split("\n").first}");
          }
        }
      }
      await done(tester, c);
      expect(failures, isEmpty);
    });
  });

  // the owner's log, 2026-11-06: the mixer docked narrow (a 281px room) ran its
  // pinned strips -- the returns, the master, the rail -- 146 pixels past
  // its right edge. Now they keep to the room and scroll themselves where
  // a channel would otherwise have none.
  testWidgets("narrow: the pinned strips keep to the room",
      semanticsEnabled: false, (tester) async {
    var c = CanvasController(
        CanvasDocument(frames: 100, frameRate: 25, elements: [
          for (var id in ["a", "b", "c"])
            VideoElement(ElementBase(id: id, name: id),
                clip: const MediaClip(
                    playlist: [MediaSource(assetId: "x", length: 4)],
                    timed: true)),
        ]),
        audioEngine: FakeEngine({"x": 4}),
        frameSource: FakeFrames(4));
    c.addReturn();
    c.addReturn();
    c.returnsShown = true;
    setTestScreen(tester, const Size(240, 700));
    await tester.pumpWidget(canvasApp(Align(
        alignment: Alignment.bottomCenter,
        child: CanvasMixer(
            controller: c, height: 420, onResize: (_) {}, onClose: () {}))));
    await sweepSizes(tester,
        sizes: [
          for (var width in [240.0, 281.0, 360.0, 520.0, 1200.0])
            Size(width, 700)
        ],
        scales: const [1.0, 1.5],
        settle: 1, check: (at) {
      // A channel still has a strip's room, and the master is there.
      var channels = tester.getRect(find.byKey(const ValueKey("strip-a")));
      expect(channels.width, greaterThanOrEqualTo(50),
          reason: "no channel $at");
      expect(find.byKey(const ValueKey("strip-master")), findsOneWidget,
          reason: at);
    });
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
