import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_highlight.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/tabular_text.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';

// table_design.dart is what the Data Studio's Table tab says about a
// table's rules, which it calls styles: what part was clicked, what each
// rule reaches, what to call it, and whether it changes anything visible.
// Words rather than the rule language: "Points column · bold" stands for
// {col: "Points", style: {weight: 700}}.

/// TablePart is one part of a table: the whole of it, its header row, a
/// column, a row, a cell, or one of its rules. Rows count as the table's
/// own rows do, the header (if it has one) being row 0.
sealed class TablePart {
  const TablePart();

  static const table = WholeTablePart._();
  static const header = HeaderPart._();
  const factory TablePart.column(int col) = ColumnPart;
  const factory TablePart.row(int row) = RowPart;
  const factory TablePart.cell(int row, int col) = CellPart;
  const factory TablePart.rule(int index) = RulePart;
}

/// WholeTablePart is the whole table; there is one ([TablePart.table]).
final class WholeTablePart extends TablePart {
  const WholeTablePart._();
}

/// HeaderPart is the header row; there is one ([TablePart.header]).
final class HeaderPart extends TablePart {
  const HeaderPart._();
}

/// ColumnPart is column [col], counted from zero.
final class ColumnPart extends TablePart {
  final int col;
  const ColumnPart(this.col);

  @override
  bool operator ==(Object other) => other is ColumnPart && other.col == col;

  @override
  int get hashCode => Object.hash(ColumnPart, col);
}

/// RowPart is row [row], the header (if there is one) being row 0.
final class RowPart extends TablePart {
  final int row;
  const RowPart(this.row);

  @override
  bool operator ==(Object other) => other is RowPart && other.row == row;

  @override
  int get hashCode => Object.hash(RowPart, row);
}

/// CellPart is the cell at [row], [col].
final class CellPart extends TablePart {
  final int row, col;
  const CellPart(this.row, this.col);

  @override
  bool operator ==(Object other) =>
      other is CellPart && other.row == row && other.col == col;

  @override
  int get hashCode => Object.hash(CellPart, row, col);
}

/// RulePart is rule [index] of the table's [TableElement.rules].
final class RulePart extends TablePart {
  final int index;
  const RulePart(this.index);

  @override
  bool operator ==(Object other) => other is RulePart && other.index == index;

  @override
  int get hashCode => Object.hash(RulePart, index);
}

/// _lookShows is whether a look changes anything you would see: a fill, a
/// border, its words' colour, size, weight, spacing or place, or hiding
/// them. Corners, insets and nudges change nothing on their own.
bool _lookShows(TableCellStyle s) =>
    s.paintsBox ||
    s.changesType ||
    s.letterWidth != 0 ||
    s.textPad != 0 ||
    s.redact;

/// ruleCells is every (row, column) [rule] reaches in [t], on or off.
List<(int, int)> ruleCells(TableElement t, TableRule rule) {
  var columns = rule.columnsOf(t, t.columnCount);
  return [
    for (var r = 0; r < t.rows.length; r++)
      if (rule.reachesRow(t, r))
        for (var c in columns)
          if (_finds(t, rule, r, c)) (r, c)
  ];
}

/// _finds is whether [rule], reaching cell [r], [c], finds its words there:
/// a rule with none finds every cell it reaches.
bool _finds(TableElement t, TableRule rule, int r, int c) =>
    rule.match.isEmpty || rule.runsIn(t.cell(r, c)).isNotEmpty;

/// ruleIdle says why a rule does nothing, or null when it does something:
/// it finds no cell (its words are nowhere in the table, or its rows or
/// column are not there), or nothing about its look shows.
String? ruleIdle(TableElement t, TableRule rule) {
  if (ruleCells(t, rule).isEmpty) {
    return rule.match.isNotEmpty
        ? "“${rule.match}” is nowhere it looks"
        : "It reaches no cells";
  }
  if (!_lookShows(rule.look)) return "It changes nothing you can see";
  return null;
}

/// rulesAt is the rules on one cell in applying order: later ones win.
List<int> rulesAt(TableElement t, int row, int col) => [
      for (var (i, rule) in t.rules.indexed)
        if (rule.reaches(t, row, col) && _finds(t, rule, row, col)) i
    ];

