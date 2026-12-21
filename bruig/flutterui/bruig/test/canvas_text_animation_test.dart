import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/arrival.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/text_animator.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'dart:convert';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';

// canvas_text_animation_test.dart is a paragraph arriving, and the words'
// and a chart's loops and directions.
//
// The thing worth pinning is that thirty names are not thirty animations: a
// preset is a scope -- the block, a line, a word, a letter -- and a motion,
// and the painter knows only the motions. So what is checked here is the
// pieces, the stagger, and that a few representative motions actually draw
// something different at half way than at the end.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const spec = TextSpec(fontSize: 20, color: Color(0xFFFFFFFF));
  const words = "One two three four";

  LaidOutWords laidOut(String text) =>
      layOutWords(text, spec, parts: const [], maxWidth: 400, fillWidth: true);

  group("what moves", () {
    test("a block is one piece whatever is in it", () {
      var pieces = piecesFor(laidOut(words), TextAnimationScope.block);
      expect(pieces.length, 1);
    });

    test("words are the words, and letters the letters", () {
      expect(piecesFor(laidOut(words), TextAnimationScope.word).length, 4);
      // Spaces are not letters: an empty piece has nothing to animate and
      // would still take its turn in the stagger, so the words would arrive
      // with gaps in the rhythm.
      expect(piecesFor(laidOut(words), TextAnimationScope.letter).length,
          words.replaceAll(" ", "").length);
    });

    test("lines come from the paragraph's own line metrics", () {
      var text = List.filled(12, "wrapping words").join(" ");
      var laid = layOutWords(text, spec,
          parts: const [], maxWidth: 200, fillWidth: true);
      var pieces = piecesFor(laid, TextAnimationScope.line);
      expect(pieces.length, laid.lines.length);
      expect(pieces.length, greaterThan(1));
    });

    test("a piece knows where it actually is", () {
      // Off the paragraph's boxes rather than counted out from the left,
      // which on a centred paragraph is wrong by half a line.
      var laid = layOutWords(words, spec.copyWith(align: TextAlignSpec.center),
          parts: const [], maxWidth: 400, fillWidth: true);
      var pieces = piecesFor(laid, TextAnimationScope.word);
      expect(pieces.first.box.left, greaterThan(1),
          reason: "a centred line does not start at the left edge");
    });
  });

  group("the stagger", () {
    test("a block has nothing to stagger", () {
      expect(TextAnimationPreset.fadeIn.staggers, isFalse);
      expect(TextAnimationPreset.letters.staggers, isTrue);
      expect(TextAnimationPreset.words.staggers, isTrue);
    });

    test("the first piece arrives before the last", () {
      const animation = TextAnimation(
          preset: TextAnimationPreset.words, gap: 1, ease: ChartEase.linear);
      expect(animation.progressAt(0.2, 0, 4),
          greaterThan(animation.progressAt(0.2, 3, 4)));
    });

    test("and the way out unwinds unless it is told otherwise", () {
      const unwinds = TextAnimation(
          exit: TextAnimationPreset.words, gap: 1, ease: ChartEase.linear);
      const empties = TextAnimation(
          exit: TextAnimationPreset.words,
          exitInOrder: true,
          gap: 1,
          ease: ChartEase.linear);

      expect(unwinds.leaving.progressAt(0.9, 3, 4),
          lessThan(unwinds.leaving.progressAt(0.9, 0, 4)),
          reason: "unwinding: the last word goes first");
      expect(empties.leaving.progressAt(0.9, 0, 4),
          lessThan(empties.leaving.progressAt(0.9, 3, 4)),
          reason: "emptying: the first word goes first");
    });

    test("it is the same arithmetic a chart staggers with", () {
      // A headline and a chart arriving together have to line up, and two
      // staggers that meant slightly different things would not.
      const text = TextAnimation(
          preset: TextAnimationPreset.letters,
          gap: 0.7,
          ease: ChartEase.linear);
      const chart = ChartAnimation(
          preset: ChartAnimationPreset.fadeIn,
          gap: 0.7,
          ease: ChartEase.linear);
      for (var reveal in [0.1, 0.4, 0.9]) {
        expect(text.progressAt(reveal, 2, 6),
            closeTo(chart.progressAt(reveal, 2, 6), 0.0001));
      }
    });
  });

  group("drawn", () {
    /// ink is how many pixels the words put on the picture.
    Future<int> ink(TextElement element, {double reveal = 1}) async {
      const size = Size(400, 200);
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.drawRect(
          Offset.zero & size, Paint()..color = const Color(0xFF000000));
      paintElement(canvas, element, 0,
          document: CanvasDocument(elements: [element]));
      var picture = recorder.endRecording();
      var image = await picture.toImage(400, 200);
      var bytes = (await image.toByteData())!;
      var lit = 0;
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        if (bytes.getUint32(i) != 0x000000FF) lit++;
      }
      image.dispose();
      picture.dispose();
      return lit;
    }

    /// at is the element posed part way through its animation, which is what
    /// a keyframe on the reveal channel does.
    TextElement at(TextAnimationPreset preset, double reveal) => TextElement(
          const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 200),
          text: words,
          textSpec: spec,
          animation: TextAnimation(preset: preset, ease: ChartEase.linear),
        ).withBase(
          track: ElementTrack([
            Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
          ]),
        ) as TextElement;

    testWidgets("nothing has arrived at the start", semanticsEnabled: false,
        (tester) async {
      late int none;
      late int all;
      await tester.runAsync(() async {
        none = await ink(at(TextAnimationPreset.fadeIn, 0));
        all = await ink(at(TextAnimationPreset.fadeIn, 1));
      });
      expect(none, 0);
      expect(all, greaterThan(100));
    });

    testWidgets("and half of it is on the way", semanticsEnabled: false,
        (tester) async {
      // Every motion has to do *something* different half way through, or it
      // is a name in a list that draws the finished thing.
      for (var preset in [
        TextAnimationPreset.fadeIn,
        TextAnimationPreset.slideLeft,
        TextAnimationPreset.scaleIn,
        TextAnimationPreset.wipe,
        TextAnimationPreset.split,
        TextAnimationPreset.letters,
        TextAnimationPreset.words,
        TextAnimationPreset.rotateIn,
        TextAnimationPreset.flipIn,
        TextAnimationPreset.underline,
        TextAnimationPreset.scramble,
        TextAnimationPreset.blurIn,
      ]) {
        late int half;
        late int whole;
        await tester.runAsync(() async {
          half = await ink(at(preset, 0.5));
          whole = await ink(at(preset, 1));
        });
        expect(half, isNot(whole),
            reason: "${preset.name} draws the finished "
                "thing half way through");
        expect(whole, greaterThan(100), reason: preset.name);
      }
    });
  });

  group("the keyframes it lays", () {
    CanvasController controllerWith(TextElement element) => CanvasController(
        CanvasDocument(frames: 48, frameRate: 12).addElement(element));

    TextElement textIn(CanvasController c) =>
        c.document.elements.single as TextElement;

    test("choosing one gives it a length on the timeline", () {
      var element = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 200),
        text: words,
      );
      var controller = controllerWith(element);
      addTearDown(controller.dispose);

      controller.applyTextAnimation(
          textIn(controller), TextAnimationPreset.words);
      var (_, took) = ownSpan(textIn(controller), MotionKind.arrive,
          controller.document.frameRate)!;
      expect(took, greaterThan(0), reason: "an arrival clip with a length");
      expect(textIn(controller).animation.preset, TextAnimationPreset.words);
    });

    test("and choosing None takes them away again", () {
      var element = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 200),
        text: words,
      );
      var controller = controllerWith(element);
      addTearDown(controller.dispose);

      controller.applyTextAnimation(
          textIn(controller), TextAnimationPreset.fadeIn);
      controller.applyTextAnimation(
          textIn(controller), TextAnimationPreset.none);

      expect(textIn(controller).animation.on, isFalse);
      expect(textIn(controller).track, isNull,
          reason: "no animation left, so no empty track in the saved file");
    });

    test("the way out is a second pair, after the first", () {
      var element = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 200),
        text: words,
      );
      var controller = controllerWith(element);
      addTearDown(controller.dispose);

      controller.frame = 0;
      controller.applyTextAnimation(
          textIn(controller), TextAnimationPreset.fadeIn);
      controller.applyTextExit(textIn(controller), TextAnimationPreset.fadeIn);

      var rate = controller.document.frameRate;
      var (at, took) = ownSpan(textIn(controller), MotionKind.arrive, rate)!;
      var (leaves, _) = ownSpan(textIn(controller), MotionKind.leave, rate)!;
      expect(leaves, greaterThan(at + took));
    });
  });

  group("saved and read back", () {
    test("a preset, its way out and its timing survive", () {
      var element = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 200),
        text: words,
        animation: const TextAnimation(
          preset: TextAnimationPreset.letterRise,
          exit: TextAnimationPreset.wipe,
          exitInOrder: true,
          gap: 0.8,
          ease: ChartEase.bounce,
        ),
      );
      var back = elementFromJson(element.toJson()) as TextElement;
      expect(back.animation.preset, TextAnimationPreset.letterRise);
      expect(back.animation.exit, TextAnimationPreset.wipe);
      expect(back.animation.exitInOrder, isTrue);
      expect(back.animation.gap, 0.8);
      expect(back.animation.ease, ChartEase.bounce);
    });

    test("and a text element saved before any of this has none", () {
      var element = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 200),
        text: words,
      );
      expect(element.toJson().containsKey("animation"), isFalse);
      expect((elementFromJson(element.toJson()) as TextElement).animation.on,
          isFalse);
    });
  });

  // Four headline slabs, each to arrive on its own word, stood empty on
  // screen from the start of the scene -- the words waited for their
  // arrival, the box did not.
  test("a box waits for its words: nothing of it before the arrival", () async {
    const red = Color(0xFFFF0000);
    var e = TextElement(
        const ElementBase(id: "slab", x: 0, y: 0, width: 200, height: 80),
        text: "WHO",
        textSpec: const TextSpec(fontSize: 20, color: Color(0xFFFFFFFF)),
        box: const BoxSpec(fill: red, padding: 20));
    var c = CanvasController(CanvasDocument(frames: 60, elements: [e]));
    addTearDown(c.dispose);
    c.frame = 20;
    c.applyTextAnimation(
        c.document.elementById("slab") as TextElement, TextAnimationPreset.wipe,
        length: 10);
    Future<int> corner(int frame) async {
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 200, 80),
          Paint()..color = const Color(0xFF000000));
      paintElement(canvas, c.document.elementById("slab")!, frame,
          document: c.document);
      var image = await recorder.endRecording().toImage(200, 80);
      var bytes = (await image.toByteData())!;
      image.dispose();
      // In the padding, clear of the letters.
      return bytes.getUint32((4 * 200 + 4) * 4);
    }

    expect(await corner(5), 0x000000FF, reason: "not yet arrived: no box");
    expect(await corner(45), 0xFF0000FF, reason: "arrived: its box");
  });

  group("what a piece drags with it", () {
    /// column is what is drawn down one vertical strip of the picture, which
    /// is how "did this letter bring its neighbours with it" is asked.
    Future<List<bool>> litColumns(TextElement element,
        {required double reveal}) async {
      const size = Size(400, 120);
      var posed = element.withBase(
        track: ElementTrack([
          Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
        ]),
      );
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.drawRect(
          Offset.zero & size, Paint()..color = const Color(0xFF000000));
      paintElement(canvas, posed, 0,
          document: CanvasDocument(elements: [posed]));
      var picture = recorder.endRecording();
      var image = await picture.toImage(400, 120);
      var bytes = (await image.toByteData())!;

      var out = <bool>[];
      for (var x = 0; x < 400; x++) {
        var lit = false;
        for (var y = 0; y < 120 && !lit; y++) {
          if (bytes.getUint32(((y * 400) + x) * 4) != 0x000000FF) lit = true;
        }
        out.add(lit);
      }
      image.dispose();
      picture.dispose();
      return out;
    }

    TextElement rising() => TextElement(
          const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 120),
          text: "ABCDEFGH",
          textSpec: const TextSpec(fontSize: 28, color: Color(0xFFFFFFFF)),
          animation: const TextAnimation(
            preset: TextAnimationPreset.letterRise,
            gap: 1,
            ease: ChartEase.linear,
          ),
        );

    testWidgets("a letter rising does not bring its neighbours",
        semanticsEnabled: false, (tester) async {
      // The clip around a piece used to be the piece plus a line height in
      // every direction, so a letter dragged whatever was beside it into
      // view -- which is why letter by letter looked like whole words moving
      // and left a ghost of the next ones trailing behind.
      late List<bool> early;
      late List<bool> whole;
      await tester.runAsync(() async {
        early = await litColumns(rising(), reveal: 0.2);
        whole = await litColumns(rising(), reveal: 1);
      });

      int lit(List<bool> c) => c.where((on) => on).length;
      expect(lit(whole), greaterThan(50), reason: "all eight letters");
      expect(lit(early), lessThan(lit(whole) * 0.6),
          reason: "a fifth of the way in, most of the letters have not "
              "started: ${lit(early)} columns lit against ${lit(whole)}");
    });

    testWidgets("and the ones that have not started are not drawn at all",
        semanticsEnabled: false, (tester) async {
      // The trailing ghost was the paragraph drawn again through a clip wide
      // enough to show the next few letters at whatever opacity the piece
      // being animated happened to have.
      late List<bool> early;
      await tester.runAsync(() async {
        early = await litColumns(rising(), reveal: 0.15);
      });
      // The right-hand third of a left-to-right stagger is empty this early.
      expect(early.sublist(280).where((on) => on), isEmpty,
          reason: "something is drawn where nothing has arrived yet");
    });
  });

  group("a drawn decoration", () {
    testWidgets("stays after it has been drawn", semanticsEnabled: false,
        (tester) async {
      // An underline taken away the moment it finishes being drawn is not an
      // underline, it is a flicker.
      expect(TextMotion.underline.keeps, isTrue);
      expect(TextMotion.highlight.keeps, isTrue);
      expect(TextMotion.fade.keeps, isFalse,
          reason: "everything else ends exactly as a still element looks");

      const size = Size(400, 120);
      Future<int> ink(double reveal) async {
        var element = TextElement(
          const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 120),
          text: "Underlined",
          textSpec: const TextSpec(fontSize: 28, color: Color(0xFFFFFFFF)),
          animation: const TextAnimation(
              preset: TextAnimationPreset.underline, ease: ChartEase.linear),
        ).withBase(
          track: ElementTrack([
            Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
          ]),
        );
        var recorder = ui.PictureRecorder();
        var canvas = ui.Canvas(recorder);
        canvas.drawRect(
            Offset.zero & size, Paint()..color = const Color(0xFF000000));
        paintElement(canvas, element, 0,
            document: CanvasDocument(elements: [element]));
        var picture = recorder.endRecording();
        var image = await picture.toImage(400, 120);
        var bytes = (await image.toByteData())!;
        var lit = 0;
        for (var i = 0; i < bytes.lengthInBytes; i += 4) {
          if (bytes.getUint32(i) != 0x000000FF) lit++;
        }
        image.dispose();
        picture.dispose();
        return lit;
      }

      late int half;
      late int done;
      late int plain;
      await tester.runAsync(() async {
        half = await ink(0.5);
        done = await ink(1);
        plain = await ink(2);
      });

      expect(done, greaterThan(half), reason: "the line finishes drawing");
      expect(done, plain,
          reason: "and is still there afterwards: $done then $plain");
    });
  });

  group("None means none", () {
    test("a dropdown whose first entry is null can choose it", () {
      // The control refused a null selection, so "Kind — None" could be
      // chosen and nothing happened. The type says whether null is an answer.
      var chosen = <Object?>[];
      var nullable = CanvasDropdown<TextAnimationFamily?>(
        label: "Kind",
        value: TextAnimationFamily.fade,
        options: const [(null, "None"), (TextAnimationFamily.fade, "Fade")],
        onChanged: chosen.add,
      );
      expect(nullable.options.first.$1, isNull);

      // And the model half: choosing nothing is a preset like any other.
      expect(TextAnimationPreset.none.family, TextAnimationFamily.fade,
          reason: "it has to name one, and the first is as good as any");
      expect(const TextAnimation(preset: TextAnimationPreset.none).on, isFalse);
    });
  });

  group("an outlined headline", () {
    testWidgets("takes its outline with it", semanticsEnabled: false,
        (tester) async {
      // The outline used to be drawn once, before the animation, so the words
      // slid out from under their own outline and left it behind.
      const size = Size(400, 120);
      Future<int> outlineInk(double reveal) async {
        var element = TextElement(
          const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 120),
          text: "Outlined",
          textSpec: const TextSpec(
            fontSize: 40,
            color: Color(0xFF000000),
            outlineWidth: 3,
            outlineColor: Color(0xFF00FF00),
          ),
          animation: const TextAnimation(
              preset: TextAnimationPreset.slideRight, ease: ChartEase.linear),
        ).withBase(
          track: ElementTrack([
            Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
          ]),
        );
        var recorder = ui.PictureRecorder();
        var canvas = ui.Canvas(recorder);
        canvas.drawRect(
            Offset.zero & size, Paint()..color = const Color(0xFF101010));
        paintElement(canvas, element, 0,
            document: CanvasDocument(elements: [element]));
        var picture = recorder.endRecording();
        var image = await picture.toImage(400, 120);
        var bytes = (await image.toByteData())!;
        // The outline's own colour, counted only in the left third -- where
        // the words have not arrived yet at a fifth of the way through.
        var left = 0;
        for (var y = 0; y < 120; y++) {
          for (var x = 0; x < 130; x++) {
            if (bytes.getUint32(((y * 400) + x) * 4) == 0x00FF00FF) left++;
          }
        }
        image.dispose();
        picture.dispose();
        return left;
      }

      late int early;
      await tester.runAsync(() async {
        early = await outlineInk(0.2);
      });
      expect(early, 0,
          reason: "the outline should have gone with the words, not stayed "
              "where they will be");
    });
  });

  group("Draw the outline", () {
    /// _lit is how many pixels a headline puts on the picture, and how many
    /// of those are in the middle of the letters rather than round their
    /// edges.
    Future<int> lit(double reveal, {double outlineWidth = 0}) async {
      var element = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 120),
        text: "Draw",
        textSpec: TextSpec(
            fontSize: 60,
            color: const Color(0xFFFFFFFF),
            outlineWidth: outlineWidth,
            outlineColor: const Color(0xFF00FF00)),
        animation: const TextAnimation(
            preset: TextAnimationPreset.strokeOn, ease: ChartEase.linear),
      ).withBase(
        track: ElementTrack([
          Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
        ]),
      );
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 400, 120),
          Paint()..color = const Color(0xFF000000));
      paintElement(canvas, element, 0,
          document: CanvasDocument(elements: [element]));
      var picture = recorder.endRecording();
      var image = await picture.toImage(400, 120);
      var bytes = (await image.toByteData())!;
      var on = 0;
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        if (bytes.getUint32(i) != 0x000000FF) on++;
      }
      image.dispose();
      picture.dispose();
      return on;
    }

    testWidgets("draws onto words that are already there",
        semanticsEnabled: false, (tester) async {
      // It is a mark drawn on the words, like an underline: they are there
      // from the first frame and the stroke arrives over them. Hiding them
      // and writing them on -- as this did -- turned the whole element into a
      // wipe, which is not an outline being drawn on anything.
      late int atStart;
      late int early;
      late int whole;
      await tester.runAsync(() async {
        atStart = await lit(0.02, outlineWidth: 4);
        early = await lit(0.5, outlineWidth: 4);
        whole = await lit(1, outlineWidth: 4);
      });
      expect(atStart, greaterThan(200),
          reason: "the words are on the page before anything is drawn");
      expect(early, greaterThan(atStart),
          reason: "the stroke is arriving over them: $atStart then $early");
      expect(whole, greaterThan(early),
          reason: "and finishes: $early then $whole");
    });

    testWidgets("and invents no outline for type that has none",
        semanticsEnabled: false, (tester) async {
      // Every colour that could be made up for that stroke came from
      // somewhere else -- the Text colour, which is not on the canvas at all
      // once a pattern has been chosen; the pattern's ink; the pattern cut
      // into a stroke, which over a dark background is invisible -- and all
      // of them read from the outside as an Outline setting that had turned
      // itself on. So there is no stroke: the pen writes the words.
      //
      // Pinned by where the ink is rather than by what it is: an outline sits
      // *outside* the letterform, so it lights pixels the finished words
      // never light. Nothing half way through may be outside them.
      Future<Set<int>> where(double reveal) async {
        var element = TextElement(
          const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 120),
          text: "Draw",
          textSpec: const TextSpec(fontSize: 60, color: Color(0xFF3060FF)),
          animation: const TextAnimation(
              preset: TextAnimationPreset.strokeOn, ease: ChartEase.linear),
        ).withBase(
          track: ElementTrack([
            Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
          ]),
        );
        var recorder = ui.PictureRecorder();
        var canvas = ui.Canvas(recorder);
        canvas.drawRect(const Rect.fromLTWH(0, 0, 400, 120),
            Paint()..color = const Color(0xFF000000));
        paintElement(canvas, element, 0,
            document: CanvasDocument(elements: [element]));
        var picture = recorder.endRecording();
        var image = await picture.toImage(400, 120);
        var bytes = (await image.toByteData())!;
        var on = <int>{};
        for (var i = 0; i < bytes.lengthInBytes; i += 4) {
          if (bytes.getUint32(i) != 0x000000FF) on.add(i ~/ 4);
        }
        image.dispose();
        picture.dispose();
        return on;
      }

      late Set<int> rest;
      late Set<int> half;
      await tester.runAsync(() async {
        rest = await where(1);
        half = await where(0.6);
      });
      expect(rest.length, greaterThan(200), reason: "the words are drawn");
      expect(half.length, greaterThan(100),
          reason: "and some of them are down half way through");
      expect(half.difference(rest).length, lessThan(30),
          reason: "nothing is drawn outside the letters: "
              "${half.difference(rest).length} pixels were");
    });

    testWidgets("is written along the words, not faded up",
        semanticsEnabled: false, (tester) async {
      // A stroke that simply appears is a fade with another name. What reads
      // as drawing is the outline arriving *along* the line, so half way
      // through there should be ink at the start of the word and none at the
      // end of it.
      Future<(int, int)> ends(double reveal) async {
        var element = TextElement(
          const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 120),
          text: "Draw",
          textSpec: const TextSpec(
              fontSize: 50,
              color: Color(0xFF000000),
              outlineWidth: 4,
              outlineColor: Color(0xFF00FF00)),
          animation: const TextAnimation(
              preset: TextAnimationPreset.strokeOn, ease: ChartEase.linear),
        ).withBase(
          track: ElementTrack([
            Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
          ]),
        );
        var recorder = ui.PictureRecorder();
        var canvas = ui.Canvas(recorder);
        canvas.drawRect(const Rect.fromLTWH(0, 0, 400, 120),
            Paint()..color = const Color(0xFF000000));
        paintElement(canvas, element, 0,
            document: CanvasDocument(elements: [element]));
        var picture = recorder.endRecording();
        var image = await picture.toImage(400, 120);
        var bytes = (await image.toByteData())!;
        var first = 0, last = 0;
        for (var y = 0; y < 120; y++) {
          for (var x = 0; x < 400; x++) {
            var pixel = bytes.getUint32(((y * 400) + x) * 4);
            var r = (pixel >> 24) & 0xFF, g = (pixel >> 16) & 0xFF;
            var b = (pixel >> 8) & 0xFF;
            if (!(g > 0x40 && g > r && g > b)) continue;
            // The word is centred, so it lies between x 100 and x 300.
            if (x < 160) first++;
            if (x > 240) last++;
          }
        }
        image.dispose();
        picture.dispose();
        return (first, last);
      }

      late (int, int) half;
      late (int, int) whole;
      await tester.runAsync(() async {
        half = await ends(0.25);
        whole = await ends(0.95);
      });
      expect(half.$1, greaterThan(50),
          reason: "the pen has started at the beginning of the line");
      expect(half.$2, 0, reason: "and has not reached the end of it");
      expect(whole.$2, greaterThan(50),
          reason: "and by the end of it has got there");
    });

    testWidgets("over a pattern as well as over a colour",
        semanticsEnabled: false, (tester) async {
      // A paragraph with a picture or a pattern showing through it is drawn
      // in two passes, and the preset needs both paragraphs at once -- so
      // each pass had only half of what it needed, fell through to the plain
      // draw, and the motion leaves the opacity alone: the finished words
      // appeared on the first frame with the outline it invents sitting over
      // them at full strength for the whole animation. Which read as "the
      // outline setting turning itself on".
      Future<(int, int)> shot(double reveal) async {
        var element = TextElement(
          const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 120),
          text: "Draw",
          textSpec: const TextSpec(
            fontSize: 60,
            color: Color(0xFF0000FF),
            fill: TextFill(
              kind: TextFillKind.pattern,
              pattern: ProceduralSpec(
                style: ProceduralStyle.halftone,
                background: Color(0xFFFF0000),
                foreground: Color(0xFFFF0000),
                accent: Color(0xFFFF0000),
              ),
            ),
          ),
          animation: const TextAnimation(
              preset: TextAnimationPreset.strokeOn, ease: ChartEase.linear),
        ).withBase(
          track: ElementTrack([
            Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
          ]),
        );
        var recorder = ui.PictureRecorder();
        var canvas = ui.Canvas(recorder);
        canvas.drawRect(const Rect.fromLTWH(0, 0, 400, 120),
            Paint()..color = const Color(0xFF000000));
        paintElement(canvas, element, 0,
            document: CanvasDocument(elements: [element]));
        var picture = recorder.endRecording();
        var image = await picture.toImage(400, 120);
        var bytes = (await image.toByteData())!;
        var blue = 0, red = 0;
        for (var i = 0; i < bytes.lengthInBytes; i += 4) {
          var pixel = bytes.getUint32(i);
          var r = (pixel >> 24) & 0xFF, g = (pixel >> 16) & 0xFF;
          var b = (pixel >> 8) & 0xFF;
          if (b > 0x40 && b > r && b > g) blue++;
          if (r > 0x40 && r > g && r > b) red++;
        }
        image.dispose();
        picture.dispose();
        return (blue, red);
      }

      late (int, int) early;
      late (int, int) late_;
      await tester.runAsync(() async {
        early = await shot(0.3);
        late_ = await shot(0.95);
      });

      // The words are painted with the pattern from the first frame -- they
      // are there, and the stroke is what arrives -- so what is on the page
      // hardly changes between the two.
      expect(early.$2, greaterThan(200),
          reason: "the words are there, in the pattern");
      expect(late_.$2, greaterThan(200));
      // And the Text colour is on the page nowhere. Taking it for an invented
      // stroke meant writing the word in a colour that is not on the canvas
      // at all once a pattern has been chosen, which read as the Outline
      // setting turning itself on. See outlineSpecFor.
      expect(early.$1, 0, reason: "no colour appears that was not asked for");
      expect(late_.$1, 0);
    });

    testWidgets("and leaves nothing behind when it is over",
        semanticsEnabled: false, (tester) async {
      // Kept, the outline it invented would sit there for good and a headline
      // with no outline set would be permanently fatter than the one beside
      // it.
      late int arrived;
      late int never;
      await tester.runAsync(() async {
        arrived = await lit(1);
        var plain = TextElement(
          const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 120),
          text: "Draw",
          textSpec: const TextSpec(fontSize: 60, color: Color(0xFFFFFFFF)),
        );
        var recorder = ui.PictureRecorder();
        var canvas = ui.Canvas(recorder);
        canvas.drawRect(const Rect.fromLTWH(0, 0, 400, 120),
            Paint()..color = const Color(0xFF000000));
        paintElement(canvas, plain, 0,
            document: CanvasDocument(elements: [plain]));
        var picture = recorder.endRecording();
        var image = await picture.toImage(400, 120);
        var bytes = (await image.toByteData())!;
        never = 0;
        for (var i = 0; i < bytes.lengthInBytes; i += 4) {
          if (bytes.getUint32(i) != 0x000000FF) never++;
        }
        image.dispose();
        picture.dispose();
      });
      expect(arrived, never);
    });
  });

  group("a paragraph in columns", () {
    /// bands is how much is drawn in each vertical strip of the picture,
    /// which is how "has the third column arrived yet" is asked.
    Future<List<int>> bands(TextAnimationPreset preset, double reveal) async {
      const size = Size(300, 200);
      var element = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 300, height: 200),
        text: List.filled(24, "words that wrap").join(" "),
        textSpec: const TextSpec(fontSize: 11, color: Color(0xFFFFFFFF)),
        columns: const TextColumns(count: 3, gap: 10),
        animation: TextAnimation(preset: preset, ease: ChartEase.linear),
      ).withBase(
        track: ElementTrack([
          Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
        ]),
      );

      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.drawRect(
          Offset.zero & size, Paint()..color = const Color(0xFF000000));
      paintElement(canvas, element, 0,
          document: CanvasDocument(elements: [element]));
      var picture = recorder.endRecording();
      var image = await picture.toImage(300, 200);
      var bytes = (await image.toByteData())!;

      var out = List.filled(3, 0);
      for (var y = 0; y < 200; y++) {
        for (var x = 0; x < 300; x++) {
          if (bytes.getUint32(((y * 300) + x) * 4) != 0x000000FF) {
            out[(x ~/ 100).clamp(0, 2)]++;
          }
        }
      }
      image.dispose();
      picture.dispose();
      return out;
    }

    testWidgets("animates column by column rather than fading as one block",
        semanticsEnabled: false, (tester) async {
      // Columns used to fall back to fading the whole thing, so every
      // sequential and reveal preset looked like a fade in.
      for (var preset in [
        TextAnimationPreset.cascade,
        TextAnimationPreset.words,
        TextAnimationPreset.wipeLines,
      ]) {
        late List<int> early;
        late List<int> whole;
        await tester.runAsync(() async {
          early = await bands(preset, 0.25);
          whole = await bands(preset, 1);
        });

        expect(whole.every((b) => b > 0), isTrue,
            reason: "${preset.name}: all three columns hold text");
        expect(early.last, lessThan(whole.last * 0.5),
            reason: "${preset.name}: the last column should still be mostly "
                "empty a quarter of the way in — $early against $whole");
      }
    });

    testWidgets("and the stagger carries on from one column to the next",
        semanticsEnabled: false, (tester) async {
      // Worked out per column, the first word of every column would start at
      // once and three columns would arrive in parallel.
      late List<int> early;
      await tester.runAsync(() async {
        early = await bands(TextAnimationPreset.words, 0.3);
      });
      expect(early.first, greaterThan(0), reason: "the first has started");
      expect(early.last, 0, reason: "and the last has not: $early");
    });
  });

  group("how far a scaling preset scales", () {
    test("is a number rather than three presets", () {
      // "Scale in" and "Zoom in" were the same motion at 0.6 and at 0.1 --
      // near enough alike to be a puzzle rather than a choice. One preset
      // with a number covers both and everything between.
      expect(
          TextAnimationPreset.values
              .where((p) => p.name.toLowerCase().contains("zoom")),
          isEmpty);

      const plain = TextAnimation(preset: TextAnimationPreset.scaleIn);
      expect(plain.scaleFor(plain.preset), TextAnimationPreset.scaleIn.from,
          reason: "left alone, a preset looks the way it is named");

      const set = TextAnimation(preset: TextAnimationPreset.scaleIn, scale: 3);
      expect(set.scaleFor(set.preset), 3);
    });

    test("and it means something only where something scales", () {
      expect(const TextAnimation(preset: TextAnimationPreset.scaleIn).scales,
          isTrue);
      expect(const TextAnimation(preset: TextAnimationPreset.punch).scales,
          isTrue);
      expect(const TextAnimation(preset: TextAnimationPreset.fadeIn).scales,
          isFalse);
      // Including when it is only the way out that scales.
      expect(
          const TextAnimation(
                  preset: TextAnimationPreset.fadeIn,
                  exit: TextAnimationPreset.scaleIn)
              .scales,
          isTrue);
    });

    test("it survives being saved, and nothing is written when unset", () {
      const set = TextAnimation(preset: TextAnimationPreset.punch, scale: 0);
      expect(set.toJson().containsKey("scale"), isFalse);
      expect(
          TextAnimation.fromJson(const TextAnimation(
                      preset: TextAnimationPreset.punch, scale: 2.5)
                  .toJson())
              .scale,
          2.5);
    });

    testWidgets("scaling past full size carries the words off",
        semanticsEnabled: false, (tester) async {
      // Which is what it is for on the way out: 2 and above takes them past
      // the edge of the box rather than shrinking them away.
      const size = Size(300, 120);
      Future<int> ink(double from) async {
        var element = TextElement(
          const ElementBase(id: "t", x: 50, y: 30, width: 200, height: 60),
          text: "Away",
          textSpec: const TextSpec(fontSize: 24, color: Color(0xFFFFFFFF)),
          animation: TextAnimation(
              preset: TextAnimationPreset.scaleIn,
              scale: from,
              ease: ChartEase.linear),
        ).withBase(
          track: ElementTrack([
            const Keyframe(frame: 0, values: {KeyframeChannel.reveal: 0.35}),
          ]),
        );
        var recorder = ui.PictureRecorder();
        var canvas = ui.Canvas(recorder);
        canvas.drawRect(
            Offset.zero & size, Paint()..color = const Color(0xFF000000));
        paintElement(canvas, element, 0,
            document: CanvasDocument(elements: [element]));
        var picture = recorder.endRecording();
        var image = await picture.toImage(300, 120);
        var bytes = (await image.toByteData())!;
        var lit = 0;
        for (var i = 0; i < bytes.lengthInBytes; i += 4) {
          if (bytes.getUint32(i) != 0x000000FF) lit++;
        }
        image.dispose();
        picture.dispose();
        return lit;
      }

      late int small;
      late int large;
      await tester.runAsync(() async {
        small = await ink(0.2);
        large = await ink(4);
      });
      expect(large, greaterThan(small * 2),
          reason: "starting at four times the size covers far more of the "
              "canvas a third of the way through: $small against $large");
    });
  });

  group("a mark drawn on the words", () {
    const size = Size(300, 120);

    Future<Map<int, int>> ink(TextAnimation animation, double reveal) async {
      var element = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 300, height: 120),
        text: "Marked",
        textSpec: const TextSpec(fontSize: 30, color: Color(0xFFFFFFFF)),
        animation: animation,
      ).withBase(
        track: ElementTrack([
          Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
        ]),
      );
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.drawRect(
          Offset.zero & size, Paint()..color = const Color(0xFF000000));
      paintElement(canvas, element, 0,
          document: CanvasDocument(elements: [element]));
      var picture = recorder.endRecording();
      var image = await picture.toImage(300, 120);
      var bytes = (await image.toByteData())!;
      var counts = <int, int>{};
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        var pixel = bytes.getUint32(i);
        counts[pixel] = (counts[pixel] ?? 0) + 1;
      }
      image.dispose();
      picture.dispose();
      return counts;
    }

    testWidgets("the words are there before the mark is",
        semanticsEnabled: false, (tester) async {
      // A draw preset hid the headline until the first frame was over, so an
      // underline being drawn under a sentence began with no sentence.
      late Map<int, int> atNothing;
      await tester.runAsync(() async {
        atNothing = await ink(
            const TextAnimation(preset: TextAnimationPreset.underline), 0);
      });
      expect(atNothing[0xFFFFFFFF] ?? 0, greaterThan(50),
          reason: "the words should already be there");
    });

    testWidgets("unless they are asked to come in with it",
        semanticsEnabled: false, (tester) async {
      late Map<int, int> atNothing;
      await tester.runAsync(() async {
        atNothing = await ink(
            const TextAnimation(
                preset: TextAnimationPreset.underline,
                draw: TextDrawSpec(start: TextDrawStart.fadeText)),
            0);
      });
      expect(atNothing[0xFFFFFFFF] ?? 0, 0);
    });

    testWidgets("the mark takes its own colour", semanticsEnabled: false,
        (tester) async {
      late Map<int, int> drawn;
      await tester.runAsync(() async {
        drawn = await ink(
            const TextAnimation(
                preset: TextAnimationPreset.underline,
                draw: TextDrawSpec(color: Color(0xFFFF0000))),
            1);
      });
      // Red, in the bytes' own order.
      expect(drawn[0xFF0000FF] ?? 0, greaterThan(50),
          reason: "a highlight in the colour of the words it sits behind is "
              "a solid block");
    });

    testWidgets("and its padding gives it room", semanticsEnabled: false,
        (tester) async {
      late Map<int, int> tight;
      late Map<int, int> roomy;
      await tester.runAsync(() async {
        tight = await ink(
            const TextAnimation(
                preset: TextAnimationPreset.highlight,
                draw: TextDrawSpec(color: Color(0xFF0000FF))),
            1);
        roomy = await ink(
            const TextAnimation(
                    preset: TextAnimationPreset.highlight,
                    draw: TextDrawSpec(color: Color(0xFF0000FF)))
                .copyWith(
                    draw: const TextDrawSpec(color: Color(0xFF0000FF))
                        .withEvenPad(10)),
            1);
      });
      var blue = 0x0000FFFF;
      expect(roomy[blue] ?? 0, greaterThan((tight[blue] ?? 0) + 1000),
          reason: "ten pixels on every side is a good deal more band");
    });

    test("the four sides can be set together or one at a time", () {
      const even = TextDrawSpec();
      expect(even.evenPad, 0, reason: "all four the same");
      expect(even.withEvenPad(8).padTop, 8);
      expect(even.withEvenPad(8).evenPad, 8);
      expect(even.copyWith(padTop: 4).evenPad, isNull,
          reason: "they differ, so there is no one number to show");
    });

    test("the mark's settings survive being saved", () {
      var animation = const TextAnimation(
        preset: TextAnimationPreset.highlight,
        draw: TextDrawSpec(
            color: Color(0xFF00FF00),
            start: TextDrawStart.fadeText,
            padLeft: 3,
            padBottom: 7),
      );
      var back = TextAnimation.fromJson(animation.toJson());
      expect(back.draw.color, const Color(0xFF00FF00));
      expect(back.draw.start, TextDrawStart.fadeText);
      expect(back.draw.padLeft, 3);
      expect(back.draw.padBottom, 7);
      // And an animation with nothing set writes nothing down.
      expect(
          const TextAnimation(preset: TextAnimationPreset.fadeIn)
              .toJson()
              .containsKey("draw"),
          isFalse);
    });
  });

  group("the cutting effects", () {
    // The same four a shape and a picture have, over words. One
    // implementation, because a photograph breaking into tiles and a headline
    // breaking into tiles are the same effect -- see element_effects.dart.
    Future<Set<int>> lit(TextAnimationPreset preset, double reveal) async {
      var element = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 120),
        text: "Effect",
        textSpec: const TextSpec(fontSize: 60, color: Color(0xFFFFFFFF)),
        animation: TextAnimation(
            preset: preset,
            ease: ChartEase.linear,
            effect: preset.effect ?? const EffectSpec()),
      ).withBase(
        track: ElementTrack([
          Keyframe(frame: 0, values: {KeyframeChannel.reveal: reveal}),
        ]),
      );
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 400, 120),
          Paint()..color = const Color(0xFF000000));
      paintElement(canvas, element, 0,
          document: CanvasDocument(elements: [element]));
      var picture = recorder.endRecording();
      var image = await picture.toImage(400, 120);
      var bytes = (await image.toByteData())!;
      var on = <int>{};
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        if (bytes.getUint32(i) != 0x000000FF) on.add(i ~/ 4);
      }
      image.dispose();
      picture.dispose();
      return on;
    }

    testWidgets("leave the words exactly as they were at the end",
        semanticsEnabled: false, (tester) async {
      late Map<TextAnimationPreset, Set<int>> ends;
      late Set<int> plain;
      await tester.runAsync(() async {
        plain = await lit(TextAnimationPreset.none, 1);
        ends = {
          for (var preset in [
            TextAnimationPreset.mosaic,
            TextAnimationPreset.glitch,
            TextAnimationPreset.assemble,
            TextAnimationPreset.shatter,
          ])
            preset: await lit(preset, 1),
        };
      });
      for (var entry in ends.entries) {
        expect(entry.value.length, plain.length,
            reason: "${entry.key.label} ends as the words themselves");
      }
    });

    testWidgets("and are on their way part of the way through",
        semanticsEnabled: false, (tester) async {
      // Something is drawn, and it is not the finished paragraph: a preset
      // whose pieces never moved would pass the test above and still do
      // nothing at all.
      for (var preset in [
        TextAnimationPreset.mosaic,
        TextAnimationPreset.glitch,
        TextAnimationPreset.assemble,
        TextAnimationPreset.shatter,
      ]) {
        late Set<int> early;
        late Set<int> done;
        await tester.runAsync(() async {
          early = await lit(preset, 0.35);
          done = await lit(preset, 1);
        });
        expect(early, isNotEmpty, reason: "${preset.label} draws something");
        expect(early.length == done.length && early.difference(done).isEmpty,
            isFalse,
            reason: "${preset.label} is part way through, not finished");
      }
    });
  });

  group("a direction chosen", () {
    // A preset comes from its own side unless a direction is chosen
    // (TextAnimation.spec); everything drawn with the moving words has to
    // follow the direction, not the preset's own dx and dy.

    /// rightmost is the furthest right any pixel is lit, with [preset]
    /// turned to come from the right, half way in.
    Future<int> rightmost(TextAnimationPreset preset) async {
      const size = Size(600, 300);
      var e = TextElement(
        const ElementBase(id: "t", x: 0, y: 100, width: 400, height: 100),
        text: "Go",
        textSpec: spec.copyWith(
            align: TextAlignSpec.left, verticalAlign: VerticalAlignSpec.middle),
        animation: TextAnimation(
            preset: preset,
            direction: AnimationDirection.right,
            ease: ChartEase.linear),
      ).withBase(
        track: ElementTrack([
          Keyframe(frame: 0, values: {KeyframeChannel.reveal: 0.5}),
        ]),
      ) as TextElement;
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.drawRect(
          Offset.zero & size, Paint()..color = const Color(0xFF000000));
      paintElement(canvas, e, 0, document: CanvasDocument(elements: [e]));
      var picture = recorder.endRecording();
      var image = await picture.toImage(600, 300);
      var bytes = (await image.toByteData())!;
      var right = -1;
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        if (bytes.getUint32(i) != 0x000000FF) {
          right = math.max(right, (i ~/ 4) % 600);
        }
      }
      image.dispose();
      picture.dispose();
      return right;
    }

    testWidgets("a trail's copies lie back along the way it came",
        semanticsEnabled: false, (tester) async {
      // Half way in from the right, the word is 180 to the right of where
      // it lands (0.9 of the box) and "Go" ends at 220; its copies lie
      // further right still, back along its path.
      late int right;
      await tester.runAsync(() async {
        right = await rightmost(TextAnimationPreset.trailDown);
      });
      expect(right, greaterThan(300),
          reason: "the copies trail to the right of the word, not above it");
    });

    test("and the room a filled layer is given reaches it", () {
      const box = Rect.fromLTWH(100, 100, 200, 50);
      var room = motionRoom(
          box,
          const TextAnimation(
              preset: TextAnimationPreset.slideUp,
              direction: AnimationDirection.left));
      expect(room.left, lessThan(box.left - 100),
          reason: "turned to come from the left, it comes from the left");
    });
  });
  _wordsAndChartLoops();
}

