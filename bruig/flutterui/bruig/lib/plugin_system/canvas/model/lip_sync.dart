import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';

// lip_sync.dart turns a voice-over into mouth shapes by frame for a 3D
// character's mouth (elements/character_performance.dart): from the words
// heard, each word spelt into shapes; from the sound alone, loudness sets
// how open the mouth is. The mouths are then tidied: none shorter than a
// couple of frames (it flickers), each a frame before its sound (the eye
// expects the shape first), and a closed mouth for M, B and P never dropped.

/// MouthShape is one of the mouths speech is drawn with: the Hanna-Barbera
/// letters A to H, and [rest] (X), which leaves the face's own mouth.
enum MouthShape {
  rest("X", "Rest", "between words"),
  closed("A", "M B P", "mum, bob, pop"),
  teeth("B", "K S T EE", "see, it's, key"),
  open("C", "EH AE", "bed, cat"),
  wide("D", "AA I", "father, eye"),
  round("E", "AO ER", "law, her, go"),
  pucker("F", "OO W", "you, wow, who"),
  lip("G", "F V", "fun, van"),
  tongue("H", "L", "la, lull, hello");

  final String letter;
  final String sounds;

  /// examples are words it is the mouth of: what to listen for.
  final String examples;
  const MouthShape(this.letter, this.sounds, this.examples);

  /// said is its sounds and their words, for a menu or a tile: "K S T EE ·
  /// see, it's, key".
  String get said => this == rest ? examples : "$sounds · $examples";

  static MouthShape fromName(String? name) =>
      values.firstWhere((m) => m.name == name, orElse: () => rest);
}

/// MouthKey is one mouth, from [frame] until the next.
typedef MouthKey = ({int frame, MouthShape shape});

class LipSyncFeel {
  /// shortest is the fewest frames a mouth is held for.
  final int shortest;

  /// lead is how many frames ahead of the sound a mouth changes.
  final int lead;

  /// pause is the gap between words, in seconds, that the mouth rests in.
  final double pause;

  const LipSyncFeel({this.shortest = 2, this.lead = 1, this.pause = 0.25});
}

/// mouthsOfWord is the shapes [word] is said with, guessed from its
/// spelling: rough, but the shapes are few and forgiving.
List<MouthShape> mouthsOfWord(String word) {
  var said = word.toLowerCase().replaceAll(RegExp(r"[^a-z']"), "").replaceAll("’", "'");
  // The words said most, whose spelling says least: as they are said.
  if (_said[said] ?? _said[said.replaceAll("'", "")] case var known?) return known;
  var w = said.replaceAll("'", "");
  // A final silent e: "make", "home", "time" -- but not "the" or "be".
  if (w.length > 3 && w.endsWith("e") && !_vowel(w[w.length - 2])) {
    w = w.substring(0, w.length - 1);
  } else if (w.length <= 3 && w.length > 1 && w.endsWith("e") && !_vowel(w[w.length - 2])) {
    // "be", "she": a long e.
    w = "${w.substring(0, w.length - 1)}ee";
  }
  // A final y: "my", "fly" say eye; "happy", "very" say ee.
  if (w.length > 1 && w.endsWith("y") && !_vowel(w[w.length - 2])) {
    w = "${w.substring(0, w.length - 1)}${w.length <= 3 ? "igh" : "ee"}";
  }
  // A final o after a consonant: "go", "hero" -- round, then pushed out.
  if (w.length > 1 && w.endsWith("o") && !_vowel(w[w.length - 2])) w = "${w}w";
  var out = <MouthShape>[];
  var i = 0;
  while (i < w.length) {
    var matched = false;
    for (var (spelt, shapes) in _rules) {
      if (w.startsWith(spelt, i)) {
        out.addAll(shapes);
        i += spelt.length;
        matched = true;
        break;
      }
    }
    if (!matched) i++;
  }
  var merged = <MouthShape>[];
  for (var s in out) {
    if (merged.isEmpty || merged.last != s) merged.add(s);
  }
  return merged;
}

bool _vowel(String c) => "aeiou".contains(c);

