import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_highlight.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart'
    show tableNumber;
import 'package:bruig/plugin_system/canvas/model/sheet_formula.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_reshape.dart';
import 'package:bruig/plugin_system/canvas/model/tabular_text.dart';

export 'package:bruig/plugin_system/canvas/model/sheet_formula.dart'
    show SheetError;

// data_sheet.dart is the Data element's data: a canvas keeps its data in
// sheets, as a Calc workbook does, and each Data element on it (a table or
// a chart) is a view of a range of one (SheetLink); a vector shape may
// follow one cell (VectorBind), and a sheet may be made from another
// (sheet_reshape.dart). Several can view one sheet, so a league table and a
// chart of its points cannot disagree. A cell holds raw typed text; what it
// shows is worked out (sheetShown). See data_sync.dart for keeping views in
// step with their sheet.

/// CellRange is a block of cells, from row [r0] and column [c0] to [r1] and
/// [c1] inclusive, counted from 0.
@immutable
class CellRange {
  final int r0, c0, r1, c1;
  const CellRange(this.r0, this.c0, this.r1, this.c1);

  /// of is the range [rows] tall and [cols] wide at [r0], [c0].
  factory CellRange.of(int rows, int cols, {int r0 = 0, int c0 = 0}) =>
      CellRange(r0, c0, r0 + math.max<int>(1, rows) - 1,
          c0 + math.max<int>(1, cols) - 1);

  int get rows => r1 - r0 + 1;
  int get cols => c1 - c0 + 1;

  bool _contains(int r, int c) => r >= r0 && r <= r1 && c >= c0 && c <= c1;

  /// clippedTo is it cut off past [used]'s last row and column, keeping its
  /// first row and column wherever they are: the cells past a sheet's last
  /// are empty, so a range reaching far past them reads only what is there.
  CellRange clippedTo(CellRange used) => CellRange(r0, c0,
      math.min(r1, math.max(used.r1, r0)), math.min(c1, math.max(used.c1, c0)));
  bool overlaps(CellRange o) =>
      !(o.r1 < r0 || o.r0 > r1 || o.c1 < c0 || o.c0 > c1);

  /// a1 is it as a spreadsheet writes it: "A1:H9".
  String get a1 => r0 == r1 && c0 == c1
      ? cellName(r0, c0)
      : "${cellName(r0, c0)}:${cellName(r1, c1)}";

  /// parse reads "A1:H9", "B4" or "a1:c3"; null for anything else.
  static CellRange? parse(String text) {
    var parts = text.trim().toUpperCase().split(":");
    if (parts.isEmpty || parts.length > 2) return null;
    var a = cellAt(parts.first), b = parts.length == 2 ? cellAt(parts[1]) : a;
    if (a == null || b == null) return null;
    return CellRange(math.min(a.$1, b.$1), math.min(a.$2, b.$2),
        math.max(a.$1, b.$1), math.max(a.$2, b.$2));
  }

  @override
  bool operator ==(Object other) =>
      other is CellRange &&
      other.r0 == r0 &&
      other.c0 == c0 &&
      other.r1 == r1 &&
      other.c1 == c1;

  @override
  int get hashCode => Object.hash(r0, c0, r1, c1);

  @override
  String toString() => a1;
}

/// columnName is column [c] as a spreadsheet letters it: A, B, … Z, AA.
String columnName(int c) {
  var s = "";
  for (var n = c + 1; n > 0; n = (n - 1) ~/ 26) {
    s = String.fromCharCode(65 + (n - 1) % 26) + s;
  }
  return s;
}

/// cellName is the cell at row [r], column [c]: "B4".
String cellName(int r, int c) => "${columnName(c)}${r + 1}";

/// _maxSheetRows and _maxSheetColumns are the most a sheet can be, as in
/// spreadsheets (1,048,576 rows, columns to XFD). A cell named past them is
/// no cell, so a received canvas's "A1:ZZZ99999999" is not worked through.
const _maxSheetRows = 1048576, _maxSheetColumns = 16384;

/// _maxRules is the most colour rules a sheet is read with: a sheet has a
/// handful, and every cell painted is checked against each.
const _maxRules = 1000;

/// cellAt reads "B4" (or "$B$4") as its row and column; null otherwise.
(int, int)? cellAt(String text) {
  var m = _cellName.firstMatch(text.trim());
  if (m == null) return null;
  var c = 0;
  for (var ch in m.group(1)!.codeUnits) {
    c = c * 26 + (ch - 64);
  }
  var r = int.parse(m.group(2)!);
  if (r < 1 || r > _maxSheetRows || c > _maxSheetColumns) return null;
  return (r - 1, c - 1);
}

final _cellName = RegExp(r"^\$?([A-Z]{1,3})\$?(\d{1,7})$");

/// SheetView is an element that shows a range of a sheet through a
/// [SheetLink] (a table, a chart), so what follows a sheet finds its views
/// and moves their links one way whatever their kind. How each kind is made
/// from the cells stays with the sheet's keeping in step (data_sync.dart).
abstract interface class SheetView {
  /// sheet is its link, null only until it is given one.
  SheetLink? get sheet;

  /// withLink is it viewing [link] instead.
  CanvasElement withLink(SheetLink link);
}

/// SortLevel is a column a view's rows are put in order by, counted from
/// its range's first, and which way.
typedef SortLevel = ({int column, bool descending});

/// SheetLink is a Data element's view of a sheet: which sheet, the range it
/// shows (its first row the headings), and for a chart which of its
/// columns label the axis and which are its series, counted from the
/// range's first column.
@immutable
class SheetLink {
  final String sheet;
  final CellRange range;
  final int labels;
  final List<int> series;

  /// The rows this view shows of its range, without changing the sheet
  /// (so a table can show all 20 clubs and a chart the top 5): in order of
  /// column [sortBy] (null, the sheet's own order), largest first where
  /// [descending]; only those whose column [whereColumn] meets [where] (a
  /// COUNTIF criterion: ">5", "Arsenal", "<>0"); the first [top] (0, all).
  final int? sortBy;
  final bool descending;

