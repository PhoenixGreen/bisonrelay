import 'dart:ui' show Color;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/compare_op.dart';
import 'package:flutter/foundation.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

/// highlightColour is what a highlight, or a sheet's spotlight, is lit in
/// until another colour is picked: amber.
const highlightColour = Color(0xFFF2B33D);

/// maxChartMarkings is the most highlights, notes or steps a chart, or one
/// of its steps, is read with: each is a row in the Charts tab and a person
/// makes a handful, while each highlight is worked out over every row
/// whenever the numbers change.
const maxChartMarkings = 100;

// chart_highlight.dart is a chart's highlights: marks lit in their own
// colour, made as a table's styles are. They follow the numbers: "top 4 by
// Points" picks out whoever is top four after a refresh.

enum ChartReach {
  /// one is the mark whose label is [ChartHighlight.who].
  one("One"),

  /// top and bottom are the [ChartHighlight.n] largest or smallest.
  top("Top"),
  bottom("Bottom"),

  /// when is every mark whose column meets a number: "GD under 0".
  when("A rule");

  final String label;
  const ChartReach(this.label);
}

/// ChartHighlight is marks picked out in a colour, the rest faded or not.
@immutable
class ChartHighlight {
  /// name is what the Charts tab calls it; empty, named from its reach.
  final String name;
  final ChartReach reach;

  /// who is the label of the one mark picked out.
  final String who;

  /// n is how many, for top and bottom.
  final int n;

  /// by is the column (counted from the range's first) whose numbers rank
  /// the marks, or are tested; -1, the chart's first series.
  final int by;

  /// op and value are the rule: "at least 40".
  final CompareOp op;
  final double value;

  final Color colour;

  /// fade dims every mark it does not pick out.
  final bool fade;

  /// off keeps it without drawing it.
  final bool off;

  const ChartHighlight({
    this.name = "",
    this.reach = ChartReach.one,
    this.who = "",
    this.n = 3,
    this.by = -1,
    this.op = CompareOp.atLeast,
    this.value = 0,
    this.colour = highlightColour,
    this.fade = false,
    this.off = false,
  });

  ChartHighlight copyWith({
    String? name,
    ChartReach? reach,
    String? who,
    int? n,
    int? by,
    CompareOp? op,
    double? value,
    Color? colour,
    bool? fade,
    bool? off,
  }) =>
      ChartHighlight(
        name: name ?? this.name,
        reach: reach ?? this.reach,
        who: who ?? this.who,
        n: n ?? this.n,
        by: by ?? this.by,
        op: op ?? this.op,
        value: value ?? this.value,
        colour: colour ?? this.colour,
        fade: fade ?? this.fade,
        off: off ?? this.off,
      );

  /// mapColours maps its colour, hidden while it is switched off.
  ChartHighlight mapColours(ColourMap f) {
    var next = f(colour, shown: !off);
    return next == colour ? this : copyWith(colour: next);
  }

  Map<String, dynamic> toJson() => {
        if (name.isNotEmpty) "name": name,
        "reach": reach.name,
        if (who.isNotEmpty) "who": who,
        if (reach == ChartReach.top || reach == ChartReach.bottom) "n": n,
        if (by >= 0) "by": by,
        if (reach == ChartReach.when) "op": op.symbol,
        if (reach == ChartReach.when) "value": value,
        "colour": colour.toARGB32(),
        if (fade) "fade": true,
        if (off) "off": true,
      };

