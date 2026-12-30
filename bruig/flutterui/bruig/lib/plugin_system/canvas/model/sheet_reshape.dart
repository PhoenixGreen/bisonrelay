import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/json_read.dart';
import 'package:bruig/plugin_system/canvas/model/tabular_text.dart';

// sheet_reshape.dart is a sheet made from another: the same numbers in
// another shape, so one sheet feeds any chart without retyping.
// - long: a column a club becomes a row a club a season (wide to long);
// - wide: a pivot, the reverse;
// - group: rows sharing a word brought together, numbers totalled,
//   averaged, counted, or the most or least;
// - join: another sheet's columns beside each row, matched on a column.
// A made sheet keeps its recipe (DataSheet.made) and is remade whenever
// its source changes, before the views follow their sheets (sheetsMade).

enum ReshapeKind {
  long("Long", "a row a value"),
  wide("Wide", "a column a word"),
  group("Grouped", "totals by a column"),
  join("Joined", "with another sheet");

  /// label and says are how the Data Studio names the shape it makes.
  final String label, says;
  const ReshapeKind(this.label, this.says);
}

/// SheetMade is how a sheet is made from sheet [from]. Columns are counted
/// from the source's first; -1 is none.
@immutable
class SheetMade {
  final String from;
  final ReshapeKind kind;

  /// keep is, for long, the columns kept on every row (the club's name); the
  /// rest each become a row, heading under [names], value under [valuesName].
  final List<int> keep;
  final String names, valuesName;

  /// rows, columns and value are, for wide, the column naming each row, the
  /// one whose words become columns, and the one filling them; [values] all
  /// of them where there are several ("Arsenal · Pts", "Arsenal · GD").
  final int rows, columns, value;
  final List<int> values;

  /// by and how are, for group (and a pivot's cells with several numbers),
  /// the column grouped by and what is made of each number column.
  final int by;
  final Aggregate how;

  /// other, on and otherOn are, for join, the other sheet and the columns
  /// matched in each.
  final String other;
  final int on, otherOn;

  const SheetMade(this.from, this.kind,
      {this.keep = const [0],
      this.names = "Series",
      this.valuesName = "Value",
      this.rows = 0,
      this.columns = 1,
      this.value = 2,
      this.values = const [],
      this.by = 0,
      this.how = Aggregate.total,
      this.other = "",
      this.on = 0,
      this.otherOn = 0});

  Map<String, dynamic> toJson() => {
        "from": from,
        "kind": kind.name,
        if (kind == ReshapeKind.long) ...{
          "keep": keep,
          "names": names,
          "valuesName": valuesName,
        },
        if (kind == ReshapeKind.wide) ...{
          "rows": rows,
          "columns": columns,
          "value": value,
          if (values.length > 1) "values": values,
          "how": how.name,
        },
        if (kind == ReshapeKind.group) ...{"by": by, "how": how.name},
        if (kind == ReshapeKind.join) ...{
          "other": other,
          "on": on,
          "otherOn": otherOn,
        },
      };

  /// fromJson is the recipe saved as [j], or null for none. A kind this
  /// build does not know (a newer one's) is no recipe: the sheet keeps the
  /// cells it was saved with, as a sheet typed in, rather than being made
  /// some other way.
  static SheetMade? fromJson(Object? j) {
    if (j is! Map || j["from"] is! String) return null;
    var kind = jsonEnum(ReshapeKind.values, j["kind"], null);
    if (kind == null) return null;
    int n(String k, int or) => jsonInt(j[k], or);
    String s(String k, String or) => jsonLabel(j[k], or);
    return SheetMade(jsonId(j["from"], ""), kind,
        keep: jsonColumns(j["keep"]),
        names: s("names", "Series"),
        valuesName: s("valuesName", "Value"),
        rows: n("rows", 0),
        columns: n("columns", 1),
        value: n("value", 2),
        values: jsonColumns(j["values"]),
        by: n("by", 0),
        how: jsonEnum(Aggregate.values, j["how"], Aggregate.total),
        other: jsonId(j["other"], ""),
        on: n("on", 0),
        otherOn: n("otherOn", 0));
  }

  @override
  bool operator ==(Object other) =>
      other is SheetMade &&
      mapEquals(other.toJson().map((k, v) => MapEntry(k, "$v")),
          toJson().map((k, v) => MapEntry(k, "$v")));

  @override
  int get hashCode => "${toJson()}".hashCode;

