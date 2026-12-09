import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/emphasis.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_text_sweep_test.dart is a text sweep (EmphasisFamily.sweep): an
// emphasis run across a text's letters, words or lines -- where its
// selector is, how much each piece is swept, paced by the voice so a
// caption lights word by word as it is said, and as drawn. Item 7 of the owner's
// video report, 2026-12-09: "text range animator".

const _red = Color(0xFFFF0000);

/// _words is a text of three words, white, with [em] placed from 1 s for
/// 2 s (at 24 a second).
TextElement _words(Emphasis em, {ClipPin? pin}) {
  var clip =
      withEmphasis(const MotionClip(id: "s", kind: MotionKind.emphasis), em)
          .copyWith(length: 2);
  return TextElement(
      ElementBase(
          id: "t",
          width: 600,
          height: 100,
          motion: ElementMotion.none.withClip(clip).withPlacement(ClipPlacement(
              id: "p", clip: "s", start: 1, length: 2, startPin: pin))),
      text: "AAAA BBBB CCCC",
      textSpec: const TextSpec(fontSize: 40, color: Color(0xFFFFFFFF)));
}

/// _redShare is how much of each piece is red, of what is inked, at [frame].
Future<List<double>> _redShare(TextElement e, int frame,
    {CanvasDocument? doc}) async {
  const bounds = Rect.fromLTWH(0, 0, 600, 100);
  var pieces = sweepPieces(e, bounds, TextAnimationScope.word);
  var rec = PictureRecorder();
  paintElement(Canvas(rec), e, frame, frameRate: 24, document: doc);
  var img = await rec.endRecording().toImage(600, 100);
  var bytes = (await img.toByteData())!;
  img.dispose();
  return [
    for (var r in pieces)
      () {
        var inked = 0, red = 0;
        for (var y = r.top.ceil(); y < r.bottom.floor(); y++) {
          for (var x = r.left.ceil(); x < r.right.floor(); x++) {
            var i = (y * 600 + x) * 4;
            if (bytes.getUint8(i + 3) < 200) continue;
            inked++;
            if (bytes.getUint8(i) > 200 && bytes.getUint8(i + 1) < 60) red++;
          }
        }
        return inked == 0 ? 0.0 : red / inked;
      }(),
  ];
}

