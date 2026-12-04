import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';

// eyes.dart is a character's eyes as a part of their own, the way the mouth
// is: a few shapes, each an animation of the part, chosen by keys along the
// timeline -- and, between keys, a blink now and then without asking. The
// lip sync can write the keys too: a blink at each pause, now and then a
// glance aside on a long run of speech (eyesForSpeech).

/// EyeShape is one look of the eyes.
enum EyeShape {
  open("Open", "looking ahead"),
  half("Half", "lids half down: a blink's middle, or sleepy"),
  shut("Shut", "a blink, or eyes closed"),
  left("Left", "looking to its left of the picture"),
  right("Right", "looking to its right of the picture");

  final String label;
  final String about;
  const EyeShape(this.label, this.about);

  static EyeShape fromName(String? name) =>
      values.firstWhere((e) => e.name == name, orElse: () => open);
}

/// EyeKey is one look, from [frame] until the next.
typedef EyeKey = ({int frame, EyeShape shape});

/// eyeBlink is the looks a blink goes through, a twelfth of a second each:
/// half down, shut, half up.
const List<EyeShape> eyeBlink = [EyeShape.half, EyeShape.shut, EyeShape.half];

/// eyesForSpeech is eye keys for [spoken] (a lip sync) at [frameRate]: a
/// blink as each pause of a quarter second or more begins -- people blink
/// between phrases -- and, on a run of speech of three seconds or more
/// without one, a glance aside and back, held half a second. [seed] makes
/// each character's glances its own. Every look ends back at open.
List<EyeKey> eyesForSpeech(List<MouthKey> spoken, int frameRate,
    {int seed = 0}) {
  if (spoken.isEmpty) return const [];
  var rate = math.max(1, frameRate);
  var step = math.max(1, (rate / 12).round());
  var out = <EyeKey>[];
  void blinkAt(int f) {
    if (out.isNotEmpty && f < out.last.frame + step * 6) return;
    for (var (i, s) in eyeBlink.indexed) {
      out.add((frame: f + i * step, shape: s));
    }
    out.add((frame: f + eyeBlink.length * step, shape: EyeShape.open));
  }

  var pause = (rate * 0.25).round();
  var longRun = rate * 3;
  var runFrom = -1;
  var glances = 0;
  for (var (i, k) in spoken.indexed) {
    var next = i + 1 < spoken.length ? spoken[i + 1].frame : k.frame + pause;
    var rest = k.shape == MouthShape.rest;
    if (rest) {
      if (next - k.frame >= pause) blinkAt(k.frame);
      runFrom = -1;
      continue;
    }
    if (runFrom < 0) runFrom = k.frame;
    if (k.frame - runFrom >= longRun) {
      // A glance aside, alternating sides, the first side by the seed.
      var side = (glances + seed).isEven ? EyeShape.left : EyeShape.right;
      glances++;
      if (out.isEmpty || k.frame > out.last.frame + step) {
        out.add((frame: k.frame, shape: side));
        out.add((frame: k.frame + (rate * 0.5).round(), shape: EyeShape.open));
      }
      runFrom = k.frame;
    }
  }
  out.sort((a, b) => a.frame.compareTo(b.frame));
  return out;
}
