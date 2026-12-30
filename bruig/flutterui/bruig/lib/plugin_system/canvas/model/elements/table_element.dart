import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/compare_op.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';

// Exported so that importing table_element.dart brings a rule's
// comparisons too.
export 'package:bruig/plugin_system/canvas/model/compare_op.dart';

import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

/// TableGrid is which rules a table draws between its cells.
enum TableGrid {
  all("All"),
  horizontal("Rows only"),
  vertical("Columns only"),
  outer("Outline only"),
  none("None");

  final String label;
  const TableGrid(this.label);

  bool get drawsHorizontal => this == all || this == horizontal;
  bool get drawsVertical => this == all || this == vertical;
  bool get drawsOuter => this != none;
}

/// TableTurn is how a table's arrival brings it in: whole, or a row or a
/// column at a time, each with the arrival's own movement.
enum TableTurn {
  together("Together"),
  rows("Row by row"),
  columns("Column by column");

  final String label;
  const TableTurn(this.label);

  /// revealOf is how far piece [index] of [count] is in when the arrival is
  /// [through] in: a cascade, each starting before the one before ends.
  static double revealOf(double through, int index, int count) {
    if (count <= 1) return through.clamp(0.0, 1.0).toDouble();
    var length = math.min(1.0, 2 / (count + 1));
    var start = index * (1 - length) / (count - 1);
    return ((through - start) / length).clamp(0.0, 1.0).toDouble();
  }
}

/// TableRange is how far a table's numbers can be set: the one range its
/// element panel and the Data Studio's Table tab both offer for each.
abstract final class TableRange {
  /// padding is round the words in a cell, all round or one side; corner
  /// the table's corners.
  static const SetRange padding = (min: 0, max: 120),
      corner = (min: 0, max: 120);

  /// pictureScale is how much of its cell a picture fills.
  static const SetRange pictureScale = (min: 0.05, max: 1.5);

  /// typeSize is the cells' and the header's type size as the Data Studio
  /// sets it. The element panel sets it in the type kit every text shares.
  static const SetRange typeSize = (min: 6, max: 72);

  // A style's look (TableCellStyle), as a rule sets it.
  static const SetRange lookRadius = (min: 0, max: 80),
      lookSize = (min: 0.2, max: 6),
      lookBorder = (min: 0, max: 40),
      lookLeast = (min: 0, max: 400),
      letterWidth = (min: 0, max: 300),
      letterSpacing = (min: -20, max: 200),
      nudge = (min: -100, max: 100),
      textPad = (min: 0, max: 200),
      inset = (min: -40, max: 60);
}

/// ColumnSizing is how a table's columns are sized: by what is in them,
/// all the same, or as their edges were dragged. Not saved: read from the
/// widths (TableElement.columnSizing).
enum ColumnSizing {
  fit("Fit to contents"),
  even("All the same"),
  dragged("As dragged");

  final String label;
  const ColumnSizing(this.label);
}

/// TableCellKind is how a column's cells are drawn (see
/// [TableElement.columnKinds]): written as words, or drawn from what they
/// say. Saved by name; words, what a column is without one, is never saved.
enum TableCellKind {
  words("Words"),

  /// spark is a small line of the cell's numbers ("3, 5, 4, 8").
  spark("A small line"),

  /// ticks is a tick or a cross for yes or no.
  ticks("Ticks and crosses"),

  /// harvey is a part-filled circle: 0 to 4, or a share.
  harvey("Part-filled circles"),

  /// change is an arrow and a size, up or down.
  change("Up or down"),

  /// merge is a run of one value down the column as one tall cell.
  merge("Repeats as one"),

  /// heat is the cell shaded by its size among the column's numbers.
  heat("Shaded by size");

  final String label;
  const TableCellKind(this.label);
}

/// _maxTableRules is the most rules a table is read with: each is a row in
/// the Table tab and a person makes a handful, while each is tried against
/// every cell drawn.
const _maxTableRules = 1000;

/// _maxRuleKeys is the most rows a rule follows by what they say (see
/// [TableRule.keys]): far more than a table a person reads has.
const _maxRuleKeys = 1000;

/// _minHeaderRatio and _maxHeaderRatio bound a header's height against a
/// row's as read: wider than the panel offers, and never none or below.
const _minHeaderRatio = 0.1, _maxHeaderRatio = 10.0;

/// tableNumber is the number a cell says, written as a table shows one: a
/// plus or a minus (a real one, U+2212, or a hyphen), a currency sign,
/// thousands split by commas and a percent sign ("−£1,200", "+3", "45%").
/// Null for anything else, a list or a number past every number. The
/// painter, a view's sort (data_sheet.dart), the designs and the words all
/// read a cell through it, so a cell drawn as a fall also sorts and matches
/// as one.
double? tableNumber(String cell) {
  var m = _numberCell.firstMatch(cell.trim());
  if (m == null) return null;
  var v = double.parse(m[2]!.replaceAll(",", ""));
  if (!v.isFinite) return null;
  return m[1]!.isEmpty || m[1] == "+" ? v : -v;
}

final _numberCell =
    RegExp(r"^([+\-−]?)[£$€¥]?(\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d*\.?\d+)%?$");

/// tableYesNo is whether a cell says yes (true) or no (false), in any of the
/// words and marks a comparison table is written in; null for neither.
bool? tableYesNo(String cell) {
  var t = cell.trim();
  if (_yesCell.hasMatch(t)) return true;
  if (_noCell.hasMatch(t)) return false;
  return null;
}

final _yesCell =
    RegExp(r"^(y|yes|true|1|✓|✔|x|on|tick)$", caseSensitive: false);
final _noCell = RegExp(r"^(n|no|false|0|✗|✘|off|cross)$", caseSensitive: false);

/// tableListParts is a list cell ("3, 5, 8") cut at its commas, semicolons
/// and spaces, for each part to be read by [tableNumber].
List<String> tableListParts(String cell) => cell.trim().split(_listGap);

final _listGap = RegExp(r"[,;\s]+");

/// tableWords are a cell's words, cut at each run of space.
List<String> tableWords(String cell) => cell.trim().split(_wordGap);

final _wordGap = RegExp(r"\s+");

/// tableRise, tableDraw and tableFall are a rise, no change and a fall (a
/// win, a draw and a loss) where a table's data style gives none.
const tableRise = Color(0xFF2EA44F),
    tableDraw = Color(0xFF9AA4B2),
    tableFall = Color(0xFFE5534B);

/// tableHeat is the shade of a heat column's highest number where a table's
/// data style gives none.
const tableHeat = Color(0xFF2667FF);

