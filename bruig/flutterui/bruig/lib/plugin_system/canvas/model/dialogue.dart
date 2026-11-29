import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';

// dialogue.dart is a conversation: one script with the speakers named
// ("STAKEY: Wake up!"), each speaker's lines spoken by a voice channel's
// Speech device, then laid out end to end in time, each speaker given one
// take as long as the conversation -- silent while the others speak -- so its
// words are timed from the start and lip sync reads them as they are.
//
// Written as:
//   STAKEY: Ninja! Wake up!
//   NINJA: [slower] I'm not asleep.
//   (pause 0.9)
//   STAKEY: Aww!
// A line with no name carries on the last speaker's. "(pause N)" is the
// pause after the line before, in seconds, "(beat)" a longer one than usual.

/// DialogueLine is one line of a conversation: who says it, what they say
/// (with any direction the Speech device reads, "[angry] …"), and the pause
/// after it, in seconds.
class DialogueLine {
  final String who;
  final String text;
  final double gap;

  /// row is the script's line it was written on, from 0.
  final int row;
  const DialogueLine(this.who, this.text, this.gap, {this.row = -1});

  DialogueLine withGap(double g) => DialogueLine(who, text, g, row: row);

  @override
  bool operator ==(Object other) =>
      other is DialogueLine && other.who == who && other.text == text && other.gap == gap;

  @override
  int get hashCode => Object.hash(who, text, gap);

  @override
  String toString() => "$who: $text (+$gap)";
}

/// speakerKey is how a speaker's name is matched: case and spacing aside.
String speakerKey(String name) => name.trim().toUpperCase().replaceAll(RegExp(r"\s+"), " ");

/// parseDialogue reads [script] into its lines, each with [gap] after it
/// unless the script gives its own.
List<DialogueLine> parseDialogue(String script, {double gap = 0.3}) {
  var out = <DialogueLine>[];
  var named = RegExp(r"^([A-Za-z][A-Za-z0-9 ._'\-]{0,30}):\s*(.*)$");
  var pause = RegExp(r"^\((?:pause\s*([0-9]*\.?[0-9]+)\s*s?|beat)\)$", caseSensitive: false);
  for (var (row, raw) in script.split("\n").indexed) {
    var line = raw.trim();
    if (line.isEmpty) continue;
    if (pause.firstMatch(line) case var m?) {
      if (out.isEmpty) continue;
      var seconds = m.group(1) == null ? gap + 0.6 : double.parse(m.group(1)!);
      out[out.length - 1] = out.last.withGap(seconds.clamp(0.0, 30.0));
      continue;
    }
    if (named.firstMatch(line) case var m? when !line.startsWith("[")) {
      var text = m.group(2)!.trim();
      if (text.isEmpty) continue;
      out.add(DialogueLine(speakerKey(m.group(1)!), text, gap, row: row));
      continue;
    }
    // No name: the last speaker carries on.
    if (out.isNotEmpty) out.add(DialogueLine(out.last.who, line, gap, row: row));
  }
  return out;
}

/// speakersOf are [lines]' speakers in the order they first speak.
List<String> speakersOf(List<DialogueLine> lines) {
  var seen = <String>[];
  for (var l in lines) {
    if (!seen.contains(l.who)) seen.add(l.who);
  }
  return seen;
}

/// sayable is [text] as a voice should read it: each word in [say] swapped
/// for how it is said, punctuation kept. A respelling's hyphens are dropped
/// ("Stay-key" is said "Staykey"), as a voice reads a hyphen as a break in
/// the middle of the word (the owner, 2026-11-29); other words are left alone, so
/// "on-chain" stays as written.
String sayable(String text, Map<String, String> say) {
  if (say.isEmpty) return text;
  var lower = {for (var e in say.entries) e.key.toLowerCase(): e.value.replaceAll("-", "")};
  return text.replaceAllMapped(RegExp(r"[A-Za-z][A-Za-z0-9']*"), (m) => lower[m.group(0)!.toLowerCase()] ?? m.group(0)!);
}

/// parseSay reads "word = how it is said" lines.
Map<String, String> parseSay(String text) => {
      for (var line in text.split("\n"))
        if (line.split("=") case [var word, var said] when word.trim().isNotEmpty && said.trim().isNotEmpty)
          word.trim(): said.trim()
    };

/// DialogueSpec is a canvas's conversation: its script, which voice channel
/// speaks for each speaker and which character's mouth moves with it, and
/// where it is laid out.
class DialogueSpec {
  final String script;

  /// voices is the channel (its key) speaking for each speaker (speakerKey).
  final Map<String, String> voices;

  /// actors is the element (a sprite or 3D character) each speaker is.
  final Map<String, String> actors;

  /// gap is the pause after a line that gives none of its own, in seconds.
  final double gap;

  /// manners is how each speaker (speakerKey) says a line that gives no
  /// direction of its own -- "Completely flat and deadpan" -- read by the
  /// expressive voices as the reader's own direction.
  final Map<String, String> manners;

  /// pace is how fast the lines are played, their pitch kept: 1 as spoken,
  /// 1.15 brisker.
  final double pace;

  /// laid is the frame of the scene each line starts on, as last laid out
  /// (empty until then): where a pose goes for a line.
  final List<int> laid;

  /// tighten is the longest pause kept inside a line, in seconds, as it is
  /// laid out: longer ones are cut down, the words moved with them; 0 keeps
  /// every pause as spoken.
  final double tighten;

  /// say is how words are said where the voice gets them wrong, as written
  /// ("Politeia": "Polly-tay-uh").
  final Map<String, String> say;