  /// thenBy are the columns that decide, in turn, the rows [sortBy] and the
  /// levels before left equal: a league's goal difference, then goals
  /// scored. At most [maxThenBy]; nothing without [sortBy].
  final List<SortLevel> thenBy;
  final int top;
  final int? whereColumn;
  final String where;

  // How a chart reads its rows (the Data Studio's Charts tab):

  /// group brings rows with the same label together, made one by how it
  /// names (null, each row its own).
  final Aggregate? group;

  /// bottom takes the last [top] rows rather than the first.
  final bool bottom;

  /// places is which places to show, as "1-3, 16-19", counted after the
  /// order; [gap] puts an empty slot between groups of them.
  final String places;
  final bool gap;

  /// colourBy is a column (counted from the range's first) that colours each
  /// mark: words a colour each, numbers a scale; on a line chart, words
  /// make a line each. Null, none.
  final int? colourBy;

  /// through is a column of dates the chart shows one at a time, [at] the
  /// one shown (empty, the last). Null, none.
  final int? through;
  final String at;

  /// split draws a small chart for each word of a column, all on one
  /// scale. Null, one chart.
  final int? split;

  /// numbering keeps a table's first column where it is while its rows
  /// are sorted or picked: a league's position belongs to the place, not
  /// to the club in it, so it goes on reading 1, 2, 3.
  final bool numbering;

  /// others adds "All others" after the first [top], adding up the rest.
  final bool others;

  /// bins draws a histogram: the first series' numbers counted into this
  /// many equal ranges. 0, none.
  final int bins;

  /// pointNames is a column (counted from the range's first) that names
  /// each point of a scatter, whose labels are its numbers across. Null,
  /// none.
  final int? pointNames;

  const SheetLink(this.sheet, this.range,
      {this.labels = 0,
      this.series = const [],
      this.sortBy,
      this.descending = true,
      this.thenBy = const [],
      this.top = 0,
      this.whereColumn,
      this.where = "",
      this.group,
      this.bottom = false,
      this.places = "",
      this.gap = true,
      this.colourBy,
      this.through,
      this.at = "",
      this.split,
      this.numbering = false,
      this.others = false,
      this.bins = 0,
      this.pointNames})
      : assert(sortBy == null || sortBy >= 0),
        assert(whereColumn == null || whereColumn >= 0),
        assert(colourBy == null || colourBy >= 0),
        assert(through == null || through >= 0),
        assert(split == null || split >= 0),
        assert(pointNames == null || pointNames >= 0);

  /// plain is whether it shows its range's rows as they are.
  bool get plain =>
      sortBy == null &&
      top <= 0 &&
      (whereColumn == null || where.trim().isEmpty) &&
      !charted;

  /// charted is whether it reads its rows as only a chart can: grouped, one
  /// date at a time, coloured by a column, or by places or from the bottom.
  bool get charted =>
      group != null ||
      through != null ||
      colourBy != null ||
      places.trim().isNotEmpty ||
      (bottom && top > 0) ||
      (others && top > 0) ||
      bins > 0 ||
      split != null;

  /// _same is what copyWith is given for a column field it leaves as it is,
  /// so null can let one go: no column is negative, and an older caller's
  /// -1 for none trips the constructor's assert rather than meaning this.
  static const _same = -0x7fffffff;

  /// copyWith is it with each field given changed, a column field given
  /// null let go; [ungrouped] is it with its [group] let go.
  SheetLink copyWith(
          {String? sheet,
          CellRange? range,
          int? labels,
          List<int>? series,
          int? sortBy = _same,
          bool? descending,
          List<SortLevel>? thenBy,
          int? top,
          int? whereColumn = _same,
          String? where,
          Aggregate? group,
          bool ungrouped = false,
          bool? bottom,
          String? places,
          bool? gap,
          int? colourBy = _same,
          int? through = _same,
          String? at,
          int? split = _same,
          bool? numbering,
          bool? others,
          int? bins,
          int? pointNames = _same}) =>
      SheetLink(sheet ?? this.sheet, range ?? this.range,
          labels: labels ?? this.labels,
          series: series ?? this.series,
          sortBy: sortBy == _same ? this.sortBy : sortBy,
          descending: descending ?? this.descending,
          thenBy: thenBy ?? this.thenBy,
          top: top ?? this.top,
          whereColumn: whereColumn == _same ? this.whereColumn : whereColumn,
          where: where ?? this.where,
          group: ungrouped ? null : group ?? this.group,
          bottom: bottom ?? this.bottom,
          places: places ?? this.places,
          gap: gap ?? this.gap,
          colourBy: colourBy == _same ? this.colourBy : colourBy,
          through: through == _same ? this.through : through,
          at: at ?? this.at,
          split: split == _same ? this.split : split,
          numbering: numbering ?? this.numbering,
          others: others ?? this.others,
          bins: bins ?? this.bins,
          pointNames: pointNames == _same ? this.pointNames : pointNames);

  /// mapColumns is it over [range] (where its range is now), each column it
  /// names where [to] puts it, counted from the sheet's first; null where it
  /// was taken out. Its labels then fall to the range's first column, a
  /// series goes, and any other column it names is none.
  SheetLink mapColumns(CellRange range, int? Function(int column) to) {
    int? at(int p) => switch (to(this.range.c0 + p)) {
          var c? => c - range.c0,
          null => null,
        };
    int? other(int? p) => p == null ? null : at(p);
    return copyWith(
        range: range,
        labels: at(labels) ?? 0,
        series: [
          for (var p in series)
            if (at(p) case var q?) q
        ],
        sortBy: other(sortBy),
        thenBy: [
          for (var l in thenBy)
            if (at(l.column) case var c?) (column: c, descending: l.descending)
        ],
        whereColumn: other(whereColumn),
        colourBy: other(colourBy),
        through: other(through),
        split: other(split),
        pointNames: other(pointNames));
  }