/// rulesOnColumn and rulesOnRow are the rules reaching a column or row.
List<int> rulesOnColumn(TableElement t, int col) => [
      for (var (i, rule) in t.rules.indexed)
        if (rule.matchesColumn(t, col) &&
            Iterable.generate(t.rows.length)
                .any((r) => rule.reachesRow(t, r) && _finds(t, rule, r, col)))
          i
    ];
List<int> rulesOnRow(TableElement t, int row) => [
      for (var (i, rule) in t.rules.indexed)
        if (rule.reachesRow(t, row) &&
            rule
                .columnsOf(t, t.columnCount)
                .any((c) => _finds(t, rule, row, c)))
          i
    ];

/// spanWords says a range in the rule language as words. [what] is "row" or
/// "column"; [header] is whether row 1 is the header.
String spanWords(String spec, String what, {bool header = false}) {
  var text = spec.trim();
  if (text.isEmpty) return "every $what";
  String one(int n) => header && what == "row"
      ? (n == 1 ? "the header" : _ordinal(n - 1))
      : "$what $n";
  if (text.startsWith(">")) {
    var n = int.tryParse(text.substring(1).trim());
    if (n == null) return "no ${what}s (“$text” can't be read)";
    if (header && what == "row" && n == 1) return "every row but the header";
    return "${what}s after ${one(n)}";
  }
  if (text.startsWith("<")) {
    var n = int.tryParse(text.substring(1).trim());
    if (n == null) return "no ${what}s (“$text” can't be read)";
    return "${what}s before ${one(n)}";
  }
  if (text.contains(":")) {
    var parts = text.split(":");
    var a = int.tryParse(parts.first.trim()),
        b = int.tryParse(parts.last.trim());
    if (a == null || b == null) return "no ${what}s (“$text” can't be read)";
    if (header && what == "row") {
      return "${_ordinal(math.min(a, b) - 1)} to ${_ordinal(math.max(a, b) - 1)}";
    }
    return "${what}s ${math.min(a, b)}–${math.max(a, b)}";
  }
  var n = int.tryParse(text);
  return n == null ? "no ${what}s (“$text” can't be read)" : one(n);
}

/// _ordinal is 1st, 2nd, 3rd, 4th, 11th, 21st.
String _ordinal(int n) {
  if (n <= 0) return "$n";
  var teen = (n % 100) >= 11 && (n % 100) <= 13;
  var end = teen
      ? "th"
      : switch (n % 10) { 1 => "st", 2 => "nd", 3 => "rd", _ => "th" };
  return "$n$end";
}

/// ruleReach says what [rule] reaches: its column, its rows and its words.
String ruleReach(TableElement t, TableRule rule) {
  var col = rule.column.trim();
  var colWords = col.isEmpty
      ? "every column"
      : t.columnByName(col) != null
          ? "$col column"
          : spanWords(col, "column");
  var rowWords = spanWords(rule.rows, "row", header: t.headerRow);
  if (t.headerRow && rule.rows.trim() == ">1") rowWords = "every row";
  if (rule.keys.isNotEmpty) {
    rowWords = rule.rows.trim().isEmpty || rule.rows.trim() == ">1"
        ? "${_keysWords(rule.keys)}, wherever ${rule.keys.length == 1 ? "it is" : "they are"}"
        : "${_keysWords(rule.keys)} in $rowWords";
  }
  var parts = [colWords, rowWords];
  var w = rule.when;
  if (w != null) parts.add("where ${whenWords(w)}");
  if (rule.match.isNotEmpty) {
    parts.add(switch (rule.how) {
      TableMatch.cell => "“${rule.match}”",
      TableMatch.word => "the word “${rule.match}”",
      TableMatch.anywhere => "“${rule.match}” anywhere",
    });
  }
  return parts.join(" · ");
}

/// _keysWords says the rows a rule follows: "Arsenal", "Arsenal and
/// Chelsea", "Arsenal, Chelsea and 2 more".
String _keysWords(List<String> keys) {
  if (keys.isEmpty) return "";
  if (keys.length == 1) return keys.first;
  if (keys.length == 2) return "${keys[0]} and ${keys[1]}";
  if (keys.length == 3) return "${keys[0]}, ${keys[1]} and ${keys[2]}";
  return "${keys[0]}, ${keys[1]} and ${keys.length - 2} more";
}

/// whenWords says a number condition: "Points is 9 or more".
String whenWords(TableWhen w) {
  var v = numText(w.value);
  return "${w.column} ${w.op.sentence(v.isEmpty ? "${w.value}" : v)}";
}