void main() {
  group("the selector", () {
    test("runs from before the first piece to past the last", () {
      const em = Emphasis(preset: EmphasisPreset.waveUp);
      expect(em.sweepAt(0, 5), -1);
      expect(em.sweepAt(1, 5), 5);
      expect(em.sweepAt(0.5, 5), 2);
    });

    test("sweeps a piece most under its middle, none a width away", () {
      const em = Emphasis(preset: EmphasisPreset.waveUp, width: 2);
      expect(em.sweepWeight(3, 3), 1);
      expect(em.sweepWeight(4, 3), closeTo(0.5, 1e-9));
      expect(em.sweepWeight(5, 3), 0);
      expect(em.sweepWeight(1, 3), 0);
    });

    test("one that holds keeps every piece it has passed", () {
      const em = Emphasis(preset: EmphasisPreset.highlighter);
      expect(em.sweepWeight(0, 3), 1);
      expect(em.sweepWeight(3, 3), 0.5);
      expect(em.sweepWeight(4, 3), 0);
    });

    test("its unit, width and pace are kept", () {
      const em = Emphasis(
          preset: EmphasisPreset.colourAlong,
          unit: TextAnimationScope.letter,
          width: 2.5,
          voice: true);
      expect(Emphasis.fromJson(em.toJson()), em);
      expect(const Emphasis().toJson().keys, ["preset"],
          reason: "the defaults left out");
    });
  });

  group("paced by the voice", () {
    // Three words said at frames 100, 120 and 150, each 10 long.
    const said = [
      SpokenWord(text: "one", frame: 100, end: 110),
      SpokenWord(text: "two", frame: 120, end: 130),
      SpokenWord(text: "three", frame: 150, end: 160),
      SpokenWord(text: "later", frame: 400, end: 410),
    ];

    test("is on the word said, and stays till the next", () {
      expect(spokenAlong(said, 90, 100, 100), -1, reason: "none yet");
      expect(spokenAlong(said, 105, 100, 100), closeTo(0.5, 1e-9));
      expect(spokenAlong(said, 115, 100, 100), closeTo(0.999, 1e-9),
          reason: "the first said, the second not begun");
      expect(spokenAlong(said, 155, 100, 100), closeTo(2.5, 1e-9));
      expect(spokenAlong(said, 105, 300, 50), isNull,
          reason: "none said in its time");
    });

    test("a passing sweep lights the word being said, whole", () {
      const em = Emphasis(preset: EmphasisPreset.colourAcross);
      var at = em.sweepAt(0, 3, spoken: spokenAlong(said, 115, 100, 100));
      expect(em.sweepWeight(0, at), 1);
      expect(em.sweepWeight(1, at), 0);
    });

    test("one that holds fills each word as it is said", () {
      const em = Emphasis(preset: EmphasisPreset.colourAlong);
      var at = em.sweepAt(0, 3, spoken: spokenAlong(said, 125, 100, 100));
      expect(em.sweepWeight(0, at), 1);
      expect(em.sweepWeight(1, at), closeTo(0.5, 1e-9));
      expect(em.sweepWeight(2, at), 0);
    });
  });

  test("an emphasis pinned to a marker plays there, not where it was put", () {
    var pinned = _words(const Emphasis(preset: EmphasisPreset.waveUp),
        pin: ClipPin(PinKind.marker, target: cueMarkerKey("w")));
    var doc = CanvasDocument(frameRate: 24, scenes: [
      CanvasScene(id: "a", frames: 240, elements: [pinned])
    ], cues: const [
      TimelineCue(id: "w", frame: 120)
    ]);
    var times = motionTimesOf(doc);
    expect(emphasesAt(pinned, 30, 24, times: times), isEmpty,
        reason: "not at 1 s, where it was put");
    expect(
        emphasesAt(pinned, 144, 24, times: times).single.$2, closeTo(0.5, 1e-9),
        reason: "half way, a second after the marker");
  });

  group("drawn", () {
    test("a text's words, in order, as pieces", () {
      var e = _words(const Emphasis(preset: EmphasisPreset.waveUp));
      const bounds = Rect.fromLTWH(0, 0, 600, 100);
      var words = sweepPieces(e, bounds, TextAnimationScope.word);
      expect(words, hasLength(3));
      expect(words[0].right, lessThan(words[1].left));
      expect(sweepPieces(e, bounds, TextAnimationScope.letter), hasLength(12));
    });

    test("colour as it goes reds each word in turn, and keeps them", () async {
      var e = _words(const Emphasis(
          preset: EmphasisPreset.colourAlong, colour: PaintSpec(_red)));
      var before = await _redShare(e, 12);
      expect(before, everyElement(lessThan(0.05)), reason: "white before");
      // Half way: the selector on the middle word, half filled.
      var half = await _redShare(e, 48);
      expect(half[0], greaterThan(0.9));
      expect(half[2], lessThan(0.05));
      var after = await _redShare(e, 100);
      expect(after, everyElement(greaterThan(0.9)), reason: "all kept red");
    });

    test("a wave lifts the word under it, and leaves the rest", () async {
      var plain = _words(const Emphasis(preset: EmphasisPreset.waveUp));
      Future<List<double>> tops(int frame) async {
        var rec = PictureRecorder();
        paintElement(Canvas(rec), plain, frame, frameRate: 24);
        var img = await rec.endRecording().toImage(600, 100);
        var bytes = (await img.toByteData())!;
        img.dispose();
        var pieces = sweepPieces(plain, const Rect.fromLTWH(0, 0, 600, 100),
            TextAnimationScope.word);
        return [
          for (var r in pieces)
            () {
              for (var y = 0; y < 100; y++) {
                var i = (y * 600 + r.center.dx.round()) * 4;
                if (bytes.getUint8(i + 3) > 200) return y.toDouble();
              }
              return 100.0;
            }(),
        ];
      }

      var still = await tops(12);
      var mid = await tops(48);
      expect(mid[1], lessThan(still[1] - 5), reason: "the middle word up");
      expect(mid[0], still[0]);
      expect(mid[2], still[2]);
    });
  });
}