  Map<String, dynamic> toJson() => {
        "id": sheet,
        "range": range.a1,
        if (labels != 0) "labels": labels,
        if (series.isNotEmpty) "series": series,
        if (sortBy != null) "sortBy": sortBy,
        if (sortBy != null && !descending) "ascending": true,
        if (sortBy != null && thenBy.isNotEmpty)
          "thenBy": [
            for (var l in thenBy)
              {"c": l.column, if (!l.descending) "ascending": true}
          ],
        if (top > 0) "top": top,
        if (whereColumn != null && where.isNotEmpty) "whereColumn": whereColumn,
        if (whereColumn != null && where.isNotEmpty) "where": where,
        if (group != null) "group": group!.name,
        if (bottom) "bottom": true,
        if (places.isNotEmpty) "places": places,
        if (!gap) "gap": false,
        if (colourBy != null) "colourBy": colourBy,
        if (through != null) "through": through,
        if (at.isNotEmpty) "at": at,
        if (split != null) "split": split,
        if (numbering) "numbering": true,
        if (others) "others": true,
        if (bins > 0) "bins": bins,
        if (pointNames != null) "pointNames": pointNames,
      };

  /// columnIn is column [c] as a menu of the range's columns shows it: one
  /// past the range's last (the range made narrower) as its last.
  int? columnIn(int? c) => c == null ? null : math.min(c, range.cols - 1);

  /// maxThenBy is the most levels after the first a view sorts by: three
  /// in all, as a league breaks its ties.
  static const maxThenBy = 2;

  /// topMost is the most rows "how many" is set to, in every panel; a view
  /// read with more keeps them.
  static const topMost = 100;

  /// topsOffered are the counts a menu of how many rows offers, [top]
  /// itself among them where it is not one.
  List<int> get topsOffered => {
        ...const [3, 5, 8, 10, 12, 15, 20, 25, 30, 50, topMost],
        if (top > 0) top,
      }.toList()
        ..sort();

  /// _sortLevel is a saved level after the first, or null where it names
  /// no column.
  static SortLevel? _sortLevel(Object? j) {
    if (j is! Map) return null;
    var c = jsonNum(j["c"]);
    if (c == null || c < 0 || c >= DataSheet.maxColumns) return null;
    return (column: c.toInt(), descending: j["ascending"] != true);
  }

  static SheetLink? fromJson(Object? j) {
    if (j is! Map) return null;
    var id = jsonId(j["id"], ""),
        range = CellRange.parse(jsonId(j["range"], ""));
    if (id.isEmpty || range == null) return null;
    int n(String k, int or) => jsonInt(j[k], or);
    // A column, or none: an older file wrote none as -1.
    int? column(String k) => switch (jsonInt(j[k], -1)) {
          >= 0 && var c => c,
          _ => null,
        };
    return SheetLink(id, range,
        labels: n("labels", 0),
        series: jsonColumns(j["series"]),
        sortBy: column("sortBy"),
        descending: j["ascending"] != true,
        thenBy: jsonList(j["thenBy"], _sortLevel, most: maxThenBy),
        top: n("top", 0),
        whereColumn: column("whereColumn"),
        where: jsonString(j["where"], ""),
        group: jsonEnum(Aggregate.values, j["group"], null),
        bottom: j["bottom"] == true,
        places: jsonString(j["places"], ""),
        gap: j["gap"] != false,
        colourBy: column("colourBy"),
        through: column("through"),
        at: jsonString(j["at"], ""),
        split: column("split"),
        numbering: j["numbering"] == true,
        others: j["others"] == true,
        bins: n("bins", 0),
        pointNames: column("pointNames"));
  }

  @override
  bool operator ==(Object other) =>
      other is SheetLink &&
      other.sheet == sheet &&
      other.range == range &&
      other.labels == labels &&
      listEquals(other.series, series) &&
      other.sortBy == sortBy &&
      other.descending == descending &&
      listEquals(other.thenBy, thenBy) &&
      other.top == top &&
      other.whereColumn == whereColumn &&
      other.where == where &&
      other.group == group &&
      other.bottom == bottom &&
      other.places == places &&
      other.gap == gap &&
      other.colourBy == colourBy &&
      other.through == through &&
      other.at == at &&
      other.split == split &&
      other.numbering == numbering &&
      other.others == others &&
      other.bins == bins &&
      other.pointNames == pointNames;

  @override
  int get hashCode => Object.hashAll([
        sheet,
        range,
        labels,
        Object.hashAll(series),
        sortBy,
        descending,
        Object.hashAll(thenBy),
        top,
        whereColumn,
        where,
        group,
        bottom,
        places,
        gap,
        colourBy,
        through,
        at,
        split,
        numbering,
        others,
        bins,
        pointNames,
      ]);
}

/// Aggregate is what one number is made of a group's numbers, as
/// SheetLink.group and SheetMade.how name it.
enum Aggregate {
  total("Added up"),
  average("Averaged"),
  count("Counted"),
  most("The most"),
  least("The least");

  /// label is how a menu of what a group's numbers become says it.
  final String label;
  const Aggregate(this.label);

  /// apply is it of [values]: count is how many there are, gaps too (a row
  /// each); the rest leave gaps (NaN) out and come to NaN where none is
  /// left, as a pivot leaves a group with no numbers blank.
  double apply(List<double> values) {
    if (this == count) return values.length.toDouble();
    var v = [
      for (var x in values)
        if (!x.isNaN) x
    ];
    if (v.isEmpty) return double.nan;
    return switch (this) {
      Aggregate.average => v.fold(0.0, (a, b) => a + b) / v.length,
      Aggregate.most => v.reduce(math.max),
      Aggregate.least => v.reduce(math.min),
      _ => v.fold(0.0, (a, b) => a + b),
    };
  }
}

/// DataSheet is one sheet: its name and what was typed in each cell, row by
/// row (rows may be ragged: a missing cell is empty).
@immutable
class DataSheet {
  final String id;
  final String name;
  final List<List<String>> cells;

  /// formats are cells' own number formats, by name ("B2"); columnFormats
  /// a whole column's, by index -- a cell's own over its column's.
  final Map<String, CellFormat> formats;
  final Map<int, CellFormat> columnFormats;

