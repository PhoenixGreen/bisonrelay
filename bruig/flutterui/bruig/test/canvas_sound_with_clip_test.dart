import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_editing.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_sound_with_clip_test.dart is a sound attached to an element's
// arrival (or any clip): linked, started as the clip starts, and carried
// wherever the clip goes -- by a pin, a word's cue moved, its Starts --
// not only when it is dragged. And a clip can start as another starts
// (PinKind.withStart). From the owner's crypto video report, 2026-12-09: "sound
// attached to an element's arrival".

CanvasController _make() {
  var box = ShapeElement(ElementBase(
      id: "box",
      motion: ElementMotion.none
          .withClip(
              const MotionClip(id: "in", kind: MotionKind.arrive, length: 1))
          .withPlacement(const ClipPlacement(id: "p", clip: "in", start: 1))
          .withClip(const MotionClip(id: "sp", length: 1))
          .withPlacement(const ClipPlacement(id: "q", clip: "sp", start: 5))));
  var whoosh = AudioElement(const ElementBase(id: "whoosh", name: "Whoosh"),
      clip: const MediaClip(timed: true, at: 0, playlist: [
        MediaSource(assetId: "w.wav", name: "Whoosh", length: 1)
      ]));
  var c = CanvasController(CanvasDocument(
      frames: 240,
      frameRate: 24,
      elements: [box, whoosh],
      cues: const [TimelineCue(id: "k", name: "key", frame: 72)]));
  return c;
}

int _soundAt(CanvasController c) =>
    (c.document.elementById("whoosh") as AudioElement).clip.at;

void main() {
  test("a clip can start as another starts", () {
    var c = _make();
    addTearDown(c.dispose);
    c.pinPlacement("box", "q", const ClipPin(PinKind.withStart, target: "p"));
    expect(motionTimesOf(c.document).span("q")!.start, closeTo(1, 1e-9));
  });

  test("a sound with it: linked, and started as it starts", () {
    var c = _make();
    addTearDown(c.dispose);
    c.soundWithClip("box", "p", "whoosh");
    expect(_soundAt(c), 24, reason: "at 1 s");
    expect(c.linkedSound("box", "p")?.element.id, "whoosh");
  });

  test("pinned elsewhere, or its cue moved, the sound goes with it", () {
    var c = _make();
    addTearDown(c.dispose);
    c.soundWithClip("box", "p", "whoosh");
    // On the word's cue, at 3 s.
    c.pinPlacement(
        "box", "p", ClipPin(PinKind.marker, target: cueMarkerKey("k")));
    expect(_soundAt(c), 72);
    // The cue dragged to 4 s: the arrival follows it, and so does its sound.
    c.moveCue("k", 96);
    expect(motionTimesOf(c.document).span("p")!.start, closeTo(4, 1e-9));
    expect(_soundAt(c), 96);
  });

  test("let go of, it stays where it is", () {
    var c = _make();
    addTearDown(c.dispose);
    c.soundWithClip("box", "p", "whoosh");
    c.soundWithClip("box", "p", "");
    expect(c.linkedSound("box", "p"), isNull);
    expect(_soundAt(c), 24);
    c.pinPlacement("box", "p", const ClipPin(PinKind.sceneStart));
    expect(_soundAt(c), 24, reason: "no longer carried");
  });
}
