import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/design_use.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_highlight.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/table_design.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';

// table_presets.dart is the Table tab's gallery: ten kinds of table, each
// with starting designs. A design sets the table's layout (header, lines,
// stripes, corners, arrival, drawn columns, headings across, cards) and
// emphasis as rules of its own (TableRule.fromDesign), all of which the
// next design replaces; the cells, the user's own rules and the style's
// colours stay. Each design reads the table's own columns and says what it
// needs when they lack it.

/// TableShape is what a table's columns hold, for its designs.
class TableShape {
  final TableElement _t;
  TableShape(this._t);

  /// _columns is the table's column count, counted once.
  late final int _columns = _t.columnCount;

  /// _key is the column naming the rows (keyColumnOf), or the first where
  /// none does: a design looks for figures in the others.
  late final int _key = math.max(0, keyColumnOf(_t));

  /// _body is column [c]'s filled cells below the header.
  List<String> _body(int c) => [
        for (var r = _t.headerRow ? 1 : 0; r < _t.rows.length; r++)
          _t.cell(r, c).trim(),
      ].where((v) => v.isNotEmpty).toList();

  /// _most is whether [test] holds of seven in ten of column [c]'s cells.
  bool _most(int c, bool Function(String) test) {
    var vs = _body(c);
    return vs.isNotEmpty && vs.where(test).length * 10 >= vs.length * 7;
  }

  /// _where is every column but the names column that [test] says of.
  List<int> _where(bool Function(int c) test) => [
        for (var c = 0; c < _columns; c++)
          if (c != _key && test(c)) c
      ];

  List<int> get _numbers => _where((c) => _most(c, _isNumber));
  int? get _lastNumber => _numbers.isEmpty ? null : _numbers.last;

  /// _yesNo leaves out 1 and 0: a column of them is more often a count.
  List<int> get _yesNo => _where((c) =>
      _most(c, (v) => (tableYesNo(v) != null && !_isNumber(v)) || v == "-"));
  List<int> get _results => _where((c) => _most(c, _result.hasMatch));
  List<int> get _lists => _where((c) => _most(c, (v) {
        var parts = tableListParts(v);
        return parts.length > 1 && parts.every(_isNumber);
      }));
  List<int> get _changes => _where((c) =>
      _changeHeading.hasMatch(columnKey(_t, c)) ||
      _most(c, (v) => v == "0" || ("+-−".contains(v[0]) && _isNumber(v))));
  List<int> get _smallSteps => [
        for (var c in _numbers)
          if (_most(c, _step.hasMatch)) c
      ];