  /// rules are its colour rules (Calc's conditional formatting): data
  /// bars, colour scales and highlights, drawn by the tables showing them.
  final List<SheetRule> rules;

  /// source is where its numbers come from (Connect data in the Data
  /// Studio): a web address or a file, mapped into columns. Every table and
  /// chart of the sheet follows a refresh. Off for a sheet typed in.
  final DataSource source;

  /// spotlight is one row picked out wherever the sheet is shown: its mark
  /// lit in every chart, its row tinted in every table. Empty, none.
  final String spotlight;
  final Color spotlightColour;

  /// gridRows and gridColumns are how many rows and columns the Data
  /// Studio's grid has at least (40 rows to start, more added at the end of
  /// the row numbers), since the cells typed always show. See [shownRows].
  final int gridRows, gridColumns;

  /// made is how it is made from another sheet (sheet_reshape.dart): made
  /// again when that one changes. Null for a sheet typed in or connected.
  final SheetMade? made;

  /// folder is its folder in the Data Studio's sheet list; "" for none.
  final String folder;

  const DataSheet(
      {required this.id,
      this.name = "Sheet",
      this.cells = const [],
      this.formats = const {},
      this.columnFormats = const {},
      this.rules = const [],
      this.source = const DataSource(),
      this.spotlight = "",
      this.spotlightColour = highlightColour,
      this.gridRows = _defaultGridRows,
      this.gridColumns = _defaultGridColumns,
      this.made,
      this.folder = ""});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = DataSheet(id: "");

  static const int _defaultGridRows = 40, _defaultGridColumns = 26;

  /// shownRows and shownColumns are how many the grid has: its own size, or
  /// as many as are typed in, whichever is more.
  int get shownRows => math.max(gridRows, rowCount);
  int get shownColumns => math.max(gridColumns, columnCount);

  /// formatAt is cell [r], [c]'s number format: its own, its column's, or
  /// null for General.
  CellFormat? formatAt(int r, int c) =>
      formats[cellName(r, c)] ?? columnFormats[c];

  int get rowCount => cells.length;

  /// columnCount is the widest row's length, kept with the sheet (which
  /// never changes): the grid asks for it at every paint.
  int get columnCount =>
      _columnsOf[this] ??= cells.fold<int>(0, (n, r) => math.max(n, r.length));
  static final _columnsOf = Expando<int>();

  /// raw is what was typed in row [r], column [c]: empty past the edge.
  String raw(int r, int c) =>
      r >= 0 && r < cells.length && c >= 0 && c < cells[r].length
          ? cells[r][c]
          : "";

  /// used is the block from A1 holding everything typed, kept with the
  /// sheet: every range a formula reads is clipped to it.
  CellRange get used => _usedOf[this] ??= CellRange.of(rowCount, columnCount);
  static final _usedOf = Expando<CellRange>();

  DataSheet copyWith(
          {String? name,
          List<List<String>>? cells,
          Map<String, CellFormat>? formats,
          Map<int, CellFormat>? columnFormats,
          List<SheetRule>? rules,
          DataSource? source,
          String? spotlight,
          Color? spotlightColour,
          int? gridRows,
          int? gridColumns,
          SheetMade? made,
          bool unmade = false,
          String? folder}) =>
      DataSheet(
          id: id,
          name: name ?? this.name,
          cells: cells ?? this.cells,
          formats: formats ?? this.formats,
          columnFormats: columnFormats ?? this.columnFormats,
          rules: rules ?? this.rules,
          source: source ?? this.source,
          spotlight: spotlight ?? this.spotlight,
          spotlightColour: spotlightColour ?? this.spotlightColour,
          gridRows: gridRows ?? this.gridRows,
          gridColumns: gridColumns ?? this.gridColumns,
          made: unmade ? null : made ?? this.made,
          folder: folder ?? this.folder);

  /// mapColours maps the rules' colours and the spotlight's, hidden with no
  /// row picked out (as it is saved).
  DataSheet mapColours(ColourMap f) {
    var p = ColourPass(f);
    var rules = p.list(this.rules, (r) => r.mapColours(f));
    var spotlightColour = p(this.spotlightColour, shown: spotlight.isNotEmpty);
    if (!p.changed) return this;
    return copyWith(rules: rules, spotlightColour: spotlightColour);
  }

  /// withBlock is it with [rows] written from [r0], [c0], and the cells of
  /// [clear] it doesn't reach emptied (where a view shrank). Rows and
  /// columns are added past the edge; empty ones left at the end go.
  DataSheet withBlock(int r0, int c0, List<List<String>> rows,
      {CellRange? clear}) {
    var height = math.max(cells.length, r0 + rows.length);
    var next = [
      for (var r = 0; r < height; r++)
        [...(r < cells.length ? cells[r] : const <String>[])]
    ];
    void put(int r, int c, String v) {
      var row = next[r];
      if (c >= row.length) {
        if (v.isEmpty) return;
        row.addAll(List.filled(c - row.length + 1, ""));
      }
      row[c] = v;
    }

    if (clear != null) {
      for (var r = clear.r0; r <= clear.r1 && r < next.length; r++) {
        for (var c = clear.c0; c <= clear.c1; c++) {
          var inBlock = r >= r0 &&
              r < r0 + rows.length &&
              c >= c0 &&
              c < c0 + rows[r - r0].length;
          if (!inBlock) put(r, c, "");
        }
      }
    }
    for (var (i, row) in rows.indexed) {
      for (var (j, v) in row.indexed) {
        put(r0 + i, c0 + j, v);
      }
    }
    return copyWith(cells: capped(trimmedRows(next)));
  }

  /// withCell is it with [text] typed in row [r], column [c].
  DataSheet withCell(int r, int c, String text) => withBlock(r, c, [
        [text]
      ]);

