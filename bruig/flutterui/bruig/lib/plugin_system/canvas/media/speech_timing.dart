import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bruig/plugin_system/canvas/model/speech_spec.dart';

// speech_timing.dart times a take's words for an engine that does not: the
// voice's pauses are matched in order to written stops and beats, words
// spread by length between them, as length alone drifts. For lip sync and
// Phrasing.

/// voicePauses is where the voice starts, ends and pauses in [sound], in
/// seconds: a pause is 60ms or more 20dB under its loud part, as breath
/// and room noise follow how loud it speaks.
({double from, double to, List<(double, double)> pauses}) voicePauses(
    Float32List sound) {
  var db = _levels(sound);
  var heard = [
    for (var d in db)
      if (d > -60) d
  ]..sort();
  if (heard.isEmpty) return (from: 0, to: 0, pauses: const []);
  var under = heard[(heard.length * 0.9).floor()] - 20;
  var first = db.indexWhere((d) => d >= under);
  var last = db.lastIndexWhere((d) => d >= under);
  var pauses = <(double, double)>[];
  var start = -1, end = -1;
  for (var f = first; f <= last + 1; f++) {
    if (f <= last && db[f] < under) {
      if (start < 0) start = f;
      end = f + 1;
    } else if (start >= 0 && (f > last || f - end >= 2)) {
      // A blip of 20ms or less within it is still the pause.
      if (end - start >= 6) pauses.add((start * 0.01, end * 0.01));
      start = -1;
    }
  }
  return (from: first * 0.01, to: (last + 1) * 0.01, pauses: pauses);
}

/// _levels is [sound]'s loudness in dB per 10ms, at the mix rate.
List<double> _levels(Float32List sound) => [
      for (var at = 0; at + 480 <= sound.length; at += 480)
        () {
          var sum = 0.0;
          for (var i = at; i < at + 480; i++) {
            sum += sound[i] * sound[i];
          }
          return 10 * math.log(sum / 480 + 1e-14) / math.ln10;
        }(),
    ];

/// timeWords is [words] timed across [sound] (mix rate), and the pause
/// after each word the voice paused after. See the file comment.
({List<TimedWord> words, Map<int, (double, double)> after}) timeWords(
    Float32List sound, List<String> words) {
  var (:from, :to, :pauses) = voicePauses(sound);
  if (words.isEmpty || to <= from) return (words: const [], after: const {});
  // The time spoken, and where in it each pause is.
  var at = <double>[];
  var spoken = 0.0, last = from;
  for (var (a, b) in pauses) {
    spoken += a - last;
    at.add(spoken);
    last = b;
  }
  spoken += to - last;
  // A word weighs its letters; a stop, comma or beat where the voice
  // should pause, a beat most.
  var weights = [
    for (var w in words)
      w.replaceAll(RegExp(r"[^\p{L}\p{N}]", unicode: true), "").length + 1.0
  ];
  var total = weights.reduce((a, b) => a + b);
  var ends = <double>[];
  var sum = 0.0;
  for (var w in weights) {
    sum += w;
    ends.add(spoken * sum / total);
  }
  var stops = <(int, double)>[
    for (var (i, w) in words.indexed)
      if (i < words.length - 1 && RegExp(r"[,.;:!?…]$").hasMatch(w))
        (
          i,
          w.endsWith("...") || w.endsWith("…")
              ? 4.0
              : RegExp(r"[.!?]$").hasMatch(w)
                  ? 2.0
                  : 0.7
        ),
  ];
  // Matched in order, cheapest: a stop far from its pause costs, as do an
  // unpaused stop and an unwritten pause.
  var n = stops.length, m = pauses.length;
  var cost = List.generate(n + 1, (_) => List.filled(m + 1, double.infinity));
  var back = List.generate(n + 1, (_) => List.filled(m + 1, 0));
  cost[0][0] = 0;
  for (var i = 0; i <= n; i++) {
    for (var j = 0; j <= m; j++) {
      var c = cost[i][j];
      if (c == double.infinity) continue;
      void step(int i2, int j2, double by, int how) {
        if (c + by < cost[i2][j2]) {
          cost[i2][j2] = c + by;
          back[i2][j2] = how;
        }
      }

      if (i < n) step(i + 1, j, stops[i].$2, 1);
      if (j < m) step(i, j + 1, (pauses[j].$2 - pauses[j].$1) / 0.15, 2);
      if (i < n && j < m) {
        var d = (ends[stops[i].$1] - at[j]) / 0.6;
        step(i + 1, j + 1, d * d, 3);
      }
    }
  }
  var matched = <int, int>{}; // a word, the pause after it
  for (var i = n, j = m; i > 0 || j > 0;) {
    switch (back[i][j]) {
      case 1:
        i--;
      case 2:
        j--;
      default:
        matched[stops[--i].$1] = --j;
    }
  }
  // The real time of a moment of spoken time: after each pause before it,
  // and the one at it for a word starting there.
  double real(double t, {required bool starting}) {
    var r = from + t;
    for (var (k, p) in at.indexed) {
      if (p < t - 1e-9 || (starting && (p - t).abs() <= 1e-9)) {
        r += pauses[k].$2 - pauses[k].$1;
      }
    }
    return r;
  }

  // Words between two matched pauses are spread across the spoken time
  // between them. A pause matched to no stop (a breath, a hesitation) is
  // put on the word boundary nearest it, so no word is stretched across a
  // silence: a mouth held open through a pause looks like a word said in two
  // (the owner, 2026-11-29).
  var unmatched = {
    for (var k = 0; k < at.length; k++) k,
  }..removeAll(matched.values);
  var timed = <TimedWord>[];
  var first = 0;
  var since = 0.0;
  for (var i = 0; i < words.length; i++) {
    var k = matched[i];
    if (k == null && i < words.length - 1) continue;
    var until = k == null ? spoken : at[k];
    var share = 0.0;
    for (var w = first; w <= i; w++) {
      share += weights[w];
    }
    // The boundaries between these words, in spoken time.
    var bounds = <double>[since];
    var t = since;
    for (var w = first; w <= i; w++) {
      t += (until - since) * weights[w] / share;
      bounds.add(t);
    }
    bounds[bounds.length - 1] = until;
    for (var p in unmatched) {
      var q = at[p];
      if (q <= since + 1e-9 || q >= until - 1e-9) continue;
      var j = 1, best = double.infinity;
      for (var b = 1; b < bounds.length - 1; b++) {
        var d = (bounds[b] - q).abs();
        if (d < best) {
          best = d;
          j = b;
        }
      }
      if (bounds.length > 2 && q > bounds[j - 1] && q < bounds[j + 1]) bounds[j] = q;
    }
    for (var w = first; w <= i; w++) {
      var b = w - first;
      timed.add((
        text: words[w],
        start: real(bounds[b], starting: true),
        end: real(bounds[b + 1], starting: false)
      ));
    }
    first = i + 1;
    since = until;
  }
  return (
    words: timed,
    after: {for (var e in matched.entries) e.key: pauses[e.value]},
  );
}