/// _colourWord names a colour roughly, as you would say it.
String _colourWord(Color c) {
  var hsl = HSLColor.fromColor(c.withValues(alpha: 1));
  var l = hsl.lightness, s = hsl.saturation, h = hsl.hue;
  if (s < 0.12 || l < 0.08 || l > 0.95) {
    if (l < 0.12) return "black";
    if (l > 0.9) return "white";
    return l < 0.4
        ? "dark grey"
        : l > 0.7
            ? "light grey"
            : "grey";
  }
  var name = h < 15 || h >= 345
      ? "red"
      : h < 36
          ? "orange"
          : h < 65
              ? "gold"
              : h < 165
                  ? "green"
                  : h < 195
                      ? "teal"
                      : h < 255
                          ? "blue"
                          : h < 290
                              ? "violet"
                              : "pink";
  return l < 0.3
      ? "dark $name"
      : l > 0.75
          ? "pale $name"
          : name;
}

/// _lookWords says what [s] does, shortly: "green fill, bold, larger".
String _lookWords(TableCellStyle s) {
  var out = <String>[];
  if (s.redact) out.add("words hidden");
  if (s.background.a > 0) {
    out.add(
        "${_colourWord(s.background)} ${s.hug || s.inset > 0 ? "box" : "fill"}");
  }
  if (s.borderColor.a > 0 && s.borderWidth > 0) {
    var sides = s.sides;
    var where = s.allSides
        ? "border"
        : [
            if (sides[0]) "line above",
            if (sides[2]) "line under",
            if (sides[1] || sides[3]) "side lines",
          ].join(", ");
    out.add("${_colourWord(s.borderColor)} $where");
  }
  if (s.textColor.a > 0) out.add("${_colourWord(s.textColor)} words");
  if (s.weight >= 600) out.add("bold");
  if (s.weight > 0 && s.weight <= 300) out.add("light");
  if (s.fontScale > 1.01) out.add("larger");
  if (s.fontScale < 0.99) out.add("smaller");
  if (s.letterWidth != 0 || s.letterSpacing != 0) out.add("spaced");
  if (s.align != null) out.add("to the ${s.align!.name}");
  if (s.verticalAlign case var v?) {
    out.add(
        v == VerticalAlignSpec.middle ? "in the middle" : "to the ${v.name}");
  }
  if (s.textPad != 0) out.add("margin");
  return out.isEmpty ? "no change" : out.join(", ");
}

/// ruleName is rule [index]'s own name, else its reach and look in words.
String ruleName(TableElement t, int index) {
  var rule = t.rules[index];
  if (rule.name.trim().isNotEmpty) return rule.name.trim();
  var look = _lookWords(rule.look);
  if (rule.match.isNotEmpty) {
    var col = rule.column.trim();
    return "“${rule.match}”${col.isEmpty ? "" : " in ${_short(t, col)}"} · $look";
  }
  var w = rule.when;
  if (rule.keys.isNotEmpty) {
    var col = rule.column.trim();
    return "${_keysWords(rule.keys)}${col.isEmpty ? "'s row" : "'s ${_short(t, col)}"} · $look";
  }
  if (w != null) {
    var col = rule.column.trim();
    return "${_capital(whenWords(w))}${col.isEmpty ? " (rows)" : col.toLowerCase() == w.column.toLowerCase() ? "" : " · ${_short(t, col)}"} · $look";
  }
  if (rule.column.trim().isEmpty) {
    return "${_capital(spanWords(rule.rows, "row", header: t.headerRow))} · $look";
  }
  return "${_capital(_short(t, rule.column.trim()))} · $look";
}

String _short(TableElement t, String col) =>
    t.columnByName(col) != null ? col : spanWords(col, "column");

