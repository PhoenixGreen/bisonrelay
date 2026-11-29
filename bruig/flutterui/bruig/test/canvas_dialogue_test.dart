import 'dart:convert';
import 'dart:typed_data';

import 'package:bruig/plugin_system/canvas/media/kokoro_speech.dart';
import 'package:bruig/plugin_system/canvas/media/mix/dsp.dart' show mixRate;
import 'package:bruig/plugin_system/canvas/media/qwen_speech.dart';
import 'package:bruig/plugin_system/canvas/media/speech_engines.dart';
import 'package:bruig/plugin_system/canvas/media/speech_timing.dart';
import 'package:bruig/plugin_system/canvas/media/warp.dart' show paced;
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/dialogue.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/model/speech_spec.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/ui/sidebar/dialogue_panel.dart';
import 'package:flutter/material.dart';

import 'support/canvas_app.dart';
import 'support/canvas_audio_fake.dart';

// canvas_dialogue_test.dart is a conversation: one script with its
// speakers, each speaker's lines spoken by its own voice and laid out end to
// end, each voice one take as long as the conversation, the characters
// lip-synced; and two things a voice got wrong: a soft last sound cut off,
// and a word timed across a pause.

/// _Voice speaks a line as a second of sound per word... at a quarter
/// second a word, so a line's length is its word count.
class _Voice extends SpeechEngine {
  @override
  Future<List<SpeechVoice>> voices() async => const [SpeechVoice("v", "V", "English")];
  @override
  Future<SpokenAudio> speak(SpeechSpec spec) async {
    var words = parseScript(spec.script).whereType<SpokenText>().expand((t) => t.words).toList();
    var n = (words.length * 0.25 * mixRate).round();
    var l = Float32List(n)..fillRange(0, n, 0.1);
    return SpokenAudio(l, Float32List.fromList(l), [
      for (var (i, w) in words.indexed) (text: w, start: i * 0.25, end: i * 0.25 + 0.2),
    ]);
  }
}

const _script = """
STAKEY: Ninja! Wake up!
NINJA: I'm not asleep.
(pause 1)
Stakey: [angry] You son of a bitch.
""";

