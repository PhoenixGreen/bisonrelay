import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_editing.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_beats_test.dart is several elements timed as one: a beat's exits
// all pinned to the marker (or word) that ends it, so one drag moves them
// all; and a list's items arriving one each on the words that name them.
// the owner's report, 2026-12-09: "Beats" and "Stagger a selection".

ShapeElement box(String id, {double x = 0, double y = 0}) =>
    ShapeElement(ElementBase(id: id, x: x, y: y, width: 50, height: 50));

/// _doc is one scene of 200 frames at 10 a second, three boxes left to
/// right (laid in the wrong order), and "one two three" said at 50, 70, 90.
CanvasDocument _doc() => CanvasDocument(
      frameRate: 10,
      scenes: [
        CanvasScene(id: "s", frames: 200, elements: [
          withOwnSpan(box("c", x: 200), MotionKind.leave, 150, 160, 10),
          box("a"),
          box("b", x: 100),
        ]),
      ],
      words: const [
        SpokenWord(text: "one", frame: 50, end: 58),
        SpokenWord(text: "two", frame: 70, end: 78),
        SpokenWord(text: "three", frame: 90, end: 98),
      ],
    );

void main() {
  test("leaving together at a beat's marker: one drag moves every exit", () {
    var c = CanvasController(_doc());
    addTearDown(c.dispose);
    var beat = c.addMarker(120, label: "Beat 1");
    c.leaveTogether(["a", "b", "c"], ClipPin(PinKind.marker, target: beat));
    for (var id in ["a", "b", "c"]) {
      var e = c.document.elementById(id)!;
      var own = ownClipOf(e, MotionKind.leave);
      expect(own, isNotNull, reason: "$id has a way out");
      expect(c.spanOf(own!.$2.id)!.start, closeTo(12, 1e-9), reason: id);
    }
    var (clip, _) = ownClipOf(c.document.elementById("c")!, MotionKind.leave)!;
    expect(clip.length, closeTo(1, 1e-9), reason: "c keeps its own exit");

    // The beat moved: every exit goes with it.
    c.apply(c.document.copyWith(actions: [
      for (var a in c.document.actions) a.copyWith(frame: 140),
    ]));
    for (var id in ["a", "b", "c"]) {
      var (_, p) = ownClipOf(c.document.elementById(id)!, MotionKind.leave)!;
      expect(c.spanOf(p.id)!.start, closeTo(14, 1e-9), reason: id);
    }
  });

  test("leaving together on a word: its cue made once, shared", () {
    var c = CanvasController(_doc());
    addTearDown(c.dispose);
    c.leaveOnWord(["a", "b"], c.words[2]);
    expect(c.cues, hasLength(1));
    for (var id in ["a", "b"]) {
      var (_, p) = ownClipOf(c.document.elementById(id)!, MotionKind.leave)!;
      expect(c.spanOf(p.id)!.start, closeTo(9, 1e-9), reason: id);
    }
  });

  test("arriving one each on the next words, in order across the page", () {
    var c = CanvasController(_doc());
    addTearDown(c.dispose);
    c.arriveOnWords(["c", "a", "b"], 0);
    expect(c.cues.map((q) => q.name), ["one", "two", "three"]);
    String cueOf(String id) => c.document.elementById(id)!.base.cue;
    expect(c.cues.firstWhere((q) => q.id == cueOf("a")).frame, 50);
    expect(c.cues.firstWhere((q) => q.id == cueOf("b")).frame, 70);
    expect(c.cues.firstWhere((q) => q.id == cueOf("c")).frame, 90);
  });
}
