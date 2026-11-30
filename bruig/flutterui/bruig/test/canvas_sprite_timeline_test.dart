import 'support/canvas_app.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/dialogue.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/model/speech_spec.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/canvas_timeline.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/sprite_timeline.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/canvas_rows.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_lanes.dart' show motionRowKey;
import 'package:bruig/plugin_system/canvas/ui/settings/character3d_settings.dart' show LipSyncGroup;
import 'package:bruig/plugin_system/canvas/ui/controls.dart' show CanvasDropdown;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_sprite_timeline_test.dart is the lanes under an element's row: its
// keyed movement as a Moves clip (moved and stretched whole; its keys are the
// Chain's), and a sprite's poses (a block per animation, dragged to move its
// cue onto a word, double-clicked to take it off), layers and lip sync.

SpriteElement _sprite() => const SpriteElement(
      ElementBase(id: "s", name: "Stakey"),
      sheet: "x",
      sheetW: 40,
      sheetH: 10,
      columns: 4,
      actions: [SpriteAction("idle"), SpriteAction("angry"), SpriteAction("happy")],
      action: "idle",
      cues: [(frame: 48, action: "angry", facing: null), (frame: 120, action: "happy", facing: null)],
      layers: [
        SpriteElement(ElementBase(id: "m", name: "Mouth"),
            sheet: "y",
            actions: [SpriteAction("rest"), SpriteAction("open")],
            action: "rest",
            mouths: {MouthShape.rest: "rest", MouthShape.open: "open"},
            spoken: [(frame: 20, shape: MouthShape.open), (frame: 30, shape: MouthShape.rest)]),
      ],
    );

ShapeElement _walker() => ShapeElement(ElementBase(
    id: "w",
    name: "Walker",
    track: ElementTrack(const [Keyframe(frame: 24, dx: -300), Keyframe(frame: 72), Keyframe(frame: 96, dy: 20)])));