String _capital(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// ruleGroups puts [t]'s rules under headings, as the Table tab lists
/// them: those about whole rows; a group for each column with three or more;
/// the other columns together; then words. Each rule once, in order.
List<(String, List<int>)> ruleGroups(TableElement t) {
  var rows = <int>[], words = <int>[], byCol = <String, List<int>>{};
  for (var (i, rule) in t.rules.indexed) {
    if (rule.column.trim().isEmpty && rule.match.isEmpty) {
      rows.add(i);
    } else if (rule.column.trim().isEmpty) {
      words.add(i);
    } else {
      (byCol[rule.column.trim().toLowerCase()] ??= []).add(i);
    }
  }
  var other = <int>[];
  var out = <(String, List<int>)>[if (rows.isNotEmpty) ("Whole rows", rows)];
  for (var MapEntry(:key, :value) in byCol.entries) {
    if (value.length >= 3 && key.isNotEmpty) {
      out.add((
        "${_capital(_short(t, t.rules[value.first].column.trim()))}"
            "${t.columnByName(key) != null ? " column" : ""}",
        value
      ));
    } else {
      other.addAll(value);
    }
  }
  other.sort();
  if (other.isNotEmpty) {
    out.add((
      out.length > (rows.isEmpty ? 0 : 1) ? "Other columns" : "Columns",
      other
    ));
  }
  if (words.isNotEmpty) out.add(("Words anywhere", words));
  return out;
}

/// keyColumnOf is the column that names a table's rows -- a team, a player,
/// a coin -- for rules that follow a row as it moves: one headed as names
/// are, else the column of the longest distinct words. -1 when none is.
int keyColumnOf(TableElement t) {
  var head = t.header;
  const named = ["team", "club", "name", "player", "country", "coin", "who"];
  for (var (i, h) in head.indexed) {
    if (named.contains(h.trim().toLowerCase())) return i;
  }
  var best = -1;
  var bestLength = 0.0;
  var start = t.headerRow ? 1 : 0;
  var columns = t.columnCount;
  for (var c = 0; c < columns; c++) {
    var words = [
      for (var r = start; r < t.rows.length; r++) t.cell(r, c).trim()
    ];
    if (words.isEmpty || words.any((w) => w.isEmpty)) continue;
    if (words.any((w) => tableNumber(w) != null)) continue;
    if (words.toSet().length != words.length) continue;
    var length = words.fold(0, (a, w) => a + w.length) / words.length;
    if (length > bestLength) {
      best = c;
      bestLength = length;
    }
  }
  return best;
}

/// ReachOption is one answer to "what should the new rule reach?", offered
/// from what was clicked: its words, and the rule it starts as.
class ReachOption {
  final String label;
  final TableRule rule;
  const ReachOption(this.label, this.rule);
}

/// columnKey is how a rule names column [col]: its heading, or its number.
String columnKey(TableElement t, int col) {
  var head = t.header;
  var name = col < head.length ? head[col].trim() : "";
  return name.isEmpty ? "${col + 1}" : name;
}

/// reachOptions is what a new rule could reach, from a click on [from]: a
/// cell offers that team's cell or row (following it), the row by place
/// (staying put), the column, a number condition from the cell, and each
/// short word in it; a row tab, the team's row or the place; a column tab,
/// the column. [rows], picked with shift, offers them by place or by who.
List<ReachOption> reachOptions(TableElement t, TablePart from,
    {List<int> rows = const []}) {
  var k = keyColumnOf(t);
  if (rows.length > 1) return _shiftOptions(t, k, rows);
  return switch (from) {
    CellPart(:var row, :var col) => _cellOptions(t, k, row, col),
    RowPart(:var row) => _rowOptions(t, k, row),
    ColumnPart(:var col) => _columnOptions(t, col),
    HeaderPart() => const [ReachOption("The header row", TableRule(rows: "1"))],
    WholeTablePart() => [
        ReachOption(t.headerRow ? "Every row but the header" : "Every row",
            TableRule(rows: t.headerRow ? ">1" : "")),
      ],
    RulePart() => const [],
  };
}

/// _keyAt is what row [row] of [t] says in its names column [k], or empty
/// where it has none.
String _keyAt(TableElement t, int k, int row) =>
    k < 0 ? "" : t.cell(row, k).trim();

/// _place says row [row] of [t] by its place: "3rd" below a header,
/// "row 3" without one.
String _place(TableElement t, int row) =>
    t.headerRow ? _ordinal(row) : "row ${row + 1}";

/// _followed is the option of [who]'s row, wherever it moves, in names
/// column [k].
ReachOption _followed(TableElement t, int k, String who) => ReachOption(
    "$who's row, wherever $who is",
    TableRule(keys: [who], keyColumn: columnKey(t, k)));

/// _placed is the option of row [row] by its place, whoever is there.
ReachOption _placed(TableElement t, int row) => ReachOption(
    "The ${_place(t, row)} row, whoever is there",
    TableRule(rows: "${row + 1}"));

/// _shiftOptions is what [rows], picked with shift, could be reached as:
/// by place where they run unbroken, and by who where all are below the
/// header and [t] has a names column [k].
List<ReachOption> _shiftOptions(TableElement t, int k, List<int> rows) {
  var sorted = [...rows]..sort();
  var runs = sorted.last - sorted.first + 1 == sorted.length;
  return [
    if (runs)
      ReachOption(
          "${_capital(_place(t, sorted.first))} to ${_place(t, sorted.last)}, whoever is there",
          TableRule(rows: "${sorted.first + 1}:${sorted.last + 1}")),
    if (k >= 0 && sorted.every((r) => !t.isHeaderRow(r)))
      ReachOption(
          "${_keysWords([
                for (var r in sorted) _keyAt(t, k, r)
              ])}, wherever they are",
          TableRule(
              keys: [for (var r in sorted) _keyAt(t, k, r)],
              keyColumn: columnKey(t, k))),
  ];
}

