import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/motion_presets.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_editing.dart';
import 'package:bruig/plugin_system/canvas/model/dock_layout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';

// What the timeline, the slots and the Animation panel do to an element's
// clips, through the controller: made, placed, moved, stretched, cut, pinned
// and taken away -- each undone as any change is. Also a canvas's own
// keyframes kept when it opens, and several elements timed as one.

CanvasController make() => CanvasController(CanvasDocument(
      frames: 240,
      frameRate: 24,
      elements: [
        ShapeElement(
            const ElementBase(id: "a", x: 100, y: 100, width: 50, height: 50)),
        ShapeElement(
            const ElementBase(id: "b", x: 400, y: 100, width: 50, height: 50)),
      ],
    ));

void main() {
  test("a clip made in a slot, then placed", () {
    var c = make();
    addTearDown(c.dispose);
    var id = c.newClip("a", preset: presetNamed("Pop"), slot: 1);
    expect(c.motionOf("a").slot(1)?.name, "Pop");
    var p = c.placeClip("a", id, seconds: 2);
    expect(c.spanOf(p)!.start, 2);
    expect(c.spanOf(p)!.end, closeTo(2.5, 1e-9));
    c.undo();
    expect(c.motionOf("a").placed, isEmpty, reason: "placing is a step");
  });

  test("moved by hand, a placed clip lets go of its pins", () {
    var c = make();
    addTearDown(c.dispose);
    var m = c.addMarker(48);
    var id = c.newClip("a", preset: presetNamed("Jump"));
    var p = c.placeClip("a", id, seconds: 0);
    c.pinPlacement("a", p, ClipPin(PinKind.marker, target: m));
    expect(c.spanOf(p)!.start, 2, reason: "pinned to the marker at 2 s");
    expect(c.movePlacement("a", p, 3, layer: 1), isTrue);
    var placed = c.motionOf("a").placement(p)!;
    expect((placed.start, placed.layer, placed.startPin), (3, 1, null));
  });

  test("stretched, a one-shot is retimed; its other end stays", () {
    var c = make();
    addTearDown(c.dispose);
    var id = c.newClip("a", preset: presetNamed("Jump")); // 0.7 s
    var p = c.placeClip("a", id, seconds: 1);
    c.stretchPlacement("a", p, end: 2.4);
    var s = c.spanOf(p)!;
    expect((s.start, s.end), (1, 2.4));
    expect(s.speed, closeTo(0.5, 1e-9));
    c.stretchPlacement("a", p, start: 2);
    expect((c.spanOf(p)!.start, c.spanOf(p)!.end), (2, 2.4));
  });

  test("cut in two, it looks the same, and what followed it follows on", () {
    var c = make();
    addTearDown(c.dispose);
    var walk = c.newClip("a", preset: presetNamed("Shake"));
    var jump = c.newClip("a", preset: presetNamed("Jump"));
    var p = c.placeClip("a", walk, seconds: 0);
    var q = c.placeClip("a", jump, seconds: 0);
    c.pinPlacement("a", q, ClipPin(PinKind.after, target: p));
    double dx(int frame) =>
        poseWithMotion(c.document.elementById("a")!, frame, c.document).dx;
    var before = [for (var f = 0; f < 12; f++) dx(f)];
    var second = c.cutPlacement("a", p, 0.25)!;
    expect([for (var f = 0; f < 12; f++) dx(f)], before);
    expect(c.motionOf("a").placement(q)!.startPin,
        ClipPin(PinKind.after, target: second));
    expect(c.spanOf(q)!.start, closeTo(0.5, 1e-9));
  });

  test("taken away, what was pinned to it keeps its time", () {
    var c = make();
    addTearDown(c.dispose);
    var x = c.newClip("a", preset: presetNamed("Jump"));
    var y = c.newClip("b", preset: presetNamed("Bump"));
    var p = c.placeClip("a", x, seconds: 1);
    var q = c.placeClip("b", y, seconds: 0);
    c.pinPlacement("b", q, ClipPin(PinKind.after, target: p));
    var was = c.spanOf(q)!.start;
    c.removePlacement("a", p);
    expect(c.motionOf("a").placed, isEmpty);
    var left = c.motionOf("b").placement(q)!;
    expect((left.startPin, c.spanOf(q)!.start), (null, was));
  });

  test("copied to another element, as its own clip in a free slot", () {
    var c = make();
    addTearDown(c.dispose);
    var x = c.newClip("a", preset: presetNamed("Float"), slot: 0);
    var y = c.copyClipTo("a", x, "b")!;
    expect(y, isNot(x));
    expect(c.motionOf("b").slot(0)?.name, "Float");
    var model = c.newClip("a", kind: MotionKind.model);
    expect(c.copyClipTo("a", model, "b"), isNull,
        reason: "a model's own animation stays with it");
  });

  test("the animation and the effects are the Chain's two views, by turns", () {
    var c = make();
    addTearDown(c.dispose);
    c.animationOpen = true;
    c.effectsOpen = true;
    expect((c.animationOpen, c.effectsOpen), (false, true),
        reason: "one view of the Chain at a time");
    c.animationOpen = true;
    expect((c.animationOpen, c.effectsOpen), (true, false));
    expect(c.dockOpen(DockPanel.chain), isTrue);
    expect(c.chainShowsMotion, isTrue);
  });

  test("moved by a clip, its box is where it is drawn", () {
    var c = make();
    addTearDown(c.dispose);
    var id = c.newClip("a", preset: presetNamed("Slide out"));
    c.placeClip("a", id, seconds: 0);
    var e = c.document.elementById("a")!;
    var end = c.frameAt(c.motionOf("a").clip(id)!.length);
    var moved = e.movedBoundsAt(end, c.document);
    expect(moved, isNot(e.boundsAt(end)), reason: "the clip has moved it");
    expect(moved.center.dx - e.bounds.center.dx,
        poseWithMotion(e, end, c.document).dx);
  });
  _keyframesKept();
  _beats();
}

// A canvas animated with keyframes keeps them when it opens: they are not
// made into clips.

ShapeElement shape(String id, List<Keyframe> keys) => ShapeElement(ElementBase(
    id: id, x: 100, y: 100, width: 50, height: 50, track: ElementTrack(keys)));

CanvasDocument doc(List<CanvasElement> elements) =>
    CanvasDocument(frames: 96, frameRate: 24, elements: elements);

void _keyframesKept() {
  // The Keyframes card keys an element's own track; opening a canvas leaves
  // them there, so the card still has them.
  test("opened, a canvas keeps its keyframes where the card keyed them", () {
    var saved = doc([
      shape("a", const [Keyframe(frame: 0), Keyframe(frame: 24, dx: 10)]),
    ]);
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    c.load(saved);
    var a = c.document.elementById("a")!;
    expect(a.track?.keys, hasLength(2), reason: "its keyframes, as saved");
    expect(a.base.motion.placed, isEmpty, reason: "not made into a clip");
  });
}

// Several elements timed as one: a beat's exits all pinned to the marker (or
// word) that ends it, so one drag moves them all; and a list's items
// arriving one each on the words that name them.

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

void _beats() {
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