/// _said are common words as they are said, not spelt: short lines are
/// mostly these, and spelling gets them wrong ("you", "one", "was").
final Map<String, List<MouthShape>> _said = {
  "a": [_c],
  "i": [_d],
  "i'm": [_d, _a],
  "i'll": [_d, _h],
  "i've": [_d, _g],
  "i'd": [_d, _b],
  "you": [_f],
  "your": [_f, _e],
  "you're": [_f, _e],
  "you'll": [_f, _h],
  "to": [_b, _f],
  "too": [_b, _f],
  "two": [_b, _f],
  "do": [_b, _f],
  "who": [_f],
  "the": [_b, _c],
  "one": [_f, _c, _b],
  "once": [_f, _c, _b],
  "my": [_a, _d],
  "by": [_a, _d],
  "why": [_f, _d],
  "me": [_a, _b],
  "be": [_a, _b],
  "we": [_f, _b],
  "he": [_b],
  "she": [_b],
  "see": [_b],
  "no": [_b, _e, _f],
  "go": [_b, _e, _f],
  "so": [_b, _e, _f],
  "oh": [_e, _f],
  "know": [_b, _e, _f],
  "are": [_d, _e],
  "our": [_d, _f, _e],
  "hour": [_d, _f, _e],
  "was": [_f, _e, _b],
  "what": [_f, _e, _b],
  "want": [_f, _e, _b],
  "water": [_f, _e, _b, _e],
  "of": [_c, _g],
  "have": [_c, _g],
  "love": [_h, _c, _g],
  "come": [_b, _c, _a],
  "some": [_b, _c, _a],
  "done": [_b, _c, _b],
  "said": [_b, _c, _b],
  "says": [_b, _c, _b],
  "there": [_b, _c, _e],
  "their": [_b, _c, _e],
  "they're": [_b, _c, _e],
  "where": [_f, _c, _e],
  "were": [_f, _e],
  "yes": [_b, _c, _b],
  "yeah": [_b, _c],
  "okay": [_e, _f, _b, _c],
  "ok": [_e, _f, _b, _c],
  "hello": [_c, _h, _e, _f],
  "hi": [_d],
  "hey": [_c],
  "this": [_b],
  "that": [_b, _c, _b],
  "with": [_f, _b],
  "just": [_b, _c, _b],
  "it": [_b],
  "is": [_b],
  "it's": [_b],
  "and": [_c, _b],
  "now": [_b, _d, _f],
  "how": [_d, _f],
  "wow": [_f, _d, _f],
  "eye": [_d],
  "every": [_c, _g, _e, _b],
  "very": [_g, _c, _e, _b],
  "really": [_e, _b, _h, _b],
  "people": [_a, _b, _a, _h],
  "because": [_a, _b, _c, _e, _b],
};

const _a = MouthShape.closed,
    _b = MouthShape.teeth,
    _c = MouthShape.open,
    _d = MouthShape.wide,
    _e = MouthShape.round,
    _f = MouthShape.pucker,
    _g = MouthShape.lip,
    _h = MouthShape.tongue;

/// _rules is how spellings sound, longest first so "ough" is tried before
/// "ou" and "o". A spelling with no shapes keeps the last mouth.
const List<(String, List<MouthShape>)> _rules = [
  ("ough", [_e]),
  ("augh", [_e]),
  ("eigh", [_c]),
  ("tion", [_b, _c, _b]),
  ("sion", [_b, _c, _b]),
  ("igh", [_d]),
  ("qu", [_b, _f]),
  ("th", [_b]),
  ("sh", [_b]),
  ("ch", [_b]),
  ("ck", [_b]),
  ("ng", [_b]),
  ("ph", [_g]),
  ("wh", [_f]),
  ("ll", [_h]),
  ("ee", [_b]),
  ("ea", [_b]),
  ("ie", [_b]),
  ("ey", [_b]),
  ("oo", [_f]),
  ("ou", [_d, _f]),
  ("ow", [_e, _f]),
  ("oi", [_e, _b]),
  ("oy", [_e, _b]),
  ("oa", [_e, _f]),
  ("au", [_e]),
  ("aw", [_e]),
  ("ai", [_c]),
  ("ay", [_c]),
  ("ew", [_f]),
  ("ue", [_f]),
  ("er", [_e]),
  ("ir", [_e]),
  ("ur", [_e]),
  ("ar", [_d]),
  ("or", [_e]),
  ("a", [_c]),
  ("e", [_c]),
  ("i", [_b]),
  ("o", [_e]),
  ("u", [_c]),
  ("y", [_b]),
  ("m", [_a]),
  ("b", [_a]),
  ("p", [_a]),
  ("f", [_g]),
  ("v", [_g]),
  ("w", [_f]),
  ("l", [_h]),
  ("r", [_e]),
  ("c", [_b]),
  ("d", [_b]),
  ("g", [_b]),
  ("j", [_b]),
  ("k", [_b]),
  ("n", [_b]),
  ("q", [_b]),
  ("s", [_b]),
  ("t", [_b]),
  ("x", [_b]),
  ("z", [_b]),
  ("h", []),
];