  Map<String, dynamic> toJson() => {
        "id": id,
        "name": name,
        "cells": cells,
        if (formats.isNotEmpty)
          "formats": {
            for (var MapEntry(:key, :value) in formats.entries)
              key: value.toJson()
          },
        if (columnFormats.isNotEmpty)
          "columnFormats": {
            for (var MapEntry(:key, :value) in columnFormats.entries)
              "$key": value.toJson()
          },
        if (rules.isNotEmpty) "rules": [for (var r in rules) r.toJson()],
        if (source.kind != DataKind.typed) "source": source.toJson(),
        if (spotlight.isNotEmpty) "spotlight": spotlight,
        if (spotlight.isNotEmpty) "spotlightColour": spotlightColour.toARGB32(),
        if (gridRows != _defaults.gridRows) "gridRows": gridRows,
        if (gridColumns != _defaults.gridColumns) "gridColumns": gridColumns,
        if (made != null) "made": made!.toJson(),
        if (folder.isNotEmpty) "folder": folder,
      };

  /// maxCells is the most cells a sheet holds, however it is written: read
  /// from a file, imported, made from another or filled by a source. A
  /// sheet is held in memory and worked through whole.
  static const maxCells = 2000000;

  /// maxColumns is the most columns a sheet has, as in spreadsheets (to XFD).
  static const maxColumns = _maxSheetColumns;

  /// maxDocumentCells is the most cells a canvas's sheets hold between
  /// them as it is read or a file is imported into it: two full sheets.
  /// Each cell is a string kept in memory, a few dozen bytes, and every
  /// sheet is worked through as the canvas opens; two full sheets are
  /// already a few hundred megabytes.
  static const maxDocumentCells = 2 * maxCells;

  /// maxSheets is the most sheets a canvas holds as it is read, pasted into
  /// or given sheets by an import: ten times the most any canvas made so
  /// far has, and few enough that every panel listing them stays quick.
  static const maxSheets = 1000;

  /// fullSays is why no sheet is added to a canvas holding [maxSheets]:
  /// said alike by an import, a sheet added by hand and Connect into a new
  /// one.
  static String get fullSays => "A canvas holds at most "
      "${textFormat(maxSheets.toDouble(), "#,##0")} sheets: take some out "
      "first.";

  /// capped is [rows] held to what a sheet holds: a row no wider than
  /// [maxColumns], no more rows than a sheet has, and whole rows only while
  /// they come to no more than [most] cells (at most [maxCells]). [rows]
  /// itself where it is a list that fits, so a caller can tell a cut. Rows
  /// are taken one at a time, so a made sheet's rows past the limit are
  /// never made.
  static List<List<String>> capped(Iterable<List<String>> rows,
      {int most = maxCells}) {
    var left = math.min(most, maxCells);
    var out = <List<String>>[];
    var cut = false;
    for (var row in rows) {
      if (out.length >= _maxSheetRows) {
        cut = true;
        break;
      }
      if (row.length > maxColumns) {
        row = row.sublist(0, maxColumns);
        cut = true;
      }
      if (row.length > left) {
        cut = true;
        break;
      }
      left -= row.length;
      out.add(row);
    }
    return !cut && rows is List<List<String>> ? rows : out;
  }

  /// cellCount is how many cells [sheets] hold between them.
  static int cellCount(Iterable<DataSheet> sheets) =>
      sheets.fold(0, (n, s) => s.cells.fold(n, (m, r) => m + r.length));

  /// cellsFromJson reads saved rows of cells as a sheet holds them (see
  /// [capped]): shared with a table, which saves its rows the same way.
  static List<List<String>> cellsFromJson(Object? j, {int most = maxCells}) =>
      capped(j is List ? _rowsFromJson(j) : const [], most: most);

  static Iterable<List<String>> _rowsFromJson(List j) sync* {
    for (var r in j) {
      if (r is! List) continue;
      // A cell is saved as its text; a number or TRUE from an older or
      // hand-written file reads as it writes, and anything else is empty.
      yield [
        for (var c in r.take(maxColumns))
          c is String ? jsonString(c, "") : (c is num || c is bool ? "$c" : "")
      ];
    }
  }

  /// listFromJson reads a canvas's sheets, the first [maxSheets] of them,
  /// every one bounded as [fromJson] says, and all of them to
  /// [maxDocumentCells] between them: a sheet past what is left is cut to
  /// it.
  static List<DataSheet> listFromJson(Object? j) {
    var left = maxDocumentCells;
    return jsonList(j, most: maxSheets, (entry) {
      var s = fromJson(entry, most: left);
      if (s != null) left -= cellCount([s]);
      return s;
    });
  }

  static DataSheet? fromJson(Object? j, {int most = maxCells}) {
    if (j is! Map) return null;
    var id = jsonId(j["id"], "");
    if (id.isEmpty) return null;
    return DataSheet(
        id: id,
        name: jsonLabel(j["name"], "Sheet"),
        cells: cellsFromJson(j["cells"], most: most),
        formats: {
          if (j["formats"] case Map f)
            for (var MapEntry(:key, :value) in f.entries.take(maxCells))
              if (key is String && key.length <= maxIdLength)
                if (CellFormat.fromJson(value) case var cf?) key: cf,
        },
        columnFormats: {
          if (j["columnFormats"] case Map f)
            for (var MapEntry(:key, :value) in f.entries.take(maxColumns))
              if (int.tryParse("$key") case var c?
                  when c >= 0 && c < maxColumns)
                if (CellFormat.fromJson(value) case var cf?) c: cf,
        },
        spotlight: jsonString(j["spotlight"], ""),
        spotlightColour: j["spotlightColour"] is int
            ? Color(j["spotlightColour"] as int)
            : highlightColour,
        gridRows: j["gridRows"] is int
            ? (j["gridRows"] as int).clamp(1, _maxSheetRows)
            : _defaultGridRows,
        gridColumns: j["gridColumns"] is int
            ? (j["gridColumns"] as int).clamp(1, _maxSheetColumns)
            : _defaultGridColumns,
        made: SheetMade.fromJson(j["made"]),
        folder: jsonLabel(j["folder"], ""),
        source: jsonSpec(j["source"], DataSource.fromJson, _defaults.source),
        rules: jsonList(j["rules"], SheetRule.fromJson, most: _maxRules));
  }
}

