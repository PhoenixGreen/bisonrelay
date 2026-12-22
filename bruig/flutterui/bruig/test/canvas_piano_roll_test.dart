import 'dart:math' as math;
import 'support/canvas_app.dart';
import 'dart:typed_data';

import 'package:bruig/models/snackbar.dart';
import 'package:bruig/plugin_system/canvas/media/mix/dsp.dart';
import 'package:bruig/plugin_system/canvas/media/synth/part_render.dart';
import 'package:bruig/plugin_system/canvas/media/synth/sampler.dart';
import 'package:bruig/plugin_system/canvas/model/audio_settings.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/instrument.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/model/midi_effects.dart';
import 'package:bruig/plugin_system/canvas/model/session.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/mixer/canvas_mixer.dart';
import 'package:bruig/plugin_system/canvas/ui/sound/piano_roll.dart';
import 'package:bruig/plugin_system/canvas/media/midi_input.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'support/canvas_audio_fake.dart';

// canvas_piano_roll_test.dart is the piano roll -- notes drawn, moved,
// stretched, quantised, their velocities -- and the controllers' curves in
// the lane under it: expression, the mod wheel, pitch bend and the rest,
// heard both when a part is played into a file and live from a keyboard.

/// loudness is how much sound there is in [l] from [from] to [to].
double loudness(Float32List l, int from, int to) {
  var sum = 0.0;
  for (var i = from; i < math.min(to, l.length); i++) {
    sum += l[i] * l[i];
  }
  return sum;
}

