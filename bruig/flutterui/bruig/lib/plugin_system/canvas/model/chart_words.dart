import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';

// chart_words.dart is a chart's live words: anything in braces in its
// title, description or a note is worked out from the numbers it draws,
// and changes with them: "{leader by Points} top on {most Points}" reads
// "Man City top on 9". The words: {leader by X}, {last by X} (who has the
// most and least of series X), {most X}, {least X}, {average of X}, {total
// of X}, {X of NAME}, {date} (the date shown) and {count} (how many shown).

/// liveWords is [text] with every {word} worked out from [chart]; a word it
/// cannot work out is left as {?word}, so the mistake shows.
String liveWords(ChartShown chart, String text) {
  if (!text.contains("{")) return text;
  return text.replaceAllMapped(RegExp(r"\{([^}]*)\}"), (m) {
    var word = m[1]!.trim();
    return _wordFor(chart, word) ?? "{?$word}";
  });
}

/// _wordFor is what one word says of [chart], or null: the first of
/// [_words] whose pattern it matches.
String? _wordFor(ChartShown chart, String word) {
  var low = word.toLowerCase();
  var w = _Words(chart);
  if (low == "date") return w.reading.at.isEmpty ? null : w.reading.at;
  if (low == "count") return "${w.shown.length}";
  for (var (pattern, lowered, say) in _words) {
    if (pattern.firstMatch(lowered ? low : word) case var m?) return say(w, m);
  }
  return null;
}

/// _words are the words with a series in them, in the order they are
/// tried: each its pattern, whether it is matched in lower case, and what
/// it says. "X of NAME" comes last, as "average of X" would match it too.
final _words = <(RegExp, bool, String? Function(_Words w, RegExpMatch m))>[
  (RegExp(r"^(average|total) of (.+)$"), true, _summed),
  (RegExp(r"^(most|least) (.+)$"), true, _extreme),
  (RegExp(r"^(leader|last) by (.+)$"), true, _ranked),
  (RegExp(r"^(.+?) of (.+)$"), false, _valueOf),
];

/// _Words is what the words read of a chart: its numbers, the marks it
/// shows, and how a series' number is written.
class _Words {
  final ChartData data;
  final ChartReading reading;

  /// shown is the marks it shows: not a gap between groups.
  final List<int> shown;

  _Words(ChartShown chart)
      : data = chart.data,
        reading = chart.reading,
        shown = [
          for (var (i, c) in chart.data.categories.indexed)
            if (c != "…") i
        ];

  /// series is the series named [name], any case, or null.
  int? series(String name) {
    var n = name.trim().toLowerCase();
    for (var (i, s) in data.series.indexed) {
      if (s.name.trim().toLowerCase() == n) return i;
    }
    return null;
  }

  /// values are series [s]'s numbers on the marks shown, gaps left out.
  List<double> values(int s) => [
        for (var i in shown)
          if (!data.valueAt(s, i).isNaN) data.valueAt(s, i)
      ];

  /// number is [v] written as series [s]'s: whole numbers stay whole, even
  /// part-way between two dates while the chart plays (ChartReading.whole
  /// is kept from where it set off).
  String number(int s, double v) {
    var whole = s < reading.whole.length
        ? reading.whole[s]
        : data.series[s].values.every((x) => x.isNaN || x == x.roundToDouble());
    return whole ? "${v.round()}" : _oneDecimal(v);
  }
}

String _oneDecimal(double v) =>
    v.toStringAsFixed(1).replaceAll(RegExp(r"\.0$"), "");

/// _summed is {average of X} and {total of X}.
String? _summed(_Words w, RegExpMatch m) {
  var s = w.series(m[2]!);
  if (s == null) return null;
  var v = w.values(s);
  if (v.isEmpty) return null;
  var sum = v.fold(0.0, (a, b) => a + b);
  return m[1] == "total" ? w.number(s, sum) : _oneDecimal(sum / v.length);
}

/// _extreme is {most X} and {least X}.
String? _extreme(_Words w, RegExpMatch m) {
  var s = w.series(m[2]!);
  if (s == null) return null;
  var v = w.values(s);
  if (v.isEmpty) return null;
  return w.number(
      s,
      m[1] == "most"
          ? v.reduce((a, b) => a > b ? a : b)
          : v.reduce((a, b) => a < b ? a : b));
}

/// _ranked is {leader by X} and {last by X}: who has the most and the
/// least of series X.
String? _ranked(_Words w, RegExpMatch m) {
  var s = w.series(m[2]!);
  if (s == null) return null;
  int? best;
  for (var i in w.shown) {
    var v = w.data.valueAt(s, i);
    if (v.isNaN) continue;
    // A tie for the leader goes to the first, as the sheet has them; a
    // tie for last to the later, the one shown last.
    if (best == null ||
        (m[1] == "leader"
            ? v > w.data.valueAt(s, best)
            : v <= w.data.valueAt(s, best))) {
      best = i;
    }
  }
  return best == null ? null : w.data.categories[best];
}

/// _valueOf is {X of NAME}: series X's number on the mark named NAME.
String? _valueOf(_Words w, RegExpMatch m) {
  var s = w.series(m[1]!);
  if (s == null) return null;
  var who = m[2]!.trim().toLowerCase();
  for (var i in w.shown) {
    if (w.data.categories[i].trim().toLowerCase() == who) {
      var v = w.data.valueAt(s, i);
      return v.isNaN ? null : w.number(s, v);
    }
  }
  return null;
}

/// wordChoices are words to offer for [chart]: as (what the button says,
/// what it puts in).
List<(String, String)> wordChoices(ChartShown chart) {
  var data = chart.data;
  if (data.series.isEmpty) return const [];
  var x = data.series.first.name;
  var who = data.categories.firstWhere((c) => c != "…", orElse: () => "");
  return [
    if (chart.reading.at.isNotEmpty) ("Date", "{date}"),
    ("Leader", "{leader by $x}"),
    ("Most $x", "{most $x}"),
    ("Average", "{average of $x}"),
    ("Total", "{total of $x}"),
    ("Last", "{last by $x}"),
    if (who.isNotEmpty) ("$x of $who", "{$x of $who}"),
    ("How many", "{count}"),
  ];
}