/// unusedName is [want], or where [taken] holds it, [want] with the first
/// number from 2 that is free after [join] ("League 2", "sheet-t-2"); what
/// it gives is added to [taken]. A sheet's name and id are made by it.
String unusedName(String want, Set<String> taken, {String join = " "}) {
  var name = want;
  for (var n = 2; taken.contains(name); n++) {
    name = "$want$join$n";
  }
  taken.add(name);
  return name;
}

/// jsonColumns is a saved list of column numbers: no more than a sheet has
/// columns, anything not a number left out.
List<int> jsonColumns(Object? j) =>
    jsonList(j, (c) => jsonNum(c)?.toInt(), most: DataSheet.maxColumns);

/// CellFormatKind is how a cell writes its number.
enum CellFormatKind { general, number, money, percent, short, date, text }

/// CellFormat is a cell's (or a column's) number format: how its number is
/// written, to how many decimals, money with which sign, a date how.
@immutable
class CellFormat {
  final CellFormatKind kind;
  final int? decimals;
  final String symbol;
  final String date;
  const CellFormat(this.kind,
      {this.decimals, this.symbol = r"$", this.date = "dd/mm/yyyy"});

  /// _defaults is one as made: what a saved one means by leaving a field
  /// out.
  static const _defaults = CellFormat(CellFormatKind.general);

  /// maxDecimals is the most decimals a format writes: the Data Studio's
  /// steps stop there, and a received file's are held to it.
  static const maxDecimals = 10;

  /// places is how many decimals it writes.
  int get places =>
      decimals ??
      switch (kind) {
        CellFormatKind.money => 2,
        CellFormatKind.percent || CellFormatKind.short => 1,
        _ => 0,
      };

  CellFormat copyWith({int? decimals}) => CellFormat(kind,
      decimals: decimals ?? this.decimals, symbol: symbol, date: date);

  String write(Object? v) {
    if (v is! double) return _sheetText(v);
    var zeros = places > 0 ? ".${"0" * places}" : "";
    return switch (kind) {
      CellFormatKind.general =>
        decimals == null ? generalNumber(v) : textFormat(v, "0$zeros"),
      CellFormatKind.number => textFormat(v, "#,##0$zeros"),
      CellFormatKind.money => v < 0
          ? "-$symbol${textFormat(-v, "#,##0$zeros")}"
          : "$symbol${textFormat(v, "#,##0$zeros")}",
      CellFormatKind.percent => textFormat(v, "0$zeros%"),
      CellFormatKind.short => _short(v, places),
      CellFormatKind.date => textFormat(v, date),
      CellFormatKind.text => generalNumber(v),
    };
  }

  static String _short(double v, int places) {
    var a = v.abs();
    var (d, s) = a >= 1e12
        ? (1e12, "T")
        : a >= 1e9
            ? (1e9, "B")
            : a >= 1e6
                ? (1e6, "M")
                : a >= 1e3
                    ? (1e3, "k")
                    : (1.0, "");
    var zeros = s.isEmpty ? "" : (places > 0 ? ".${"0" * places}" : "");
    return "${textFormat(v / d, "0$zeros")}$s";
  }

  Map<String, dynamic> toJson() => {
        "kind": kind.name,
        if (decimals != null) "decimals": decimals,
        if (kind == CellFormatKind.money) "symbol": symbol,
        if (kind == CellFormatKind.date) "date": date,
      };

  static CellFormat? fromJson(Object? j) {
    if (j is! Map) return null;
    var kind = jsonEnum(CellFormatKind.values, j["kind"], null);
    if (kind == null) return null;
    return CellFormat(kind,
        decimals: jsonNum(j["decimals"])?.toInt().clamp(0, maxDecimals),
        symbol: jsonLabel(j["symbol"], _defaults.symbol),
        date: jsonLabel(j["date"], _defaults.date));
  }

  @override
  bool operator ==(Object other) =>
      other is CellFormat &&
      other.kind == kind &&
      other.decimals == decimals &&
      other.symbol == symbol &&
      other.date == date;
  @override
  int get hashCode => Object.hash(kind, decimals, symbol, date);
}

/// _sheetText is a value as General writes it.
String _sheetText(Object? v) => switch (v) {
      null => "",
      double d => generalNumber(d),
      bool b => b ? "TRUE" : "FALSE",
      SheetError e => e.code,
      _ => "$v",
    };

/// trimmedRows is [rows] without the empty cells ending each row and the
/// empty rows ending the sheet, a row with none to drop kept as it was.
List<List<String>> trimmedRows(List<List<String>> rows) {
  var out = [
    for (var r in rows)
      () {
        var n = r.length;
        while (n > 0 && r[n - 1].isEmpty) {
          n--;
        }
        return n == r.length ? r : r.sublist(0, n);
      }(),
  ];
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out;
}

/// _calcs are each sheet's worked-out values, kept with it: a sheet never
/// changes, so what its formulas come to doesn't either -- but for TODAY(),
/// so they are worked out afresh in each quarter of an hour
/// (formulaQuarter), the step every time zone's midnight falls on.
final Expando<_SheetCalc> _calcs = Expando();

class _SheetCalc {
  final DataSheet sheet;
  final int at;
  final Map<int, Object?> _done = {};
  final Set<int> _working = {};

  /// _cuts counts the steps cut short at [_maxChain]: a value worked out in
  /// one is not kept, as it is the cut's and not the cell's.
  int _cuts = 0;

  /// _cutAt is the cell the step being tried was cut short at, and
  /// _cutFrom the cells reading it then.
  int? _cutAt;
  Set<int> _cutFrom = const {};

  /// _waiting are the cells of the steps put off until a deeper one is
  /// worked out: one of them read again there is a cycle.
  final Set<int> _waiting = {};
  static const _maxChain = 500;
  _SheetCalc(this.sheet, this.at);