  static ChartHighlight? fromJson(Object? j) {
    if (j is! Map) return null;
    return ChartHighlight(
      name: jsonLabel(j["name"], ""),
      reach: jsonEnum(ChartReach.values, j["reach"], ChartReach.one),
      who: jsonLabel(j["who"], ""),
      n: j["n"] is num ? (j["n"] as num).toInt().clamp(1, 1000) : 3,
      by: j["by"] is num ? (j["by"] as num).toInt() : -1,
      op: CompareOp.fromSymbol(j["op"]),
      value: j["value"] is num ? (j["value"] as num).toDouble() : 0,
      colour: j["colour"] is int ? Color(j["colour"] as int) : highlightColour,
      fade: j["fade"] == true,
      off: j["off"] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChartHighlight &&
      other.name == name &&
      other.reach == reach &&
      other.who == who &&
      other.n == n &&
      other.by == by &&
      other.op == op &&
      other.value == value &&
      other.colour == colour &&
      other.fade == fade &&
      other.off == off;

  @override
  int get hashCode =>
      Object.hash(name, reach, who, n, by, op, value, colour, fade, off);
}

/// marksOf is each of [labels]' colour from [highlights], later winning;
/// [valuesOf] gives a column's numbers. Null where none reaches, faded
/// where one fades the rest; [base] is a faded mark's colour.
List<Color?> marksOf(List<ChartHighlight> highlights, List<String> labels,
    List<double> Function(int by) valuesOf, Color Function(int i) base) {
  var out = List<Color?>.filled(labels.length, null);
  var lit = List<bool>.filled(labels.length, false);
  var fades = false;
  var reached = _Reach(labels, valuesOf);
  for (var h in highlights) {
    if (h.off) continue;
    for (var i in reached(h)) {
      out[i] = h.colour;
      lit[i] = true;
    }
    fades = fades || h.fade;
  }
  if (fades) {
    for (var i = 0; i < labels.length; i++) {
      if (!lit[i]) out[i] = base(i).withValues(alpha: base(i).a * 0.25);
    }
  }
  return out;
}

/// litOf is which of [labels] [highlights] light, all together.
Set<int> litOf(List<ChartHighlight> highlights, List<String> labels,
    List<double> Function(int by) valuesOf) {
  var reached = _Reach(labels, valuesOf);
  return {
    for (var h in highlights)
      if (!h.off) ...reached(h)
  };
}

/// _Reach is which of [labels] each highlight picks out. What highlights
/// share is worked out once for them all: the labels looked up by name,
/// and each column's numbers and their ranking, so many highlights over
/// many rows cost little more than one.
class _Reach {
  final List<String> labels;
  final List<double> Function(int by) valuesOf;

  _Reach(this.labels, this.valuesOf);

  late final Map<String, List<int>> _byName = () {
    var index = <String, List<int>>{};
    for (var (i, l) in labels.indexed) {
      (index[l.trim().toLowerCase()] ??= []).add(i);
    }
    return index;
  }();
  final _values = <int, List<double>>{};
  final _ranked = <int, List<int>>{};

  List<double> _column(int by) => _values[by] ??= valuesOf(by);

  /// _rank is the rows with a number in column [by], largest first; ties
  /// keep the sheet's order (Dart's sort is not stable).
  List<int> _rank(int by) => _ranked[by] ??= () {
        var v = _column(by);
        return [
          for (var i = 0; i < labels.length; i++)
            if (i < v.length && !v[i].isNaN) i
        ]..sort((a, b) {
            var c = v[b].compareTo(v[a]);
            return c != 0 ? c : a.compareTo(b);
          });
      }();

  Iterable<int> call(ChartHighlight h) {
    switch (h.reach) {
      case ChartReach.one:
        return _byName[h.who.trim().toLowerCase()] ?? const [];
      case ChartReach.top:
      case ChartReach.bottom:
        var order = _rank(h.by);
        var n = h.n.clamp(0, order.length);
        return h.reach == ChartReach.top
            ? order.take(n)
            : order.skip(order.length - n);
      case ChartReach.when:
        var v = _column(h.by);
        return [
          for (var i = 0; i < labels.length && i < v.length; i++)
            if (!v[i].isNaN && h.op.holds(v[i], h.value)) i
        ];
    }
  }
}

/// ChartNoteKind is a note on a chart: a line at a value or the average, a
/// band behind places, a word over a mark, or, bound by name, a callout, an
/// arrow, or a bracket saying a gap. Each follows its mark through
/// refreshes and draws on once the chart has arrived.
enum ChartNoteKind { line, band, label, callout, arrow, bracket }

/// ChartNote is something written or drawn on a chart beside its data: an
/// average line, a band behind 18th to 20th, a word over a bar.
@immutable
class ChartNote {
  final ChartNoteKind kind;

  /// text is its words: a line's and a band's label, a label's text.
  final String text;

  /// value is where a line crosses; NaN, the average of the first series.
  final double value;

  /// from and to are the places a band lies behind, from 1, as shown.
  final int from, to;

  /// who is the label of the mark a label is written over (a callout's or
  /// an arrow's mark; a bracket's first); [whom] a bracket's second.
  final String who;
  final String whom;

  final Color colour;
  final bool off;

  const ChartNote({
    this.kind = ChartNoteKind.line,
    this.text = "",
    this.value = double.nan,
    this.from = 1,
    this.to = 1,
    this.who = "",
    this.whom = "",
    this.colour = highlightColour,
    this.off = false,
  });

  ChartNote copyWith({
    ChartNoteKind? kind,
    String? text,
    double? value,
    int? from,
    int? to,
    String? who,
    String? whom,
    Color? colour,
    bool? off,
  }) =>
      ChartNote(
        kind: kind ?? this.kind,
        text: text ?? this.text,
        value: value ?? this.value,
        from: from ?? this.from,
        to: to ?? this.to,
        who: who ?? this.who,
        whom: whom ?? this.whom,
        colour: colour ?? this.colour,
        off: off ?? this.off,
      );

  /// mapColours maps its colour, hidden while it is switched off.
  ChartNote mapColours(ColourMap f) {
    var next = f(colour, shown: !off);
    return next == colour ? this : copyWith(colour: next);
  }

  Map<String, dynamic> toJson() => {
        "kind": kind.name,
        if (text.isNotEmpty) "text": text,
        if (kind == ChartNoteKind.line && !value.isNaN) "value": value,
        if (kind == ChartNoteKind.band) "from": from,
        if (kind == ChartNoteKind.band) "to": to,
        if (who.isNotEmpty) "who": who,
        if (whom.isNotEmpty) "whom": whom,
        "colour": colour.toARGB32(),
        if (off) "off": true,
      };

  static ChartNote? fromJson(Object? j) {
    if (j is! Map) return null;
    int n(String k, int or) => j[k] is num ? (j[k] as num).toInt() : or;
    return ChartNote(
      kind:
          ChartNoteKind.values.where((k) => k.name == j["kind"]).firstOrNull ??
              ChartNoteKind.line,
      text: jsonLabel(j["text"], ""),
      value: j["value"] is num ? (j["value"] as num).toDouble() : double.nan,
      from: n("from", 1),
      to: n("to", 1),
      who: jsonLabel(j["who"], ""),
      whom: jsonLabel(j["whom"], ""),
      colour: j["colour"] is int ? Color(j["colour"] as int) : highlightColour,
      off: j["off"] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChartNote &&
      other.kind == kind &&
      other.text == text &&
      (other.value == value || (other.value.isNaN && value.isNaN)) &&
      other.from == from &&
      other.to == to &&
      other.who == who &&
      other.whom == whom &&
      other.colour == colour &&
      other.off == off;

  @override
  int get hashCode => Object.hash(
      kind, text, value.isNaN ? -1 : value, from, to, who, whom, colour, off);
}

/// ChartStepsFollow is what moves a chart from step to step (chart_play.dart):
/// its own pace (ChartElement.play seconds each); the timeline's marks, a
/// step from each mark on (a Stop mark waits for a click, as a presentation
/// does); or the scenes (or pages), a step in each scene the chart is in.
enum ChartStepsFollow {
  time("Its own pace"),
  marks("Timeline marks"),
  scenes("Scenes or pages"),

  /// speech is a step per line of narration spoken (chart_story.dart).
  speech("The narration"),

  /// words is a step as the voice says its name, or a name it lights: the
  /// recorded voice's own word track (CanvasDocument.words; wordStarts).
  words("Words said");

  final String label;
  const ChartStepsFollow(this.label);
}

/// ChartStep is one step of a chart told in parts: its own title,
/// highlights, notes and date; the chart eases from step to step.
@immutable
class ChartStep {
  final String name;
  final String title;
  final List<ChartHighlight> highlights;
  final List<ChartNote> notes;

  /// at is the date it shows, playing through dates; empty, the last.
  final String at;

  const ChartStep({
    this.name = "",
    this.title = "",
    this.highlights = const [],
    this.notes = const [],
    this.at = "",
  });

  ChartStep copyWith({
    String? name,
    String? title,
    List<ChartHighlight>? highlights,
    List<ChartNote>? notes,
    String? at,
  }) =>
      ChartStep(
        name: name ?? this.name,
        title: title ?? this.title,
        highlights: highlights ?? this.highlights,
        notes: notes ?? this.notes,
        at: at ?? this.at,
      );

  ChartStep mapColours(ColourMap f) {
    var p = ColourPass(f);
    var highlights = p.list(this.highlights, (h) => h.mapColours(f));
    var notes = p.list(this.notes, (n) => n.mapColours(f));
    if (!p.changed) return this;
    return copyWith(highlights: highlights, notes: notes);
  }

  Map<String, dynamic> toJson() => {
        if (name.isNotEmpty) "name": name,
        if (title.isNotEmpty) "title": title,
        if (highlights.isNotEmpty)
          "highlights": [for (var h in highlights) h.toJson()],
        if (notes.isNotEmpty) "notes": [for (var n in notes) n.toJson()],
        if (at.isNotEmpty) "at": at,
      };

  static ChartStep? fromJson(Object? j) {
    if (j is! Map) return null;
    return ChartStep(
      name: jsonLabel(j["name"], ""),
      title: jsonLabel(j["title"], ""),
      highlights: jsonList(j["highlights"], ChartHighlight.fromJson,
          most: maxChartMarkings),
      notes: jsonList(j["notes"], ChartNote.fromJson, most: maxChartMarkings),
      at: jsonLabel(j["at"], ""),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChartStep &&
      other.name == name &&
      other.title == title &&
      listEquals(other.highlights, highlights) &&
      listEquals(other.notes, notes) &&
      other.at == at;

  @override
  int get hashCode => Object.hash(
      name, title, Object.hashAll(highlights), Object.hashAll(notes), at);
}