void main() {
  test("each animation runs from its cue to the next; a sprite's lanes", () {
    expect(cueSpans(_sprite(), 240).map((s) => (s.from, s.to, s.action, s.cue)),
        [(0, 48, "idle", -1), (48, 120, "angry", 0), (120, 240, "happy", 1)]);
    expect(partLanesOf(_sprite()).map((l) => (l.kind, l.label)), [("cues", "Poses"), ("mouth", "Lip sync")],
        reason: "the mouth layer's own animations are the lip sync's, not a lane of poses");
    expect(partLanesOf(_sprite(), folded: true), isEmpty, reason: "folded, the row's toggle hides them all");
    expect(partLanesOf(_walker()).single.kind, "moves");
    expect(hasPartLanes(ShapeElement(const ElementBase(id: "still"))), isFalse);
  });

  test("keyed movement: its span, the Motion summary, retimed whole", () {
    expect(elementKeyedSpan(_walker()), (from: 24, to: 96, keys: 3));
    expect(motionSaid(_walker()), "Moves · 3 keys", reason: "not Still");
    var c = CanvasController(CanvasDocument(frames: 240, elements: [_walker()]));
    addTearDown(c.dispose);
    c.retimeKeys("w", 24, 96, 48, 192);
    expect(c.document.elementById("w")!.track!.keys.map((k) => k.frame), [48, 144, 192], reason: "twice as long");
    expect(c.document.elementById("w")!.track!.keys.first.dx, -300, reason: "the same moves");
  });

  Future<CanvasController> show(WidgetTester tester, List<CanvasElement> elements) async {
    setTestScreen(tester, const Size(1200, 800));
    var c = CanvasController(CanvasDocument(frames: 240, frameRate: 24, elements: elements, words: const [
      SpokenWord(text: "Exactly", frame: 72, end: 84, from: "voice:v"),
    ]));
    addTearDown(c.dispose);
    await tester.pumpWidget(canvasApp(
        Align(alignment: Alignment.bottomCenter, child: CanvasTimeline(controller: c, showBar: true, height: 400))));
    await tester.pumpAndSettle();
    return c;
  }

  testWidgets("a sprite's poses under its row, picked or not: moved onto a word, one undo; double-click takes one off",
      (tester) async {
    var c = await show(tester, [_sprite()]);
    expect(find.byKey(const ValueKey("partLanes-s")), findsOneWidget, reason: "shown without picking it");
    SpriteElement get() => c.document.elementById("s") as SpriteElement;
    var box = tester.getRect(find.byKey(const ValueKey("partLanesPaint-s")));
    Offset at(num frame, int row) =>
        Offset(box.left + box.width * frame / 240, box.top + box.height / 2 * (row + 0.5));
    var g = await tester.startGesture(at(50, 0));
    await g.moveBy(const Offset(10, 0));
    await tester.pump();
    await g.moveTo(at(73, 0));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(get().cues.first.frame, 72, reason: "moved, and snapped onto the word");
    c.undo();
    expect(get().cues.first.frame, 48, reason: "one undo step");
    await tester.pumpAndSettle();
    await tester.tapAt(at(180, 0));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at(180, 0));
    await tester.pumpAndSettle();
    expect(get().cues.map((c) => c.action), ["angry"]);
  });

  testWidgets("keyed movement is a Moves clip: dragged it moves, stretched it retimes; one undo each",
      (tester) async {
    var c = await show(tester, [_walker()]);
    expect(find.byKey(const ValueKey("partLanes-w")), findsOneWidget);
    List<int> frames() => [for (var k in c.document.elementById("w")!.track!.keys) k.frame];
    var box = tester.getRect(find.byKey(const ValueKey("partLanesPaint-w")));
    Offset at(num frame) => Offset(box.left + box.width * frame / 240, box.center.dy);
    Future<void> drag(num from, num to) async {
      var g = await tester.startGesture(at(from));
      await g.moveBy(const Offset(10, 0));
      await tester.pump();
      await g.moveTo(at(to));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
    }

    await drag(60, 84);
    expect(frames(), [48, 96, 120], reason: "the whole movement 24 frames later");
    c.undo();
    expect(frames(), [24, 72, 96]);
    await tester.pumpAndSettle();
    await drag(96, 168);
    expect(frames(), [24, 120, 168], reason: "stretched by its end, in proportion");
  });

  testWidgets("a pose block clicked: its dropdown makes it another, splits it, takes it off; edges and Alt-drag",
      (tester) async {
    var c = await show(tester, [_sprite()]);
    SpriteElement get() => c.document.elementById("s") as SpriteElement;
    var box = tester.getRect(find.byKey(const ValueKey("partLanesPaint-s")));
    Offset at(num frame) => Offset(box.left + box.width * frame / 240, box.top + box.height / 4);
    Future<void> menu(num frame, String item) async {
      await tester.tapAt(at(frame));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey("poseMenu-$item")));
      await tester.pumpAndSettle();
    }

    // The angry block made happy.
    await menu(80, "happy");
    expect(get().cues.first.action, "happy");
    c.undo();
    expect(get().cues.first.action, "angry", reason: "one undo step");
    await tester.pumpAndSettle();
    // The opening stretch made angry: the animation it is set to.
    await menu(20, "angry");
    expect(get().action, "angry");
    // Split at the frame clicked, then the new half removed.
    await menu(100, "split");
    expect(get().cues.map((c) => (c.frame, c.action)), [(48, "angry"), (100, "angry"), (120, "happy")]);
    await menu(105, "remove");
    expect(get().cues.length, 2);
    // Taken by its right edge, the angry block ends later: happy starts at 150.
    var g = await tester.startGesture(at(120) - const Offset(2, 0));
    await g.moveBy(const Offset(-10, 0));
    await tester.pump();
    await g.moveTo(at(150));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(get().cues.map((c) => c.frame), [48, 150]);
    // Alt-dragged, a copy goes where it is dropped; the pose stays.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    g = await tester.startGesture(at(60));
    await g.moveBy(const Offset(10, 0));
    await tester.pump();
    await g.moveTo(at(100));
    await tester.pump();
    await g.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(get().cues.map((c) => (c.frame, c.action)), [(48, "angry"), (88, "angry"), (150, "happy")]);
  });

  AudioElement voice({String id = "v", int at = 12, String channel = ""}) => AudioElement(ElementBase(id: id),
      clip: MediaClip(timed: true, at: at, channel: channel, playlist: const [MediaSource(assetId: "a1", length: 4)]));
  SpriteElement speaking() => _sprite().copyWith(speaks: "v");

  test("a sprite speaks with a voice: kept, moved with its mouths; a talk's voices move together", () async {
    var back = elementFromJson(speaking().toJson()) as SpriteElement;
    expect(back.speaks, "v");
    var c = CanvasController(CanvasDocument(frames: 240, elements: [speaking(), voice()]));
    addTearDown(c.dispose);
    expect(c.voiceOfSprite(speaking())!.id, "v");
    c.moveSpokenVoice("s", 10);
    expect((c.document.elementById("v") as AudioElement).clip.at, 22);
    expect((c.document.elementById("s") as SpriteElement).mouthLayer!.spoken.map((k) => k.frame), [30, 40]);
    // In a conversation: both speakers' tracks and mouths, and where it is laid.
    var ninja = _sprite().rebase(const ElementBase(id: "n", name: "Ninja")) as SpriteElement;
    var d = CanvasController(CanvasDocument(
        frames: 240,
        elements: [_sprite(), ninja, voice(id: "vs"), voice(id: "vn")],
        dialogue: const DialogueSpec(script: "STAKEY: Hi.\nNINJA: No.", at: 12, laid: [12, 40])));
    addTearDown(d.dispose);
    d.setSpeech("vs", const SpeechSpec(clip: "vs"));
    d.setSpeech("vn", const SpeechSpec(clip: "vn"));
    d.setDialogue(d.dialogue.copyWith(voices: {"STAKEY": "vs", "NINJA": "vn"}));
    d.moveSpokenVoice("s", 6);
    expect([for (var id in ["vs", "vn"]) (d.document.elementById(id) as AudioElement).clip.at], [18, 18]);
    expect((d.document.elementById("n") as SpriteElement).mouthLayer!.spoken.first.frame, 26, reason: "his mouths too");
    expect(d.dialogue.at, 18);
    expect(d.dialogue.laid, [18, 46]);
  });

  test("a stretch lip-synced again: the mouths outside it left as they are", () async {
    var c = CanvasController(CanvasDocument(frames: 240, elements: [speaking(), voice()], words: const [
      SpokenWord(text: "hello", frame: 20, end: 32, from: "voice:v"),
      SpokenWord(text: "there", frame: 60, end: 72, from: "voice:v"),
    ]));
    addTearDown(c.dispose);
    SpriteElement get() => c.document.elementById("s") as SpriteElement;
    await c.lipSync(get(), voice());
    var whole = get().mouthLayer!.spoken;
    // Hand-edited after "hello", then only "there" laid again.
    var edited = [for (var k in whole) k.frame < 40 ? (frame: k.frame, shape: MouthShape.wide) : k];
    c.replaceElement(get().withSpoken(edited));
    await c.lipSync(get(), voice(), only: (from: 50, to: 80));
    var after = get().mouthLayer!.spoken;
    expect([for (var k in after) if (k.frame < 40) k.shape].toSet(), {MouthShape.wide}, reason: "kept");
    expect(after.where((k) => k.frame >= 50 && k.frame < 80), isNotEmpty);
    expect(get().speaks, "v");
  });

  testWidgets("lip sync edited on its lane, and the voice on its channel dragged with its mouths", (tester) async {
    var c = await show(tester, [speaking(), voice(channel: "snd-s")]);
    SpriteElement get() => c.document.elementById("s") as SpriteElement;
    List<(int, MouthShape)> mouths() => [for (var k in get().mouthLayer!.spoken) (k.frame, k.shape)];
    var box = tester.getRect(find.byKey(const ValueKey("partLanesPaint-s")));
    Offset at(num frame, int row) =>
        Offset(box.left + box.width * frame / 240, box.top + box.height / 2 * (row + 0.5));
    // Its lanes are inside its row, under its clips, as tall as its lanes.
    var row = tester.getRect(find.byKey(const ValueKey("motionRow-s")));
    expect(box.top, greaterThan(row.top));
    expect(box.bottom, lessThanOrEqualTo(row.bottom));
    Future<void> menu(num frame, String item) async {
      await tester.tapAt(at(frame, 1));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey("mouthMenu-$item")));
      await tester.pumpAndSettle();
    }

    // At a mouth's start: that mouth changed.
    await menu(20, "wide");
    expect(mouths(), [(20, MouthShape.wide), (30, MouthShape.rest)]);
    // Within it: a new one from there, in one step.
    await menu(25, "teeth");
    expect(mouths(), [(20, MouthShape.wide), (25, MouthShape.teeth), (30, MouthShape.rest)]);
    // Past the last: one added there too.
    await menu(60, "open");
    expect(mouths().last, (60, MouthShape.open));
    await menu(60, "remove");
    await menu(26, "remove");
    expect(mouths().length, 2);
    // The rest after it, dragged later.
    var g = await tester.startGesture(at(30, 1));
    await g.moveBy(const Offset(10, 0));
    await tester.pump();
    await g.moveTo(at(36, 1));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(mouths().last.$1, 36);
    // The voice, on its own channel in the same row, dragged 24 frames
    // later: its mouths go with it.
    var sound = tester.getRect(find.byKey(const ValueKey("lane-snd-s")).first);
    // Low on it: across its middle is its volume.
    Offset on(num frame) => Offset(sound.left + sound.width * frame / 240, sound.bottom - 8);
    g = await tester.startGesture(on(40));
    await g.moveBy(const Offset(10, 0));
    await tester.pump();
    await g.moveTo(on(64));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect((c.document.elementById("v") as AudioElement).clip.at, closeTo(36, 1));
    expect(mouths().first.$1, closeTo(44, 1));
    c.undo();
    expect((c.document.elementById("v") as AudioElement).clip.at, 12, reason: "one undo step");
    // A key double-clicked is taken off.
    await tester.pumpAndSettle();
    await tester.tapAt(at(22, 1));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at(22, 1));
    await tester.pumpAndSettle();
    expect(mouths().length, 1);
  });

  testWidgets("its lanes grow with its row dragged taller, and fold away with it", (tester) async {
    var c = await show(tester, [_sprite()]);
    var before = tester.getRect(find.byKey(const ValueKey("partLanesPaint-s")));
    c.setLaneHeight(motionRowKey("s"), 300);
    await tester.pumpAndSettle();
    var after = tester.getRect(find.byKey(const ValueKey("partLanesPaint-s")));
    expect(after.height, greaterThan(before.height * 2), reason: "each lane its share of the row");
    expect(find.text("Lip sync"), findsOneWidget, reason: "named in the row's header, as its layers are");
    c.toggleRowFold("s");
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("partLanesPaint-s")), findsNothing);
    expect(find.text("Poses"), findsNothing);
    expect(find.byKey(const ValueKey("rowSummary-s")), findsOneWidget, reason: "folded, outlined, not empty");
  });

  testWidgets("folded at S, its row outlines its sounds too", (tester) async {
    var c = await show(tester, [speaking(), voice(channel: "snd-s")]);
    expect(find.byKey(const ValueKey("rowSummary-s")), findsNothing, reason: "open, its lanes show it");
    c.nextLaneSize();
    c.nextLaneSize();
    await tester.pumpAndSettle();
    expect(c.laneSize, 0);
    expect(find.byKey(const ValueKey("lane-snd-s")), findsNothing, reason: "its sound folded away");
    var summary = tester.widget<ElementRowSummary>(find.byType(ElementRowSummary));
    expect(summary.sounds, [(from: 12, to: 12 + 4 * 24)]);
  });

  test("a conversation's voices go on its characters' own channels", () {
    var ninja = _sprite().rebase(const ElementBase(id: "n", name: "Ninja")) as SpriteElement;
    var c = CanvasController(CanvasDocument(frames: 240, elements: [_sprite(), ninja]));
    addTearDown(c.dispose);
    c.setDialogue(const DialogueSpec(script: "STAKEY: Hello.\nNINJA: Hi.\nNOBODY: Hm."));
    expect(c.addDialogueVoice("STAKEY"), "snd-s");
    expect(c.speechOf("snd-s"), isNotNull, reason: "its Speech device on the character's channel");
    expect(c.addDialogueVoice("NOBODY"), isNot(startsWith("snd-")), reason: "no character: a channel of its own");
    // One made before, on a channel of its own: moved onto the character's.
    var old = AudioElement(const ElementBase(id: "old", visible: false),
        clip: MediaClip(timed: true, channelName: "Ninja voice", playlist: const [MediaSource(assetId: "a", length: 2)]));
    c.addElement(old);
    c.setSpeech("old", const SpeechSpec(script: "Hi."));
    c.setDialogue(c.dialogue.copyWith(voices: {...c.dialogue.voices, "NINJA": "old"}));
    c.voicesOntoActors();
    expect(c.dialogue.voices["NINJA"], "snd-n");
    expect((c.document.elementById("old") as AudioElement).clip.channel, "snd-n");
    expect(c.speechOf("snd-n")?.script, "Hi.", reason: "its strip and Speech device came with it");
    expect(canvasRowsOf(c).firstWhere((r) => r.element?.id == "n").channel?.key, "snd-n",
        reason: "one row: the character and its voice");
  });

  test("the Chain's Sound on a character: its own channel, made for it, where its voice goes", () {
    var c = CanvasController(CanvasDocument(frames: 240, elements: [speaking().copyWith(speaks: "")]));
    addTearDown(c.dispose);
    c.selectOnly("s");
    c.showChain(motion: false);
    expect(c.effectsOf, "snd-s", reason: "not the master");
    expect(c.timelineChannels.any((ch) => ch.key == "snd-s"), isTrue);
    expect(canvasRowsOf(c).firstWhere((r) => r.element?.id == "s").channel?.key, "snd-s",
        reason: "in the character's row");
    c.setSpeech("snd-s", const SpeechSpec(script: "Hello."));
    expect(c.speechOf("snd-s"), isNotNull, reason: "a Speech device can go on it");
    // What it speaks is the character's voice.
    c.addElement(voice(id: "take", channel: "snd-s"));
    c.setSpeech("snd-s", c.speechOf("snd-s")!.copyWith(clip: "take"));
    expect(c.voiceOfSprite(c.document.elementById("s") as SpriteElement)?.id, "take");
    // Asked again, the same channel; not a second.
    c.selectOnly("s");
    c.showChain(motion: false);
    expect(c.timelineChannels.where((ch) => ch.key == "snd-s").length, 1);
  });

  testWidgets("lip sync on a character: its own voice picked, not the longest sound", (tester) async {
    var long = AudioElement(const ElementBase(id: "music"),
        clip: const MediaClip(timed: true, channel: "music", playlist: [MediaSource(assetId: "m", length: 60)]));
    var c = CanvasController(CanvasDocument(frames: 240, elements: [
      speaking().copyWith(speaks: ""),
      long,
      voice(id: "take", channel: "snd-s"),
    ]));
    addTearDown(c.dispose);
    c.setSpeech("snd-s", const SpeechSpec(clip: "take"));
    await tester.pumpWidget(canvasApp(SingleChildScrollView(
        child: LipSyncGroup(controller: c, character: c.document.elementById("s")!, keys: "sprite"))));
    await tester.pumpAndSettle();
    expect(tester.widget<CanvasDropdown<String>>(find.byKey(const ValueKey("spriteLipVoice"))).value, "take");
  });

  test("words said as they are said, not spelt", () {
    expect(mouthsOfWord("you"), [MouthShape.pucker]);
    expect(mouthsOfWord("I'm"), [MouthShape.wide, MouthShape.closed]);
    expect(mouthsOfWord("my"), [MouthShape.closed, MouthShape.wide]);
    expect(mouthsOfWord("fly").last, MouthShape.wide, reason: "a final y in a short word: eye");
    expect(mouthsOfWord("happy").last, MouthShape.teeth, reason: "in a longer word: ee");
    expect(mouthsOfWord("hero").last, MouthShape.pucker, reason: "a final o: round, then pushed out");
    expect(mouthsOfWord("be"), [MouthShape.closed, MouthShape.teeth]);
    expect(MouthShape.teeth.said, "K S T EE · see, it's, key");
  });
}