  /// value is cell [r], [c]'s value. A formula reading a formula reading
  /// one... is worked out by recursion, which a chain thousands long would
  /// run out of stack for: so it is worked out in steps of at most
  /// [_maxChain]. A step going deeper is cut short there, the cell it
  /// stopped at worked out first, on its own, and the step tried again.
  /// Nothing worked out in a step cut short is kept, so a cell comes to the
  /// same whichever is read first, and each is worked out about once.
  Object? value(int r, int c) {
    var key = r * 100000 + c;
    if (_working.isNotEmpty) return _value(key);
    // Each step put off, with the cells it was reading when it was cut.
    var steps = [(key, <int>{})];
    while (true) {
      var (at, held) = steps.last;
      _waiting.removeAll(held);
      held.clear();
      _cutAt = null;
      var v = _value(at);
      var cut = _cutAt;
      if (cut == null) {
        // Kept even where it is a cycle found at once, so the step that
        // put it off, tried again, is not cut there again.
        _done.putIfAbsent(at, () => v);
        steps.removeLast();
        if (steps.isEmpty) return v;
      } else {
        held.addAll(_cutFrom);
        _waiting.addAll(_cutFrom);
        steps.add((cut, <int>{}));
      }
    }
  }

  Object? _value(int key) {
    if (_done.containsKey(key)) return _done[key];
    var raw = sheet.raw(key ~/ 100000, key % 100000);
    Object? v;
    var cuts = _cuts;
    if (raw.startsWith("=") && raw.length > 1) {
      if (_waiting.contains(key) || _working.contains(key)) {
        return SheetError.cycle;
      }
      if (_working.length >= _maxChain) {
        if (_cutAt == null) {
          _cutAt = key;
          _cutFrom = {..._working};
        }
        _cuts++;
        // Never shown: the step is tried again once this cell is known.
        return SheetError.ref;
      }
      _working.add(key);
      try {
        var node = parseFormula(raw.substring(1));
        v = node == null
            ? SheetError.syntax
            : evaluateFormula(node, value, within: sheet.used);
      } finally {
        _working.remove(key);
      }
    } else {
      v = typedValue(raw);
    }
    if (_cuts == cuts) _done[key] = v;
    return v;
  }
}

/// typedValue is what typed text [raw] is: a number where it reads as one
/// ("1,240", "+4%" -- read as tables and charts always read them), nothing
/// where it is empty, and otherwise the text ("'" in front keeps it text).
Object? typedValue(String raw) {
  if (raw.isEmpty) return null;
  if (raw.startsWith("'")) return raw.substring(1);
  return cellNumber(raw) ?? raw;
}

/// sheetValue is the value of cell [r], [c] of [sheet]: a number, text,
/// TRUE/FALSE, an error or null; a formula's worked out.
Object? sheetValue(DataSheet sheet, int r, int c) {
  var calc = _calcs[sheet], now = formulaQuarter();
  if (calc == null || calc.at != now) {
    _calcs[sheet] = calc = _SheetCalc(sheet, now);
  }
  return calc.value(r, c);
}

/// sheetPlain is what cell [r], [c] of [sheet] holds, written as General
/// writes it: a formula's value, and a number as its value rather than its
/// format (a 25% cell as 0.25). A date or text format, which a number's
/// value would not read as, writes it as it shows.
String sheetPlain(DataSheet sheet, int r, int c) =>
    switch (sheet.formatAt(r, c)?.kind) {
      CellFormatKind.date || CellFormatKind.text => sheetShown(sheet, r, c),
      _ => _sheetText(sheetValue(sheet, r, c)),
    };

/// sheetShown is what cell [r], [c] of [sheet] shows: what was typed, as
/// it was typed, unless a formula works it out or a format writes it.
String sheetShown(DataSheet sheet, int r, int c) {
  var raw = sheet.raw(r, c);
  var format = sheet.formatAt(r, c);
  if (!raw.startsWith("=") &&
      (format == null || format.kind == CellFormatKind.text)) {
    return raw.startsWith("'") ? raw.substring(1) : raw;
  }
  var v = sheetValue(sheet, r, c);
  return format == null ? _sheetText(v) : format.write(v);
}

// ---------- Colour rules ----------

/// _ruleColour is a colour rule's, and a data bar's, until another is
/// picked: green.
const _ruleColour = Color(0xFF2ED6A1);

/// SheetRuleKind is what a colour rule does.
enum SheetRuleKind { bars, scale, above, below, top, equal }

/// SheetRule is a colour rule over [range]: data bars in [colour]; a scale
/// from [low] to [high]; or [colour] behind the cells above or below
/// [value] (the average, empty), among the top [value], or equal to it.
@immutable
class SheetRule {
  final CellRange range;
  final SheetRuleKind kind;
  final Color colour;
  final Color low, high;
  final String value;
  const SheetRule(this.range, this.kind,
      {this.colour = _ruleColour,
      this.low = const Color(0xFFF4A6A0),
      this.high = const Color(0xFFA6E6C8),
      this.value = ""});

  SheetRule copyWith({CellRange? range}) => SheetRule(range ?? this.range, kind,
      colour: colour, low: low, high: high, value: value);

  /// mapColours maps the rule's colours: [colour] shown for every kind but a
  /// scale, which draws from [low] to [high] instead (it is saved for every
  /// kind; the scale's two only for a scale).
  SheetRule mapColours(ColourMap f) {
    var scale = kind == SheetRuleKind.scale;
    var p = ColourPass(f);
    var colour = p(this.colour, shown: !scale);
    var low = p(this.low, shown: scale);
    var high = p(this.high, shown: scale);
    if (!p.changed) return this;
    return SheetRule(range, kind,
        colour: colour, low: low, high: high, value: value);
  }

  Map<String, dynamic> toJson() => {
        "range": range.a1,
        "kind": kind.name,
        "colour": colour.toARGB32(),
        if (kind == SheetRuleKind.scale) "low": low.toARGB32(),
        if (kind == SheetRuleKind.scale) "high": high.toARGB32(),
        if (value.isNotEmpty) "value": value,
      };