/// _cellOptions is what a click on cell [row], [col] offers: a heading,
/// its column's or the header's; else its row's cell or row by who, the
/// row by place, the column, its number as a condition, and each short
/// word in it.
List<ReachOption> _cellOptions(TableElement t, int k, int row, int col) {
  var colKey = columnKey(t, col), colName = t.columnName(col);
  if (t.isHeaderRow(row)) {
    return [
      ReachOption("The $colName heading", TableRule(column: colKey, rows: "1")),
      const ReachOption("The header row", TableRule(rows: "1")),
    ];
  }
  var who = _keyAt(t, k, row);
  var n = tableNumber(t.cell(row, col));
  var v = n == null ? "" : numText(n);
  return [
    if (who.isNotEmpty && col != k)
      ReachOption("$who's $colName, wherever $who is",
          TableRule(column: colKey, keys: [who], keyColumn: columnKey(t, k))),
    if (who.isNotEmpty) _followed(t, k, who),
    _placed(t, row),
    ReachOption("The $colName column",
        TableRule(column: colKey, rows: t.headerRow ? ">1" : "")),
    if (n != null && t.header.isNotEmpty) ...[
      ReachOption(
          "$colName $v or more",
          TableRule(
              column: colKey, when: TableWhen(colKey, CompareOp.atLeast, n))),
      ReachOption("Rows where $colName is $v or more",
          TableRule(when: TableWhen(colKey, CompareOp.atLeast, n))),
    ],
    for (var w in _shortWords(t.cell(row, col)))
      ReachOption("Every “$w” in $colName",
          TableRule(column: colKey, match: w, how: TableMatch.word)),
  ];
}

/// _shortWords is each different word of three letters or fewer in a cell
/// of several words, the first four.
List<String> _shortWords(String cell) {
  var words = cell.trim().split(_space);
  if (words.length < 2) return const [];
  var seen = <String>{};
  var out = <String>[];
  for (var w in words) {
    if (w.isEmpty || w.length > 3 || !seen.add(w)) continue;
    if (seen.length > 4) break;
    out.add(w);
  }
  return out;
}

/// _rowOptions is what a click on row [row]'s tab offers: who is in it,
/// wherever it moves, and its place.
List<ReachOption> _rowOptions(TableElement t, int k, int row) {
  var who = _keyAt(t, k, row);
  return [
    if (who.isNotEmpty) _followed(t, k, who),
    _placed(t, row),
  ];
}

/// _columnOptions is what a click on column [col]'s tab offers: the column
/// below its heading, and the heading.
List<ReachOption> _columnOptions(TableElement t, int col) => [
      ReachOption("The ${t.columnName(col)} column",
          TableRule(column: columnKey(t, col), rows: t.headerRow ? ">1" : "")),
      if (t.headerRow)
        ReachOption(
            "Its heading", TableRule(column: columnKey(t, col), rows: "1")),
    ];

/// lookFor is the look a new rule starts with, so it shows at once: a pale
/// gold fill for rows and cells, a gold box round words.
TableCellStyle lookFor(TableRule rule) => rule.match.isNotEmpty
    ? const TableCellStyle(background: highlightColour, hug: true, inset: 2)
    : TableCellStyle(
        background: highlightColour.withAlpha(0x40),
        hug: false,
        inset: 0,
        radius: 0);

final _space = RegExp(r"\s+");