/// quietestNear is the quietest moment of [sound] (mix rate) within
/// [within] seconds of [at]: where an unpaused beat goes, between words.
double quietestNear(Float32List sound, double at, {double within = 0.4}) {
  var db = _levels(sound);
  if (db.length < 3) return at.clamp(0, sound.length / 48000);
  var lo = ((at - within) * 100).floor().clamp(1, db.length - 2);
  var hi = ((at + within) * 100).ceil().clamp(1, db.length - 2);
  var best = lo, quietest = double.infinity;
  for (var f = lo; f <= hi; f++) {
    var level = db[f - 1] + db[f] + db[f + 1];
    if (level < quietest) {
      quietest = level;
      best = f;
    }
  }
  return (best + 0.5) * 0.01;
}

/// tightened is [sound] (mix rate) with each pause inside it longer than
/// [most] seconds cut down to [kept], the words after each moved up to
/// match, so a take spoken with long, slow beats can be brought to a pace
/// without speaking it again. A pause at either end is left alone.
({Float32List sound, List<TimedWord> words}) tightened(Float32List sound, List<TimedWord> words,
    {double most = 0.4, double kept = 0.25}) {
  if (most <= 0) return (sound: sound, words: words);
  kept = kept.clamp(0.0, most);
  var (:from, :to, :pauses) = voicePauses(sound);
  const rate = 48000;
  var cuts = <(double, double)>[]; // stretches taken out, in seconds
  for (var (a, b) in pauses) {
    if (a <= from + 1e-9 || b >= to - 1e-9 || b - a <= most) continue;
    cuts.add((a + kept / 2, b - kept / 2));
  }
  if (cuts.isEmpty) return (sound: sound, words: words);
  var out = <double>[];
  var at = 0;
  for (var (a, b) in cuts) {
    var s0 = (a * rate).round(), s1 = (b * rate).round();
    out.addAll(sound.sublist(at, s0.clamp(at, sound.length)));
    at = s1.clamp(0, sound.length);
  }
  out.addAll(sound.sublist(at));
  double moved(double t) {
    var shift = 0.0;
    for (var (a, b) in cuts) {
      if (t >= b) {
        shift += b - a;
      } else if (t > a) {
        shift += t - a;
      }
    }
    return t - shift;
  }

  return (
    sound: Float32List.fromList(out),
    words: [
      for (var w in words) (text: w.text, start: moved(w.start), end: math.max(moved(w.start), moved(w.end))),
    ],
  );
}
