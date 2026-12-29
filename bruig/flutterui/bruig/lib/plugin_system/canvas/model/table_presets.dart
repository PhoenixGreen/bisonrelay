import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:bruig/plugin_system/canvas/model/design_use.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_highlight.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/table_design.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';

// table_presets.dart is the Table tab's gallery: ten kinds of table, each
// with starting designs. A design sets the table's layout (header, lines,
// stripes, drawn columns, headings across) and emphasis as styles
// (TableRules) named "Design: ...", which the next design replaces; the
// cells, the user's own styles and the style's colours stay. Each design
// reads the table's own columns and says what it needs when they lack it.

/// TableShape is what a table's columns hold, for its designs.
class TableShape {
  final TableElement _t;
  TableShape(this._t);

  /// _columns is the table's column count, counted once.
  late final int _columns = _t.columnCount;

  List<String> _body(int c) => [
        for (var r = _t.headerRow ? 1 : 0; r < _t.rows.length; r++)
          _t.cell(r, c).trim(),
      ].where((v) => v.isNotEmpty).toList();

  bool _most(int c, bool Function(String) test) {
    var vs = _body(c);
    return vs.isNotEmpty && vs.where(test).length * 10 >= vs.length * 7;
  }

  /// _where is every column after the first that [test] says of.
  List<int> _where(bool Function(int c) test) => [
        for (var c = 1; c < _columns; c++)
          if (test(c)) c
      ];

  List<int> get _numbers => _where((c) => _most(c, _isNumber));
  int? get lastNumber => _numbers.isEmpty ? null : _numbers.last;

  /// yesNo leaves out 1 and 0: a column of them is more often a count.
  List<int> get yesNo => _where((c) =>
      _most(c, (v) => (tableYesNo(v) != null && !_isNumber(v)) || v == "-"));
  List<int> get results => _where((c) => _most(c, _result.hasMatch));
  List<int> get lists => _where((c) => _most(c, (v) {
        var parts = tableListParts(v);
        return parts.length > 1 && parts.every(_isNumber);
      }));
  List<int> get changes => _where((c) =>
      _changeHeading.hasMatch(columnKey(_t, c)) ||
      _most(c, (v) => v == "0" || ("+-−".contains(v[0]) && _isNumber(v))));
  List<int> get smallSteps => [
        for (var c in _numbers)
          if (_most(c, _step.hasMatch)) c
      ];

  /// lead is the first data row's key, for a design that lights one row:
  /// one with figures in it, not a heading over a group of rows.
  String get lead {
    for (var r = _t.headerRow ? 1 : 0; r < _t.rows.length; r++) {
      var filled = false;
      for (var c = 1; c < _columns; c++) {
        if (_t.cell(r, c).trim().isNotEmpty) filled = true;
      }
      if (filled) return _t.cell(r, 0).trim();
    }
    return "";
  }
}

bool _isNumber(String v) => tableNumber(v) != null;

// The patterns a column's values are read by, made once rather than once a
// value.
final _result = RegExp(r"^[WDL][\sWDL]*$");
final _changeHeading =
    RegExp(r"chang|moved|move|±|diff|vs|delta", caseSensitive: false);

/// _step is a whole step of 0 to 4 as typed, unsigned: a change of +2 is
/// not a Harvey ball's half.
final _step = RegExp(r"^[0-4]$");

/// TablePreset is one starting design for a kind of table.
class TablePreset {
  final String name, says;
  final List<DesignUse> uses;

  /// needs, when set, says what the table lacks for it; null, it can.
  final String? Function(TableShape)? needs;
  final TableElement Function(TableElement t, TableShape s) _apply;
  const TablePreset(this.name, this.says, this.uses, this._apply, {this.needs});
}

class TableKind {
  final String id, name, use;
  final List<TablePreset> presets;
  const TableKind(this.id, this.name, this.use, this.presets);
}

const _i = DesignUse.infographic, _v = DesignUse.video, _a = DesignUse.analysis;
const designPrefix = "Design: ";