  static SheetRule? fromJson(Object? j) {
    if (j is! Map) return null;
    var range = CellRange.parse(jsonId(j["range"], ""));
    var kind = jsonEnum(SheetRuleKind.values, j["kind"], null);
    if (range == null || kind == null) return null;
    Color c(String k, Color or) => j[k] is int ? Color(j[k] as int) : or;
    const plain = SheetRule(CellRange(0, 0, 0, 0), SheetRuleKind.bars);
    return SheetRule(range, kind,
        colour: c("colour", plain.colour),
        low: c("low", plain.low),
        high: c("high", plain.high),
        value: jsonString(j["value"], ""));
  }

  @override
  bool operator ==(Object other) =>
      other is SheetRule &&
      other.range == range &&
      other.kind == kind &&
      other.colour == colour &&
      other.low == low &&
      other.high == high &&
      other.value == value;
  @override
  int get hashCode => Object.hash(range, kind, colour, low, high, value);
}

/// SheetCellLook is what a sheet's colour rules make of one cell: a colour
/// behind it, a bar along it (how far, 0 to 1, and its colour).
@immutable
class SheetCellLook {
  final Color? fill;
  final double? bar;
  final Color barColour;
  const SheetCellLook({this.fill, this.bar, this.barColour = _ruleColour});

  @override
  bool operator ==(Object other) =>
      other is SheetCellLook &&
      other.fill == fill &&
      other.bar == bar &&
      other.barColour == barColour;
  @override
  int get hashCode => Object.hash(fill, bar, barColour);
}

/// sheetLook is what [sheet]'s colour rules make of cell [r], [c]: null
/// where none of them says anything. A later rule over an earlier.
SheetCellLook? sheetLook(DataSheet sheet, int r, int c) {
  if (sheet.rules.isEmpty) return null;
  var v = sheetValue(sheet, r, c);
  if (v is! double && v is! String) return null;
  Color? fill;
  double? bar;
  var barColour = _ruleColour;
  for (var rule in sheet.rules) {
    if (!rule.range._contains(r, c)) continue;
    if (rule.kind == SheetRuleKind.equal) {
      if (criterionMatches(v, rule.value.isEmpty ? "" : "=${rule.value}")) {
        fill = rule.colour;
      }
      continue;
    }
    if (v is! double) continue;
    var (all, mean) = _ruleNumbers(sheet, rule.range);
    if (all.isEmpty) continue;
    var lo = all.first, hi = all.last;
    switch (rule.kind) {
      case SheetRuleKind.bars:
        var base = math.min(0.0, lo);
        bar = hi == base ? 1 : ((v - base) / (hi - base)).clamp(0.0, 1.0);
        barColour = rule.colour;
      case SheetRuleKind.scale:
        var t = hi == lo ? 0.5 : (v - lo) / (hi - lo);
        fill = Color.lerp(rule.low, rule.high, t);
      case SheetRuleKind.above || SheetRuleKind.below:
        var at = cellNumber(rule.value) ?? mean;
        if (rule.kind == SheetRuleKind.above ? v > at : v < at) {
          fill = rule.colour;
        }
      case SheetRuleKind.top:
        var n = (cellNumber(rule.value) ?? 3).round().clamp(1, all.length);
        if (v >= all[all.length - n]) fill = rule.colour;
      case SheetRuleKind.equal:
        break;
    }
  }
  return fill == null && bar == null
      ? null
      : SheetCellLook(fill: fill, bar: bar, barColour: barColour);
}

final Expando<Map<CellRange, (List<double>, double)>> _ruleNumbersOf =
    Expando();

/// _ruleNumbers is the numbers in [range] of [sheet], smallest first, and
/// their average: kept per sheet and range, as every cell a rule reaches
/// asks for both.
(List<double>, double) _ruleNumbers(DataSheet sheet, CellRange range) =>
    (_ruleNumbersOf[sheet] ??= {}).putIfAbsent(range, () {
      var out = <double>[];
      var g = range.clippedTo(sheet.used);
      for (var r = g.r0; r <= g.r1; r++) {
        for (var c = g.c0; c <= g.c1; c++) {
          if (sheetValue(sheet, r, c) case double v) out.add(v);
        }
      }
      return (out..sort(), out.fold<double>(0, (a, b) => a + b) / out.length);
    });

/// _sortValue is [v] as a view sorts it: words a table reads as a number
/// ("−5", "£1,200") that number, so a table sorts what it draws as a fall
/// as one.
Object? _sortValue(Object? v) => v is String ? tableNumber(v) ?? v : v;

/// viewRows is the sheet rows view [link] shows of [sheet] under its
/// headings, in order: filtered by its [SheetLink.where], sorted by its
/// column and the levels after it, cut to its top.
List<int> viewRows(DataSheet sheet, SheetLink link) {
  var g = link.range;
  // Rows past the sheet's last are empty: a view of "A1:A1000000" over
  // ten rows is ten rows.
  var last = g.clippedTo(sheet.used).r1;
  var rows = [for (var r = g.r0 + 1; r <= last; r++) r];
  if (link.plain) return rows;
  if (link.whereColumn case var w? when link.where.trim().isNotEmpty) {
    rows = [
      for (var r in rows)
        if (criterionMatches(sheetValue(sheet, r, g.c0 + w), link.where.trim()))
          r
    ];
  }
  if (link.sortBy case var by?) {
    // Each sort keeps the order of the rows it finds equal, so sorting by
    // the last level first leaves each level deciding only the ties of the
    // one before. A level past the range's last column reads nothing.
    var levels = [
      (column: by, descending: link.descending),
      ...link.thenBy,
    ];
    for (var l in levels.reversed) {
      if (l.column >= g.cols) continue;
      rows = sortedCells(
          rows, (r) => _sortValue(sheetValue(sheet, r, g.c0 + l.column)),
          descending: l.descending);
    }
  }
  if (link.top > 0 && rows.length > link.top) rows = rows.sublist(0, link.top);
  return rows;
}

/// sheetColumnName is column [c]'s heading, or its letter.
String sheetColumnName(DataSheet sheet, SheetLink link, int c) {
  var heading = sheetShown(sheet, link.range.r0, link.range.c0 + c).trim();
  var letter = columnName(link.range.c0 + c);
  return heading.isEmpty ? "Column $letter" : "$heading ($letter)";
}
