import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_editing.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_word_pins_test.dart is one clip on its own word: a placement's
// start or end pinned to a cue (the run's named moments, words among
// them), as "On a word" ties a whole element. So an exit or an emphasis
// sits on the word that names it, and goes where the cue is dragged. the owner's
// report, 2026-12-09: "word pins per clip".

/// _doc is two scenes of 100 frames at 10 a second; the second has a box
/// with one clip, placed at 2 s, pinned (when [pinned]) to cue "w", said
/// at run frame 160 -- 6 s into the second scene.
CanvasDocument _doc({bool pinned = true, int cueAt = 160}) {
  var motion = ElementMotion.none
      .withClip(const MotionClip(id: "c", length: 1))
      .withPlacement(ClipPlacement(
          id: "p",
          clip: "c",
          start: 2,
          startPin: pinned
              ? ClipPin(PinKind.marker, target: cueMarkerKey("w"))
              : null));
  return CanvasDocument(
    frameRate: 10,
    scenes: [
      const CanvasScene(id: "one", frames: 100),
      CanvasScene(
          id: "two",
          frames: 100,
          elements: [ShapeElement(ElementBase(id: "box", motion: motion))]),
    ],
    cues: [TimelineCue(id: "w", name: "word", frame: cueAt)],
  ).goToScene(1);
}

void main() {
  test("a clip pinned to a word starts as it is said, on its scene's clock",
      () {
    expect(motionTimesOf(_doc()).span("p")!.start, closeTo(6, 1e-9));
    expect(motionTimesOf(_doc(pinned: false)).span("p")!.start, 2,
        reason: "unpinned, where it is put");
  });

  test("the cue dragged, the clip goes with it", () {
    var doc = _doc();
    expect(motionTimesOf(doc).span("p")!.start, closeTo(6, 1e-9));
    var moved = doc
        .copyWith(cues: [const TimelineCue(id: "w", name: "word", frame: 130)]);
    expect(motionTimesOf(moved).span("p")!.start, closeTo(3, 1e-9));
  });

  test("the words in a scene are offered, on its own clock", () {
    var doc = _doc().copyWith(cues: const [
      TimelineCue(id: "early", frame: 40),
      TimelineCue(id: "w", frame: 160),
    ]);
    expect([for (var (c, f) in cuesInScene(doc)) (c.id, f)], [("w", 60)],
        reason: "a cue in the first scene is not this one's");
  });

  test("pinned on a word: to its cue, or a new one named by it", () {
    var c = CanvasController(_doc(pinned: false));
    addTearDown(c.dispose);
    // On the cue already there.
    c.pinOnWord(
        "box", "p", const SpokenWord(text: "word", frame: 160, end: 168));
    expect(c.cues, hasLength(1));
    var p = c.document.elementById("box")!.base.motion.placement("p")!;
    expect(p.startPin, ClipPin(PinKind.marker, target: cueMarkerKey("w")));
    expect(c.spanOf("p")!.start, closeTo(6, 1e-9));

    // A word with no cue gets one; its end pinned there.
    c.pinOnWord(
        "box", "p", const SpokenWord(text: "later.", frame: 185, end: 192),
        end: true);
    expect(c.cues, hasLength(2));
    expect(c.cues.last.name, "later.");
    expect(c.spanOf("p")!.end, closeTo(8.5, 1e-9));
  });
}