/// _fresh is [t] with the last design's choices taken off: its styles
/// named "Design: ...", its drawn columns and headings across.
TableElement _fresh(TableElement t) => t.copyWith(
      rules: [
        for (var r in t.rules)
          if (!r.name.startsWith(designPrefix)) r
      ],
      columnKinds: const {},
      groupRows: false,
      cards: false,
      picked: -1,
      ribbon: "",
      headerRow: true,
      headerColumn: false,
      zebra: false,
      grid: TableGrid.horizontal,
      gridWidth: 1,
      showOutline: false,
    );

TableRule _rule(String name, TableRule r) =>
    r.copyWith(name: "$designPrefix$name");

/// _right is each column of numbers set on the right, its heading with it,
/// so a plain table's figures line up by their units.
List<TableRule> _right(TableElement t, TableShape s) => [
      for (var c in {...s._numbers, ...s.changes})
        _rule(
            "${columnKey(t, c)} on the right",
            TableRule(
                column: columnKey(t, c),
                style: const TableCellStyle(align: TextAlignSpec.right))),
    ];

TableElement _with(TableElement t, List<TableRule> rules,
        {Map<int, String> kinds = const {}}) =>
    t.copyWith(
        rules: [...t.rules, ...rules],
        columnKinds: {...t.columnKinds, ...kinds});

/// _boldLast is the last column of numbers in bold: a league's points.
List<TableRule> _boldLast(TableElement t, TableShape s) => s.lastNumber == null
    ? const []
    : [
        _rule(
            "${columnKey(t, s.lastNumber!)} in bold",
            TableRule(
                column: columnKey(t, s.lastNumber!),
                rows: ">1",
                style: const TableCellStyle(weight: 800))),
      ];

/// _lit is the first row picked out: tinted and bold, wherever it moves.
List<TableRule> _lit(TableElement t, TableShape s, Color tint) => s.lead.isEmpty
    ? const []
    : [
        _rule(
            "${s.lead} picked out",
            TableRule(
                keys: [s.lead],
                keyColumn: columnKey(t, 0),
                style: TableCellStyle(
                    background: tint,
                    weight: 700,
                    radius: 0,
                    inset: 0,
                    hug: false))),
      ];

/// _form is W, D and L as coloured boxes in a results column.
List<TableRule> _form(TableElement t, TableShape s) => [
      for (var c in s.results)
        for (var (w, colour) in const [
          ("W", tableRise),
          ("D", tableDraw),
          ("L", tableFall),
        ])
          _rule(
              "$w in ${columnKey(t, c)}",
              TableRule(
                  column: columnKey(t, c),
                  match: w,
                  how: TableMatch.word,
                  style: TableCellStyle(
                      background: colour,
                      textColor: const Color(0xFFFFFFFF),
                      weight: 700,
                      radius: 3,
                      inset: 2))),
    ];

/// _top is the first [n] rows larger and bold.
List<TableRule> _top(int n) => [
      _rule(
          "The first $n larger",
          TableRule(
              rows: "2:${n + 1}",
              style: const TableCellStyle(weight: 700, fontScale: 1.12))),
    ];

String? _needsResults(TableShape s) =>
    s.results.isEmpty ? "a column of results like W D L" : null;
String? _needsChanges(TableShape s) =>
    s.changes.isEmpty ? "a column of changes like +2 or −1" : null;
String? _needsLists(TableShape s) =>
    s.lists.isEmpty ? "a column of numbers like 3, 5, 8" : null;
String? _needsYesNo(TableShape s) =>
    s.yesNo.isEmpty ? "a column of yes and no" : null;
String? _needsSteps(TableShape s) =>
    s.smallSteps.isEmpty ? "a column of numbers 0 to 4" : null;
String? _needsNumbers(TableShape s) =>
    s._numbers.isEmpty ? "a column of numbers" : null;

final _tint = highlightColour.withAlpha(0x33);

