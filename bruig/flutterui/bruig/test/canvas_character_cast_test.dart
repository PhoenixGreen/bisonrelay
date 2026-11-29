import 'package:bruig/plugin_system/canvas/media/kokoro_speech.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/cast.dart';
import 'package:bruig/plugin_system/canvas/model/dialogue.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/model/speech_spec.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_character_cast_test.dart is a character as one Cast member: its
// look, mouth and voice shared by every copy, what it does in each scene its
// own (its layers' too), its voice used by the conversations it is in, and
// a character kept in one canvas brought into another.

SpriteElement _stakey({List<SpriteCue> cues = const [], List<MouthKey> spoken = const [], SpeechSpec? voice}) =>
    SpriteElement(const ElementBase(id: "st", name: "Stakey", width: 200, height: 240),
        sheet: "b",
        actions: const [SpriteAction("idle"), SpriteAction("walk")],
        action: "idle",
        cues: cues,
        voice: voice,
        layers: [
          SpriteElement(const ElementBase(id: "mouth", name: "Mouth"),
              sheet: "m",
              actions: const [SpriteAction("rest"), SpriteAction("open")],
              mouths: const {MouthShape.open: "open"},
              spoken: spoken),
        ]);

void main() {
  test("a linked sprite: its look shared, what it does here its own, its layers' too", () {
    var shared = _stakey(cues: const [(frame: 0, action: "idle", facing: null)], spoken: const [(frame: 3, shape: MouthShape.open)])
        .copyWith(actions: const [SpriteAction("idle"), SpriteAction("walk"), SpriteAction("wave")]);
    var own = _stakey(cues: const [(frame: 40, action: "walk", facing: null)], spoken: const [(frame: 90, shape: MouthShape.open)]);
    var linked = castLinked(shared, own) as SpriteElement;
    expect(linked.actions.map((a) => a.name), ["idle", "walk", "wave"], reason: "the look is every copy's");
    expect(linked.cues.single.frame, 40, reason: "what it does here is its own");
    expect(linked.layers.single.spoken.single.frame, 90, reason: "its mouth's lip sync is its own");
    expect(linked.layers.single.mouths, {MouthShape.open: "open"});
  });

  test("its voice is kept without the lines and takes of where it came from", () {
    var spec = const SpeechSpec(engine: SpeechEngineKind.expressive, voice: "aiden", voiceName: "Aiden", speed: 1.1)
        .withScript("Hello there.");
    var e = _stakey(voice: voiceTemplate(spec));
    var back = elementFromJson(e.toJson()) as SpriteElement;
    expect(back.voice!.voice, "aiden");
    expect(back.voice!.speed, 1.1);
    expect(back.voice!.lines, isEmpty);
    expect(back.voice!.script, isEmpty);
  });

  group("in a conversation", () {
    setUp(() => KokoroDownload.instance.ready = true);
    tearDown(() => KokoroDownload.instance.ready = null);

    test("speaks with its own voice, or keeps the one it is given", () {
      var c = CanvasController(CanvasDocument(frames: 100, elements: [
        _stakey(voice: const SpeechSpec(engine: SpeechEngineKind.expressive, voice: "ryan", voiceName: "Ryan")),
        SpriteElement(const ElementBase(id: "nj", name: "Ninja"), sheet: "n", actions: const [SpriteAction("idle")]),
      ]));
      addTearDown(c.dispose);
      c.setDialogue(const DialogueSpec(script: "STAKEY: Hi.\nNINJA: No."));
      c.addDialogueVoice("STAKEY");
      expect(c.speechOf(c.dialogueVoiceOf("STAKEY")!)!.voice, "ryan", reason: "his own voice");
      expect(c.speechOf(c.dialogueVoiceOf("STAKEY")!)!.lines.single.text, "Hi.");
      var given = c.addDialogueVoice("NINJA");
      var ninja = c.document.elementById("nj") as SpriteElement;
      expect(ninja.voice, isNotNull, reason: "the voice given is kept by the character");
      expect(ninja.voice!.voice, c.speechOf(given)!.voice);
      expect(ninja.voice!.lines, isEmpty);
    });
  });

  test("a kept character brought into another canvas: in its Cast, nothing of what it did", () {
    var kept = _stakey(cues: const [(frame: 40, action: "walk", facing: null)], spoken: const [(frame: 9, shape: MouthShape.open)])
        .withBase(track: ElementTrack(const [Keyframe(frame: 0, dx: 50)]))
        .toJson();
    var c = CanvasController(const CanvasDocument(frames: 100));
    addTearDown(c.dispose);
    var id = c.bringInCharacter(kept);
    var e = c.document.elementById(id) as SpriteElement;
    expect(e.name, "Stakey");
    expect(e.cues, isEmpty);
    expect(e.layers.single.spoken, isEmpty);
    expect(e.layers.single.mouths, isNotEmpty, reason: "its mouth comes with it");
    expect(e.track, isNull);
    expect(c.cast.length, 1, reason: "a Cast member, with this a linked copy");
    expect(c.castOf(id), isNotNull);
    c.undo();
    expect(c.document.elements, isEmpty, reason: "one undo step");
    expect(c.cast, isEmpty);
  });
}