  /// mapColumns is it with the columns it names of sheet [sheet] (its
  /// source's, or a join's other sheet's) where [to] puts them; null where
  /// one was taken out, which leaves a list and is none alone. Itself where
  /// it reads no column of [sheet].
  SheetMade mapColumns(String sheet, int? Function(int column) to) {
    var mine = from == sheet,
        theirs = kind == ReshapeKind.join && other == sheet;
    if (!mine && !theirs) return this;
    int one(int c, bool moves) => !moves || c < 0 ? c : to(c) ?? -1;
    List<int> all(List<int> cs) => [
          for (var c in cs)
            if (!mine) c else if (to(c) case var m?) m
        ];
    return SheetMade(from, kind,
        keep: all(keep),
        names: names,
        valuesName: valuesName,
        rows: one(rows, mine),
        columns: one(columns, mine),
        value: one(value, mine),
        values: all(values),
        by: one(by, mine),
        how: how,
        other: other,
        on: one(on, mine),
        otherOn: one(otherOn, theirs));
  }

  /// says is what it is, in a few words, for the Studio; [joined] is a
  /// join's other sheet.
  String says(DataSheet source, DataSheet? joined) => switch (kind) {
        ReshapeKind.long => "${source.name}, a row a value",
        ReshapeKind.wide => "${source.name}, a column a "
            "${_head(source, columns).toLowerCase()}",
        ReshapeKind.group =>
          "${source.name}, ${how == Aggregate.count ? "counted" : how.name} "
              "by ${_head(source, by).toLowerCase()}",
        ReshapeKind.join => "${source.name} with ${joined?.name ?? "another"}",
      };
}

String _head(DataSheet s, int c) =>
    s.cells.isNotEmpty && c >= 0 && c < s.cells.first.length
        ? s.cells.first[c].trim()
        : "column ${c + 1}";

/// _grid is [s]'s used cells as values (formulas worked out, numbers as
/// their values, not their formats), header first: its first [rows] rows
/// only, where that is given.
List<List<String>> _grid(DataSheet s, [int? rows]) {
  var g = s.used;
  var last = rows == null ? g.r1 : math.min(g.r1, g.r0 + rows - 1);
  return [
    for (var r = g.r0; r <= last; r++)
      [for (var c = g.c0; c <= g.c1; c++) sheetPlain(s, r, c)],
  ];
}

/// _made is what [m] makes of [numbers], as a cell holds it, to two
/// decimals.
String _made(SheetMade m, List<double> numbers) =>
    numText(m.how.apply(numbers), places: 2);

/// reshaped is the cells [m] makes from [from] (and [other] for a join),
/// header first, held to what a sheet holds (DataSheet.capped) as they are
/// made: a pivot of a long sheet can ask for the square of its rows.
List<List<String>> reshaped(SheetMade m, DataSheet from, [DataSheet? other]) =>
    DataSheet.capped(_reshaped(m, from, other));

/// reshapedFromFirst is what [reshaped] makes of the first [rows] rows of
/// [from] and of [other], header among them: a look at what a big sheet
/// makes, without reading all of it.
List<List<String>> reshapedFromFirst(
        SheetMade m, DataSheet from, DataSheet? other, int rows) =>
    DataSheet.capped(_reshaped(m, from, other, rows));

Iterable<List<String>> _reshaped(SheetMade m, DataSheet from,
    [DataSheet? other, int? rows]) {
  var g = _grid(from, rows);
  if (g.isEmpty) return const [];
  var head = g.first, body = g.skip(1).toList();
  return switch (m.kind) {
    ReshapeKind.long => _long(m, head, body),
    ReshapeKind.wide => _wide(m, head, body),
    ReshapeKind.group => _group(m, head, body),
    ReshapeKind.join => _join(m, g, other, rows),
  };
}

/// _at is cell [c] of [row], empty past its end.
String _at(List<String> row, int c) => c >= 0 && c < row.length ? row[c] : "";

/// _long is wide to long: each cell of a column not kept becomes a row,
/// beside the kept cells of its row.
Iterable<List<String>> _long(
    SheetMade m, List<String> head, List<List<String>> body) sync* {
  var keep = [
    for (var c in m.keep)
      if (c >= 0 && c < head.length) c
  ];
  var kept = keep.toSet();
  yield [for (var c in keep) head[c], m.names, m.valuesName];
  for (var row in body) {
    for (var c = 0; c < head.length; c++) {
      if (!kept.contains(c) && _at(row, c).trim().isNotEmpty) {
        yield [for (var k in keep) _at(row, k), head[c], _at(row, c)];
      }
    }
  }
}

