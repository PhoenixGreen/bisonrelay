import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';

// canvas_cues.dart is the named moments of a whole run, on the master
// timeline every scene plays under (where a voice-over sits). What is tied to
// a cue keeps its timing relative to it, so moving the cue moves the clip
// placements and keyframes that arrive on it, in whichever scene they are.

class TimelineCue {
  final String id;
  final String name;
  final int frame;

  const TimelineCue({required this.id, this.name = "", required this.frame});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = TimelineCue(id: "", frame: 0);

  TimelineCue copyWith({String? name, int? frame}) =>
      TimelineCue(id: id, name: name ?? this.name, frame: frame ?? this.frame);

  Map<String, dynamic> toJson() => {
        "id": id,
        if (name.isNotEmpty) "name": name,
        "frame": frame,
      };

  static TimelineCue? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    var id = jsonString(json["id"], "");
    if (id.isEmpty) return null;
    return TimelineCue(
        id: id,
        name: jsonString(json["name"], _defaults.name),
        frame: math.max(0, jsonInt(json["frame"], 0)));
  }
}

/// SpokenWord is one word of a voice-over as a transcription heard it, in
/// frames of the whole run: to name cues by what is said, and to put an
/// element on its word. [from] is the clip it was heard on, `voice:<id>`,
/// so hearing the clip again replaces only its own words.
class SpokenWord {
  final String text;
  final int frame;
  final int end;
  final String from;

  const SpokenWord(
      {required this.text,
      required this.frame,
      required this.end,
      this.from = ""});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = SpokenWord(text: "", frame: 0, end: 0);

  Map<String, dynamic> toJson() => {
        "t": text,
        "f": frame,
        "e": end,
        if (from.isNotEmpty) "of": from,
      };

  static SpokenWord? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    var text = jsonString(json["t"], "");
    if (text.isEmpty) return null;
    var frame = math.max(0, jsonInt(json["f"], 0));
    return SpokenWord(
        text: text,
        frame: frame,
        end: math.max(frame, jsonInt(json["e"], frame)),
        from: jsonString(json["of"], _defaults.from));
  }
}

/// saidBetween is what [words] say from frame [from] up to [to], cut to
/// about [most] characters at a word's end: a cue's name, or empty. A word
/// starting up to [lead] frames before a cue is that cue's: a cue found at a
/// pause lands just after the voice starts again, and would lose its first
/// word.
String saidBetween(List<SpokenWord> words, int from, int to,
    {int most = 34, int lead = 2}) {
  var out = StringBuffer();
  for (var w in words) {
    if (w.frame < from - lead) continue;
    if (w.frame >= to - lead) break;
    var next = out.isEmpty ? w.text : "${out.toString()} ${w.text}";
    if (out.isNotEmpty && next.length > most) {
      out.write("…");
      return out.toString();
    }
    out
      ..clear()
      ..write(next);
  }
  return out.toString();
}

int _cueCounter = 0;

/// newCueId is an id unique within a session, and in practice across them.
String newCueId() =>
    "cue${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}"
    "_${_cueCounter++}";

/// speechStarts is where somebody starts speaking after a pause, in seconds
/// into a recording whose shape is [peaks] (evenly spaced loudness, nought
/// to one, across [seconds]). A pause is at least [gap] seconds quieter than
/// [floor] of the loudest; the first sound in the file counts too.
List<double> speechStarts(Float32List peaks, double seconds,
    {double gap = 0.35, double floor = 0.08}) {
  if (peaks.isEmpty || seconds <= 0) return const [];
  var loudest = 0.0;
  for (var p in peaks) {
    if (p > loudest) loudest = p;
  }
  if (loudest <= 0) return const [];
  var quiet = loudest * floor;
  var step = seconds / peaks.length;
  var starts = <double>[];
  var silent = 0;
  var first = true;
  for (var i = 0; i < peaks.length; i++) {
    if (peaks[i] <= quiet) {
      silent++;
      continue;
    }
    if (first || silent * step >= gap) starts.add(i * step);
    first = false;
    silent = 0;
  }
  return starts;
}

/// wordCueMoves is where each word's cue among [cues] goes when a voice
/// whose words were [was] is heard again as [now] (a line re-recorded): a
/// cue on one of [was] -- on its frame -- goes to the same word, said the
/// same time over, in [now]; to the nearest saying of it where it is said
/// fewer times; and stays where the word is no longer said. By cue id, only
/// those that move.
Map<String, int> wordCueMoves(
    List<TimelineCue> cues, List<SpokenWord> was, List<SpokenWord> now) {
  String plain(String s) =>
      s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9]+"), "");
  List<SpokenWord> sayings(List<SpokenWord> words, String key) => [
        for (var w in words)
          if (plain(w.text) == key) w
      ]..sort((a, b) => a.frame.compareTo(b.frame));
  var out = <String, int>{};
  for (var c in cues) {
    var word = was.where((w) => w.frame == c.frame).firstOrNull;
    if (word == null) continue;
    var key = plain(word.text);
    if (key.isEmpty) continue;
    var k = sayings(was, key).indexOf(word);
    var then = sayings(now, key);
    if (then.isEmpty) continue;
    var to = k >= 0 && k < then.length
        ? then[k]
        : then.reduce((a, b) =>
            (a.frame - c.frame).abs() <= (b.frame - c.frame).abs() ? a : b);
    if (to.frame != c.frame) out[c.id] = to.frame;
  }
  return out;
}