// The words' and a chart's animations brought up to what every other
// element's has: a loop, a
// direction and a strength each way, and the one Timing / Keyframe group.

void _wordsAndChartLoops() {
  group("the words", () {
    test("a direction and a strength each way, kept", () {
      const a = TextAnimation(
          preset: TextAnimationPreset.slideLeft,
          exit: TextAnimationPreset.slideLeft,
          direction: AnimationDirection.above,
          strength: 2,
          exitDirection: AnimationDirection.right);
      expect(a.spec.dx, closeTo(0, 1e-9));
      expect(a.spec.dy, closeTo(-1.2, 1e-9),
          reason: "from above, twice as far");
      expect(a.leaving.spec.dx, closeTo(0.6, 1e-9),
          reason: "out to the right, its own way");
      // Nothing set: exactly the preset's own.
      const plain = TextAnimation(preset: TextAnimationPreset.slideUp);
      expect(plain.spec.dy, TextAnimationPreset.slideUp.spec.dy);
      var back = TextAnimation.fromJson(
          jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>);
      expect(back.direction, a.direction);
      expect(back.exitDirection, a.exitDirection);
      expect(back.strength, 2);
    });

    test("a loop of their own, kept with nothing else, and drawn", () async {
      var doc = const CanvasDocument().copyWith(frames: 120);
      var t = newElement(ElementKind.text, doc) as TextElement;
      t = t.copyWith(
          animation: const TextAnimation(
              loop: ElementLoop(preset: LoopPreset.float, cycle: 40)));
      var back = elementFromJson(
          jsonDecode(jsonEncode(t.toJson())) as Map<String, dynamic>);
      expect((back as TextElement).animation.loop.preset, LoopPreset.float,
          reason: "a loop alone is still kept");

      Future<List<int>> draw(int frame) async {
        var rec = ui.PictureRecorder();
        paintElement(Canvas(rec), t, frame);
        var img = await rec.endRecording().toImage(1400, 900);
        return (await img.toByteData())!.buffer.asUint8List();
      }

      var at0 = await draw(0), at10 = await draw(10);
      var moved = false;
      for (var i = 0; i < at0.length && !moved; i += 4) {
        if (at0[i + 3] != at10[i + 3]) moved = true;
      }
      expect(moved, isTrue, reason: "floating, a quarter of the way round");
    });
  });

  test("a chart's loop is kept with nothing else", () {
    var doc = const CanvasDocument();
    var c = newElement(ElementKind.chart, doc);
    var json = c.toJson();
    expect(json.containsKey("anim"), isFalse);
    var looped = elementFromJson({
      ...json,
      "anim": const ChartAnimation(loop: ElementLoop(preset: LoopPreset.pulse))
          .toJson(),
    });
    var again = elementFromJson(
        jsonDecode(jsonEncode(looped.toJson())) as Map<String, dynamic>);
    expect(CanvasController.elementLoopOf(again).preset, LoopPreset.pulse);
  });
}