  /// _lead is the first data row's name, for a design that lights one row:
  /// one with figures in it, not a heading over a group of rows.
  String get _lead {
    for (var r = _t.headerRow ? 1 : 0; r < _t.rows.length; r++) {
      var filled = false;
      for (var c = 0; c < _columns; c++) {
        if (c != _key && _t.cell(r, c).trim().isNotEmpty) filled = true;
      }
      if (filled) return _t.cell(r, _key).trim();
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

/// TablePreset is one starting design for a kind of table: its name, what
/// it says it does, what it suits, and the design it lays on a table.
class TablePreset {
  final String name, says;
  final List<DesignUse> uses;

  /// needs, when set, says what the table lacks for it; null, it can.
  final String? Function(TableShape)? needs;
  final _Design Function(TableElement t, TableShape s) _design;
  const TablePreset(this.name, this.says, this.uses, this._design,
      {this.needs});
}

/// TableKind is one kind of table in the gallery: its id (which names its
/// designs' kept pictures), its name, what it is for, and its designs.
class TableKind {
  final String id, name, use;
  final List<TablePreset> presets;
  const TableKind(this.id, this.name, this.use, this.presets);
}

/// _i, _v and _a are what a design suits, shortly: infographics, video and
/// analysis.
const _i = DesignUse.infographic, _v = DesignUse.video, _a = DesignUse.analysis;

/// _Design is all a design sets, each field at what a table has under no
/// design until a design says otherwise: laid over the table whole
/// ([_laid]), so the next design leaves nothing of the last.
class _Design {
  final bool zebra, groupRows, cards;
  final TableGrid grid;
  final double gridWidth;

  /// cornerRadius is null for the table's data style's corners, or a new
  /// table's.
  final double? cornerRadius;
  final TableTurn turn;
  final int? picked;
  final String ribbon;
  final Map<int, TableCellKind> kinds;

  /// rules are the design's own, after the user's.
  final List<TableRule> rules;

  const _Design({
    this.zebra = false,
    this.groupRows = false,
    this.cards = false,
    this.grid = TableGrid.horizontal,
    this.gridWidth = 1,
    this.cornerRadius,
    this.turn = TableTurn.together,
    this.picked,
    this.ribbon = "",
    this.kinds = const {},
    this.rules = const [],
  });
}

/// _plain is a new table, whose corners a design with none of its own and
/// no data style leaves.
const _plain = TableElement(ElementBase(id: ""));

/// _laid is [t] in design [d]: every field a design sets, set, and the
/// last design's rules replaced by [d]'s.
TableElement _laid(TableElement t, _Design d) => t.copyWith(
      rules: [
        for (var r in t.rules)
          if (!r.fromDesign) r,
        for (var r in d.rules) r.copyWith(fromDesign: true),
      ],
      columnKinds: d.kinds,
      groupRows: d.groupRows,
      cards: d.cards,
      picked: d.picked,
      noPicked: d.picked == null,
      ribbon: d.ribbon,
      headerRow: true,
      headerColumn: false,
      zebra: d.zebra,
      grid: d.grid,
      gridWidth: d.gridWidth,
      showOutline: false,
      cornerRadius: d.cornerRadius ??
          dataStyleNamed(t.dataStyle)?.round ??
          _plain.cornerRadius,
      turn: d.turn,
    );

/// _right is each column of numbers set on the right, its heading with it,
/// so a plain table's figures line up by their units.
List<TableRule> _right(TableElement t, TableShape s) => [
      for (var c in {...s._numbers, ...s._changes})
        TableRule(
            name: "${columnKey(t, c)} on the right",
            column: columnKey(t, c),
            look: const TableCellStyle(align: TextAlignSpec.right)),
    ];

/// _boldLast is the last column of numbers in bold: a league's points.
List<TableRule> _boldLast(TableElement t, TableShape s) => [
      if (s._lastNumber case var c?)
        TableRule(
            name: "${columnKey(t, c)} in bold",
            column: columnKey(t, c),
            rows: ">1",
            look: const TableCellStyle(weight: 800)),
    ];

/// _lit is the first row picked out by its name: tinted and bold, wherever
/// it moves.
List<TableRule> _lit(TableElement t, TableShape s, Color tint) => [
      if (s._lead.isNotEmpty)
        TableRule(
            name: "${s._lead} picked out",
            keys: [s._lead],
            keyColumn: columnKey(t, s._key),
            look: TableCellStyle(
                background: tint,
                weight: 700,
                radius: 0,
                inset: 0,
                hug: false)),
    ];

/// _form is W, D and L as coloured boxes in a results column.
List<TableRule> _form(TableElement t, TableShape s) => [
      for (var c in s._results)
        for (var (w, colour) in const [
          ("W", tableRise),
          ("D", tableDraw),
          ("L", tableFall),
        ])
          TableRule(
              name: "$w in ${columnKey(t, c)}",
              column: columnKey(t, c),
              match: w,
              how: TableMatch.word,
              look: TableCellStyle(
                  background: colour,
                  textColor: const Color(0xFFFFFFFF),
                  weight: 700,
                  radius: 3,
                  inset: 2)),
    ];

/// _top is the first [n] rows larger and bold.
List<TableRule> _top(int n) => [
      TableRule(
          name: "The first $n larger",
          rows: "2:${n + 1}",
          look: const TableCellStyle(weight: 700, fontScale: 1.12)),
    ];

/// _underHeader is one rule under the header and no other line, in the
/// table's edge colour: along the top of the first row below it, as a
/// rule a design adds draws inside the rows it reaches.
List<TableRule> _underHeader(TableElement t) => [
      TableRule(
          name: "A rule under the header",
          rows: "2",
          look: TableCellStyle(
              borderColor: t.edgeColour,
              borderWidth: 1,
              sides: const [true, false, false, false],
              radius: 0,
              inset: 0,
              hug: false)),
    ];

/// _drawn is each of [columns] drawn as [kind].
Map<int, TableCellKind> _drawn(Iterable<int> columns, TableCellKind kind) =>
    {for (var c in columns) c: kind};

String? _needsResults(TableShape s) =>
    s._results.isEmpty ? "a column of results like W D L" : null;
String? _needsChanges(TableShape s) =>
    s._changes.isEmpty ? "a column of changes like +2 or −1" : null;
String? _needsLists(TableShape s) =>
    s._lists.isEmpty ? "a column of numbers like 3, 5, 8" : null;
String? _needsYesNo(TableShape s) =>
    s._yesNo.isEmpty ? "a column of yes and no" : null;
String? _needsSteps(TableShape s) =>
    s._smallSteps.isEmpty ? "a column of numbers 0 to 4" : null;
String? _needsNumbers(TableShape s) =>
    s._numbers.isEmpty ? "a column of numbers" : null;

/// _tint is the pale gold a lit row is filled with.
final _tint = highlightColour.withAlpha(0x33);

/// tableKinds is the gallery: each kind of table, in the order it lists
/// them.
final tableKinds = <TableKind>[
  _leagueKind,
  _leaderboardKind,
  _plainKind,
  _heatKind,
  _chartsKind,
  _accountsKind,
  _compareKind,
  _scorecardKind,
  _fixturesKind,
  _plansKind,
];

final _leagueKind = TableKind(
    "league", "League table", "Standings: positions, results and points.", [
  TablePreset(
      "Broadcast standings",
      "Rounded panel, the top four marked, bold points, row by row.",
      [_v, _i],
      (t, s) => _Design(cornerRadius: 10, turn: TableTurn.rows, rules: [
            ..._boldLast(t, s),
            TableRule(
                name: "The top four marked",
                rows: "2:5",
                column: columnKey(t, 0),
                look: const TableCellStyle(
                    background: Color(0x552F6FDE),
                    radius: 0,
                    inset: 0,
                    hug: false)),
          ])),
  TablePreset("Newspaper", "Compact, hairlines only, bold points.", [_a],
      (t, s) => _Design(gridWidth: 0.6, rules: _boldLast(t, s))),
  TablePreset(
      "With form",
      "The results as W, D and L boxes; striped.",
      [_a, _i],
      (t, s) =>
          _Design(zebra: true, rules: [..._boldLast(t, s), ..._form(t, s)]),
      needs: _needsResults),
  TablePreset(
      "Movers",
      "Places gained and lost as arrows.",
      [_v, _a],
      (t, s) => _Design(
          rules: _boldLast(t, s),
          kinds: _drawn(s._changes, TableCellKind.change)),
      needs: _needsChanges),
  TablePreset(
      "One club lit",
      "The first club's row tinted and bold, wherever it goes.",
      [_a, _v],
      (t, s) => _Design(rules: [..._boldLast(t, s), ..._lit(t, s, _tint)])),
]);

final _leaderboardKind = TableKind(
    "leaderboard", "Leaderboard", "A ranked list: the top few stand out.", [
  TablePreset(
      "Podium",
      "The top three larger and bold; arriving one by one.",
      [_i, _v],
      (t, s) =>
          _Design(grid: TableGrid.none, turn: TableTurn.rows, rules: _top(3))),
  TablePreset(
      "Striped",
      "Stripes for a long list, the last column bold.",
      [_a, _i],
      (t, s) =>
          _Design(zebra: true, grid: TableGrid.none, rules: _boldLast(t, s))),
  TablePreset(
      "Results",
      "Changes up and down beside each, no lines.",
      [_a],
      (t, s) => _Design(
          grid: TableGrid.none,
          rules: _boldLast(t, s),
          kinds: _drawn(s._changes, TableCellKind.change)),
      needs: _needsChanges),
]);

final _plainKind = TableKind("plain", "Plain and clean",
    "Newspaper and report tables: few lines, numbers right.", [
  TablePreset("Newsroom", "One rule under the header, hairlines, nothing else.",
      [_a], (t, s) => _Design(gridWidth: 0.6, rules: _right(t, s))),
  TablePreset(
      "Three rules",
      "No lines but under the header: the academic way.",
      [_a],
      (t, s) => _Design(
          grid: TableGrid.none, rules: [..._right(t, s), ..._underHeader(t)])),
  TablePreset(
      "One row lit",
      "The first row tinted and bold.",
      [_a, _v],
      (t, s) => _Design(
          gridWidth: 0.6, rules: [..._right(t, s), ..._lit(t, s, _tint)])),
  TablePreset(
      "In groups",
      "Rows with only a first cell become headings across.",
      [_a],
      (t, s) => _Design(groupRows: true, rules: _right(t, s))),
]);

final _heatKind = TableKind(
    "heat", "Heatmap table", "Each number shaded by how high it is.", [
  TablePreset(
      "Shaded by column",
      "Every column of numbers shaded on its own scale.",
      [_a],
      (t, s) => _Design(
          grid: TableGrid.all,
          gridWidth: 2,
          kinds: _drawn(s._numbers, TableCellKind.heat)),
      needs: _needsNumbers),
  TablePreset(
      "Shaded, no lines",
      "The shades alone, no lines between.",
      [_i, _a],
      (t, s) => _Design(
          grid: TableGrid.none, kinds: _drawn(s._numbers, TableCellKind.heat)),
      needs: _needsNumbers),
  TablePreset(
      "Last column shaded",
      "Only the column that matters most.",
      [_a],
      (t, s) => _Design(
          kinds:
              _drawn([if (s._lastNumber case var c?) c], TableCellKind.heat)),
      needs: _needsNumbers),
]);

final _chartsKind =
    TableKind("charts", "Table with charts", "A small chart in the cells.", [
  TablePreset("Sparklines", "Each row's numbers as a small line.", [_a],
      (t, s) => _Design(kinds: _drawn(s._lists, TableCellKind.spark)),
      needs: _needsLists),
  TablePreset("Up and down", "Changes as coloured arrows.", [_a, _v],
      (t, s) => _Design(kinds: _drawn(s._changes, TableCellKind.change)),
      needs: _needsChanges),
]);

final _accountsKind =
    TableKind("accounts", "Accounts", "Statements, budgets and price boards.", [
  TablePreset(
      "Statement",
      "Sections as headings across, the last column bold.",
      [_a],
      (t, s) =>
          _Design(groupRows: true, gridWidth: 0.6, rules: _boldLast(t, s))),
  TablePreset(
      "Price board",
      "Changes in colour with arrows.",
      [_a, _v],
      (t, s) =>
          _Design(zebra: true, kinds: _drawn(s._changes, TableCellKind.change)),
      needs: _needsChanges),
]);

final _compareKind =
    TableKind("compare", "Comparison", "Options against features.", [
  TablePreset(
      "Ticks",
      "Yes and no as ticks and crosses.",
      [_i, _a],
      (t, s) => _Design(
          grid: TableGrid.all, kinds: _drawn(s._yesNo, TableCellKind.ticks)),
      needs: _needsYesNo),
  TablePreset(
      "How much",
      "0 to 4 as part-filled circles.",
      [_a],
      (t, s) => _Design(
          grid: TableGrid.all,
          kinds: _drawn(s._smallSteps, TableCellKind.harvey)),
      needs: _needsSteps),
  TablePreset(
      "In groups",
      "Headings across for each group of features.",
      [_a],
      (t, s) => _Design(
          groupRows: true,
          zebra: true,
          kinds: _drawn(s._yesNo, TableCellKind.ticks))),
]);

final _scorecardKind =
    TableKind("scorecard", "Scorecard", "Measures against their targets.", [
  TablePreset(
      "Arrows",
      "Ahead or behind as arrows, the figures lined up on the right.",
      [_a, _v],
      (t, s) => _Design(
          rules: _right(t, s), kinds: _drawn(s._changes, TableCellKind.change)),
      needs: _needsChanges),
  TablePreset("How far along", "0 to 4 as part-filled circles.", [_i, _a],
      (t, s) => _Design(kinds: _drawn(s._smallSteps, TableCellKind.harvey)),
      needs: _needsSteps),
]);

final _fixturesKind =
    TableKind("fixtures", "Fixtures", "Who plays whom, and when.", [
  TablePreset(
      "By date",
      "Dates as headings across, one row a match.",
      [_i, _v],
      (t, s) =>
          const _Design(groupRows: true, grid: TableGrid.none, zebra: true)),
  TablePreset(
      "Repeats merged",
      "A repeated date or group as one tall cell.",
      [_a],
      (t, s) =>
          const _Design(grid: TableGrid.all, kinds: {0: TableCellKind.merge})),
]);

final _plansKind = TableKind("plans", "Plans", "Tiers side by side.", [
  TablePreset(
      "Cards",
      "Each plan a card of its own, the middle one raised with a ribbon.",
      [_i, _v],
      (t, s) => _Design(
          cards: true,
          picked: t.columnCount > 1 ? math.max(1, t.columnCount ~/ 2) : null,
          ribbon: "Most popular",
          cornerRadius: 10,
          kinds: _drawn(s._yesNo, TableCellKind.ticks))),
  TablePreset(
      "Ticks, one lit",
      "Ticks for what each has; the first row bold.",
      [_i, _a],
      (t, s) => _Design(
          grid: TableGrid.all,
          cornerRadius: 10,
          rules: _top(1),
          kinds: _drawn(s._yesNo, TableCellKind.ticks)),
      needs: _needsYesNo),
]);

/// presetTable is [preset] on [t]: its design, the cells kept.
TableElement presetTable(TablePreset preset, TableElement t) =>
    _laid(t, preset._design(t, TableShape(t)));