/// _weight is how long a shape is held against the others in its word:
/// vowels are the long part of a syllable.
int _weight(MouthShape s) => switch (s) {
      MouthShape.open || MouthShape.wide || MouthShape.round => 3,
      MouthShape.pucker || MouthShape.tongue => 2,
      _ => 1,
    };

bool _isVowel(MouthShape s) =>
    s == MouthShape.open || s == MouthShape.wide || s == MouthShape.round;

/// mouthsFromWords is the mouths for [words], tidied by [feel].
List<MouthKey> mouthsFromWords(List<SpokenWord> words,
    {required int frameRate, LipSyncFeel feel = const LipSyncFeel()}) {
  var out = <MouthKey>[];
  var pause = (feel.pause * frameRate).round();
  for (var (i, w) in words.indexed) {
    var length = math.max(1, w.end - w.frame);
    var shapes = mouthsOfWord(w.text);
    if (shapes.isEmpty) continue;
    // Too many shapes for the time: keep the closures and the vowels, which
    // the eye reads, and drop the rest.
    var most = math.max(1, length ~/ math.max(1, feel.shortest));
    if (shapes.length > most) {
      var kept = [
        for (var s in shapes)
          if (s == MouthShape.closed || _isVowel(s)) s,
      ];
      shapes = kept.isEmpty ? [shapes.first] : kept;
      if (shapes.length > most) {
        shapes = [
          for (var (j, s) in shapes.indexed)
            if (j * most ~/ shapes.length != (j - 1) * most ~/ shapes.length ||
                j == 0)
              s,
        ].take(most).toList();
      }
    }
    var total = shapes.fold(0, (n, s) => n + _weight(s));
    var at = w.frame.toDouble();
    for (var s in shapes) {
      out.add((frame: at.round(), shape: s));
      at += length * _weight(s) / total;
    }
    // Rest after the word, unless the next follows on closely.
    var next = i + 1 < words.length ? words[i + 1].frame : null;
    if (next == null || next - w.end >= pause) {
      out.add((frame: w.end, shape: MouthShape.rest));
    }
  }
  return _tidyMouths(out, feel);
}

/// mouthsFromLoudness is the mouths for a recording whose [peaks] (0 to 1,
/// evenly across [seconds]) start at [startFrame]. Louder is more open; a
/// sharp brief dip mid-speech closes the lips (m, b, p); a long even stretch
/// alternates two shapes so a held vowel does not freeze the face.
List<MouthKey> mouthsFromLoudness(Float32List peaks, double seconds,
    {required int startFrame,
    required int frameRate,
    LipSyncFeel feel = const LipSyncFeel()}) {
  if (peaks.isEmpty || seconds <= 0) return const [];
  var frames = (seconds * frameRate).ceil();
  var per = peaks.length / frames;
  var level = List<double>.filled(frames, 0);
  var loudest = 0.0;
  for (var f = 0; f < frames; f++) {
    var a = (f * per).floor(), b = math.max(a + 1, ((f + 1) * per).floor());
    var v = 0.0;
    for (var i = a; i < b && i < peaks.length; i++) {
      v = math.max(v, peaks[i]);
    }
    level[f] = v;
    loudest = math.max(loudest, v);
  }
  if (loudest <= 0) return const [];
  var out = <MouthKey>[];
  var held = 0;
  MouthShape? last;
  for (var f = 0; f < frames; f++) {
    var v = level[f] / loudest;
    MouthShape s;
    if (v < 0.08) {
      s = MouthShape.rest;
    } else if (f > 0 &&
        f + 1 < frames &&
        v < 0.45 * level[f - 1] / loudest &&
        v < 0.45 * level[f + 1] / loudest) {
      s = MouthShape.closed;
    } else if (v < 0.25) {
      s = MouthShape.teeth;
    } else if (v < 0.5) {
      s = MouthShape.open;
    } else if (v < 0.75) {
      s = MouthShape.round;
    } else {
      s = MouthShape.wide;
    }
    if (s == last && s != MouthShape.rest && ++held >= 6) {
      // Held open too long: a second shape of about the same size.
      s = s == MouthShape.wide || s == MouthShape.round
          ? MouthShape.open
          : MouthShape.round;
      held = 0;
    } else if (s != last) {
      held = 0;
    }
    if (s != last) out.add((frame: startFrame + f, shape: s));
    last = s;
  }
  if (last != MouthShape.rest) {
    out.add((frame: startFrame + frames, shape: MouthShape.rest));
  }
  return _tidyMouths(out, feel);
}

