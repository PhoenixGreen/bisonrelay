import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bruig/plugin_system/canvas/media/kokoro_speech.dart'
    show kokoroSoftLevel;
import 'package:bruig/plugin_system/canvas/media/mix/pitch.dart';
import 'package:bruig/plugin_system/canvas/media/speech_cues.dart';
import 'package:bruig/plugin_system/canvas/model/speech_spec.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_speech_cues_test.dart is what our own voices do for a script's
// cues that are not words: a whisper made by the Vocoder, and the recorded
// sounds that are no longer laid in.

double rms(Float32List x, [int from = 0]) {
  var s = 0.0;
  for (var i = from; i < x.length; i++) {
    s += x[i] * x[i];
  }
  return math.sqrt(s / math.max(1, x.length - from));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("no recorded sounds: breaths, laughs, sighs and coughs are gone, and old scripts drop them", () {
    // Laid between the words they sounded laid on, and a vivid voice got a
    // breath between every sentence (the owner, 2026-11-29).
    expect(SpeechCue.values.map((c) => c.name), isNot(anyOf(contains("breath"), contains("laugh"))));
    var pieces = parseScript("Hello. [breath] Well [laugh] then. [sigh] [cough] [exhale] Bye.");
    expect(pieces.every((p) => p is SpokenText), isTrue);
    expect([for (var p in pieces) (p as SpokenText).text].join(" "), "Hello. Well then. Bye.");
  });

  test("only mono 16-bit WAVs are read", () {
    ByteData wav(int channels, int bits) {
      var b = ByteData(44 + 8);
      void tag(int at, String s) {
        for (var i = 0; i < 4; i++) {
          b.setUint8(at + i, s.codeUnitAt(i));
        }
      }

      tag(0, "RIFF");
      b.setUint32(4, 44, Endian.little);
      tag(8, "WAVE");
      tag(12, "fmt ");
      b.setUint32(16, 16, Endian.little);
      b.setUint16(20, 1, Endian.little);
      b.setUint16(22, channels, Endian.little);
      b.setUint32(24, 24000, Endian.little);
      b.setUint16(34, bits, Endian.little);
      tag(36, "data");
      b.setUint32(40, 8, Endian.little);
      b.setInt16(44, 16384, Endian.little);
      b.setInt16(46, -32768, Endian.little);
      return b;
    }

    expect(readWav16(wav(1, 16)), [0.5, -1, 0, 0]);
    expect(readWav16(wav(2, 16)), isNull);
    expect(readWav16(wav(1, 24)), isNull);
    expect(readWav16(ByteData(8)), isNull);
  });

  test("a whisper is the voice said softly: quieter, its pitch kept", () {
    // A voiced vowel: a saw at 140 Hz. Made hiss, it was heard as a
    // vocoder (the owner, 2026-10-31).
    var n = 48000;
    var voice = Float32List(n);
    for (var i = 0; i < n; i++) {
      var t = i / 48000;
      voice[i] = 0.3 * (2 * ((t * 140) % 1) - 1);
    }
    Float32List window(Float32List x) =>
        Float32List.fromList(x.sublist(24000, 26048));
    var soft = softly(voice, by: kokoroSoftLevel);
    expect(detectPitch(window(soft))!.hz,
        closeTo(detectPitch(window(voice))!.hz, 1));
    expect(rms(soft, 4800), closeTo(rms(voice, 4800) * kokoroSoftLevel, 1e-3));
  });
}