  /// at is the frame of the scene the conversation starts on, once laid out.
  final int at;

  const DialogueSpec({
    this.script = "",
    this.voices = const {},
    this.actors = const {},
    this.gap = 0.3,
    this.at = 0,
    this.say = const {},
    this.manners = const {},
    this.tighten = 0,
    this.laid = const [],
    this.pace = 1,
  });

  static const _defaults = DialogueSpec();

  List<DialogueLine> get lines => parseDialogue(script, gap: gap);

  bool get isEmpty => script.trim().isEmpty;

  DialogueSpec copyWith({
    String? script,
    Map<String, String>? voices,
    Map<String, String>? actors,
    double? gap,
    int? at,
    Map<String, String>? say,
    Map<String, String>? manners,
    double? tighten,
    List<int>? laid,
    double? pace,
  }) =>
      DialogueSpec(
        script: script ?? this.script,
        voices: voices ?? this.voices,
        actors: actors ?? this.actors,
        gap: gap ?? this.gap,
        at: at ?? this.at,
        say: say ?? this.say,
        manners: manners ?? this.manners,
        tighten: tighten ?? this.tighten,
        laid: laid ?? this.laid,
        pace: (pace ?? this.pace).clamp(0.5, 2.0),
      );

  /// scriptOf is [speaker]'s lines, in order, as their voice's script: a
  /// paragraph each, said as [say] has it, a line with no direction of its
  /// own given the speaker's manner.
  String scriptOf(String speaker) {
    var manner = (manners[speakerKey(speaker)] ?? "").replaceAll("]", "").trim();
    return [
      for (var l in lines)
        if (l.who == speaker)
          manner.isNotEmpty && !l.text.startsWith("[") ? "[say: $manner] ${sayable(l.text, say)}" : sayable(l.text, say)
    ].join("\n");
  }

  /// withSpeakerLines is this with [speaker]'s lines, in order, as [texts]:
  /// each written over the script line it was on (its name kept), any more
  /// added after the speaker's last line, any fewer taken out -- the rest of
  /// the script, its pauses and other speakers, as it was.
  DialogueSpec withSpeakerLines(String speaker, List<String> texts) {
    var who = speakerKey(speaker);
    var rows = script.split("\n");
    var mine = [for (var l in lines) if (l.who == who) l];
    var named = RegExp(r"^(\s*[A-Za-z][A-Za-z0-9 ._'\-]{0,30}:\s*)");
    for (var k = 0; k < mine.length && k < texts.length; k++) {
      var row = mine[k].row;
      if (row < 0 || row >= rows.length) continue;
      var head = named.firstMatch(rows[row])?.group(1) ?? "";
      rows[row] = "$head${texts[k]}";
    }
    var drop = {for (var k = texts.length; k < mine.length; k++) mine[k].row};
    var after = mine.isEmpty ? rows.length - 1 : mine.last.row;
    var extra = [for (var k = mine.length; k < texts.length; k++) "$who: ${texts[k]}"];
    var out = <String>[];
    for (var (i, r) in rows.indexed) {
      if (!drop.contains(i)) out.add(r);
      if (i == after) out.addAll(extra);
    }
    if (rows.isEmpty) out.addAll(extra);
    return copyWith(script: out.join("\n"));
  }

  Map<String, dynamic> toJson() => {
        "script": script,
        if (voices.isNotEmpty) "voices": voices,
        if (actors.isNotEmpty) "actors": actors,
        if (gap != _defaults.gap) "gap": gap,
        if (at != _defaults.at) "at": at,
        if (say.isNotEmpty) "say": say,
        if (manners.isNotEmpty) "manners": manners,
        if (tighten != _defaults.tighten) "tighten": tighten,
        if (laid.isNotEmpty) "laid": laid,
        if (pace != _defaults.pace) "pace": pace,
      };

  static DialogueSpec? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    Map<String, String> names(Object? raw) => {
          if (raw is Map)
            for (var e in raw.entries)
              if (e.key is String && e.value is String) speakerKey(e.key as String): e.value as String
        };
    return DialogueSpec(
      script: jsonStr(json["script"]) ?? "",
      voices: names(json["voices"]),
      actors: names(json["actors"]),
      gap: jsonDouble(json["gap"], _defaults.gap).clamp(0.0, 10.0),
      at: jsonDouble(json["at"], 0).round().clamp(0, 1 << 30),
      manners: names(json["manners"]),
      tighten: jsonDouble(json["tighten"], 0).clamp(0.0, 5.0),
      pace: jsonDouble(json["pace"], 1).clamp(0.5, 2.0),
      laid: [
        if (json["laid"] case List raw)
          for (var f in raw.take(10000)) if (f is num) f.toInt()
      ],
      say: {
        if (json["say"] case Map raw)
          for (var e in raw.entries)
            if (e.key is String && e.value is String) e.key as String: e.value as String
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DialogueSpec &&
      other.script == script &&
      other.gap == gap &&
      other.tighten == tighten &&
      other.pace == pace &&
      other.laid.length == laid.length &&
      [for (var i = 0; i < laid.length; i++) other.laid[i] == laid[i]].every((x) => x) &&
      other.at == at &&
      _same(other.voices, voices) &&
      _same(other.actors, actors) &&
      _same(other.say, say) &&
      _same(other.manners, manners);

  static bool _same(Map<String, String> a, Map<String, String> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  @override
  int get hashCode => Object.hash(script, gap, at, voices.length, actors.length);
}
