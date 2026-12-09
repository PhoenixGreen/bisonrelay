import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/element_reading.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/emphasis.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_shapes.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_editing.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_emphasis_test.dart is an emphasis clip (emphasis.dart): a pulse,
// a glow, a shake, played once on the timeline while the element is on
// screen -- when it plays, what it does, how it is kept, and that it joins
// the element's loop rather than taking its place. the owner, 2026-12-09: "yes,
// start the emphasis clips".

/// box is a drawing of one blue square, 40 across, at (100, 100), with
/// [em] placed from frame 24 for 24 frames (at 24 a second).
VectorElement box(
    {Emphasis? em, ElementLoop loop = const ElementLoop(), double length = 1}) {
  var motion = ElementMotion.none;
  if (em != null) {
    var clip =
        withEmphasis(const MotionClip(id: "e1", kind: MotionKind.emphasis), em);
    motion = motion.withClip(clip.copyWith(length: length)).withPlacement(
        ClipPlacement(id: "p1", clip: "e1", start: 1, length: length));
  }
  return VectorElement(
      ElementBase(
          id: "v", x: 100, y: 100, width: 40, height: 40, motion: motion),
      viewBox: const Rect.fromLTWH(0, 0, 40, 40),
      shapes: [
        shapeOf(VectorShapeKind.box, const Rect.fromLTWH(0, 0, 40, 40),
            fill: const Color(0xFF0000FF)),
      ],
      animation: ElementAnimation(loop: loop));
}

CanvasDocument doc(CanvasElement e) =>
    CanvasDocument(frames: 120, frameRate: 24, elements: [e]);