void main() {
  group("controllers", () {
    test("a curve goes in straight lines between its points", () {
      const points = [(1.0, 0.0), (3.0, 1.0)];
      double at(List<ControlPoint> p, double t, double rest) =>
          ControlCursor(p, rest).at(t);
      expect(at(points, 0, 0.5), 0, reason: "before: the first");
      expect(at(points, 2, 0.5), closeTo(0.5, 1e-9));
      expect(at(points, 9, 0.5), 1, reason: "after: the last");
      expect(at(const [], 2, 0.7), 0.7, reason: "none: at rest");
    });

    test("a part's curves are saved, and change what is played", () {
      var part = const InstrumentPart(notes: [
        MidiNote(60, 0, 1)
      ], controls: {
        MidiControl.expression: [(0.0, 0.5), (1.0, 1.0)],
        MidiControl.pitchBend: [(0.5, 0.75)],
      });
      var back = InstrumentPart.fromJson(part.toJson());
      expect(back.controls[MidiControl.expression], [(0.0, 0.5), (1.0, 1.0)]);
      expect(back.controls[MidiControl.pitchBend], [(0.5, 0.75)]);
      expect(part.signature,
          isNot(const InstrumentPart(notes: [MidiNote(60, 0, 1)]).signature));
    });

    test("expression turns a part down, to nothing at nought", () {
      const note = [MidiNote(60, 0, 1)];
      var (full, _) = renderPart(const InstrumentPart(notes: note), null);
      var (quiet, _) = renderPart(
          const InstrumentPart(notes: note, controls: {
            MidiControl.expression: [(0.0, 0.0)],
          }),
          null);
      expect(loudness(full, 0, mixRate), greaterThan(0));
      expect(loudness(quiet, 0, mixRate), lessThan(1e-9));
    });

    test("the sustain pedal holds a note past its end", () {
      // A note of a tenth of a second, the pedal down for the first half
      // second: heard on after the note has ended.
      const note = [MidiNote(60, 0, 0.1)];
      var (dry, _) = renderPart(const InstrumentPart(notes: note), null);
      var (held, _) = renderPart(
          const InstrumentPart(notes: note, controls: {
            MidiControl.sustain: [(0.0, 1.0), (0.5, 1.0), (0.51, 0.0)],
          }),
          null);
      var after = (0.3 * mixRate).round(), until = (0.45 * mixRate).round();
      expect(loudness(held, after, until),
          greaterThan(loudness(dry, after, until) * 4));
    });

    test("pitch bend raises the pitch, and the mod wheel swings it", () {
      // The piano's pitch, as how often it crosses nought.
      int crossings(Float32List l) {
        var n = 0;
        for (var i = 1; i < mixRate ~/ 4; i++) {
          if ((l[i - 1] < 0) != (l[i] < 0)) n++;
        }
        return n;
      }

      var plain = Sampler(), bent = Sampler();
      bent.control(MidiControl.pitchBend, 1);
      var a = Float32List(mixRate ~/ 4), b = Float32List(mixRate ~/ 4);
      plain.noteOn(57, 100);
      bent.noteOn(57, 100);
      for (var at = 0; at < a.length; at += 256) {
        var n = math.min(256, a.length - at);
        var x = Float32List(n), y = Float32List(n);
        plain.render(x, x, n);
        bent.render(y, y, n);
        a.setRange(at, at + n, x);
        b.setRange(at, at + n, y);
      }
      // Two semitones up: about an eighth more crossings.
      expect(crossings(b) / crossings(a), closeTo(math.pow(2, 2 / 12), 0.06));
    });
  });

  group("live", () {
    test("a keyboard's controllers reach the channels that hear it", () async {
      var engine = FakeEngine({});
      var c = CanvasController(
          CanvasDocument(frames: 100, elements: [
            AudioElement(const ElementBase(id: "p"),
                clip: const MediaClip(timed: true),
                instrument: const InstrumentPart(monitor: MidiMonitor.input)),
          ]),
          audioEngine: engine);
      addTearDown(c.dispose);
      c.midiNote(60, 100); // the engine started, as the first note does
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      c.midiControl(MidiControl.modulation, 0.6);
      expect(engine.controls, [("p", MidiControl.modulation, 0.6)]);
    });

    test("recorded, the controllers moved go into the part", () async {
      var c = CanvasController(
          CanvasDocument(frames: 2000, frameRate: 100, elements: [
            AudioElement(const ElementBase(id: "p"),
                clip: const MediaClip(timed: true),
                instrument: const InstrumentPart()),
          ]),
          audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      c.recording = true;
      c.midiControl(MidiControl.expression, 0.2);
      c.tickForTest();
      c.midiControl(MidiControl.expression, 0.9);
      c.recording = false;
      var part = (c.document.elements.single as AudioElement).instrument!;
      expect(
          part.controls[MidiControl.expression]!.map((p) => p.$2), [0.2, 0.9]);
      c.pause();
    });

    test("pitch bend and the mod wheel are read from the keyboard", () {
      var got = <(MidiControl, double)>[];
      var input = MidiInput()..onControl = (c, v) => got.add((c, v));
      input.handle(Uint8List.fromList([0xE0, 0x00, 0x60])); // bent up
      input.handle(Uint8List.fromList([0xB0, 1, 127])); // mod wheel full
      expect(got.first.$1, MidiControl.pitchBend);
      expect(got.first.$2, closeTo(0.75, 0.01));
      expect(got.last, (MidiControl.modulation, 1.0));
    });
  });

  group("the piano roll", () {
    late CanvasController c;

    Future<void> open(WidgetTester tester,
        {int? row,
        double height = 760,
        double bars = 2,
        double? scale = 1,
        bool lanes = true}) async {
      c = CanvasController(
          CanvasDocument(
              frames: 100,
              audio: const AudioSettings(tempo: 120),
              elements: [
                AudioElement(const ElementBase(id: "p", name: "Keys"),
                    clip: const MediaClip(timed: true),
                    instrument: const InstrumentPart()),
              ],
              session: const SessionGrid().put(
                  "p",
                  0,
                  SessionClip(
                      id: "clip",
                      name: "Chords",
                      midi: true,
                      bars: bars,
                      notes: const [
                        MidiNote(60, 0.1, 1),
                        MidiNote(64, 1.05, 1),
                      ]))),
          audioEngine: FakeEngine({}));
      c.openPianoRoll("p", row: row);
      // Tall enough that the keys the tests press are in view, in the
      // editor in the effects strip.
      setTestScreen(tester, const Size(1600, 1100));
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeNotifier>(
              create: (c) => ThemeNotifier(doLoad: false)),
          ChangeNotifierProvider<SnackBarModel>(create: (c) => SnackBarModel()),
        ],
        // Without a scale the text size is the platform's, for a test to
        // change.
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
                    child: ListenableBuilder(
                        listenable: c,
                        builder: (context, _) => CanvasMixer.effects(
                            controller: c,
                            height: height,
                            onResize: (_) {},
                            onClose: () {}))))),
      ));
      await tester.pump();
      await tester.pump();
      // Any scroll to the editor done: a scroll view takes no presses while
      // it moves.
      await tester.pump(const Duration(milliseconds: 450));
      // The lanes start folded: opened, for the tests that use them.
      var folded = find.byKey(const ValueKey("rollLanesFolded"));
      if (lanes && folded.evaluate().isNotEmpty) {
        await tester.tap(folded);
        await tester.pump();
      }
    }

    /// pickLane shows [lane] in the first lane: its line in the list
    /// beside it, pressed.
    Future<void> pickLane(WidgetTester tester, RollLane lane) async {
      var line = find.descendant(
          of: find.byKey(const ValueKey("rollLane")),
          matching: find.text(lane.label));
      await tester.ensureVisible(line);
      await tester.pump();
      await tester.tap(line);
      await tester.pump();
    }

    // Every note laid out again at every
    // frame of play.
    testWidgets("playing, only its playhead moves", semanticsEnabled: false,
        (tester) async {
      await open(tester);
      c.play();
      addTearDown(c.pause);
      await tester.pump(const Duration(milliseconds: 50));
      var builds = pianoRollBuilds, moved = c.playheadMoved.value;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(c.playheadMoved.value, greaterThan(moved), reason: "it plays");
      expect(pianoRollBuilds - builds, 0, reason: "the notes not laid again");
      c.pause();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets("the lanes start folded, a bar to open them by",
        semanticsEnabled: false, (tester) async {
      await open(tester, lanes: false);
      expect(find.byKey(const ValueKey("rollLanesFolded")), findsOneWidget);
      expect(find.byKey(const ValueKey("rollLaneHeading-0")), findsNothing);
      await tester.tap(find.byKey(const ValueKey("rollLanesFolded")));
      await tester.pump();
      expect(find.byKey(const ValueKey("rollLaneHeading-0")), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    Future<void> done(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    }

    /// at is where beat [beat] of key [key] is on the screen: a beat is 48
    /// wide, a key 12 high, the top row key 127.
    Offset at(WidgetTester tester, double beat, int key) =>
        tester.getTopLeft(find.byKey(const ValueKey("rollGrid"))) +
        Offset(beat * 48 + 3, (127 - key) * 12 + 6);

    List<MidiNote> notes() => c.session.at("p", 0)!.notes;

    testWidgets("opens on a clip's notes, from its slot's menu too",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      expect(find.byKey(const ValueKey("rollGrid")), findsOneWidget);
      // No title row above the roll: the clip's Play is
      // first in the roll's own toolbar, beside its tools.
      expect(find.text("Chords"), findsNothing);
      expect(find.byKey(const ValueKey("clipEditorName")), findsNothing);
      var play = find.byKey(const ValueKey("clipPreview"));
      expect(play, findsOneWidget);
      var tool = find.byKey(const ValueKey("rollSelect"));
      expect(tester.getCenter(play).dy, closeTo(tester.getCenter(tool).dy, 2),
          reason: "on the tools' row");
      expect(tester.getCenter(play).dx, lessThan(tester.getCenter(tool).dx),
          reason: "first, before the tools");
      expect(
          tester.getTopLeft(play).dy,
          lessThan(
              tester.getTopLeft(find.byKey(const ValueKey("rollRuler"))).dy));
      await tester.tap(play);
      await tester.pump();
      expect(c.clipPreviewing, isTrue);
      await tester.tap(play);
      await tester.pump();
      expect(c.clipPreviewing, isFalse);
      expect(c.rollContent!.beats, 8, reason: "two bars of four");
      // In the clip's editor, first in the channel's effects strip; closed
      // from its bar.
      expect(find.byKey(const ValueKey("device-clip")), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey("editorClose")));
      await tester.pump();
      expect(c.clipEditorShown, isFalse);
      expect(find.byKey(const ValueKey("rollGrid")), findsNothing);
      await done(tester);
    });

    testWidgets("a press draws a note a grid step long, on its key",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      await tester.tapAt(at(tester, 4, 67));
      await tester.pump();
      var n = notes().last;
      expect(n.key, 67);
      expect(n.start, 4);
      expect(n.length, 0.25, reason: "a sixteenth: the grid");
      c.undo();
      expect(notes(), hasLength(2), reason: "one change to undo");
      await done(tester);
    });

    testWidgets("drawn by dragging, a note is as long as the drag",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      var g = await tester.startGesture(at(tester, 2, 62));
      await g.moveBy(const Offset(20, 0));
      await g.moveTo(at(tester, 3.5, 62));
      await g.up();
      await tester.pump();
      var n = notes().last;
      expect((n.key, n.start), (62, 2));
      expect(n.length, closeTo(1.5, 0.26));
      c.undo();
      expect(notes(), hasLength(2), reason: "the whole drag, one undo");
      await done(tester);
    });

    testWidgets("a note dragged moves on the grid, and Delete takes it out",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      var g = await tester.startGesture(at(tester, 0.3, 60));
      await g.moveBy(const Offset(10, 0));
      await g.moveTo(at(tester, 2.3, 62));
      await g.up();
      await tester.pump();
      var n = notes().first;
      expect(n.key, 62);
      expect(n.start, closeTo(2.1, 0.001),
          reason: "moved two beats, kept "
              "where it was within one");
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(notes(), hasLength(1));
      await done(tester);
    });

    testWidgets("Quantise puts them on the grid", semanticsEnabled: false,
        (tester) async {
      await open(tester, row: 0);
      // Along the toolbar, which scrolls where it is longer than the room.
      await tester.ensureVisible(find.byKey(const ValueKey("rollQuantise")));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey("rollQuantise")));
      await tester.pump();
      expect(notes().map((n) => n.start), [0, 1]);
      await done(tester);
    });

    testWidgets("the velocity lane sets how hard a note is played",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      var lane = find.byKey(const ValueKey("rollVelocity"));
      var box = tester.getRect(lane);
      // The first note's bar, near the top: hard.
      await tester.tapAt(Offset(box.left + 0.1 * 48 + 2, box.top + 8));
      await tester.pump();
      expect(notes().first.velocity, greaterThan(115));
      await done(tester);
    });

    testWidgets("a controller's lane takes points", semanticsEnabled: false,
        (tester) async {
      await open(tester, row: 0);
      await pickLane(tester, const RollLane(MidiControl.expression));
      var lane = find.byKey(const ValueKey("rollLane-expression"));
      expect(lane, findsOneWidget);
      var box = tester.getRect(lane);
      await tester.tapAt(Offset(box.left + 96, box.bottom - 6));
      await tester.pump();
      var points = c.session.at("p", 0)!.controls[MidiControl.expression]!;
      expect(points.single.$1, closeTo(2, 0.01));
      expect(points.single.$2, lessThan(0.1));
      await done(tester);
    });

    // A drag on an empty stretch of a controller's lane threw
    // a RangeError -- its first move came before the frame showing the
    // point its press had put down.
    testWidgets("a drag on an empty lane puts a point down and moves it",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      await pickLane(tester, const RollLane(MidiControl.modulation));
      var box =
          tester.getRect(find.byKey(const ValueKey("rollLane-modulation")));
      var g = await tester.startGesture(Offset(box.left + 48, box.bottom - 10));
      // Moves with no frame between them.
      await g.moveBy(const Offset(0, -20));
      await g.moveBy(const Offset(10, -20));
      await g.moveBy(const Offset(10, -20));
      await g.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
      var points = c.session.at("p", 0)!.controls[MidiControl.modulation]!;
      expect(points, hasLength(1));
      expect(points.single.$2, greaterThan(0.5), reason: "dragged up");
      c.undo();
      expect(c.session.at("p", 0)!.controls[MidiControl.modulation], isNull,
          reason: "one change to undo");
      await done(tester);
    });

    // The clip editor's piano roll overflowed, short.
    testWidgets("short, its lanes fold to a bar, never overflowing",
        semanticsEnabled: false, (tester) async {
      // In the mixer's effects at any height: never an overflow.
      for (var h in [200.0, 240.0, 300.0, 760.0]) {
        await open(tester, row: 0, height: h);
        expect(tester.takeException(), isNull, reason: "at $h");
        await done(tester);
      }
      // As short as it was reported: 117 high, the lanes folded away.
      await open(tester, row: 0);
      for (var (h, lanes) in [(117.0, false), (400.0, true)]) {
        await tester.pumpWidget(canvasApp(Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
                width: 574,
                height: h,
                child: PianoRoll(controller: c, inClipEditor: true)))));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: "$h high");
        // Tall enough, the folded bar opens them (they start folded).
        if (lanes) {
          await tester.tap(find.byKey(const ValueKey("rollLanesFolded")));
          await tester.pump();
        }
        expect(find.byKey(const ValueKey("rollVelocity")),
            lanes ? findsOneWidget : findsNothing,
            reason: "$h high");
        // Folded, a bar naming them.
        expect(find.byKey(const ValueKey("rollLaneHeading-0")),
            lanes ? findsOneWidget : findsNothing);
        expect(find.byKey(const ValueKey("rollLanesFolded")),
            lanes ? findsNothing : findsOneWidget);
      }
      await done(tester);
    });

    // The lanes folded, chosen in the lane itself, and a second one.
    testWidgets(
        "the lanes fold, are chosen in their panels, and a second is "
        "added",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      expect(
          find.descendant(
              of: find.byKey(const ValueKey("rollLaneHeading-0")),
              matching: find.byKey(const ValueKey("rollLane"))),
          findsOneWidget,
          reason: "the lane's choice in its panel, not the toolbar");
      await tester.tap(find.byKey(const ValueKey("rollLanesOpen-0")));
      await tester.pump();
      expect(find.byKey(const ValueKey("rollVelocity")), findsNothing);
      await tester.tap(find.byKey(const ValueKey("rollLanesOpen-0")));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey("rollLaneAdd")));
      await tester.pump();
      expect(find.byKey(const ValueKey("rollLaneHeading-1")), findsOneWidget);
      expect(find.byKey(const ValueKey("rollVelocity")), findsOneWidget);
      expect(find.byKey(const ValueKey("rollLane-expression")), findsOneWidget,
          reason: "the second lane: the first controller");
      expect(find.byKey(const ValueKey("rollLaneAdd")), findsNothing,
          reason: "two at most");
      await tester.tap(find.byKey(const ValueKey("rollLaneRemove")));
      await tester.pump();
      expect(find.byKey(const ValueKey("rollLaneHeading-1")), findsNothing);
      expect(tester.takeException(), isNull);
      await done(tester);
    });

    // Two fingers on a trackpad scroll, and drew notes.
    testWidgets("a two-finger swipe over the notes draws none",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      var before = notes().length;
      var swipe = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      var from = at(tester, 3, 70);
      await swipe.panZoomStart(from);
      for (var i = 1; i <= 6; i++) {
        await swipe.panZoomUpdate(from, pan: Offset(i * 12.0, i * 6.0));
        await tester.pump();
      }
      await swipe.panZoomEnd();
      await tester.pump();
      expect(notes(), hasLength(before));
      await done(tester);
    });

    // At its far end the zoom shows every bar -- 32 of them.
    testWidgets("zoomed all the way out, the whole clip is in view",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0, bars: 32);
      tester
          .widget<Slider>(find.byKey(const ValueKey("rollZoom")))
          .onChanged!(1);
      await tester.pump();
      var grid = tester.getSize(find.byKey(const ValueKey("rollGrid")));
      // The width beside the keys -- and the lanes' panels under them.
      var view = tester.getSize(find.byType(PianoRoll)).width -
          tester.getSize(find.byKey(const ValueKey("rollLaneHeading-0"))).width;
      expect(grid.width, lessThanOrEqualTo(view + 0.01),
          reason: "32 bars in the width there is");
      tester
          .widget<Slider>(find.byKey(const ValueKey("rollZoom")))
          .onChanged!(0);
      await tester.pump();
      expect(tester.getSize(find.byKey(const ValueKey("rollGrid"))).width,
          closeTo(32 * 4 * 160.0, 0.01),
          reason: "closest: a beat 160 wide");
      await done(tester);
    });

    // A lane's settings in its panel at the left, not along its top.
    // One roll at each text size in turn, the lane added taken away again
    // so each size starts with one.
    testWidgets("a lane's settings are in its panel at its left",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0, scale: null);
      for (var scale in [1.0, 1.5]) {
        setTestTextScale(tester, scale);
        await tester.pump();
        await tester.pump();
        // Zoomed, the desk is built anew and the lanes start folded again:
        // opened, as open() opens them.
        var folded = find.byKey(const ValueKey("rollLanesFolded"));
        if (folded.evaluate().isNotEmpty) {
          await tester.tap(folded);
          await tester.pump();
        }
        var at = "at ${scale}x";
        expect(tester.takeException(), isNull, reason: at);
        var panel =
            tester.getRect(find.byKey(const ValueKey("rollLaneHeading-0")));
        var lane = tester.getRect(find.byKey(const ValueKey("rollVelocity")));
        expect(panel.right, lessThanOrEqualTo(lane.left + 0.5), reason: at);
        expect(panel.top, closeTo(lane.top, 0.5), reason: "beside it, $at");
        expect(
            find.descendant(
                of: find.byKey(const ValueKey("rollLaneHeading-0")),
                matching: find.byKey(const ValueKey("rollLane"))),
            findsOneWidget,
            reason: at);
        await tester.tap(find.byKey(const ValueKey("rollLaneAdd")));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: at);
        expect(find.byKey(const ValueKey("rollLaneHeading-1")), findsOneWidget,
            reason: at);
        await tester.tap(find.byKey(const ValueKey("rollLaneRemove")));
        await tester.pump();
      }
      await done(tester);
    });

    // The lanes made taller or shorter.
    testWidgets("the lanes' edge is dragged to make them taller or shorter",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      double lane() =>
          tester.getSize(find.byKey(const ValueKey("rollVelocity"))).height;
      var was = lane();
      var edge = find.byKey(const ValueKey("rollLanesEdge"));
      var drag = await tester.startGesture(tester.getCenter(edge),
          kind: PointerDeviceKind.mouse);
      for (var i = 0; i < 6; i++) {
        await drag.moveBy(const Offset(0, -10));
        await tester.pump();
      }
      await drag.up();
      await tester.pump();
      expect(lane(), closeTo(was + 60, 1));
      // Down past its least: no shorter than that.
      await tester.drag(edge, const Offset(0, 400),
          kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(lane(), 48);
      expect(tester.takeException(), isNull);
      await done(tester);
    });

    // The playhead dragged, for notes copied to be pasted there.
    testWidgets("the ruler's playhead is dragged, and notes paste at it",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      var ruler = tester.getTopLeft(find.byKey(const ValueKey("rollRuler")));
      var drag = await tester.startGesture(ruler + const Offset(10, 10),
          kind: PointerDeviceKind.mouse);
      for (var i = 0; i < 10; i++) {
        await drag.moveBy(const Offset(18.2, 0));
        await tester.pump();
      }
      await drag.up();
      await tester.pump();
      expect(c.rollCursor, 4, reason: "to the grid, from where it was pressed");
      // The first note picked, copied, pasted at it -- picked in its place.
      await tester.tapAt(at(tester, 0.3, 60));
      await tester.pump();
      // Along the toolbar, scrolled to in an editor this narrow.
      for (var k in ["rollCopy", "rollPaste"]) {
        await tester.ensureVisible(find.byKey(ValueKey(k)));
        await tester.pump();
        await tester.tap(find.byKey(ValueKey(k)));
      }
      await tester.pump();
      expect(notes(), hasLength(3));
      expect(notes().last.key, 60);
      expect(notes().last.start, 4);
      expect(c.rollSelected, {2});
      expect(c.rollCursor, 5, reason: "on past it: the next follows on");
      // And by the keys.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(notes(), hasLength(4));
      expect(notes().last.start, 5);
      await done(tester);
    });

    // A part's piano roll had no settings beside it, and no Play.
    testWidgets("a part's roll has its settings beside it, and Play",
        semanticsEnabled: false, (tester) async {
      await open(tester);
      c.setRollContent(notes: const [MidiNote(60, 0, 1)]);
      await tester.pump();
      expect(find.byKey(const ValueKey("device-roll")), findsOneWidget);
      // Folded away at first -- the notes first -- and
      // opened from the strip at its side.
      expect(find.byKey(const ValueKey("partColumn")), findsNothing);
      await tester.tap(find.byKey(const ValueKey("editorSettingsOpen")));
      await tester.pump();
      expect(find.byKey(const ValueKey("partColumn")), findsOneWidget);
      expect(c.settingsShut("roll"), isFalse, reason: "and kept so");
      // Its notes' tools, as a clip's: their column picked where the panel
      // shows one column at a time.
      if (find.byKey(const ValueKey("clipShow-2")).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const ValueKey("clipShow-2")));
        await tester.pump();
      }
      await tester.tap(find.byKey(const ValueKey("noteTool-up")));
      await tester.pump();
      expect(c.rollContent!.notes.single.key, 61);
      if (find.byKey(const ValueKey("clipShow-0")).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const ValueKey("clipShow-0")));
        await tester.pump();
      }
      // Moved along the timeline a bar: four beats at 120.
      var bar = (4 * 0.5 * c.document.frameRate).round();
      await tester.tap(find.byKey(const ValueKey("partStart-up")));
      await tester.pump();
      var part = c.document.elements.single as AudioElement;
      expect(part.clip.at, bar);
      await tester.tap(find.byKey(const ValueKey("partStart-down")));
      await tester.pump();
      // The playhead, dragged along the ruler, is the timeline's.
      var ruler = tester.getTopLeft(find.byKey(const ValueKey("rollRuler")));
      await tester.tapAt(ruler + const Offset(48 * 2 + 1, 10),
          kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(c.frame, (2 * 0.5 * c.document.frameRate).round());
      expect(c.rollCursor, closeTo(2, 1e-9));
      // Play, from there; and Stop.
      await tester.tap(find.byKey(const ValueKey("partPlay")));
      await tester.pump();
      expect(c.playing, isTrue);
      await tester.tap(find.byKey(const ValueKey("partPlay")));
      await tester.pump();
      expect(c.playing, isFalse);
      // Launched only from a slot: copied into the first empty one, and
      // opened there.
      if (find.byKey(const ValueKey("clipShow-1")).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const ValueKey("clipShow-1")));
        await tester.pump();
      }
      expect(find.byKey(const ValueKey("launchColumn")), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey("partToSlot")));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey("partToSlot")));
      await tester.pump(const Duration(milliseconds: 450));
      // Slot 1 held the test's clip already: the part went into slot 2.
      var copy = c.session.at("p", 1)!;
      expect(copy.midi, isTrue);
      expect(copy.notes.single.key, 61);
      expect(c.clipEditing?.row, 1);
      expect(find.byKey(const ValueKey("device-clip")), findsOneWidget);
      expect(tester.takeException(), isNull);
      await done(tester);
    });

    testWidgets("a part's editor fits, narrow and wide, at every text size",
        semanticsEnabled: false, (tester) async {
      // Filling the panel: every column where there is room for them at
      // each text size, one at a time where not -- and nothing spills. One
      // editor, opened and folded again at each.
      await open(tester, scale: null);
      for (var scale in [1.0, 1.25, 1.5]) {
        setTestTextScale(tester, scale);
        await tester.pump();
        await tester.pump();
        var at = "at ${scale}x";
        expect(tester.takeException(), isNull, reason: at);
        // Folded, and open.
        expect(find.byKey(const ValueKey("editorSettingsOpen")), findsOneWidget,
            reason: at);
        await tester.tap(find.byKey(const ValueKey("editorSettingsOpen")));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: at);
        expect(find.byKey(const ValueKey("partColumn")), findsOneWidget,
            reason: at);
        // Folded again from the open columns.
        await tester.tap(find.byKey(const ValueKey("editorSettingsShut")));
        await tester.pump();
        expect(find.byKey(const ValueKey("partColumn")), findsNothing,
            reason: at);
      }
      await done(tester);
    });

    testWidgets("Fold shows the scale's keys round the notes, and theirs",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      var tall = tester.getSize(find.byKey(const ValueKey("rollGrid"))).height;
      await tester.ensureVisible(find.byKey(const ValueKey("rollFold")));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey("rollFold")));
      await tester.pump();
      // An octave either side of the notes, in C major: a few dozen rows of
      // the hundred and twenty-eight.
      expect(tester.getSize(find.byKey(const ValueKey("rollGrid"))).height,
          lessThan(tall / 3));
      await done(tester);
    });

    /// pick presses the toolbar's [key], scrolled to it.
    Future<void> pick(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump();
    }

    testWidgets("Erase takes a note out; Split cuts one in two",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      await pick(tester, "rollKnife");
      // The note on C from 0.1 for a beat, cut on the grid at a half.
      await tester.tapAt(at(tester, 0.45, 60));
      await tester.pump();
      expect([
        for (var n in notes())
          if (n.key == 60) (n.start, n.end)
      ], [
        (0.1, 0.5),
        (0.5, 1.1)
      ]);
      await pick(tester, "rollErase");
      await tester.tapAt(at(tester, 1.2, 64));
      await tester.pump();
      expect(notes().where((n) => n.key == 64), isEmpty);
      await done(tester);
    });

    testWidgets("Mute keeps a note but not its sound, and back",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      await pick(tester, "rollMute");
      await tester.tapAt(at(tester, 0.2, 60));
      await tester.pump();
      expect(notes().firstWhere((n) => n.key == 60).muted, isTrue);
      await tester.tapAt(at(tester, 0.2, 60));
      await tester.pump();
      expect(notes().firstWhere((n) => n.key == 60).muted, isFalse);
      await done(tester);
    });

    testWidgets("Paint puts a note on every step dragged over",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      await pick(tester, "rollPaint");
      var from = at(tester, 2.05, 67);
      await tester.dragFrom(from, const Offset(48 * 0.95, 0));
      await tester.pump();
      expect([
        for (var n in notes())
          if (n.key == 67) n.start
      ], [
        2,
        2.25,
        2.5,
        2.75,
        3
      ]);
      await done(tester);
    });

    // The prototype's Step input: each key played a note at the cursor.
    testWidgets("Step input writes what is played at the cursor, and on",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      var before = notes().length;
      await tester.ensureVisible(find.byKey(const ValueKey("rollStep")));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey("rollStep")));
      await tester.pump();
      expect(c.rollStep, isTrue);
      c.rollCursor = 4;
      // A, a note; then A and F held together, a chord, then let go.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
      await tester.pump();
      expect(c.rollCursor, closeTo(4.25, 1e-9));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
      await tester.pump();
      expect(c.rollCursor, closeTo(4.25, 1e-9), reason: "a chord still held");
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      expect(c.rollCursor, closeTo(4.5, 1e-9));
      // Tab, a rest.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(c.rollCursor, closeTo(4.75, 1e-9));
      var added = notes().skip(before).map((n) => (n.key, n.start)).toSet();
      expect(added, {(60, 4.0), (60, 4.25), (65, 4.25)});
      await done(tester);
    });

    testWidgets("Transform and Generate are the notes' tools, as menus",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      var before = notes().length;
      await tester.ensureVisible(find.byKey(const ValueKey("rollGenerate")));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey("rollGenerate")));
      await tester.pump();
      expect(find.byKey(const ValueKey("rollTool-duplicate")), findsNothing,
          reason: "Duplicate is Transform's");
      await tester.tap(find.byKey(const ValueKey("rollTool-fillChords")));
      await tester.pump();
      await tester.pump();
      expect(notes().length, greaterThan(before));
      await done(tester);
    });

    testWidgets("a chord drawn at once; kept in key", semanticsEnabled: false,
        (tester) async {
      await open(tester, row: 0);
      await tester.ensureVisible(find.byKey(const ValueKey("rollChord")));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey("rollChord")));
      await tester.pump();
      await tester.tap(find.text("Minor").last);
      await tester.pump();
      await tester.pump();
      await pick(tester, "rollDraw");
      await tester.tapAt(at(tester, 4.05, 62));
      await tester.pump();
      expect(
          [
            for (var n in notes())
              if (n.start == 4) n.key
          ]..sort(),
          [62, 65, 69]);
      await tester.ensureVisible(find.byKey(const ValueKey("rollChord")));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey("rollChord")));
      await tester.pump();
      await tester.tap(find.text("One note").last);
      await tester.pump();
      await tester.pump();
      await pick(tester, "rollKeep");
      // C sharp is not in C major: drawn as C.
      await tester.tapAt(at(tester, 6.05, 61));
      await tester.pump();
      expect([
        for (var n in notes())
          if (n.start == 6) n.key
      ], [
        60
      ]);
      await done(tester);
    });

    testWidgets("a part is edited in beats, written back in seconds",
        semanticsEnabled: false, (tester) async {
      await open(tester);
      expect(c.rollContent!.clip, isFalse);
      await tester.tapAt(at(tester, 2, 60));
      await tester.pump();
      var part = (c.document.elements.single as AudioElement).instrument!;
      expect(part.notes.single.start, closeTo(1, 1e-9),
          reason: "two beats at 120 is a second");
      expect(part.notes.single.length, closeTo(0.125, 1e-9));
      await done(tester);
    });

    testWidgets("an empty MIDI slot makes a clip to draw into",
        semanticsEnabled: false, (tester) async {
      await open(tester, row: 0);
      c.newMidiClip("p", 1);
      c.openPianoRoll("p", row: 1);
      await tester.pump();
      expect(c.rollContent!.notes, isEmpty);
      expect(c.rollContent!.beats, 4);
      await done(tester);
    });
  });

  // The panel was also reported a few pixels too short: a MIDI channel's
  // chain and the piano roll, at every height and text size.
  testWidgets("a MIDI channel's chain and piano roll fit, at every size",
      semanticsEnabled: false, (tester) async {
    var failures = <String>[];
    // A chain and a roll, each one panel laid out at every text size and
    // resized at each.
    for (var roll in [false, true]) {
      var height = ValueNotifier(200.0);
      {
        var c = CanvasController(
            CanvasDocument(frames: 100, elements: [
              AudioElement(const ElementBase(id: "p", name: "Keys"),
                  clip: const MediaClip(timed: true),
                  instrument: const InstrumentPart(effects: [
                    MidiEffect(MidiEffectKind.arpeggiator),
                    MidiEffect(MidiEffectKind.chord),
                  ])),
            ]),
            audioEngine: FakeEngine({}));
        roll ? c.openPianoRoll("p") : c.openEffects("p");
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<ThemeNotifier>(
                create: (c) => ThemeNotifier(doLoad: false)),
            ChangeNotifierProvider<SnackBarModel>(
                create: (c) => SnackBarModel()),
          ],
          child: MaterialApp(
              home: Scaffold(
                  body: Align(
                      alignment: Alignment.bottomCenter,
                      child: ValueListenableBuilder(
                          valueListenable: height,
                          builder: (context, h, _) => CanvasMixer.effects(
                              controller: c,
                              height: h,
                              onResize: (_) {},
                              onClose: () {}))))),
        ));
        for (var scale in [1.0, 1.15, 1.25, 1.5]) {
          setTestTextScale(tester, scale);
          // Resized, as a drag resizes it.
          for (var h = 200.0; h <= 620; h += 20) {
            height.value = h;
            await tester.pump();
            if (tester.takeException() case var e?) {
              failures.add("${roll ? "roll" : "chain"} $h ${scale}x: "
                  "${e.toString().split("\n").first}");
            }
          }
        }
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpWidget(const SizedBox());
        c.dispose();
      }
    }
    tester.view.reset();
    expect(failures, isEmpty);
  });
}