final tableKinds = <TableKind>[
  TableKind(
      "league", "League table", "Standings: positions, results and points.", [
    TablePreset(
        "Broadcast standings",
        "Rounded panel, the top four marked, bold points, row by row.",
        [_v, _i], (t, s) {
      var f = _fresh(t).copyWith(cornerRadius: 10, turn: TableTurn.rows);
      return _with(f, [
        ..._boldLast(f, s),
        _rule(
            "The top four marked",
            TableRule(
                rows: "2:5",
                column: columnKey(f, 0),
                style: const TableCellStyle(
                    background: Color(0x552F6FDE),
                    radius: 0,
                    inset: 0,
                    hug: false))),
      ]);
    }),
    TablePreset("Newspaper", "Compact, hairlines only, bold points.", [_a],
        (t, s) => _with(_fresh(t).copyWith(gridWidth: 0.6), _boldLast(t, s))),
    TablePreset(
        "With form",
        "The results as W, D and L boxes; striped.",
        [_a, _i],
        (t, s) => _with(_fresh(t).copyWith(zebra: true),
            [..._boldLast(t, s), ..._form(t, s)]),
        needs: _needsResults),
    TablePreset(
        "Movers",
        "Places gained and lost as arrows.",
        [_v, _a],
        (t, s) => _with(_fresh(t), _boldLast(t, s),
            kinds: {for (var c in s.changes) c: "change"}),
        needs: _needsChanges),
    TablePreset(
        "One club lit",
        "The first club's row tinted and bold, wherever it goes.",
        [_a, _v],
        (t, s) => _with(_fresh(t), [..._boldLast(t, s), ..._lit(t, s, _tint)])),
  ]),
  TableKind(
      "leaderboard", "Leaderboard", "A ranked list: the top few stand out.", [
    TablePreset(
        "Podium",
        "The top three larger and bold; arriving one by one.",
        [_i, _v],
        (t, s) => _with(
            _fresh(t).copyWith(grid: TableGrid.none, turn: TableTurn.rows),
            _top(3))),
    TablePreset(
        "Striped",
        "Stripes for a long list, the last column bold.",
        [_a, _i],
        (t, s) => _with(_fresh(t).copyWith(zebra: true, grid: TableGrid.none),
            _boldLast(t, s))),
    TablePreset(
        "Results",
        "Changes up and down beside each.",
        [_a],
        (t, s) => _with(_fresh(t), _boldLast(t, s),
            kinds: {for (var c in s.changes) c: "change"}),
        needs: _needsChanges),
  ]),
  TableKind("plain", "Plain and clean",
      "Newspaper and report tables: few lines, numbers right.", [
    TablePreset(
        "Newsroom",
        "One rule under the header, hairlines, nothing else.",
        [_a],
        (t, s) => _with(_fresh(t).copyWith(gridWidth: 0.6), _right(t, s))),
    TablePreset(
        "Three rules",
        "No lines but under the header: the academic way.",
        [_a],
        (t, s) =>
            _with(_fresh(t).copyWith(grid: TableGrid.none), _right(t, s))),
    TablePreset(
        "One row lit",
        "The first row tinted and bold.",
        [_a, _v],
        (t, s) => _with(_fresh(t).copyWith(gridWidth: 0.6),
            [..._right(t, s), ..._lit(t, s, _tint)])),
    TablePreset(
        "In groups",
        "Rows with only a first cell become headings across.",
        [_a],
        (t, s) => _with(_fresh(t).copyWith(groupRows: true), _right(t, s))),
  ]),
  TableKind("heat", "Heatmap table", "Each number shaded by how high it is.", [
    TablePreset(
        "Shaded by column",
        "Every column of numbers shaded on its own scale.",
        [_a],
        (t, s) => _with(
            _fresh(t).copyWith(grid: TableGrid.all, gridWidth: 2), const [],
            kinds: {for (var c in s._numbers) c: "heat"}),
        needs: _needsNumbers),
    TablePreset(
        "Shaded, no lines",
        "The shades alone, no lines between.",
        [_i, _a],
        (t, s) => _with(_fresh(t).copyWith(grid: TableGrid.none), const [],
            kinds: {for (var c in s._numbers) c: "heat"}),
        needs: _needsNumbers),
    TablePreset(
        "Last column shaded",
        "Only the column that matters most.",
        [_a],
        (t, s) => _with(_fresh(t), const [],
            kinds: {if (s.lastNumber != null) s.lastNumber!: "heat"}),
        needs: _needsNumbers),
  ]),
  TableKind("charts", "Table with charts", "A small chart in the cells.", [
    TablePreset(
        "Sparklines",
        "Each row's numbers as a small line.",
        [_a],
        (t, s) => _with(_fresh(t), const [],
            kinds: {for (var c in s.lists) c: "spark"}),
        needs: _needsLists),
    TablePreset(
        "Up and down",
        "Changes as coloured arrows.",
        [_a, _v],
        (t, s) => _with(_fresh(t), const [],
            kinds: {for (var c in s.changes) c: "change"}),
        needs: _needsChanges),
  ]),
  TableKind("accounts", "Accounts", "Statements, budgets and price boards.", [
    TablePreset(
        "Statement",
        "Sections as headings across, the last column bold.",
        [_a],
        (t, s) => _with(_fresh(t).copyWith(groupRows: true, gridWidth: 0.6),
            _boldLast(t, s))),
    TablePreset(
        "Price board",
        "Changes in colour with arrows.",
        [_a, _v],
        (t, s) => _with(_fresh(t).copyWith(zebra: true), const [],
            kinds: {for (var c in s.changes) c: "change"}),
        needs: _needsChanges),
  ]),
  TableKind("compare", "Comparison", "Options against features.", [
    TablePreset(
        "Ticks",
        "Yes and no as ticks and crosses.",
        [_i, _a],
        (t, s) => _with(_fresh(t).copyWith(grid: TableGrid.all), const [],
            kinds: {for (var c in s.yesNo) c: "ticks"}),
        needs: _needsYesNo),
    TablePreset(
        "How much",
        "0 to 4 as part-filled circles.",
        [_a],
        (t, s) => _with(_fresh(t).copyWith(grid: TableGrid.all), const [],
            kinds: {for (var c in s.smallSteps) c: "harvey"}),
        needs: _needsSteps),
    TablePreset(
        "In groups",
        "Headings across for each group of features.",
        [_a],
        (t, s) => _with(
            _fresh(t).copyWith(groupRows: true, zebra: true), const [],
            kinds: {for (var c in s.yesNo) c: "ticks"})),
  ]),
  TableKind("scorecard", "Scorecard", "Measures against their targets.", [
    TablePreset(
        "Arrows",
        "Ahead or behind as arrows.",
        [_a, _v],
        (t, s) => _with(_fresh(t), const [],
            kinds: {for (var c in s.changes) c: "change"}),
        needs: _needsChanges),
    TablePreset(
        "How far along",
        "0 to 4 as part-filled circles.",
        [_i, _a],
        (t, s) => _with(_fresh(t), const [],
            kinds: {for (var c in s.smallSteps) c: "harvey"}),
        needs: _needsSteps),
  ]),
  TableKind("fixtures", "Fixtures", "Who plays whom, and when.", [
    TablePreset(
        "By date",
        "Dates as headings across, one row a match.",
        [_i, _v],
        (t, s) => _fresh(t)
            .copyWith(groupRows: true, grid: TableGrid.none, zebra: true)),
    TablePreset(
        "Repeats merged",
        "A repeated date or group as one tall cell.",
        [_a],
        (t, s) => _fresh(t)
            .copyWith(grid: TableGrid.all, columnKinds: const {0: "merge"})),
  ]),
  TableKind("plans", "Plans", "Tiers side by side.", [
    TablePreset(
        "Cards",
        "Each plan a card of its own, the middle one raised with a ribbon.",
        [_i, _v],
        (t, s) => _fresh(t).copyWith(
            cards: true,
            picked: t.columnCount > 1 ? math.max(1, t.columnCount ~/ 2) : -1,
            ribbon: "Most popular",
            cornerRadius: 10,
            columnKinds: {for (var c in s.yesNo) c: "ticks"})),
    TablePreset(
        "Ticks, one lit",
        "Ticks for what each has; the first row bold.",
        [_i, _a],
        (t, s) => _with(
            _fresh(t).copyWith(grid: TableGrid.all, cornerRadius: 10), _top(1),
            kinds: {for (var c in s.yesNo) c: "ticks"}),
        needs: _needsYesNo),
  ]),
];

/// presetTable is [preset] on [t]: its design, the cells kept.
TableElement presetTable(TablePreset preset, TableElement t) =>
    preset._apply(t, TableShape(t));