void main() {
  group("an emphasis is kept", () {
    test("in its clip, saved and read back", () {
      const em = Emphasis(
          preset: EmphasisPreset.glow,
          strength: 1.5,
          colour: PaintSpec(Color(0xFF2ED6A1)));
      expect(Emphasis.fromJson(em.toJson()), em);
      expect(const Emphasis().toJson(), {"preset": "pulse"},
          reason: "defaults left out");
      var e = box(em: em);
      var back = elementFromJson(e.toJson());
      var clip = back.base.motion.clip("e1")!;
      expect(clip.kind, MotionKind.emphasis);
      expect(emphasisOf(clip), em);
    });

    test("made from another clip, its keys and own mark go", () {
      var c = const MotionClip(id: "c", kind: MotionKind.arrive, inside: {
        "own": true
      }, keys: {
        MotionProp.x: [MotionKey(0, MotionNumber(0))]
      });
      var made = withEmphasis(c, const Emphasis());
      expect(made.kind, MotionKind.emphasis);
      expect(made.keys, isEmpty);
      expect(made.inside.containsKey("own"), isFalse);
      expect(emphasisOf(c), isNull, reason: "an arrival is not one");
    });
  });

  group("when it plays", () {
    test("only across its clip, unless it holds", () {
      var e = box(em: const Emphasis());
      expect(emphasesAt(e, 23, 24), isEmpty, reason: "before");
      expect(emphasesAt(e, 36, 24).single.$2, closeTo(0.5, 1e-9));
      expect(emphasesAt(e, 48, 24), isEmpty, reason: "after");
      var grown = box(em: const Emphasis(preset: EmphasisPreset.grow));
      expect(emphasesAt(grown, 90, 24).single.$2, 1, reason: "it stays");
    });

    test("every motion moves part way and ends where it began", () {
      for (var p in EmphasisPreset.inFamily(EmphasisFamily.motion)) {
        var em = Emphasis(preset: p);
        var mid = [0.2, 0.3, 0.45, 0.6].map((t) => em.poseAt(t)!);
        expect(
            mid.any((m) => m.dx != 0 || m.dy != 0 || m.turn != 0 || m.sx != 1),
            isTrue,
            reason: "$p moves");
        if (p.holds) continue;
        var end = em.poseAt(1)!;
        expect(end.dx, closeTo(0, 1e-6), reason: "$p");
        expect(end.dy, closeTo(0, 1e-6), reason: "$p");
        expect(end.sx, closeTo(1, 1e-6), reason: "$p");
        expect(end.turn % 360, closeTo(0, 1e-6), reason: "$p");
      }
      for (var p in EmphasisPreset.inFamily(EmphasisFamily.light)) {
        expect(Emphasis(preset: p).poseAt(0.5), isNull, reason: "$p draws");
      }
    });
  });

  group("in the element's motion", () {
    test("a pulse sizes it while it plays", () {
      var e = box(em: const Emphasis());
      var d = doc(e);
      expect(poseWithMotion(e, 10, d).values[KeyframeChannel.loopSx], isNull);
      expect(poseWithMotion(e, 36, d).values[KeyframeChannel.loopSx],
          greaterThan(1.05));
      expect(poseWithMotion(e, 60, d).values[KeyframeChannel.loopSx], isNull);
    });

    test("a shake joins a float: both move it", () {
      const float = ElementLoop(preset: LoopPreset.float, cycle: 48);
      var alone = box(loop: float);
      var shaken = box(
          loop: float,
          em: const Emphasis(preset: EmphasisPreset.shake),
          length: 2);
      // 1/16 of the way through the shake: its first swing out.
      var f = 24 + 3;
      expect(poseWithMotion(shaken, f, doc(shaken)).dy,
          closeTo(poseWithMotion(alone, f, doc(alone)).dy, 1e-9),
          reason: "the float is kept");
      expect(poseWithMotion(shaken, f, doc(shaken)).dx, greaterThan(0.5));
    });
  });

  group("drawn", () {
    Future<Color> middle(VectorElement e, int frame) async {
      var rec = PictureRecorder();
      paintElement(Canvas(rec), e, frame, frameRate: 24);
      var img = await rec.endRecording().toImage(240, 240);
      var bytes = (await img.toByteData())!;
      var i = (120 * 240 + 120) * 4;
      return Color.fromARGB(bytes.getUint8(i + 3), bytes.getUint8(i),
          bytes.getUint8(i + 1), bytes.getUint8(i + 2));
    }

    Future<Color> at(VectorElement e, int frame, int x, int y) async {
      var rec = PictureRecorder();
      paintElement(Canvas(rec), e, frame, frameRate: 24);
      var img = await rec.endRecording().toImage(240, 240);
      var bytes = (await img.toByteData())!;
      var i = (y * 240 + x) * 4;
      return Color.fromARGB(bytes.getUint8(i + 3), bytes.getUint8(i),
          bytes.getUint8(i + 1), bytes.getUint8(i + 2));
    }

    test("an underline sweeps along under it, and stays", () async {
      var e = box(em: const Emphasis(preset: EmphasisPreset.underline));
      // Under the box's bottom (140), a little down: at its left end once
      // it has begun, at its right end only once it is done.
      expect((await at(e, 10, 104, 142)).a, 0, reason: "not yet");
      expect((await at(e, 36, 104, 142)).a, greaterThan(0.5));
      expect((await at(e, 36, 136, 142)).a, 0, reason: "half way along");
      expect((await at(e, 90, 136, 142)).a, greaterThan(0.5), reason: "kept");
    });

    test("an underline goes under a text's words, not its box", () {
      const t = TextElement(ElementBase(id: "t", width: 400, height: 200),
          text: "Hi", textSpec: TextSpec(fontSize: 20));
      var lines = underlineLines(t, const Rect.fromLTWH(0, 0, 400, 200));
      expect(lines, hasLength(1));
      expect(lines.single.width, lessThan(60), reason: "two letters wide");
      expect(lines.single.bottom, lessThan(200));
    });

    test("colour to turns it, and keeps it so", () async {
      var e = box(
          em: const Emphasis(
              preset: EmphasisPreset.colourTo,
              colour: PaintSpec(Color(0xFFFF0000))));
      expect((await middle(e, 10)).r, lessThan(0.1), reason: "blue before");
      expect((await middle(e, 90)).r, greaterThan(0.9), reason: "red after");
      expect((await middle(e, 90)).b, lessThan(0.1));
    });

    test("a flash washes it white, then lets it go", () async {
      var e = box(em: const Emphasis(preset: EmphasisPreset.flash));
      expect((await middle(e, 10)).r, lessThan(0.1), reason: "blue before");
      expect((await middle(e, 27)).r, greaterThan(0.5), reason: "lit");
      expect((await middle(e, 60)).r, lessThan(0.1), reason: "blue after");
    });
  });

  test("added at the playhead, on a free layer", () {
    var c = CanvasController(doc(box()));
    c.frame = 48;
    var placed = c.addEmphasis("v",
        em: const Emphasis(preset: EmphasisPreset.glow), length: 0.5);
    var m = c.document.elementById("v")!.base.motion;
    var p = m.placement(placed)!;
    expect(p.start, 2);
    expect(emphasisOf(m.clip(p.clip)!)!.preset, EmphasisPreset.glow);
    var id = c.addEmphasis("v");
    var second = c.document.elementById("v")!.base.motion.placement(id)!;
    expect(second.layer, isNot(p.layer), reason: "not on top of the glow");
  });
}