/// mouthsFromWordsHeard is [words]' mouths kept to the voice saying them,
/// whose [peaks] (0 to 1, evenly across [seconds]) start at frame 0: the
/// words choose each shape, the sound when the mouth moves -- shut where it
/// is quiet, opened as loud as it is where the words have it at rest. Words
/// timed by length alone drift from what is heard; the sound does not.
List<MouthKey> mouthsFromWordsHeard(
    List<SpokenWord> words, Float32List peaks, double seconds,
    {required int frameRate, LipSyncFeel feel = const LipSyncFeel()}) {
  // Each unled, so the two agree frame for frame; led once, at the end.
  var raw = LipSyncFeel(shortest: feel.shortest, lead: 0, pause: feel.pause);
  var spoken = mouthsFromWords(words, frameRate: frameRate, feel: raw);
  var heard = mouthsFromLoudness(peaks, seconds,
      startFrame: 0, frameRate: frameRate, feel: raw);
  if (heard.isEmpty) return spoken;
  var frames = (seconds * frameRate).ceil();
  MouthShape at(List<MouthKey> keys, int f) {
    var shape = MouthShape.rest;
    for (var k in keys) {
      if (k.frame > f) break;
      shape = k.shape;
    }
    return shape;
  }

  bool shut(MouthShape s) => s == MouthShape.rest || s == MouthShape.closed;
  var out = <MouthKey>[];
  MouthShape? last;
  for (var f = 0; f <= frames; f++) {
    var word = at(spoken, f), sound = at(heard, f);
    var shape = shut(sound)
        ? sound
        : shut(word)
            ? sound
            : word;
    if (shape != last) out.add((frame: f, shape: shape));
    last = shape;
  }
  if (last != MouthShape.rest) {
    out.add((frame: frames + 1, shape: MouthShape.rest));
  }
  return _tidyMouths(out, feel);
}

/// _tidyMouths is [keys] sorted, led by `feel.lead` frames, each held at
/// least `feel.shortest` frames: a mouth too short is dropped, unless it
/// closes the lips (the one before gives way) or is the rest (it waits its
/// turn). Repeats are merged.
List<MouthKey> _tidyMouths(List<MouthKey> keys, LipSyncFeel feel) {
  var sorted = [
    for (var k in keys)
      (frame: math.max(0, k.frame - feel.lead), shape: k.shape),
  ]..sort((a, b) => a.frame.compareTo(b.frame));
  var out = <MouthKey>[];
  for (var k in sorted) {
    if (out.isNotEmpty && out.last.frame == k.frame) {
      // Two on one frame: the later wins, unless the earlier closes the lips.
      if (out.last.shape != MouthShape.closed) out.removeLast();
      if (out.isNotEmpty && out.last.frame == k.frame) continue;
    }
    if (out.isNotEmpty && k.frame - out.last.frame < feel.shortest) {
      if (k.shape == MouthShape.closed && out.last.shape != MouthShape.closed) {
        // The closure stays; the shape it cut short goes.
        out.removeLast();
      } else if (out.last.shape == MouthShape.closed ||
          k.shape == MouthShape.rest) {
        // After a closure, or for a rest (a phrase must end closed), wait until
        // the shape before has had its frames.
        k = (frame: out.last.frame + feel.shortest, shape: k.shape);
      } else {
        continue;
      }
    }
    if (out.isNotEmpty && out.last.shape == k.shape) continue;
    out.add(k);
  }
  return out;
}