/// TableCellStyle is a look one rule paints onto the cells it matches.
/// Every field has a "leave it alone" value: a rule is an exception.
class TableCellStyle {
  /// background is painted behind the cell; transparent keeps the row's fill.
  final Color background;

  /// textColor is transparent to keep the type's own colour.
  final Color textColor;

  /// fontScale multiplies the cell's font size. 1 leaves it.
  final double fontScale;

  /// weight is 0 to keep the type's own, and 100..900 to override it.
  final int weight;

  /// letterWidth sets the characters on a fixed pitch so letter boxes line
  /// up; zero is natural. Only a rule about the whole cell may set it (see
  /// [_over]).
  final double letterWidth;

  /// letterSpacing is 0 to keep the type's own.
  final double letterSpacing;

  /// align and verticalAlign are null to keep the type's own.
  final TextAlignSpec? align;
  final VerticalAlignSpec? verticalAlign;

  final Color borderColor;
  final double borderWidth;

  /// sides is which edges the border is drawn on: top, right, bottom, left.
  final List<bool> sides;

  final double radius;

  /// inset shrinks the painted box inside its cell, making a chip.
  final double inset;

  /// textPad is extra room either side of the words, beyond cell padding.
  final double textPad;

  /// minWidth and minHeight are the least a hugging box may be, so chips
  /// round letters of different widths come out the same size.
  final double minWidth;
  final double minHeight;

  /// nudgeX and nudgeY move the letter, not its box, for a glyph whose ink
  /// is not centred on its advance: the text engine cannot measure ink.
  final double nudgeX;
  final double nudgeY;

  /// hug fits the box to the words (a chip) rather than filling the cell.
  final bool hug;

  /// redact draws a bar over each line of the words, which stay in the cell.
  /// Only a rule about the whole cell may set it (see [_over]).
  final bool redact;