void main() {
  test("the script: speakers, lines carried on, pauses, directions kept", () {
    var lines = parseDialogue("$_script\nmore from stakey", gap: 0.25);
    expect(lines.map((l) => (l.who, l.text, l.gap)), [
      ("STAKEY", "Ninja! Wake up!", 0.25),
      ("NINJA", "I'm not asleep.", 1.0),
      ("STAKEY", "[angry] You son of a bitch.", 0.25),
      ("STAKEY", "more from stakey", 0.25),
    ]);
    expect(speakersOf(lines), ["STAKEY", "NINJA"]);
    expect(parseDialogue("A: one\n(beat)", gap: 0.3).single.gap, closeTo(0.9, 1e-9));
  });

  test("said as: a respelling's hyphens dropped, other words left alone", () {
    var say = parseSay("Stakey = Stay-key\nPoliteia = Polly-tay-uh");
    expect(sayable("Stakey wrote on Politeia about on-chain votes.", say),
        "Staykey wrote on Pollytayuh about on-chain votes.");
    var d = DialogueSpec(script: _script, say: say);
    expect(d.scriptOf("NINJA"), "I'm not asleep.");
    expect(d.scriptOf("STAKEY"), "Ninja! Wake up!\n[angry] You son of a bitch.");
    var mannered = d.copyWith(manners: {"STAKEY": "Overexcited"});
    expect(mannered.scriptOf("STAKEY"), "[say: Overexcited] Ninja! Wake up!\n[angry] You son of a bitch.",
        reason: "the manner for lines with no direction of their own");
  });

  test("a speaker's lines written back over their own places in the script", () {
    var d = const DialogueSpec(script: _script, say: {"Ninja": "Nin-jah"}, manners: {"STAKEY": "Loud"});
    var back = d.withSpeakerLines("STAKEY", ["One.", "[angry] Two."]);
    expect(back.script, "STAKEY: One.\nNINJA: I'm not asleep.\n(pause 1)\nStakey: [angry] Two.\n");
    expect(d.withSpeakerLines("NINJA", ["Hm.", "Hm again."]).lines.map((l) => (l.who, l.text)).toList()[2],
        ("NINJA", "Hm again."), reason: "added after his last line");
  });

  test("saved with the canvas and read back", () {
    var d = const DialogueSpec(
        script: _script, voices: {"STAKEY": "a"}, actors: {"NINJA": ""}, gap: 0.4, at: 12, say: {"x": "y"}, manners: {"NINJA": "Flat"});
    var doc = CanvasDocument(dialogue: d);
    var back = CanvasDocument.fromJson(jsonDecode(jsonEncode(doc.toJson())));
    expect(back.dialogue, d);
    expect(CanvasDocument.fromJson(jsonDecode(jsonEncode(const CanvasDocument().toJson()))).dialogue, isNull);
  });

  test("a soft last sound is kept, and the end faded", () {
    var rate = 24000;
    var pcm = Float32List(rate * 2);
    pcm.fillRange(0, rate, 0.2); // a second of voice
    pcm.fillRange(rate, rate + rate ~/ 8, 0.003); // a soft "s", under the floor
    var kept = qwenTrimmed(pcm);
    expect(kept.length, greaterThanOrEqualTo(rate + rate ~/ 8), reason: "the soft ending is still there");
    expect(kept.length, lessThan(rate * 1.5), reason: "the silence after it goes");
    expect(kept.last, 0);
  });

  test("a pause no stop explains falls between words, never inside one", () {
    // Voice, a pause with no comma, voice: three words.
    var sound = Float32List((mixRate * 1.3).round());
    var loud = (int a, int b) {
      for (var i = a; i < b; i++) {
        sound[i] = (i % 40 < 20) ? 0.3 : -0.3;
      }
    };
    loud(0, (mixRate * 0.5).round());
    loud((mixRate * 0.8).round(), sound.length);
    var timed = timeWords(sound, ["Stakey", "wrote", "it"]).words;
    for (var w in timed) {
      var inside = w.start < 0.55 && w.end > 0.75;
      expect(inside, isFalse, reason: "${w.text} ${w.start}-${w.end} spans the pause");
    }
  });

  test("a long pause inside a line is shortened, the words after it moved", () {
    var sound = Float32List((mixRate * 2.2).round());
    for (var (a, b) in [(0.0, 0.5), (1.7, 2.2)]) {
      for (var i = (a * mixRate).round(); i < (b * mixRate).round(); i++) {
        sound[i] = (i % 40 < 20) ? 0.3 : -0.3;
      }
    }
    var t = tightened(sound, const [(text: "Well", start: 0.0, end: 0.5), (text: "no", start: 1.7, end: 2.2)],
        most: 0.4, kept: 0.25);
    expect(t.sound.length / mixRate, closeTo(0.5 + 0.25 + 0.5, 0.03));
    expect(t.words.last.start, closeTo(0.75, 0.03));
    expect(t.words.last.end - t.words.last.start, closeTo(0.5, 0.01), reason: "the word itself untouched");
    // Short pauses, and those at the ends, are left as spoken.
    expect(tightened(sound, const [], most: 2).sound.length, sound.length);
  });

  test("paced: shorter by the pace asked", () {
    var tone = Float32List(mixRate);
    for (var i = 0; i < tone.length; i++) {
      tone[i] = (i % 109 < 54) ? 0.3 : -0.3;
    }
    expect(paced(tone, 1.25).length, closeTo(mixRate / 1.25, 2));
    expect(identical(paced(tone, 1), tone), isTrue);
  });

  group("on the timeline", () {
    late SpeechEngine Function(SpeechSpec) engineWas;
    late Future<String?> Function(String) storeWas;
    late Future<Float32List?> Function(String) audioWas;
    late Future<void> Function(String, String, double) libraryWas;
    late Future<String?> Function(Uint8List) takeStoreWas;
    var lengths = <String, int>{};

    setUp(() {
      KokoroDownload.instance.ready = true;
      engineWas = CanvasController.speechEngineFor;
      storeWas = CanvasController.speechStore;
      audioWas = CanvasController.takeAudio;
      libraryWas = CanvasController.speechLibrary;
      takeStoreWas = CanvasController.speechTakeStore;
      var voice = _Voice();
      CanvasController.speechEngineFor = (spec) => voice;
      var kept = 0;
      CanvasController.speechStore = (file) async => "track${++kept}.wav";
      CanvasController.speechLibrary = (id, name, seconds) async {};
      // A take's sound is as long as it was spoken.
      lengths = {};
      var lines = 0;
      CanvasController.speechTakeStore = (wav) async {
        var id = "line${++lines}.wav";
        lengths[id] = (wav.length - 44) ~/ 4; // 16-bit stereo
        return id;
      };
      CanvasController.takeAudio = (id) async {
        var n = lengths[id] ?? mixRate;
        return Float32List(n)..fillRange(0, n, 0.1);
      };
    });

    tearDown(() {
      KokoroDownload.instance.ready = null;
      CanvasController.speechEngineFor = engineWas;
      CanvasController.speechStore = storeWas;
      CanvasController.takeAudio = audioWas;
      CanvasController.speechLibrary = libraryWas;
      CanvasController.speechTakeStore = takeStoreWas;
    });

    test("voiced, spoken and laid out: one take each as long as the talk, the sprite lip-synced", () async {
      var stakey = SpriteElement(const ElementBase(id: "st", name: "Stakey"),
          sheet: "b",
          actions: const [SpriteAction("idle")],
          action: "idle",
          layers: [
            SpriteElement(const ElementBase(id: "mouth", name: "Mouth"), sheet: "m", actions: [
              for (var m in MouthShape.values) SpriteAction(m.name),
            ]),
          ]);
      var c = CanvasController(CanvasDocument(frames: 600, frameRate: 24, elements: [stakey]),
          audioEngine: FakeEngine(const {}));
      addTearDown(c.dispose);
      c.setDialogue(const DialogueSpec(script: _script, gap: 0.5));
      expect(c.dialogueMissing.voiceless, ["STAKEY", "NINJA"]);
      expect(await c.layOutDialogue(), contains("voice"));
      c.addDialogueVoice("STAKEY");
      c.addDialogueVoice("ninja");
      var s = c.dialogueVoiceOf("STAKEY")!, n = c.dialogueVoiceOf("NINJA")!;
      expect(c.speechOf(s)!.lines.map((l) => l.text), ["Ninja! Wake up!", "You son of a bitch."]);
      expect(c.speechOf(s)!.lines.last.direction, SpeechDirection.angry, reason: "the direction read");
      expect(c.speechOf(s)!.voice, isNot(c.speechOf(n)!.voice), reason: "a voice each");
      expect(await c.layOutDialogue(), contains("no take"));
      expect(await c.speakDialogue(), isNull);
      expect(c.dialogueMissing.lines, 0);
      expect(await c.layOutDialogue(at: 12), isNull);
      // Line lengths: 3, 3 and 5 words at a quarter second, then the pauses.
      var clips = c.document.elements.whereType<AudioElement>().where((e) => e.clip.playlist.isNotEmpty).toList();
      expect(clips.length, 2);
      expect(clips.every((e) => e.clip.at == 12), isTrue, reason: "both from the playhead");
      var takeS = c.speechOf(s)!.takes.single;
      var takeN = c.speechOf(n)!.takes.single;
      expect(takeS.length, closeTo(takeN.length, 0.01), reason: "both as long as the talk");
      // Stakey's second line starts after his first, the Ninja's, and both pauses.
      var second = takeS.words.firstWhere((w) => w.text == "You");
      expect(second.start, closeTo(0.75 + 0.5 + 0.75 + 1.0, 0.02));
      expect(takeN.words.first.start, closeTo(0.75 + 0.5, 0.02));
      expect(takeS.exact, isTrue);
      expect(c.dialogue.laid.length, 3, reason: "each line's start kept");
      expect(c.dialogue.laid[2], 12 + ((0.75 + 0.5 + 0.75 + 1.0) * 24).round());
      // His sprite (found by its name) has its mouth moved.
      var mouth = (c.document.elementById("st") as SpriteElement).layers.single;
      expect(mouth.spoken, isNotEmpty);
      expect(mouth.spoken.first.frame, greaterThanOrEqualTo(10));
      // At a brisker pace: the whole talk shorter, the words with it.
      c.setDialogue(c.dialogue.copyWith(pace: 1.5));
      expect(await c.layOutDialogue(), isNull);
      var brisk = c.speechOf(s)!.takes.single;
      // The lines a third shorter, the pauses between them as written.
      expect(brisk.length, closeTo(takeS.length - 2.75 * (1 - 1 / 1.5), 0.05));
      expect(brisk.words.firstWhere((w) => w.text == "You").start, closeTo(0.5 + 0.5 + 0.5 + 1.0, 0.03));
      expect(c.dialogue.laid[2], lessThan(12 + ((0.75 + 0.5 + 0.75 + 1.0) * 24).round()));
      c.setDialogue(c.dialogue.copyWith(pace: 1));
      // The Speech device's own "add the lines to the timeline", on a voice
      // in the conversation, lays out the conversation instead of joining
      // that voice's lines end to end over its clip.
      expect(await c.joinSpeech(n), isNull);
      expect(c.speechOf(n)!.takes.single.length, closeTo(c.speechOf(s)!.takes.single.length, 0.01),
          reason: "still as long as the talk");
      expect(c.speechOf(n)!.takes.single.words.first.start, closeTo(0.75 + 0.5, 0.02));
      // Edited in Stakey's Speech device -- his second line's direction and
      // his first line's words -- the conversation's script follows, and
      // laying out keeps the edits rather than writing over them.
      var spec = c.speechOf(s)!;
      c.setSpeech(
          s,
          spec.withLines([
            spec.lines[0].copyWith(text: "Ninja! Wake UP!"),
            spec.lines[1].copyWith(own: "Calm, then furious"),
          ]));
      expect(c.dialogue.script, contains("STAKEY: Ninja! Wake UP!"));
      expect(c.dialogue.script, contains("Stakey: [say: Calm, then furious] You son of a bitch."),
          reason: "his own name and the line's place kept");
      expect(c.dialogue.script, contains("(pause 1)"), reason: "the rest as it was");
      expect(await c.layOutDialogue(), isNull);
      expect(c.speechOf(s)!.lines[1].own, "Calm, then furious", reason: "not written over");
      expect(c.speechOf(s)!.lines[0].text, "Ninja! Wake UP!");
      // A line added there is his next line in the script; one taken out goes.
      var now = c.speechOf(s)!;
      c.setSpeech(s, now.withLines([...now.lines, const SpeechLine("And another thing.")]));
      expect(c.dialogue.lines.where((l) => l.who == "STAKEY").map((l) => l.text).last, "And another thing.");
      now = c.speechOf(s)!;
      c.setSpeech(s, now.withLines(now.lines.sublist(0, 2)));
      expect(c.dialogue.lines.where((l) => l.who == "STAKEY").length, 2);
      // Laid out again where it was, after a retake: the same clips move.
      expect(await c.layOutDialogue(), isNull);
      expect(c.document.elements.whereType<AudioElement>().where((e) => e.clip.playlist.isNotEmpty).length, 2);
    });
  });

  for (var scale in [1.0, 1.5]) {
    testWidgets("the panel fits 300 wide at text x$scale, a voice given from it", (tester) async {
      setTestScreen(tester, const Size(900, 3000));
      var c = CanvasController(CanvasDocument(frames: 600, elements: [
        SpriteElement(const ElementBase(id: "st", name: "Stakey"), sheet: "b", actions: const [SpriteAction("idle")]),
      ]));
      addTearDown(c.dispose);
      c.setDialogue(const DialogueSpec(script: _script));
      await tester.pumpWidget(canvasApp(MediaQuery(
          data: MediaQueryData(size: const Size(900, 3000), textScaler: TextScaler.linear(scale)),
          child: SizedBox(width: 300, child: DialoguePanel(controller: c)))));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("dialogueSpeaker-STAKEY")), findsOneWidget);
      expect(tester.widget<CanvasDropdown<String>>(find.byKey(const ValueKey("dialogueActor-STAKEY"))).value, "st",
          reason: "the sprite named for him");
      await tester.tap(find.byKey(const ValueKey("dialogueAddVoice-NINJA")));
      await tester.pumpAndSettle();
      expect(c.dialogueVoiceOf("NINJA"), isNotNull);
      expect(find.byKey(const ValueKey("dialogueOpenVoice-NINJA")), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