/// _wide is a pivot: a row for each word of one column, a column for each
/// of another, filled from a third (or several).
Iterable<List<String>> _wide(
    SheetMade m, List<String> head, List<List<String>> body) sync* {
  // Sets keep the order they are met in, and are found in at once.
  var keys = <String>{}, cols = <String>{};
  var cells = <String, List<String>>{};
  var fill = m.values.length > 1 ? m.values : [m.value];
  for (var row in body) {
    var k = _at(row, m.rows), c = _at(row, m.columns);
    if (k.trim().isEmpty || c.trim().isEmpty) continue;
    keys.add(k);
    cols.add(c);
    for (var v in fill) {
      (cells["$k\u0000$c\u0000$v"] ??= []).add(_at(row, v));
    }
  }
  String one(List<String>? vs) {
    if (vs == null || vs.isEmpty) return "";
    if (vs.length == 1) return vs.single;
    var n = [for (var v in vs) cellNumber(v)].whereType<double>().toList();
    return n.length == vs.length ? _made(m, n) : vs.last;
  }

  var many = fill.length > 1;
  // No wider than a sheet: the columns past its last are never made.
  var shown = cols.take((DataSheet.maxColumns - 1) ~/ fill.length).toList();
  yield [
    _at(head, m.rows),
    for (var c in shown)
      for (var v in fill) many ? "$c · ${_at(head, v)}" : c,
  ];
  for (var k in keys) {
    yield [
      k,
      for (var c in shown)
        for (var v in fill) one(cells["$k\u0000$c\u0000$v"]),
    ];
  }
}

/// _group is the rows sharing a word of one column brought together, each
/// column of numbers made one, or the rows counted.
Iterable<List<String>> _group(
    SheetMade m, List<String> head, List<List<String>> body) sync* {
  var numbers = [
    for (var c = 0; c < head.length; c++)
      if (c != m.by &&
          body.isNotEmpty &&
          body.every(
              (r) => _at(r, c).trim().isEmpty || cellNumber(_at(r, c)) != null))
        c
  ];
  var groups = <String, List<List<String>>>{};
  for (var row in body) {
    var k = _at(row, m.by);
    if (k.trim().isEmpty) continue;
    (groups[k] ??= []).add(row);
  }
  yield [
    _at(head, m.by),
    if (m.how == Aggregate.count)
      "Count"
    else ...[for (var c in numbers) head[c]],
  ];
  for (var MapEntry(key: k, value: rows) in groups.entries) {
    yield [
      k,
      if (m.how == Aggregate.count)
        "${rows.length}"
      else
        for (var c in numbers)
          _made(m, [
            for (var r in rows)
              if (cellNumber(_at(r, c)) case var v?) v
          ]),
    ];
  }
}

/// _join is each row of [g] with the columns of the [other] sheet's row
/// that matches it, case and spaces aside; [g] as it is with no other.
Iterable<List<String>> _join(
    SheetMade m, List<List<String>> g, DataSheet? other, int? rows) sync* {
  var o = other == null ? const <List<String>>[] : _grid(other, rows);
  if (o.isEmpty) {
    yield* g;
    return;
  }
  var head = g.first, oHead = o.first;
  var extra = [
    for (var c = 0; c < oHead.length; c++)
      if (c != m.otherOn) c
  ];
  String key(String v) => v.trim().toLowerCase();
  var match = {for (var r in o.skip(1)) key(_at(r, m.otherOn)): r};
  yield [...head, for (var c in extra) oHead[c]];
  for (var row in g.skip(1)) {
    yield [
      ...row,
      for (var c in extra) _at(match[key(_at(row, m.on))] ?? const [], c),
    ];
  }
}

/// sheetsMade is [next] with each made sheet remade where its source
/// changed since [was] (or it or its recipe is new): a chain settles in as
/// many passes as it is long, up to four.
CanvasDocument sheetsMade(CanvasDocument was, CanvasDocument next) {
  if (!next.sheets.any((s) => s.made != null)) return next;
  var before = {for (var s in was.sheets) s.id: s};
  var sheets = [...next.sheets];
  var changed = <String>{
    for (var s in sheets)
      if (!identical(before[s.id], s)) s.id,
  };
  var any = false;
  for (var pass = 0; pass < 4; pass++) {
    var byId = {for (var s in sheets) s.id: s};
    var again = false;
    for (var (i, s) in sheets.indexed) {
      var m = s.made;
      if (m == null) continue;
      var from = byId[m.from];
      if (from == null) continue; // its source gone: kept as it was
      var other = m.kind == ReshapeKind.join ? byId[m.other] : null;
      var stale = changed.contains(m.from) ||
          (other != null && changed.contains(m.other)) ||
          before[s.id] == null ||
          before[s.id]!.made != m;
      if (!stale) continue;
      var cells = reshaped(m, from, other);
      if (listEquals([for (var r in s.cells) r.join("\u0001")],
          [for (var r in cells) r.join("\u0001")])) {
        continue;
      }
      sheets[i] = s.copyWith(cells: cells);
      changed.add(s.id);
      again = true;
      any = true;
    }
    if (!again) break;
  }
  return any ? next.copyWith(sheets: sheets) : next;
}