  const TableCellStyle({
    this.background = const Color(0x00000000),
    this.textColor = const Color(0x00000000),
    this.fontScale = 1,
    this.weight = 0,
    this.letterSpacing = 0,
    this.letterWidth = 0,
    this.align,
    this.verticalAlign,
    this.borderColor = const Color(0x00000000),
    this.borderWidth = 0,
    this.sides = const [true, true, true, true],
    this.radius = 4,
    this.inset = 6,
    this.hug = true,
    this.redact = false,
    this.textPad = 0,
    this.nudgeX = 0,
    this.nudgeY = 0,
    this.minWidth = 0,
    this.minHeight = 0,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = TableCellStyle();

  bool get allSides => !sides.contains(false);

  bool get paintsBox =>
      background.a > 0 || (borderColor.a > 0 && borderWidth > 0);

  bool get changesType =>
      _changesWords ||
      letterSpacing != 0 ||
      align != null ||
      verticalAlign != null;

  /// _changesWords is whether it changes what a word of its own may: its
  /// colour, size or weight.
  bool get _changesWords => textColor.a > 0 || fontScale != 1 || weight != 0;

  /// on is [spec] as this look types it: about the whole cell
  /// ([wholeCell]), its colour, size, weight, places and spacing; about a
  /// word, its colour, size and weight alone, as the word shares the
  /// cell's line.
  TextSpec on(TextSpec spec, {required bool wholeCell}) {
    if (!changesType) return spec;
    return spec.copyWith(
      fontSize: spec.fontSize * fontScale,
      weight: weight == 0 ? spec.weight : weight,
      color: textColor.a > 0 ? textColor : spec.color,
      align: wholeCell ? align ?? spec.align : spec.align,
      verticalAlign:
          wholeCell ? verticalAlign ?? spec.verticalAlign : spec.verticalAlign,
      letterSpacing:
          wholeCell && letterSpacing != 0 ? letterSpacing : spec.letterSpacing,
    );
  }

  /// _over is this rule's look laid over [earlier], what the rules before it
  /// made of the cell: each field it sets wins, and the box's shape (its
  /// corners, inset and hug) is always the later rule's. A rule naming a
  /// word ([wholeCell] false) describes that word: its type and pitch are
  /// not the cell's to take. The first rule's is over a look as made.
  TableCellStyle _over(TableCellStyle earlier, {required bool wholeCell}) =>
      TableCellStyle(
        background: background.a > 0 ? background : earlier.background,
        textColor: wholeCell && textColor.a > 0 ? textColor : earlier.textColor,
        fontScale: wholeCell && fontScale != 1 ? fontScale : earlier.fontScale,
        weight: wholeCell && weight != 0 ? weight : earlier.weight,
        letterSpacing: wholeCell && letterSpacing != 0
            ? letterSpacing
            : earlier.letterSpacing,
        letterWidth:
            wholeCell && letterWidth != 0 ? letterWidth : earlier.letterWidth,
        align: align ?? earlier.align,
        verticalAlign: verticalAlign ?? earlier.verticalAlign,
        borderColor: borderColor.a > 0 ? borderColor : earlier.borderColor,
        borderWidth: borderWidth != 0 ? borderWidth : earlier.borderWidth,
        sides: allSides ? earlier.sides : sides,
        radius: radius,
        inset: inset,
        hug: hug,
        redact: (wholeCell && redact) || earlier.redact,
        textPad: textPad != 0 ? textPad : earlier.textPad,
        nudgeX: nudgeX != 0 ? nudgeX : earlier.nudgeX,
        nudgeY: nudgeY != 0 ? nudgeY : earlier.nudgeY,
        minWidth: minWidth != 0 ? minWidth : earlier.minWidth,
        minHeight: minHeight != 0 ? minHeight : earlier.minHeight,
      );

  TableCellStyle copyWith({
    Color? background,
    Color? textColor,
    double? fontScale,
    int? weight,
    double? letterSpacing,
    double? letterWidth,
    TextAlignSpec? align,
    VerticalAlignSpec? verticalAlign,
    bool clearAlign = false,
    bool clearVerticalAlign = false,
    Color? borderColor,
    double? borderWidth,
    List<bool>? sides,
    double? radius,
    double? inset,
    bool? hug,
    bool? redact,
    double? textPad,
    double? minWidth,
    double? minHeight,
    double? nudgeX,
    double? nudgeY,
  }) =>
      TableCellStyle(
        background: background ?? this.background,
        textColor: textColor ?? this.textColor,
        fontScale: fontScale ?? this.fontScale,
        weight: weight ?? this.weight,
        letterSpacing: letterSpacing ?? this.letterSpacing,
        letterWidth: letterWidth ?? this.letterWidth,
        align: clearAlign ? null : (align ?? this.align),
        verticalAlign:
            clearVerticalAlign ? null : (verticalAlign ?? this.verticalAlign),
        borderColor: borderColor ?? this.borderColor,
        borderWidth: borderWidth ?? this.borderWidth,
        sides: sides ?? this.sides,
        radius: radius ?? this.radius,
        inset: inset ?? this.inset,
        hug: hug ?? this.hug,
        redact: redact ?? this.redact,
        textPad: textPad ?? this.textPad,
        minWidth: minWidth ?? this.minWidth,
        minHeight: minHeight ?? this.minHeight,
        nudgeX: nudgeX ?? this.nudgeX,
        nudgeY: nudgeY ?? this.nudgeY,
      );

  /// mapColours maps the cell's fill, words and border colours, each
  /// transparent one hidden (as it is saved: transparent is "the table's
  /// own").
  TableCellStyle mapColours(ColourMap f) {
    var p = ColourPass(f);
    var background = p(this.background, shown: this.background.a > 0);
    var textColor = p(this.textColor, shown: this.textColor.a > 0);
    var borderColor = p(this.borderColor, shown: this.borderColor.a > 0);
    if (!p.changed) return this;
    return copyWith(
        background: background, textColor: textColor, borderColor: borderColor);
  }

  /// _scaledBy scales the measurements only, not fontScale, which multiplies
  /// a size that is scaled already.
  TableCellStyle _scaledBy(double by) => copyWith(
        letterSpacing: letterSpacing * by,
        letterWidth: letterWidth * by,
        borderWidth: borderWidth * by,
        radius: radius * by,
        inset: inset * by,
        textPad: textPad * by,
        minWidth: minWidth * by,
        minHeight: minHeight * by,
        nudgeX: nudgeX * by,
        nudgeY: nudgeY * by,
      );

  Map<String, dynamic> toJson() => {
        if (background.a > 0) "bg": colorToJson(background),
        if (textColor.a > 0) "fg": colorToJson(textColor),
        if (fontScale != _defaults.fontScale) "scale": fontScale,
        if (weight != _defaults.weight) "weight": weight,
        if (letterSpacing != _defaults.letterSpacing) "ls": letterSpacing,
        if (letterWidth != _defaults.letterWidth) "lw": letterWidth,
        if (align != null) "align": align!.name,
        if (verticalAlign != null) "valign": verticalAlign!.name,
        if (borderColor.a > 0) "bc": colorToJson(borderColor),
        if (borderWidth != _defaults.borderWidth) "bw": borderWidth,
        if (!allSides) "sides": sides,
        if (radius != _defaults.radius) "r": radius,
        if (inset != _defaults.inset) "inset": inset,
        if (!hug) "fill": true,
        if (redact) "redact": true,
        if (textPad != _defaults.textPad) "pad": textPad,
        if (minWidth != _defaults.minWidth) "minw": minWidth,
        if (minHeight != _defaults.minHeight) "minh": minHeight,
        if (nudgeX != _defaults.nudgeX) "nx": nudgeX,
        if (nudgeY != _defaults.nudgeY) "ny": nudgeY,
      };

  factory TableCellStyle.fromJson(Map<String, dynamic> json) => TableCellStyle(
        background: colorFromJson(json["bg"], _defaults.background),
        textColor: colorFromJson(json["fg"], _defaults.textColor),
        fontScale:
            jsonDouble(json["scale"], _defaults.fontScale).clamp(0.2, 6.0),
        weight: jsonInt(json["weight"], _defaults.weight).clamp(0, 1000),
        letterSpacing:
            jsonLength(json["ls"], _defaults.letterSpacing, signed: true),
        letterWidth: jsonLength(json["lw"], _defaults.letterWidth),
        align: json["align"] is String
            ? TextAlignSpec.fromName(jsonStr(json["align"]))
            : null,
        verticalAlign: json["valign"] is String
            ? VerticalAlignSpec.fromName(jsonStr(json["valign"]))
            : null,
        borderColor: colorFromJson(json["bc"], _defaults.borderColor),
        borderWidth: jsonLength(json["bw"], _defaults.borderWidth),
        sides: json["sides"] is List && (json["sides"] as List).length == 4
            ? [for (var v in json["sides"] as List) v == true]
            : const [true, true, true, true],
        radius: jsonLength(json["r"], _defaults.radius),
        inset: jsonLength(json["inset"], _defaults.inset, signed: true),
        hug: !jsonBool(json["fill"], false),
        redact: jsonBool(json["redact"], false),
        textPad: jsonLength(json["pad"], _defaults.textPad, signed: true),
        minWidth: jsonLength(json["minw"], _defaults.minWidth),
        minHeight: jsonLength(json["minh"], _defaults.minHeight),
        nudgeX: jsonLength(json["nx"], _defaults.nudgeX, signed: true),
        nudgeY: jsonLength(json["ny"], _defaults.nudgeY, signed: true),
      );
}

/// _Span is a parsed range: "", "3", "2:4", ">1", "<4".
class _Span {
  final int from;
  final int to;
  const _Span(this.from, this.to);

  /// any is the empty spec; none, an unreadable one, matches nothing.
  static const any = _Span(1, 1 << 30);
  static const none = _Span(1, 0);

  bool covers(int at) => at >= from && at <= to;

  factory _Span.parse(String spec) {
    var text = spec.trim();
    if (text.isEmpty) return any;

    if (text.startsWith(">")) {
      var from = int.tryParse(text.substring(1).trim());
      return from == null ? none : _Span(from + 1, 1 << 30);
    }
    if (text.startsWith("<")) {
      var to = int.tryParse(text.substring(1).trim());
      return to == null ? none : _Span(1, to - 1);
    }
    if (text.contains(":")) {
      var parts = text.split(":");
      var from = int.tryParse(parts.first.trim());
      var to = int.tryParse(parts.last.trim());
      if (from == null || to == null) return none;
      return _Span(math.min(from, to), math.max(from, to));
    }
    var one = int.tryParse(text);
    return one == null ? none : _Span(one, one);
  }
}

/// TableMatch is how a rule finds its words ([TableRule.match]) in a cell.
enum TableMatch {
  /// cell wants the whole cell: "W" finds neither "Won" nor "--- W".
  cell("The whole cell"),

  anywhere("Anywhere in it"),

  /// word finds it as a word of its own ("--- W", not "Won"), and the chip is
  /// drawn round that word rather than the whole cell.
  word("A whole word");

  final String label;
  const TableMatch(this.label);
}

/// TableWhen is a number a row must have for a rule to reach it: "Points 9
/// or more". [column] is a heading or a number counting from one.
class TableWhen {
  final String column;

  final CompareOp op;
  final double value;
  const TableWhen(this.column, this.op, this.value);

  TableWhen copyWith({String? column, CompareOp? op, double? value}) =>
      TableWhen(column ?? this.column, op ?? this.op, value ?? this.value);

  Map<String, dynamic> toJson() => {"col": column, "op": op.symbol, "v": value};

  static TableWhen? fromJson(dynamic json) {
    if (json is! Map) return null;
    return TableWhen(jsonLabel(json["col"], ""),
        CompareOp.fromSymbol(json["op"]), jsonDouble(json["v"], 0));
  }

  @override
  bool operator ==(Object other) =>
      other is TableWhen &&
      other.column == column &&
      other.op == op &&
      other.value == value;

  @override
  int get hashCode => Object.hash(column, op, value);
}

/// TableRule is "these cells look like that": a column, rows and text to
/// match, each meaning "any" when blank.
class TableRule {
  /// column is a heading or a range of column numbers (see [_spanMatches]).
  final String column;

  /// rows counts from one, including the header (see [_spanMatches]).
  final String rows;

  /// match is the text to look for; empty matches every cell.
  final String match;

  final TableMatch how;

  /// look is how the cells it reaches are drawn (saved as "style").
  final TableCellStyle look;

  /// name is what the Data Studio's Table tab calls this rule; empty is
  /// named from what it reaches (see table_design.dart).
  final String name;

  /// off keeps the rule without drawing it (the Table tab's eye).
  final bool off;

  /// keys are rows this rule follows by what they say in [keyColumn], so a
  /// rule stays with its team as the team moves. Empty is rows by place
  /// only; both apply if both are set.
  final List<String> keys;
  final String keyColumn;

  final TableWhen? when;

  /// fromDesign is whether a design (table_presets.dart) made this rule, so
  /// the next design replaces it; a person's own rules stay, whatever they
  /// are called.
  final bool fromDesign;

  const TableRule({
    this.column = "",
    this.rows = "",
    this.match = "",
    this.how = TableMatch.cell,
    this.look = const TableCellStyle(),
    this.name = "",
    this.off = false,
    this.keys = const [],
    this.keyColumn = "",
    this.when,
    this.fromDesign = false,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = TableRule();

  /// banded is a rule with no text: one box round all it picks out rather
  /// than a chip round each match.
  bool get banded => match.isEmpty;

  /// matchesRow reads the range language; [index] counts from zero.
  bool matchesRow(int index) => _spanMatches(rows, index);

  /// readsRows is whether reaching a row needs what the row says.
  bool get readsRows => keys.isNotEmpty || when != null;

  /// reaches is whether this rule reaches cell [r], [c] of [t], on or off.
  bool reaches(TableElement t, int r, int c) =>
      reachesRow(t, r) && matchesColumn(t, c);

  /// reachesRow is whether this rule reaches row [r] of [t]: by its place,
  /// and by what the row says where the rule follows keys or a number.
  bool reachesRow(TableElement t, int r) {
    if (!matchesRow(r)) return false;
    if (keys.isNotEmpty) {
      var k = _columnIndexOf(keyColumn, t);
      if (k == null) return false;
      var said = t.cell(r, k).trim().toLowerCase();
      if (!keys.any((x) => x.trim().toLowerCase() == said)) return false;
    }
    var w = when;
    if (w != null) {
      var k = _columnIndexOf(w.column, t);
      if (k == null) return false;
      var n = tableNumber(t.cell(r, k));
      if (n == null || !w.op.holds(n, w.value)) return false;
    }
    return true;
  }

  /// _columnIndexOf finds a column of [t] by heading or number from one.
  static int? _columnIndexOf(String spec, TableElement t) {
    var s = spec.trim();
    if (s.isEmpty) return null;
    if (t.columnByName(s) case var named?) return named;
    var n = int.tryParse(s);
    return n == null || n < 1 ? null : n - 1;
  }

  /// _spans caches parsed ranges: asked of every row and column a rule is
  /// tried on, and only a handful are distinct.
  static final Map<String, _Span> _spans = {};

  /// _spanOf parses [spec], clearing the cache past a few hundred entries.
  static _Span _spanOf(String spec) {
    if (_spans.length > 256) _spans.clear();
    return _Span.parse(spec);
  }

  /// _spanMatches is the range language shared by rows and columns: empty is
  /// any, "3" one (from one), "2:4" a block, `>1` after, `<4` before. An
  /// unreadable range matches nothing, so a typo does not paint the table.
  static bool _spanMatches(String spec, int index) =>
      (_spans[spec] ??= _spanOf(spec)).covers(index + 1);

  /// matchesColumn checks by heading first, else as a range.
  bool matchesColumn(TableElement t, int index) {
    var spec = column.trim();
    if (spec.isEmpty) return true;
    if (t.columnByName(spec) case var named?) return named == index;
    return _spanMatches(spec, index);
  }

  /// columnsOf is every one of [t]'s first [count] columns [matchesColumn]
  /// picks, in order: the heading looked for once, not once a column.
  List<int> columnsOf(TableElement t, int count) {
    var spec = column.trim();
    var named = spec.isEmpty ? null : t.columnByName(spec);
    if (named != null) return [if (named < count) named];
    return [
      for (var c = 0; c < count; c++)
        if (spec.isEmpty || _spanMatches(spec, c)) c
    ];
  }

  /// _lowered caches each rule text lowered, kept to a few hundred entries:
  /// every keystroke in a rule is a new key.
  static final Map<String, String> _lowered = {};

  /// runsIn is every character range the match falls in, each getting its
  /// own chip. [lowered] is [cell] lowered, if the caller has it.
  List<(int, int)> runsIn(String cell, [String? lowered]) {
    if (_lowered.length > 256) _lowered.clear();
    var wanted = _lowered[match] ??= match.trim().toLowerCase();
    if (wanted.isEmpty) return const [];
    var lower = lowered ?? cell.toLowerCase();

    switch (how) {
      case TableMatch.cell:
        return cell.trim().toLowerCase() == wanted
            ? [(0, cell.length)]
            : const [];
      case TableMatch.anywhere:
      case TableMatch.word:
        // A whole word is bounded by anything that is not a letter or digit.
        var out = <(int, int)>[];
        for (var at = lower.indexOf(wanted);
            at >= 0;
            at = lower.indexOf(wanted, at + 1)) {
          var end = at + wanted.length;
          if (how == TableMatch.word) {
            var before = at == 0 ? "" : lower[at - 1];
            var after = end >= lower.length ? "" : lower[end];
            if (_wordish(before) || _wordish(after)) continue;
          }
          out.add((at, end));
        }
        return out;
    }
  }

  static bool _wordish(String c) => c.isNotEmpty && _letterOrDigit.hasMatch(c);
  static final RegExp _letterOrDigit = RegExp(r"[a-z0-9]");

  TableRule copyWith({
    String? column,
    String? rows,
    String? match,
    TableMatch? how,
    TableCellStyle? look,
    String? name,
    bool? off,
    List<String>? keys,
    String? keyColumn,
    TableWhen? when,
    bool noWhen = false,
    bool? fromDesign,
  }) =>
      TableRule(
        column: column ?? this.column,
        rows: rows ?? this.rows,
        match: match ?? this.match,
        how: how ?? this.how,
        look: look ?? this.look,
        name: name ?? this.name,
        off: off ?? this.off,
        keys: keys ?? this.keys,
        keyColumn: keyColumn ?? this.keyColumn,
        when: noWhen ? null : when ?? this.when,
        fromDesign: fromDesign ?? this.fromDesign,
      );

  /// mapColours maps the rule's style, hidden while the rule is off.
  TableRule mapColours(ColourMap f) {
    var next = look.mapColours(f.shownOnlyIf(!off));
    return identical(next, look) ? this : copyWith(look: next);
  }

  Map<String, dynamic> toJson() => {
        if (column.isNotEmpty) "col": column,
        if (rows.isNotEmpty) "rows": rows,
        if (match.isNotEmpty) "match": match,
        if (how != _defaults.how) "how": how.name,
        "style": look.toJson(),
        if (name.isNotEmpty) "name": name,
        if (off) "off": true,
        if (keys.isNotEmpty) "keys": keys,
        if (keys.isNotEmpty) "keyCol": keyColumn,
        if (when != null) "when": when!.toJson(),
        // A person's rule whose name begins as a design's once did says it
        // is not one: a rule without the flag is read by its name, as one
        // saved before the flag is.
        if (fromDesign || name.startsWith(_olderDesignPrefix))
          "design": fromDesign,
      };

  /// _olderDesignPrefix began the name of a rule a design made, before a
  /// rule said so itself ([fromDesign]): read only from files saved then.
  static const _olderDesignPrefix = "Design: ";

  factory TableRule.fromJson(Map<String, dynamic> json) {
    var name = jsonLabel(json["name"], _defaults.name);
    var older = json["design"] == null && name.startsWith(_olderDesignPrefix);
    return TableRule(
        column: jsonLabel(json["col"], _defaults.column),
        rows: jsonLabel(json["rows"], _defaults.rows),
        match: jsonLabel(json["match"], _defaults.match),
        how: jsonEnum(TableMatch.values, json["how"], _defaults.how),
        look: jsonSpec(json["style"], TableCellStyle.fromJson, _defaults.look),
        name: older ? name.substring(_olderDesignPrefix.length) : name,
        off: json["off"] == true,
        keys: jsonList(
            json["keys"], (k) => k is String ? jsonLabel(k, "") : null,
            most: _maxRuleKeys),
        keyColumn: jsonLabel(json["keyCol"], _defaults.keyColumn),
        when: TableWhen.fromJson(json["when"]),
        fromDesign: older || json["design"] == true);
  }
}

/// TableCellLook is all the rules say about one cell, worked out in one
/// walk so the painter's several questions share it.
class TableCellLook {
  final TableCellStyle? style;

  /// words are the rules that named a word, with where they found it, in
  /// written order so a later one draws over an earlier.
  final List<(TableRule, List<(int, int)>)> words;

  const TableCellLook(this.style, this.words);

  static const _nothing = TableCellLook(null, []);

  /// ruleAt is the rule that claims character [index]; a later rule wins.
  TableRule? ruleAt(int index) {
    for (var i = words.length - 1; i >= 0; i--) {
      for (var (from, to) in words[i].$2) {
        if (index >= from && index < to) return words[i].$1;
      }
    }
    return null;
  }

  /// typeAt is the look of the word-naming rule that changes character
  /// [index]'s type (see [TableCellStyle._changesWords]), or null where none
  /// does.
  TableCellStyle? typeAt(int index) {
    var rule = ruleAt(index);
    return rule != null && rule.look._changesWords ? rule.look : null;
  }
}

/// TableElement is a grid of strings, its view of a sheet's cells
/// (data_sync.dart), painted (render/table_painter.dart) rather than laid
/// out as widgets, so it exports, rotates and animates like the rest of the
/// canvas. Its cells are words: what a column is drawn as is [columnKinds],
/// and any working out is the sheet's.
class TableElement extends CanvasElement implements SheetView {
  /// rows is the whole grid including any header, as its view shows it; a
  /// ragged row reads as empty past its end (see [cell]).
  final List<List<String>> rows;

  /// headerRow and headerColumn are whether the first row and the first
  /// column are headers, written in [headerSpec] on [headerFill].
  final bool headerRow;
  final bool headerColumn;

  /// hiddenHeaders are columns whose header is not drawn; the text stays as
  /// the column's name for the data mapping and the rules.
  final List<int> hiddenHeaders;

  /// showOutline is the rule round the table, apart from [grid].
  final bool showOutline;

  final TextSpec cellSpec;
  final TextSpec headerSpec;

  final Color headerFill;
  final Color cellFill;

  /// headerFade and cellFade are second colours to fade to, or null for flat,
  /// running across the whole table.
  final GradientSpec? headerFade;
  final GradientSpec? cellFade;

  final bool zebra;
  final Color zebraFill;

  final TableGrid grid;
  final double gridWidth;
  final Color gridColor;

  /// cellPadding is the room round a cell's words on sides with no own figure.
  final double cellPadding;

  /// padTop, padRight, padBottom and padLeft are null to follow [cellPadding].
  final double? padTop;
  final double? padRight;
  final double? padBottom;
  final double? padLeft;

  final double cornerRadius;

  /// pictureScale is how much of its padded cell a picture fills.
  final double pictureScale;

  /// columnWidths are each column's share of the width (normalised by their
  /// sum), or empty for columns sized to their contents.
  final List<double> columnWidths;

  /// headerHeightRatio is the header row's height against another row's.
  final double headerHeightRatio;

  /// rules are the looks laid over the cells, later over earlier.
  final List<TableRule> rules;

  final ElementAnimation animation;

  /// turn is how the arrival brings it in; leaving is always whole.
  final TableTurn turn;

  /// dataStyle is the name of the data style last given (data_styles.dart),
  /// or empty: saved as "style". A name, whose colours are the app's: not
  /// put through mapColours.
  final String dataStyle;

  /// columnKinds is how some columns' cells are drawn rather than written
  /// (see [TableCellKind]); a column not in it is words.
  final Map<int, TableCellKind> columnKinds;

  /// groupRows draws a row with only its first cell filled as a heading.
  final bool groupRows;

  /// cards draws each column after the first as a card of its own; [picked]
  /// is the column raised above the rest (null for none: the first column,
  /// the rows' names, has no card), with [ribbon]'s words on a band across
  /// its top.
  final bool cards;
  final int? picked;
  final String ribbon;

  /// sheet is the canvas sheet range this table shows (data_sheet.dart), kept
  /// in step both ways (data_sync.dart). Null only until it gets a sheet.
  @override
  final SheetLink? sheet;

  /// sheetLooks is what its sheet's colour rules make of each cell, row by
  /// row: made with the rows (data_sync.dart), not saved. Not put through
  /// mapColours: it follows the sheet's rules, whose colours are mapped.
  final List<List<SheetCellLook?>> sheetLooks;

  SheetCellLook? sheetLookAt(int r, int c) =>
      r < sheetLooks.length && c < sheetLooks[r].length
          ? sheetLooks[r][c]
          : null;

  double get topPad => padTop ?? cellPadding;
  double get rightPad => padRight ?? cellPadding;
  double get bottomPad => padBottom ?? cellPadding;
  double get leftPad => padLeft ?? cellPadding;

  /// evenPadding is whether every side is [cellPadding] (one panel field).
  bool get evenPadding =>
      padTop == null &&
      padRight == null &&
      padBottom == null &&
      padLeft == null;

  /// evenColumns is whether the columns are sized to their contents
  /// rather than given shares ([columnWidths]).
  bool get evenColumns => columnWidths.isEmpty;

  /// columnSizing is which of the ColumnSizing states its widths are in.
  ColumnSizing get columnSizing {
    if (evenColumns) return ColumnSizing.fit;
    var first = columnWidths.first;
    for (var w in columnWidths) {
      if ((w - first).abs() > 0.001) return ColumnSizing.dragged;
    }
    return ColumnSizing.even;
  }

  /// sizingsOffered are the sizings its columns may be set to: "As
  /// dragged" only while they are, as only an edge can make it so.
  List<ColumnSizing> get sizingsOffered => [
        for (var s in ColumnSizing.values)
          if (s != ColumnSizing.dragged || columnSizing == s) s,
      ];

  /// withColumnSizing is it with its columns sized as [s] says; dragging,
  /// which only an edge can do, and the state it is in leave it as it is.
  TableElement withColumnSizing(ColumnSizing s) =>
      s == ColumnSizing.dragged || s == columnSizing
          ? this
          : copyWith(
              columnWidths: s == ColumnSizing.fit
                  ? const []
                  : List.filled(columnCount, 1 / math.max(1, columnCount)));

  /// edgeColour is what a line of its own (a card's edge, a design's rule)
  /// is drawn in: the grid's colour, or its words' faintly where the grid
  /// has none.
  Color get edgeColour =>
      gridColor.a > 0 ? gridColor : cellSpec.color.withValues(alpha: 0.25);

  const TableElement(
    super.base, {
    this.rows = const [],
    this.headerRow = true,
    this.headerColumn = false,
    this.showOutline = true,
    this.cellSpec =
        const TextSpec(fontSize: 18, weight: 400, align: TextAlignSpec.left),
    this.headerSpec =
        const TextSpec(fontSize: 18, weight: 700, align: TextAlignSpec.left),
    this.headerFill = const Color(0xFF1D2733),
    this.cellFill = const Color(0x00000000),
    this.headerFade,
    this.cellFade,
    this.zebra = true,
    this.zebraFill = const Color(0x0DFFFFFF),
    this.grid = TableGrid.horizontal,
    this.gridWidth = 1,
    this.gridColor = const Color(0x33FFFFFF),
    this.cellPadding = 10,
    this.padTop,
    this.padRight,
    this.padBottom,
    this.padLeft,
    this.cornerRadius = 6,
    this.pictureScale = 1,
    this.columnWidths = const [],
    this.headerHeightRatio = 1.15,
    this.rules = const [],
    this.hiddenHeaders = const [],
    this.animation = const ElementAnimation(),
    this.turn = TableTurn.together,
    this.dataStyle = "",
    this.columnKinds = const {},
    this.groupRows = false,
    this.cards = false,
    this.picked,
    this.ribbon = "",
    this.sheet,
    this.sheetLooks = const [],
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = TableElement(ElementBase(id: ""));

  @override
  ElementKind get kind => ElementKind.table;

  int get columnCount => rows.fold(0, (n, r) => r.length > n ? r.length : n);

  @override
  Set<String> get assetIds => {
        for (var row in rows)
          for (var cell in row)
            if (pictureIn(cell) case var asset?) asset,
      };

  /// pictureCell is the prefix that makes a cell a picture. Kept in the cell's
  /// text, not a map of positions, so it moves with the cell.
  static const String pictureCell = "img:";

  /// pictureIn is the picture a cell names ([pictureCell]), or null.
  static String? pictureIn(String cell) {
    var text = cell.trim();
    return text.startsWith(pictureCell) && text.length > pictureCell.length
        ? text.substring(pictureCell.length)
        : null;
  }

  /// header is the header row's cells, or none without one.
  List<String> get header =>
      headerRow && rows.isNotEmpty ? rows.first : const [];

  /// columnByName is the column headed [name], trimmed and case aside, or
  /// null where none is.
  int? columnByName(String name) {
    var wanted = name.trim().toLowerCase();
    if (wanted.isEmpty) return null;
    var at = header.indexWhere((h) => h.trim().toLowerCase() == wanted);
    return at < 0 ? null : at;
  }

  /// columnName is the header's text, or the column number when it is empty.
  /// Shared by the element's panel and the Table tab so they agree.
  String columnName(int column) {
    var names = header;
    var name = column < names.length ? names[column].trim() : "";
    return name.isEmpty ? "Column ${column + 1}" : name;
  }

  /// lookAt is what the rules make of cell [row], [col].
  TableCellLook lookAt(int row, int col) => rules.isEmpty
      ? TableCellLook._nothing
      : lookAmong(row, col, [
          for (var rule in rules)
            if (!rule.off && rule.reaches(this, row, col)) rule
        ]);

  /// lookAmong is [lookAt] given the rules known to reach the cell, in
  /// written order: the painter keeps which rules reach which cells rather
  /// than ask every rule of every cell each frame.
  TableCellLook lookAmong(int row, int col, List<TableRule> reaching) {
    if (reaching.isEmpty) return TableCellLook._nothing;
    var text = cell(row, col);
    String? lower;
    TableCellStyle? style;
    var words = <(TableRule, List<(int, int)>)>[];
    for (var rule in reaching) {
      if (rule.match.isNotEmpty) {
        var runs = rule.runsIn(text, lower ??= text.toLowerCase());
        if (runs.isEmpty) continue;
        words.add((rule, runs));
      }
      style = rule.look._over(style ?? const TableCellStyle(),
          wholeCell: rule.match.isEmpty);
    }
    return style == null && words.isEmpty
        ? TableCellLook._nothing
        : TableCellLook(style, words);
  }

  /// shows is false only for a header in [hiddenHeaders]. Its width, rules
  /// and background still apply.
  bool shows(int row, int col) =>
      !(isHeaderRow(row) && hiddenHeaders.contains(col));

  /// isHeaderRow is whether row [r] is the header row.
  bool isHeaderRow(int r) => headerRow && r == 0;

  /// isHeaderCell is whether cell [r], [c] is a header's: in the header row
  /// or the header column, written in [headerSpec].
  bool isHeaderCell(int r, int c) => isHeaderRow(r) || (headerColumn && c == 0);

  /// cell is the string at a position, or "" past a ragged row's end.
  String cell(int row, int col) {
    if (row < 0 || row >= rows.length) return "";
    var r = rows[row];
    return col >= 0 && col < r.length ? r[col] : "";
  }

  @override
  CanvasElement rebase(ElementBase base) => copyWith(base: base);

  @override
  TableElement withLink(SheetLink link) => copyWith(sheet: link);

  @override
  bool get scalesInside => true;

  /// scaledBy scales the type, padding, grid width, corners and rules'
  /// looks. Columns and rows are fractions of the box and follow it on their
  /// own.
  @override
  CanvasElement scaledBy(double by) => copyWith(
        cellSpec: cellSpec.scaledBy(by),
        headerSpec: headerSpec.scaledBy(by),
        cellPadding: cellPadding * by,
        // Null sides follow cellPadding, so stay null.
        padTop: padTop == null ? null : padTop! * by,
        padRight: padRight == null ? null : padRight! * by,
        padBottom: padBottom == null ? null : padBottom! * by,
        padLeft: padLeft == null ? null : padLeft! * by,
        gridWidth: gridWidth * by,
        cornerRadius: cornerRadius * by,
        rules: [
          for (var rule in rules) rule.copyWith(look: rule.look._scaledBy(by))
        ],
      );

  /// copyWith is this table with the fields given changed, and [base] for
  /// [rebase]. [flatHeader] and [flatCells] take a fade away, [evenPadding]
  /// every side's own padding, [noPicked] the picked card.
  TableElement copyWith({
    ElementBase? base,
    List<List<String>>? rows,
    bool? headerRow,
    bool? headerColumn,
    bool? showOutline,
    TextSpec? cellSpec,
    TextSpec? headerSpec,
    Color? headerFill,
    Color? cellFill,
    GradientSpec? headerFade,
    GradientSpec? cellFade,
    bool flatHeader = false,
    bool flatCells = false,
    bool? zebra,
    Color? zebraFill,
    TableGrid? grid,
    double? gridWidth,
    Color? gridColor,
    double? cellPadding,
    double? padTop,
    double? padRight,
    double? padBottom,
    double? padLeft,
    bool evenPadding = false,
    double? cornerRadius,
    double? pictureScale,
    List<double>? columnWidths,
    double? headerHeightRatio,
    List<TableRule>? rules,
    List<int>? hiddenHeaders,
    ElementAnimation? animation,
    TableTurn? turn,
    String? dataStyle,
    Map<int, TableCellKind>? columnKinds,
    bool? groupRows,
    bool? cards,
    int? picked,
    bool noPicked = false,
    String? ribbon,
    SheetLink? sheet,
    List<List<SheetCellLook?>>? sheetLooks,
  }) =>
      TableElement(base ?? this.base,
          rows: rows ?? this.rows,
          headerRow: headerRow ?? this.headerRow,
          headerColumn: headerColumn ?? this.headerColumn,
          showOutline: showOutline ?? this.showOutline,
          cellSpec: cellSpec ?? this.cellSpec,
          headerSpec: headerSpec ?? this.headerSpec,
          headerFill: headerFill ?? this.headerFill,
          cellFill: cellFill ?? this.cellFill,
          headerFade: flatHeader ? null : (headerFade ?? this.headerFade),
          cellFade: flatCells ? null : (cellFade ?? this.cellFade),
          zebra: zebra ?? this.zebra,
          zebraFill: zebraFill ?? this.zebraFill,
          grid: grid ?? this.grid,
          gridWidth: gridWidth ?? this.gridWidth,
          gridColor: gridColor ?? this.gridColor,
          cellPadding: cellPadding ?? this.cellPadding,
          padTop: evenPadding ? null : (padTop ?? this.padTop),
          padRight: evenPadding ? null : (padRight ?? this.padRight),
          padBottom: evenPadding ? null : (padBottom ?? this.padBottom),
          padLeft: evenPadding ? null : (padLeft ?? this.padLeft),
          cornerRadius: cornerRadius ?? this.cornerRadius,
          pictureScale: pictureScale ?? this.pictureScale,
          columnWidths: columnWidths ?? this.columnWidths,
          headerHeightRatio: headerHeightRatio ?? this.headerHeightRatio,
          rules: rules ?? this.rules,
          hiddenHeaders: hiddenHeaders ?? this.hiddenHeaders,
          animation: animation ?? this.animation,
          turn: turn ?? this.turn,
          dataStyle: dataStyle ?? this.dataStyle,
          columnKinds: columnKinds ?? this.columnKinds,
          groupRows: groupRows ?? this.groupRows,
          cards: cards ?? this.cards,
          picked: noPicked ? null : picked ?? this.picked,
          ribbon: ribbon ?? this.ribbon,
          sheet: sheet ?? this.sheet,
          sheetLooks: sheetLooks ?? this.sheetLooks);

  /// mapOwnColours maps the table's type, fills, fades, grid and rules: the
  /// header's fill and type hidden without a header, the stripes' fill
  /// without stripes, the grid's colour without a grid.
  @override
  TableElement mapOwnColours(ColourMap f) {
    var headed = headerRow || headerColumn;
    var p = ColourPass(f);
    var cellSpec = p.part(this.cellSpec, (s) => s.mapColours(f));
    var headerSpec =
        p.part(this.headerSpec, (s) => s.mapColours(f.shownOnlyIf(headed)));
    var headerFill = p(this.headerFill, shown: headed);
    var cellFill = p(this.cellFill);
    var headerFade = p.partOrNone(
        this.headerFade, (g) => g.mapColours(f.shownOnlyIf(headed)));
    var cellFade = p.partOrNone(this.cellFade, (g) => g.mapColours(f));
    var zebraFill = p(this.zebraFill, shown: zebra);
    var gridColor =
        p(this.gridColor, shown: grid != TableGrid.none && gridWidth > 0);
    var rules = p.list(this.rules, (r) => r.mapColours(f));
    var animation = p.part(this.animation, (a) => a.mapColours(f));
    if (!p.changed) return this;
    return copyWith(
      cellSpec: cellSpec,
      headerSpec: headerSpec,
      headerFill: headerFill,
      cellFill: cellFill,
      headerFade: headerFade,
      cellFade: cellFade,
      zebraFill: zebraFill,
      gridColor: gridColor,
      rules: rules,
      animation: animation,
    );
  }

  /// props writes thirteen settings even at their defaults (headerRow, both
  /// specs, both fills, zebra and its fill, grid, its width and colour,
  /// pad, cr, headerRatio): the table's first saved form wrote them all, and
  /// every table saved since holds them. Every reader there has been falls
  /// back to the same defaults, so one left out would read the same; they
  /// stay so a table saves as it always has.
  @override
  Map<String, dynamic> props() => {
        "rows": rows,
        "headerRow": headerRow,
        if (headerColumn) "headerCol": true,
        if (!showOutline) "noOutline": true,
        "cellSpec": cellSpec.toJson(),
        "headerSpec": headerSpec.toJson(),
        "headerFill": colorToJson(headerFill),
        "cellFill": colorToJson(cellFill),
        if (headerFade != null) "headerFade": headerFade!.toJson(),
        if (cellFade != null) "cellFade": cellFade!.toJson(),
        "zebra": zebra,
        "zebraFill": colorToJson(zebraFill),
        "grid": grid.name,
        "gridWidth": gridWidth,
        "gridColor": colorToJson(gridColor),
        "pad": cellPadding,
        if (padTop != null) "padTop": padTop,
        if (padRight != null) "padRight": padRight,
        if (padBottom != null) "padBottom": padBottom,
        if (padLeft != null) "padLeft": padLeft,
        "cr": cornerRadius,
        if (pictureScale != _defaults.pictureScale) "picScale": pictureScale,
        if (columnWidths.isNotEmpty) "cols": columnWidths,
        "headerRatio": headerHeightRatio,
        if (rules.isNotEmpty) "rules": [for (var rule in rules) rule.toJson()],
        if (hiddenHeaders.isNotEmpty) "hiddenHeaders": hiddenHeaders,
        if (animation.any) "anim": animation.toJson(),
        if (turn != _defaults.turn) "turn": turn.name,
        if (dataStyle.isNotEmpty) "style": dataStyle,
        if (columnKinds.isNotEmpty)
          "columnKinds": {
            for (var MapEntry(:key, :value) in columnKinds.entries)
              "$key": value.name
          },
        if (groupRows) "groupRows": true,
        if (cards) "cards": true,
        if (picked != null) "picked": picked,
        if (ribbon.isNotEmpty) "ribbon": ribbon,
        if (sheet != null) "sheet": sheet!.toJson(),
      };

  /// fromJson reads a table as a sheet's cells are read
  /// (DataSheet.cellsFromJson: a nested list or object in a cell reads as
  /// empty), and every list to what a sheet has columns for.
  factory TableElement.fromJson(Map<String, dynamic> json, ElementBase b) {
    double? side(Object? v) =>
        jsonNum(v) == null ? null : jsonLength(v, _defaults.cellPadding);
    GradientSpec? fade(Object? v) =>
        v is Map ? GradientSpec.fromJson(v.cast<String, dynamic>()) : null;
    return TableElement(b,
        rows: DataSheet.cellsFromJson(json["rows"]),
        headerRow: jsonBool(json["headerRow"], true),
        headerColumn: jsonBool(json["headerCol"], false),
        showOutline: !jsonBool(json["noOutline"], false),
        cellSpec:
            jsonSpec(json["cellSpec"], TextSpec.fromJson, _defaults.cellSpec),
        headerSpec: jsonSpec(
            json["headerSpec"], TextSpec.fromJson, _defaults.headerSpec),
        headerFill: colorFromJson(json["headerFill"], _defaults.headerFill),
        cellFill: colorFromJson(json["cellFill"], _defaults.cellFill),
        headerFade: fade(json["headerFade"]),
        cellFade: fade(json["cellFade"]),
        zebra: jsonBool(json["zebra"], true),
        zebraFill: colorFromJson(json["zebraFill"], _defaults.zebraFill),
        grid: jsonEnum(TableGrid.values, json["grid"], _defaults.grid),
        gridWidth: jsonLength(json["gridWidth"], _defaults.gridWidth),
        gridColor: colorFromJson(json["gridColor"], _defaults.gridColor),
        cellPadding: jsonLength(json["pad"], _defaults.cellPadding),
        padTop: side(json["padTop"]),
        padRight: side(json["padRight"]),
        padBottom: side(json["padBottom"]),
        padLeft: side(json["padLeft"]),
        cornerRadius: jsonLength(json["cr"], _defaults.cornerRadius),
        pictureScale: jsonDouble(json["picScale"], _defaults.pictureScale)
            .clamp(0.05, 1.0),
        // A share of the width: a negative one is none, as a drag makes.
        columnWidths: jsonList(
            json["cols"], (c) => jsonIn(c, 1.0, 0, maxDesignLength),
            most: DataSheet.maxColumns),
        headerHeightRatio: jsonIn(json["headerRatio"],
            _defaults.headerHeightRatio, _minHeaderRatio, _maxHeaderRatio),
        rules: jsonObjects(json["rules"], TableRule.fromJson,
            most: _maxTableRules),
        hiddenHeaders: jsonList(
            json["hiddenHeaders"], (c) => jsonNum(c)?.toInt(),
            most: DataSheet.maxColumns),
        animation: jsonSpec(
            json["anim"], ElementAnimation.fromJson, _defaults.animation),
        turn: jsonEnum(TableTurn.values, json["turn"], _defaults.turn),
        dataStyle: jsonLabel(json["style"], _defaults.dataStyle),
        columnKinds: _kindsFromJson(json["columnKinds"]),
        groupRows: json["groupRows"] == true,
        cards: json["cards"] == true,
        picked: switch (jsonInt(json["picked"], 0)) {
          var c when c > 0 && c < DataSheet.maxColumns => c,
          _ => null,
        },
        ribbon: jsonLabel(json["ribbon"], _defaults.ribbon),
        sheet: SheetLink.fromJson(json["sheet"]));
  }

  /// _kindsFromJson reads saved column kinds ({"3": "ticks"}): a column a
  /// sheet could have, a kind known by name, words (never saved) left out.
  static Map<int, TableCellKind> _kindsFromJson(Object? json) => {
        if (json case Map m)
          for (var MapEntry(:key, :value)
              in m.entries.take(DataSheet.maxColumns))
            if (int.tryParse("$key") case var c?
                when c >= 0 && c < DataSheet.maxColumns)
              if (jsonEnum(TableCellKind.values, value, null) case var kind?
                  when kind != TableCellKind.words)
                c: kind,
      };
}
