import 'dart:convert' show jsonEncode;
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show listEquals;

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/data_source_interval.dart';
import 'package:bruig/plugin_system/canvas/model/decimal_dates.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_formula.dart';
import 'package:bruig/plugin_system/canvas/model/tabular_text.dart';

// data_sync.dart keeps every Data element (a table or a chart) in step with
// the sheet it views (data_sheet.dart), so there is one set of numbers. A
// sheet changed in the Data Studio remakes every view of it, everywhere; a
// view that changed its own data (a typed cell, its editor, a refresh)
// writes that into the sheet, reaching every other view; a table or chart
// with no sheet is given one made from its own data.

/// linkOf is [e]'s view of a sheet, if it is a Data element with one.
SheetLink? linkOf(CanvasElement e) => switch (e) {
      SheetView v => v.sheet,
      _ => null,
    };

bool isDataView(CanvasElement e) => e is SheetView;

CanvasElement withLink(CanvasElement e, SheetLink link) => switch (e) {
      SheetView v => v.withLink(link),
      _ => e,
    };

/// _viewFromSheet is [e] made from its sheet; [e] itself if it already agrees.
CanvasElement _viewFromSheet(CanvasElement e, DataSheet sheet) {
  var link = linkOf(e);
  if (link == null) return e;
  if (e is TableElement) {
    // The columns past the sheet's last are empty: none is shown.
    var g = link.range.clippedTo(sheet.used);
    var order = [g.r0, ...viewRows(sheet, link)];
    // Numbered: the first column read down the sheet's own rows, whichever
    // rows are shown beside it (1, 2, 3 however the clubs are sorted).
    var numbered = link.numbering && !link.plain;
    var block = [
      for (var (i, r) in order.indexed)
        [
          for (var c = g.c0; c <= g.c1; c++)
            numbered && c == g.c0 && i > 0
                ? sheetShown(sheet, g.r0 + i, c)
                : sheetShown(sheet, r, c)
        ],
    ];
    var looks = <List<SheetCellLook?>>[];
    if (sheet.rules.isNotEmpty || sheet.spotlight.isNotEmpty) {
      looks = [
        for (var r in order)
          [
            for (var c = g.c0; c <= g.c1; c++)
              r == g.r0 ? null : _spotlit(sheet, r, g) ?? sheetLook(sheet, r, c)
          ],
      ];
      if (looks.every((row) => row.every((l) => l == null))) looks = const [];
    }
    if (_sameGrid(e.rows, block) && _sameLooks(e.sheetLooks, looks)) return e;
    return e.copyWith(rows: block, sheetLooks: looks);
  }
  if (e is ChartElement) {
    var read = chartDataOf(sheet, link, e.data,
        type: e.type, highlights: chartLights(e.highlights, sheet));
    return sameData(e.data, read.data) && _sameReading(e.reading, read.reading)
        ? e
        : e.withShown(read);
  }
  return e;
}

/// chartDataOf is the chart [link]'s range of [sheet] makes (first row the
/// headings): labelled by column [SheetLink.labels] as shown, a series from
/// each of [SheetLink.series] read from the cells' values (so "\$14.20" and
/// a formula are numbers), each looking as [was]'s in its place; a blank or
/// a word is a gap. A date ("2026-06-15") is a year and how far through it
/// (decimal_dates.dart), for a timeline. With them, their reading: what the
/// sheet says of them besides (ChartReading).
ChartShown chartDataOf(DataSheet sheet, SheetLink link, ChartData was,
    {ChartType type = ChartType.bar,
    List<ChartHighlight> highlights = const []}) {
  if (link.split case var s? when s < link.range.cols) {
    return _splitData(sheet, link, s, was, type, highlights);
  }
  if (link.bins > 0 && link.series.isNotEmpty) {
    return (data: _binnedData(sheet, link, was), reading: const ChartReading());
  }
  var (read, valuesOf) = link.charted
      ? _chartedData(sheet, link, was, type)
      : _plainData(sheet, link, was);
  var (:data, :reading) = read;
  // A scatter's points named from their own column, row for row.
  if (link.pointNames case var p? when p < link.range.cols && !link.charted) {
    reading = reading.copyWith(pointNames: [
      for (var r in viewRows(sheet, link))
        sheetShown(sheet, r, link.range.c0 + p)
    ]);
  }
  // A few lines, a column each, are named at their ends.
  if ((type == ChartType.line || type == ChartType.area) &&
      reading.named.isEmpty &&
      data.series.length > 1 &&
      data.series.length <= 6) {
    reading = reading
        .copyWith(named: [for (var i = 0; i < data.series.length; i++) i]);
  }
  return _highlighted(data, reading, link, type, highlights, valuesOf);
}

/// _highlighted is [data] and its [reading] with [highlights] picking out
/// its lines or its marks, ranked by the numbers [valuesOf] gives a column.
ChartShown _highlighted(
    ChartData data,
    ChartReading reading,
    SheetLink link,
    ChartType type,
    List<ChartHighlight> highlights,
    List<double> Function(int col) valuesOf) {
  if (!highlights.any((h) => !h.off) || data.series.isEmpty) {
    return (data: data, reading: reading);
  }
  var first = link.series.isEmpty ? -1 : link.series.first;
  List<double> by(int col) => valuesOf(col < 0 ? first : col);
  // A line each (a column or a name): the highlights pick out lines, ranked
  // by where each ends. A radar's shapes are ranked by their totals, so
  // "the leader" is the biggest shape.
  var radar = type == ChartType.radar;
  if (data.categories.isNotEmpty &&
      data.series.length > 1 &&
      (type == ChartType.line || type == ChartType.area || radar)) {
    var names = [for (var s in data.series) s.name];
    List<double> ends(int col) => [
          for (var s in data.series)
            radar
                ? s.values.where((v) => !v.isNaN).fold(0.0, (a, b) => a + b)
                : s.values.lastWhere((v) => !v.isNaN, orElse: () => double.nan)
        ];
    var lit = marksOf(highlights, names, ends, (i) => data.series[i].color);
    return (
      data: data.copyWith(series: [
        for (var (i, s) in data.series.indexed)
          lit[i] == null ? s : s.copyWith(color: lit[i]),
      ]),
      reading: reading.copyWith(named: [
        // The lines picked out are named at their ends; the faded are not.
        for (var (i, c) in lit.indexed)
          if (c != null && c.a > 0.5) i
      ]),
    );
  }
  var lit = marksOf(highlights, data.categories, by,
      (i) => reading.colourAt(i) ?? data.series.first.color);
  return (
    data: data,
    reading: reading.copyWith(categoryColours: [
      for (var i = 0; i < data.categories.length; i++)
        lit[i] ?? reading.colourAt(i),
    ]),
  );
}

/// _chartNumber is cell [r], [c] of [sheet] as a chart draws it: its
/// number, a date ("2026-06-15") as a year and how far through it, and
/// anything else a gap (NaN).
double _chartNumber(DataSheet sheet, int r, int c) =>
    switch (sheetValue(sheet, r, c)) {
      double v => v,
      String t when isoDateYear(t) != null => isoDateYear(t)!,
      _ => double.nan,
    };

/// _plainData is a chart of the rows its link shows, a category each; with
/// it, the numbers of any column of the range, one per category.
(ChartShown, List<double> Function(int col)) _plainData(
    DataSheet sheet, SheetLink link, ChartData was) {
  var g = link.range;
  var rows = viewRows(sheet, link);
  List<double> valuesOf(int col) =>
      [for (var r in rows) _chartNumber(sheet, r, g.c0 + col)];
  var est = was.estimated;
  return (
    (
      data: ChartData(
        categories: [
          for (var r in rows) sheetShown(sheet, r, g.c0 + link.labels)
        ],
        series: _columnSeries(sheet, link, was, valuesOf),
        estimated: est.isEmpty
            ? const []
            : [for (var i = 0; i < rows.length; i++) i < est.length && est[i]],
      ),
      reading: const ChartReading(),
    ),
    valuesOf
  );
}

/// _columnSeries is a series for each of [link]'s series columns, named by
/// its heading, its numbers as [valuesOf] gives them, each looking as
/// [was]'s in its place.
List<ChartSeries> _columnSeries(DataSheet sheet, SheetLink link, ChartData was,
        List<double> Function(int col) valuesOf) =>
    [
      for (var (i, col) in link.series.indexed)
        () {
          var name = sheetShown(sheet, link.range.r0, link.range.c0 + col);
          var values = valuesOf(col);
          return i < was.series.length
              ? was.series[i].copyWith(name: name, values: values)
              : ChartSeries(
                  name: name,
                  color: chartPalette[i % chartPalette.length],
                  values: values);
        }(),
    ];

bool _sameLooks(List<List<SheetCellLook?>> a, List<List<SheetCellLook?>> b) {
  if (a.length != b.length) return false;
  for (var r = 0; r < a.length; r++) {
    if (a[r].length != b[r].length) return false;
    for (var c = 0; c < a[r].length; c++) {
      if (a[r][c] != b[r][c]) return false;
    }
  }
  return true;
}

/// _sameGrid is whether [a] and [b] read the same, a missing cell empty.
bool _sameGrid(List<List<String>> a, List<List<String>> b) {
  var rows = math.max(a.length, b.length);
  for (var r = 0; r < rows; r++) {
    var x = r < a.length ? a[r] : const <String>[];
    var y = r < b.length ? b[r] : const <String>[];
    for (var c = 0; c < math.max(x.length, y.length); c++) {
      if ((c < x.length ? x[c] : "") != (c < y.length ? y[c] : "")) {
        return false;
      }
    }
  }
  return true;
}

/// sameData is whether two charts' data draw the same numbers and labels.
bool sameData(ChartData a, ChartData b) {
  if (a.categories.length != b.categories.length ||
      a.series.length != b.series.length) {
    return false;
  }
  for (var i = 0; i < a.categories.length; i++) {
    if (a.categories[i] != b.categories[i]) return false;
  }
  for (var s = 0; s < a.series.length; s++) {
    var x = a.series[s], y = b.series[s];
    if (x.name != y.name || x.values.length != y.values.length) return false;
    for (var i = 0; i < x.values.length; i++) {
      var p = x.values[i], q = y.values[i];
      if (!(p == q || (p.isNaN && q.isNaN))) return false;
    }
  }
  return true;
}

/// _sheetWithView is [sheet] with what view [e] shows written into it (only
/// cells that read differently, so a formula or typed "1,240" that reads the
/// same is kept), and the range it views, grown or shrunk to what it holds.
(DataSheet, SheetLink) _sheetWithView(DataSheet sheet, CanvasElement e) {
  var link = linkOf(e)!;
  if (!link.plain) return (_mappedBack(sheet, e, link), link);
  return switch (e) {
    TableElement t => _tableWritten(sheet, t, link),
    ChartElement c => _chartWritten(sheet, c, link),
    _ => (sheet, link),
  };
}

/// _tableWritten is [sheet] with table [e]'s rows written over its range,
/// the range now as many rows and columns as the table has.
(DataSheet, SheetLink) _tableWritten(
    DataSheet sheet, TableElement e, SheetLink link) {
  var range = link.range;
  var rows = e.rows;
  var cols = math.max(1, e.columnCount);
  var block = [
    for (var r = 0; r < math.max(1, rows.length); r++)
      [
        for (var c = 0; c < cols; c++)
          () {
            var want = r < rows.length && c < rows[r].length ? rows[r][c] : "";
            var sr = range.r0 + r, sc = range.c0 + c;
            return sheetShown(sheet, sr, sc) == want ? sheet.raw(sr, sc) : want;
          }(),
      ],
  ];
  var next = CellRange.of(block.length, cols, r0: range.r0, c0: range.c0);
  return (
    sheet.withBlock(range.r0, range.c0, block, clear: range),
    link.copyWith(range: next)
  );
}

/// _chartWritten is [sheet] with chart [e]'s labels and series written over
/// its range, the range now as many rows as it has categories.
(DataSheet, SheetLink) _chartWritten(
    DataSheet sheet, ChartElement e, SheetLink link) {
  var range = link.range;
  var data = e.data;
  var series = [...link.series];
  // More series than columns: each new one takes the next column past
  // the range. Fewer: the link lets go of the last ones; the cells stay.
  var width = range.cols;
  while (series.length < data.series.length) {
    series.add(width++);
  }
  if (series.length > data.series.length) {
    series = series.sublist(0, data.series.length);
  }
  var height = 1 + data.categories.length;
  var block = [
    for (var r = 0; r < height; r++)
      [for (var c = 0; c < width; c++) sheet.raw(range.r0 + r, range.c0 + c)],
  ];
  void want(int r, int c, String text, {double? number}) {
    if (!_readsAs(sheet, range.r0 + r, range.c0 + c, text, number)) {
      block[r][c] = text;
    }
  }

  for (var (i, s) in data.series.indexed) {
    want(0, series[i], s.name);
    for (var r = 0; r < data.categories.length; r++) {
      var v = r < s.values.length ? s.values[r] : double.nan;
      want(1 + r, series[i], numText(v), number: v);
    }
  }
  for (var r = 0; r < data.categories.length; r++) {
    want(1 + r, link.labels, data.categories[r]);
  }
  var next = CellRange.of(height, width, r0: range.r0, c0: range.c0);
  return (
    sheet.withBlock(range.r0, range.c0, block, clear: range),
    link.copyWith(range: next, series: series)
  );
}

/// _readsAs is whether cell [r], [c] of [sheet] already reads as a view
/// shows it: as [number] where it is one (a gap, blank), else as [text].
bool _readsAs(DataSheet sheet, int r, int c, String text, double? number) =>
    number != null
        ? switch (sheetValue(sheet, r, c)) {
            double v => v == number,
            null => number.isNaN,
            _ => false,
          }
        : sheetShown(sheet, r, c) == text;

/// _mappedBack is [sheet] with what view [e] changed written into the rows
/// each of its rows shows (it may sort, filter or cut them to its top). Its
/// range stays: rows it gained or lost can't be placed from here.
DataSheet _mappedBack(DataSheet sheet, CanvasElement e, SheetLink link) {
  var g = link.range;
  var order = [g.r0, ...viewRows(sheet, link)];
  var out = sheet;
  void put(int r, int c, String text, {double? number}) {
    if (!_readsAs(sheet, r, c, text, number)) out = out.withCell(r, c, text);
  }

  if (e is TableElement) {
    // A numbered first column isn't the shown rows' own: not written back.
    var from = link.numbering ? 1 : 0;
    for (var (i, r) in order.indexed) {
      if (i >= e.rows.length) break;
      for (var c = i == 0 ? 0 : from; c < g.cols && c < e.rows[i].length; c++) {
        put(r, g.c0 + c, e.rows[i][c]);
      }
    }
  } else if (e is ChartElement) {
    var data = e.data;
    for (var (i, col) in link.series.indexed) {
      if (i >= data.series.length) break;
      put(g.r0, g.c0 + col, data.series[i].name);
      for (var (k, r) in order.skip(1).indexed) {
        if (k >= data.series[i].values.length) break;
        var v = data.series[i].values[k];
        put(r, g.c0 + col, numText(v), number: v);
      }
    }
    for (var (k, r) in order.skip(1).indexed) {
      if (k < data.categories.length) {
        put(r, g.c0 + link.labels, data.categories[k]);
      }
    }
  }
  return out;
}

/// _mapViews is [doc] with [f] applied to every element everywhere (this
/// scene, the others, the master and the Cast), unchanged lists kept.
CanvasDocument _mapViews(
        CanvasDocument doc, CanvasElement Function(CanvasElement e) f,
        {bool Function(CanvasElement e) which = isDataView}) =>
    doc.withEveryList((list, _) {
      List<CanvasElement>? out;
      for (var (i, e) in list.indexed) {
        var n = which(e) ? f(e) : e;
        if (!identical(n, e)) (out ??= [...list])[i] = n;
      }
      return out ?? list;
    });

Iterable<CanvasElement> _allViews(CanvasDocument doc) =>
    doc.everyElement().where(isDataView);

/// viewsOf is every Data element in [doc] that views sheet [id].
List<CanvasElement> viewsOf(CanvasDocument doc, String id) =>
    [...?viewsBySheet(doc)[id]];

/// viewsBySheet is every Data element in [doc] by the sheet it views:
/// worked out once a document, as the Data Studio asks it of every sheet
/// on every rebuild.
Map<String, List<CanvasElement>> viewsBySheet(CanvasDocument doc) =>
    _viewsBySheet[doc] ??= () {
      var out = <String, List<CanvasElement>>{};
      for (var e in _allViews(doc)) {
        if (linkOf(e)?.sheet case var id?) (out[id] ??= []).add(e);
      }
      return out;
    }();

final Expando<Map<String, List<CanvasElement>>> _viewsBySheet =
    Expando("viewsBySheet");

/// dataAdopted is [doc] with every table and chart that has no sheet -- or
/// names one it doesn't have -- given one made from its own data, a table
/// keeping the order its view had ([_orderKept]), while the canvas has
/// room for one (DataSheet.maxSheets): one past it keeps drawing its own.
/// [doc] itself when there is nothing to do.
CanvasDocument dataAdopted(CanvasDocument doc) {
  var have = {for (var s in doc.sheets) s.id};
  var orphans = [
    for (var e in _allViews(doc))
      if (linkOf(e) case var link
          when link == null || !have.contains(link.sheet))
        e,
  ];
  if (orphans.isEmpty) return doc;

  var sheets = [...doc.sheets];
  var names = {for (var s in sheets) s.name};
  var made = <String, SheetLink>{};
  SheetLink? adopt(CanvasElement e, List<List<String>> cells,
      {int labels = 0, List<int> series = const []}) {
    var wanted = linkOf(e)?.sheet ?? "";
    // A view pasted with others of its sheet: the first brings the sheet,
    // the rest find it.
    if (wanted.isNotEmpty && made.containsKey("#$wanted")) {
      return made["#$wanted"]!.copyWith(labels: labels, series: series);
    }
    if (sheets.length >= DataSheet.maxSheets) return null;
    var id = unusedName(wanted.isNotEmpty ? wanted : "sheet-${e.id}", have,
        join: "-");
    var name = unusedName(
        e.base.name.trim().isNotEmpty
            ? e.base.name.trim()
            : (e is ChartElement ? "Chart" : "Table"),
        names);
    sheets.add(DataSheet(id: id, name: name, cells: cells));
    var cols = cells.fold(1, (n, r) => math.max(n, r.length));
    var link = SheetLink(id, CellRange.of(cells.length, cols),
        labels: labels, series: series);
    if (wanted.isNotEmpty) made["#$wanted"] = link;
    return link;
  }

  for (var e in orphans.whereType<TableElement>()) {
    var link = adopt(e, [
      for (var r in e.rows.isEmpty
          ? const [
              <String>[""]
            ]
          : e.rows)
        [...r]
    ]);
    if (link != null) made[e.id] = _orderKept(e, link);
  }
  for (var e in orphans.whereType<ChartElement>()) {
    var link = adopt(e, _chartCells(e), labels: 0, series: [
      for (var i = 0; i < e.data.series.length; i++) i + 1,
    ]);
    if (link != null) made[e.id] = link;
  }
  if (sheets.length == doc.sheets.length) return doc;

  var next = doc.copyWith(sheets: sheets);
  var byId = {for (var s in sheets) s.id: s};
  return _mapViews(next, (e) {
    var link = made[e.id];
    if (link == null) return e;
    return _viewFromSheet(withLink(e, link), byId[link.sheet]!);
  });
}

/// _orderKept is [link], table [t]'s view of the sheet made for it, in the
/// order of the view [t] had of a sheet the canvas lacks (a preset's, a
/// table pasted from another canvas): its rows are that view's columns,
/// so its levels name the same ones.
SheetLink _orderKept(TableElement t, SheetLink link) {
  var had = t.sheet;
  var by = had?.sortBy;
  if (had == null || by == null) return link;
  return _orderOn(
          link, [(column: by, descending: had.descending), ...had.thenBy],
          pinned: had.numbering) ??
      link;
}

/// _chartCells is chart [e]'s own data as a sheet's cells: its axis label
/// and series' names, then a row for each category.
List<List<String>> _chartCells(ChartElement e) {
  var d = e.data;
  return [
    [e.xAxisLabel, for (var s in d.series) s.name],
    for (var (i, c) in d.categories.indexed)
      [
        c,
        for (var s in d.series)
          numText(i < s.values.length ? s.values[i] : double.nan),
      ],
  ];
}

/// dataRefreshed is [doc] with every view made from its sheet as it opens,
/// remaking what the file doesn't keep (a table's colour-rule looks).
CanvasDocument dataRefreshed(CanvasDocument doc) {
  if (doc.sheets.isEmpty) return doc;
  doc = _vectorsBound(doc);
  var sheets = {for (var s in doc.sheets) s.id: s};
  return _mapViews(doc, (e) {
    var sheet = sheets[linkOf(e)?.sheet];
    return sheet == null ? e : _viewFromSheet(e, sheet);
  });
}

/// _sheetIds is each list of sheets' ids. Lists of sheets are replaced,
/// never changed, so one set per list holds.
final _sheetIds = Expando<Set<String>>("sheetIds");

/// _boundShapes is whether [e] is a drawing with a shape bound to a sheet.
bool _boundShapes(CanvasElement e) =>
    e is VectorElement && (e.shapes?.any((s) => s.bind != null) ?? false);

/// boundValue is the number in [bind]'s cell of [sheets], or null.
double? boundValue(List<DataSheet> sheets, VectorBind bind) {
  var sheet = sheets
      .where((s) => s.id == bind.sheet || s.name == bind.sheet)
      .firstOrNull;
  var at = cellAt(bind.cell.trim().toUpperCase());
  if (sheet == null || at == null) return null;
  var v = sheetValue(sheet, at.$1, at.$2);
  return v is num && v.isFinite ? v.toDouble() : null;
}

/// _vectorsBound is [doc] with every bound shape (VectorBind) holding its
/// cell's number as the sheets have it now; [doc] itself when none changed.
CanvasDocument _vectorsBound(CanvasDocument doc) => _mapViews(doc, (e) {
      var v = e as VectorElement;
      var shapes = v.shapes!;
      List<VectorShape>? out;
      for (var (i, s) in shapes.indexed) {
        var bind = s.bind;
        if (bind == null) continue;
        var value = boundValue(doc.sheets, bind);
        // No number to read (the sheet gone, the cell empty or text): it
        // keeps the last it had, and draws as before.
        if (value == null || value == bind.value) continue;
        (out ??= [...shapes])[i] = s.copyWith(bind: bind.withValue(value));
      }
      return out == null ? e : v.copyWith(shapes: out);
    }, which: _boundShapes);

/// dataSynced is [next], a change from [was], with its sheets and every
/// view of them in step, and every bound shape (see _vectorsBound) holding
/// its number; [next] itself when it changed no data.
CanvasDocument dataSynced(CanvasDocument was, CanvasDocument next) {
  var out = _dataSynced(was, next);
  return identical(was.sheets, out.sheets) ? out : _vectorsBound(out);
}

CanvasDocument _dataSynced(CanvasDocument was, CanvasDocument next) {
  if (identical(was.sheets, next.sheets) &&
      identical(was.elements, next.elements)) {
    return next;
  }
  if (identical(was.sheets, next.sheets) && _viewsUntouched(was, next)) {
    return next;
  }
  var sheets = {for (var s in next.sheets) s.id: s};
  var before = {for (var e in was.elements) e.id: e};
  var changed = _sheetsChanged(was, next);
  var relinked = <String, SheetLink>{};
  var remake = <String>{};
  var orphan = false;

  for (var e in next.elements) {
    if (!isDataView(e)) continue;
    var link = linkOf(e);
    if (link == null || !sheets.containsKey(link.sheet)) {
      orphan = true;
      continue;
    }
    var old = before[e.id];
    if (identical(old, e)) continue;
    // Shown from elsewhere (another range, sheet or column): made from the
    // sheet, not written into it.
    if (old == null || linkOf(old) != link || old.kind != e.kind) {
      remake.add(e.id);
      continue;
    }
    // Highlights or type changed: its marks and lines remade from the sheet.
    if (e is ChartElement &&
        old is ChartElement &&
        (!listEquals(old.highlights, e.highlights) || old.type != e.type)) {
      remake.add(e.id);
      continue;
    }
    // A chart reading its rows as only a chart can (grouped, one date at a
    // time) holds no cells of the sheet to write back.
    if (link.charted) continue;
    var sheet = sheets[link.sheet]!;
    if (changed.contains(link.sheet)) continue;
    if (identical(_viewFromSheet(e, sheet), e)) continue;
    var (written, now) = _sheetWithView(sheet, e);
    sheets[link.sheet] = written;
    changed.add(link.sheet);
    if (now != link) relinked[e.id] = now;
  }

  var out = next;
  if (orphan) {
    out = dataAdopted(out);
    for (var s in out.sheets) {
      sheets.putIfAbsent(s.id, () => s);
    }
  }
  if (changed.isEmpty && remake.isEmpty) return out;
  out = out.copyWith(sheets: [
    for (var s in out.sheets) sheets[s.id] ?? s,
  ]);
  return _mapViews(out, (e) {
    var link = relinked[e.id] ?? linkOf(e);
    if (link == null) return e;
    if (!changed.contains(link.sheet) && !remake.contains(e.id)) return e;
    var sheet = sheets[link.sheet];
    if (sheet == null) return e;
    var linked = relinked.containsKey(e.id) ? withLink(e, link) : e;
    return _viewFromSheet(linked, sheet);
  });
}

/// _viewsUntouched is whether [next], holding [was]'s sheets, changed no
/// view of one. Most edits touch no sheet and no view of one (a drag step,
/// say): seen here from indexes kept per list, without building the maps
/// [_dataSynced] builds.
bool _viewsUntouched(CanvasDocument was, CanvasDocument next) {
  var ids = _sheetIds[next.sheets] ??= {for (var s in next.sheets) s.id};
  for (var e in next.elements) {
    if (!isDataView(e)) continue;
    var link = linkOf(e);
    if (link == null ||
        !ids.contains(link.sheet) ||
        !identical(was.elementById(e.id), e)) {
      return false;
    }
  }
  return true;
}

/// _sheetsChanged is the ids of [next]'s sheets that are not [was]'s, found
/// by id: searching the old list for each sheet cost the square of their
/// number on every edit, a drag step included.
Set<String> _sheetsChanged(CanvasDocument was, CanvasDocument next) {
  var changed = <String>{};
  if (identical(was.sheets, next.sheets)) return changed;
  var wasSheets = <String, DataSheet>{};
  for (var w in was.sheets) {
    wasSheets.putIfAbsent(w.id, () => w);
  }
  for (var s in next.sheets) {
    if (!identical(wasSheets[s.id], s)) changed.add(s.id);
  }
  return changed;
}

/// namingScore is how well column [col] of [range] (from its first) names
/// its rows: the average length of each value's longest word, halved where
/// values repeat. A club's name beats its code, and both a form guide ("W W
/// D W W"); 0 for a column of numbers or nothing.
double namingScore(DataSheet sheet, CellRange range, int col) {
  var words = <String>[];
  var last = range.clippedTo(sheet.used).r1;
  for (var r = range.r0 + 1; r <= last; r++) {
    var v = sheetValue(sheet, r, range.c0 + col);
    if (v == null || v == "") continue;
    if (v is double) return 0;
    words.add("$v".trim());
  }
  if (words.isEmpty) return 0;
  var longest = [
    for (var w in words)
      w.split(_spaces).fold<int>(0, (m, t) => math.max(m, t.length))
  ];
  var score = longest.fold(0, (a, b) => a + b) / words.length;
  return words.toSet().length == words.length ? score : score / 2;
}

final _spaces = RegExp(r"\s+");

/// ColumnKind is what a sheet column holds, as a chart reads it: numbers,
/// dates (rows come in runs of it, or headed so), or names.
enum ColumnKind { numbers, dates, names, empty }

/// sheetColumnKinds is what each column of [range] holds, read from the
/// rows under its first.
List<ColumnKind> sheetColumnKinds(DataSheet sheet, CellRange range) {
  var datey = RegExp(r"date|week|month|year|day|time|season|round|period",
      caseSensitive: false);
  // A heading that is a date word itself ("Week", "Season 2025", "Year"),
  // not one that merely holds one ("Days injured").
  var dateHead = RegExp(
      r"^\s*(date|week|wk|month|year|yr|day|time|season|"
      r"round|period|quarter|qtr)s?(\s*\d+|\s*\(.*\))?\s*$",
      caseSensitive: false);
  var monthOrDay = RegExp(
      r"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec|mon|tue|wed|thu|"
      r"fri|sat|sun|q[1-4])",
      caseSensitive: false);
  return [
    for (var col = 0; col < range.cols; col++)
      () {
        var values = [
          for (var r = range.r0 + 1; r <= range.r1; r++)
            sheetValue(sheet, r, range.c0 + col)
        ].where((v) => v != null && v != "").toList();
        if (values.isEmpty) return ColumnKind.empty;
        var head = sheetShown(sheet, range.r0, range.c0 + col);
        var numbers = values.whereType<double>().toList();
        if (numbers.length * 2 > values.length) {
          // Whole numbers that count time (weeks 1 to 38, seasons, years) are
          // when, not how much, so a line can be drawn by season.
          var whole = numbers.length == values.length &&
              numbers.every((v) => v == v.roundToDouble());
          var years = whole && numbers.every((v) => v >= 1800 && v <= 2200);
          // A date word over years, or over small counts (weeks 1 to 38,
          // rounds, months): not over a club's matchday income.
          var counts = whole && numbers.every((v) => v >= 0 && v <= 60);
          return whole && ((dateHead.hasMatch(head) && counts) || years)
              ? ColumnKind.dates
              : ColumnKind.numbers;
        }
        var words = [for (var v in values) "$v"];
        // Runs: each value one block of rows, longer than one (weeks,
        // dates). Runs of words that are not dates ("Top four") are names.
        var runs = <String>[];
        for (var w in words) {
          if (runs.isEmpty || runs.last != w) runs.add(w);
        }
        var blocks =
            runs.toSet().length == runs.length && runs.length < words.length;
        var datelike = words
            .every((w) => RegExp(r"\d").hasMatch(w) || monthOrDay.hasMatch(w));
        return datey.hasMatch(head) || (blocks && datelike)
            ? ColumnKind.dates
            : ColumnKind.names;
      }(),
  ];
}

/// namingColumn is the column that best names its rows, or null for none.
int? namingColumn(DataSheet sheet, CellRange range) {
  int? best;
  var most = 0.0;
  for (var c = 0; c < range.clippedTo(sheet.used).cols; c++) {
    var score = namingScore(sheet, range, c);
    if (score > most) {
      most = score;
      best = c;
    }
  }
  return best;
}

/// chartColumnsOf is the column a chart of [range] is labelled by (the
/// first not numbers) and those it draws (every other column of numbers).
(int, List<int>) chartColumnsOf(DataSheet sheet, CellRange range) {
  // Only the sheet's own cells are read; a column past them holds nothing.
  var read = range.clippedTo(sheet.used);
  var cols = range.cols;
  bool numbers(int c) {
    var seen = 0, ok = 0;
    for (var r = read.r0 + 1; r <= read.r1; r++) {
      var v = sheetValue(sheet, r, range.c0 + c);
      if (v == null || v == "") continue;
      seen++;
      if (v is double) ok++;
    }
    return seen > 0 && ok * 5 >= seen * 4;
  }

  var labels = 0;
  for (var c = 0; c < cols; c++) {
    if (!numbers(c)) {
      labels = c;
      break;
    }
  }
  var series = [
    for (var c = 0; c < read.cols; c++)
      if (c != labels && numbers(c)) c,
  ];
  if (series.isEmpty && cols > 1) series = [labels == cols - 1 ? 0 : cols - 1];
  return (labels, series);
}

// ---------- Rows and columns put in and taken out ----------
// As in Calc: a view's range moves with the cells it shows, grows when rows
// or columns go in inside it and shrinks when they come out, and every
// column anything names follows its column: a chart's labels and series,
// a bound shape's cell, a made sheet's columns, the sheet's colour rules
// and formats, and its source's.

/// _Change is one change to a sheet's rows or [columns], as everything
/// naming a place in it follows: [to] is where row or column x goes (null
/// where it was taken out), [block] where rows or columns a..b go (null
/// where all of them were), [view] where a view's go, [formula] is a
/// formula with its references moved, and [source] the sheet's source.
typedef _Change = ({
  bool columns,
  int? Function(int x) to,
  (int, int)? Function(int a, int b) block,
  (int, int) Function(int a, int b) view,
  String Function(String raw) formula,
  DataSource Function(DataSource s) source,
});

/// _shifted is [n] rows (or [columns]) put in before [at] (n > 0), or the
/// -n from [at] taken out (n < 0). One put in among a source's columns is
/// kept as typed; a view all of whose rows went keeps an empty one at [at].
_Change _shifted(int at, int n, {bool columns = false}) => (
      columns: columns,
      to: (x) {
        if (n > 0) return x >= at ? x + n : x;
        if (x >= at && x < at - n) return null;
        return x >= at - n ? x + n : x;
      },
      block: (a, b) => _spanAfter(a, b, at, n),
      view: (a, b) => _spanAfter(a, b, at, n) ?? (at, at),
      formula: (f) => movedFormula(f, at, n, columns: columns),
      source: (s) => columns ? s.withColumnsShifted(at, n) : s,
    );

/// _columnMoved is column [from] moved to [to], as a source's columns are
/// put in another order: a block of columns covers those its own went to,
/// and a view keeps its columns, which go on being the source's.
_Change _columnMoved(int from, int to) {
  int map(int c) => movedIndex(c, from, to);
  return (
    columns: true,
    to: map,
    block: (a, b) {
      var lo = map(a), hi = lo;
      for (var c = a + 1; c <= b; c++) {
        lo = math.min(lo, map(c));
        hi = math.max(hi, map(c));
      }
      return (lo, hi);
    },
    view: (a, b) => (a, b),
    formula: (f) => columnsMovedFormula(f, map),
    source: (s) => s.withColumnMoved(from, to),
  );
}

/// _withSheet is [doc] with sheet [s] as [cells] after [change]: its
/// formulas, formats, colour rules and source following, and everything
/// reading it in step in the same pass -- the views of it, the shapes
/// bound to its cells and the sheets made from it.
CanvasDocument _withSheet(
    CanvasDocument doc, DataSheet s, List<List<String>> cells, _Change change) {
  var columns = change.columns, to = change.to;
  int? column(int c) => columns ? to(c) : c;
  var out = doc.copyWith(sheets: [
    for (var x in doc.sheets)
      if (x.id == s.id)
        _moved(s, cells, change)
      else if (x.made case var m? when columns)
        x.copyWith(made: m.mapColumns(s.id, to))
      else
        x,
  ]);
  out = _mapViews(out, (e) {
    var link = linkOf(e);
    if (link == null || link.sheet != s.id) return e;
    var g = link.range;
    var next = link.mapColumns(
        columns
            ? switch (change.view(g.c0, g.c1)) {
                (var a, var b) => CellRange(g.r0, a, g.r1, b)
              }
            : switch (change.view(g.r0, g.r1)) {
                (var a, var b) => CellRange(a, g.c0, b, g.c1)
              },
        column);
    return next == link ? e : withLink(e, next);
  });
  // As a formula's reference moves: "#REF!" where its cell went.
  return _bindsMoved(out, s, change.formula);
}

/// _bindsMoved is [doc] with every shape bound to a cell of [s] bound to
/// where [move] puts a formula of that one cell, as a reference moves.
CanvasDocument _bindsMoved(
        CanvasDocument doc, DataSheet s, String Function(String f) move) =>
    _mapViews(doc, (e) {
      var v = e as VectorElement;
      var shapes = v.shapes!;
      List<VectorShape>? moved;
      for (var (i, shape) in shapes.indexed) {
        var bind = shape.bind;
        if (bind == null || (bind.sheet != s.id && bind.sheet != s.name)) {
          continue;
        }
        var cell = move("=${bind.cell}").substring(1);
        if (cell != bind.cell) {
          (moved ??= [...shapes])[i] =
              shape.copyWith(bind: bind.copyWith(cell: cell));
        }
      }
      return moved == null ? e : v.copyWith(shapes: moved);
    }, which: _boundShapes);

/// _moved is [s] -- its cells already moved into [cells] -- with every
/// formula's references, every cell's and column's format and every colour
/// rule following [change], and its source's columns following its columns.
DataSheet _moved(DataSheet s, List<List<String>> cells, _Change change) {
  var columns = change.columns, to = change.to;
  var fixed = [
    for (var row in cells)
      [for (var v in row) v.startsWith("=") ? change.formula(v) : v],
  ];
  var formats = <String, CellFormat>{
    for (var MapEntry(:key, :value) in s.formats.entries)
      if (cellAt(key) case (var r, var c))
        if (columns ? to(c) : to(r) case var m?)
          (columns ? cellName(r, m) : cellName(m, c)): value,
  };
  var columnFormats = columns
      ? <int, CellFormat>{
          for (var MapEntry(:key, :value) in s.columnFormats.entries)
            if (to(key) case var m?) m: value,
        }
      : s.columnFormats;
  // Colour rules' ranges move and grow as views' do.
  var rules = [
    for (var rule in s.rules)
      if (columns
              ? change.block(rule.range.c0, rule.range.c1)
              : change.block(rule.range.r0, rule.range.r1)
          case (var a, var b))
        rule.copyWith(
            range: columns
                ? CellRange(rule.range.r0, a, rule.range.r1, b)
                : CellRange(a, rule.range.c0, b, rule.range.c1)),
  ];
  return s.copyWith(
      cells: fixed,
      formats: formats,
      columnFormats: columnFormats,
      rules: rules,
      source: change.source(s.source));
}

/// _spanAfter is span [a]..[b] with [n] put in before [at] (n > 0) or the
/// [-n] at [at] taken out (n < 0); null where all of it was taken out.
(int, int)? _spanAfter(int a, int b, int at, int n) {
  if (n > 0) {
    if (at <= a) return (a + n, b + n);
    if (at <= b) return (a, b + n);
    return (a, b);
  }
  var end = at - n - 1;
  var na = a < at ? a : (a > end ? a + n : at);
  var nb = b < at ? b : (b > end ? b + n : at - 1);
  if (nb < na) return a >= at && b <= end ? null : (na, na);
  return (na, nb);
}

/// rowsInserted is [doc] with [n] empty rows put in sheet [id] before [at].
CanvasDocument rowsInserted(CanvasDocument doc, String id, int at, int n) {
  var s = doc.sheetById(id);
  if (s == null || n <= 0) return doc;
  var cells = [...s.cells];
  if (at < cells.length) {
    cells.insertAll(at, [for (var i = 0; i < n; i++) <String>[]]);
  }
  return _withSheet(doc, s, cells, _shifted(at, n));
}

/// rowsDeleted is [doc] without rows [at] to [at] + [n] - 1 of sheet [id].
CanvasDocument rowsDeleted(CanvasDocument doc, String id, int at, int n) {
  var s = doc.sheetById(id);
  if (s == null || n <= 0) return doc;
  var cells = [
    for (var (r, row) in s.cells.indexed)
      if (r < at || r >= at + n) row,
  ];
  return _withSheet(doc, s, cells, _shifted(at, -n));
}

/// sheetResized is [doc] with sheet [id]'s grid [rows] by [columns] (at
/// least one of each): what is typed past the new edge goes, the views of
/// it following as when rows or columns are taken out.
CanvasDocument sheetResized(
    CanvasDocument doc, String id, int rows, int columns) {
  var s = doc.sheetById(id);
  if (s == null) return doc;
  rows = math.max(1, rows);
  columns = math.max(1, columns);
  var out = doc;
  if (s.rowCount > rows) out = rowsDeleted(out, id, rows, s.rowCount - rows);
  if (s.columnCount > columns) {
    out = columnsDeleted(out, id, columns, s.columnCount - columns);
  }
  var now = out.sheetById(id)!;
  return out.copyWith(sheets: [
    for (var x in out.sheets)
      x.id == id ? now.copyWith(gridRows: rows, gridColumns: columns) : x,
  ]);
}

/// sheetsRemoved is [doc] without sheets [ids] and every view of them,
/// wherever it is: a view left in the Cast would bring its sheet back as
/// the canvas opens (dataAdopted).
CanvasDocument sheetsRemoved(CanvasDocument doc, Set<String> ids) {
  var out = doc;
  for (var id in ids) {
    for (var v in viewsOf(out, id)) {
      out = viewRemoved(out, v.id);
    }
  }
  return out.copyWith(sheets: [
    for (var s in out.sheets)
      if (!ids.contains(s.id)) s
  ]);
}

/// viewRemoved is [doc] without Data element [id], in any scene, the master
/// or the Cast; on the canvas edited as removeElement takes it out.
CanvasDocument viewRemoved(CanvasDocument doc, String id) =>
    (doc.elementById(id) != null ? doc.removeElement(id) : doc).withEveryList(
        (list, here) => here || !list.any((e) => e.id == id)
            ? list
            : [...list.where((e) => e.id != id)]);

/// columnsInserted is [doc] with [n] empty columns in sheet [id] before [at].
CanvasDocument columnsInserted(CanvasDocument doc, String id, int at, int n) {
  var s = doc.sheetById(id);
  if (s == null || n <= 0) return doc;
  var cells = [
    for (var row in s.cells)
      at < row.length
          ? [
              ...row.sublist(0, at),
              for (var i = 0; i < n; i++) "",
              ...row.sublist(at)
            ]
          : row,
  ];
  return _withSheet(doc, s, cells, _shifted(at, n, columns: true));
}

/// columnsDeleted is [doc] with columns [at] to [at] + [n] - 1 of sheet
/// [id] taken out; a chart's series of them let go, its labels on the
/// first column left if those went.
CanvasDocument columnsDeleted(CanvasDocument doc, String id, int at, int n) {
  var s = doc.sheetById(id);
  if (s == null || n <= 0) return doc;
  var cells = [
    for (var row in s.cells)
      [
        for (var (c, v) in row.indexed)
          if (c < at || c >= at + n) v
      ],
  ];
  return _withSheet(doc, s, cells, _shifted(at, -n, columns: true));
}

/// columnMoved is [doc] with column [from] of sheet [id] moved to [to], as
/// a source's columns are put in another order: its cells, and everything
/// naming a column of it, following as [_columnMoved] says.
CanvasDocument columnMoved(CanvasDocument doc, String id, int from, int to) {
  var s = doc.sheetById(id);
  if (s == null || from == to || from < 0 || to < 0) return doc;
  var reach = math.max(from, to);
  List<String> moved(List<String> row) {
    if (row.length <= math.min(from, to)) return row;
    var out = [...row, for (var c = row.length; c <= reach; c++) ""];
    return out..insert(to, out.removeAt(from));
  }

  return _withSheet(
      doc, s, [for (var row in s.cells) moved(row)], _columnMoved(from, to));
}

/// rowsSorted is [doc] with rows [rows] of sheet [id] ordered by column
/// [by] (numbers by value, then words; errors, then blanks, last),
/// ascending unless [descending]. Only columns [rows].c0 to c1 move, formats
/// with them, and a formula's references move as a copied one's do (as Calc
/// sorts).
CanvasDocument rowsSorted(CanvasDocument doc, String id, CellRange rows, int by,
    {bool descending = false}) {
  var s = doc.sheetById(id);
  if (s == null || rows.rows < 2) return doc;
  var order = sortedCells(
      [for (var r = rows.r0; r <= rows.r1; r++) r], (r) => sheetValue(s, r, by),
      descending: descending);
  var block = [
    for (var (i, r) in order.indexed)
      [
        for (var c = rows.c0; c <= rows.c1; c++)
          shiftedFormula(s.raw(r, c), rows.r0 + i - r, 0)
      ],
  ];
  var formats = {...s.formats};
  for (var (i, r) in order.indexed) {
    for (var c = rows.c0; c <= rows.c1; c++) {
      var f = s.formats[cellName(r, c)];
      var to = cellName(rows.r0 + i, c);
      if (f == null) {
        formats.remove(to);
      } else {
        formats[to] = f;
      }
    }
  }
  var sorted = s.withBlock(rows.r0, rows.c0, block).copyWith(formats: formats);
  return doc.copyWith(sheets: [
    for (var x in doc.sheets) x.id == id ? sorted : x,
  ]);
}

// ---------- The fill handle ----------

/// _fillLists are the words the fill handle carries on in order: months
/// and days, in full and short.
final _fillLists = [
  monthNames,
  [for (var m in monthNames) shortName(m)],
  dayNames,
  [for (var d in dayNames) shortName(d)],
];

/// _filled is the [count] cells that carry on after [src] (one line of a
/// selection): numbers by their step (one alone counting up by 1), months
/// and days in order, words ending in a number counting on, and anything
/// else repeated, a formula moved by [copied] as its copy that many cells on
/// would be.
List<String> _filled(List<String> src, int count,
    String Function(String raw, int moved) copied) {
  var n = src.length;
  double? step(List<double> v) =>
      v.length == 1 ? 1 : (v.last - v.first) / (v.length - 1);

  var formulas = src.any((v) => v.startsWith("="));
  var numbers = [for (var v in src) typedValue(v)];
  if (!formulas && numbers.every((v) => v is double)) {
    var v = numbers.cast<double>();
    var d = step(v)!;
    return [
      for (var t = 1; t <= count; t++)
        generalNumber(double.parse((v.last + d * t).toStringAsFixed(10)))
    ];
  }
  if (!formulas) {
    for (var list in _fillLists) {
      var at = [
        for (var v in src)
          list.indexWhere((x) => x.toLowerCase() == v.trim().toLowerCase())
      ];
      if (at.any((i) => i < 0)) continue;
      var d = n == 1 ? 1 : ((at.last - at.first) / (n - 1)).round();
      String styled(String word) {
        var sample = src.last.trim();
        if (sample == sample.toUpperCase()) return word.toUpperCase();
        if (sample == sample.toLowerCase()) return word.toLowerCase();
        return word;
      }

      return [
        for (var t = 1; t <= count; t++)
          styled(list[(at.last + d * t) % list.length])
      ];
    }
    var parts = [for (var v in src) _endingNumber.firstMatch(v)];
    if (parts.every((m) => m != null) &&
        parts.map((m) => "${m!.group(1)}|${m.group(3)}").toSet().length == 1) {
      var head = parts.first!.group(1)!, tail = parts.first!.group(3)!;
      var width = parts.last!.group(2)!.length;
      var v = [for (var m in parts) double.parse(m!.group(2)!)];
      var d = step(v)!;
      return [
        for (var t = 1; t <= count; t++)
          "$head${(v.last + d * t).round().abs().toString().padLeft(width, "0")}$tail"
      ];
    }
  }
  return [
    for (var t = 0; t < count; t++) copied(src[t % n], n + t - t % n),
  ];
}

/// _endingNumber reads a word ending in a number: "Week 3", "Q4".
final _endingNumber = RegExp(r"^(.*?)(\d+)(\D*)$");

/// sheetFilled is [sheet] with [from] carried on over [to], below it (same
/// columns) or to its right (same rows), formats too.
DataSheet sheetFilled(DataSheet sheet, CellRange from, CellRange to) {
  var down = to.r0 > from.r1;
  var formats = {...sheet.formats};
  var block = List.generate(to.rows, (_) => List.filled(to.cols, ""));
  if (down) {
    for (var c = from.c0; c <= from.c1; c++) {
      var src = [for (var r = from.r0; r <= from.r1; r++) sheet.raw(r, c)];
      var out =
          _filled(src, to.rows, (raw, moved) => shiftedFormula(raw, moved, 0));
      for (var t = 0; t < to.rows; t++) {
        block[t][c - to.c0] = out[t];
        var f = sheet.formats[cellName(from.r0 + t % from.rows, c)];
        var at = cellName(to.r0 + t, c);
        f == null ? formats.remove(at) : formats[at] = f;
      }
    }
  } else {
    for (var r = from.r0; r <= from.r1; r++) {
      var src = [for (var c = from.c0; c <= from.c1; c++) sheet.raw(r, c)];
      var out =
          _filled(src, to.cols, (raw, moved) => shiftedFormula(raw, 0, moved));
      for (var t = 0; t < to.cols; t++) {
        block[r - to.r0][t] = out[t];
        var f = sheet.formats[cellName(r, from.c0 + t % from.cols)];
        var at = cellName(r, to.c0 + t);
        f == null ? formats.remove(at) : formats[at] = f;
      }
    }
  }
  return sheet.withBlock(to.r0, to.c0, block).copyWith(formats: formats);
}

/// OwnSource is a source an element saved of its own, from before a source
/// lived on a sheet only, and for a chart its "fromSource": which of the
/// source's columns it drew and how many of the rows it kept.
typedef OwnSource = (DataSource, Map<String, dynamic>?);

/// ownSourcesIn is, by element id, the source each element of saved canvas
/// [json] kept of its own, wherever it is (each scene, the master, the
/// Cast): read only for [sourcesAdopted] to move, never written again.
Map<String, OwnSource> ownSourcesIn(Map<String, dynamic> json) => {
      for (var e in _savedElements(json))
        if (jsonSpec(e["source"], DataSource.fromJson, null) case var source?
            when source.on)
          jsonString(e["id"], ""): (source, jsonMap(e["fromSource"])),
    };

/// _savedElements is every element of saved canvas [json] as saved,
/// wherever it is: each scene, the master, the Cast.
Iterable<Map<String, dynamic>> _savedElements(Map<String, dynamic> json) sync* {
  var lists = [
    json["elements"],
    if (json["scenes"] case List scenes)
      for (var s in scenes.take(maxScenes)) jsonMap(s)?["elements"],
    jsonMap(json["master"])?["elements"],
    json["cast"],
  ];
  for (var list in lists) {
    if (list is! List) continue;
    for (var e in list.take(maxSceneElements)) {
      if (jsonMap(e) case var e?) yield e;
    }
  }
}

/// OwnSort is the order a table kept of its own, from before a table's
/// order lived on its view of a sheet: the columns it sorted by, and
/// whether its first column kept its place (as SheetLink.numbering does).
typedef OwnSort = ({List<SortLevel> levels, bool pinned});

/// ownSortsIn is, by element id, the order each table of saved canvas
/// [json] kept of its own: read only for [sortsAdopted] to move, never
/// written again.
Map<String, OwnSort> ownSortsIn(Map<String, dynamic> json) => {
      for (var e in _savedElements(json))
        if (ownSortOf(e) case var sort?) jsonString(e["id"], ""): sort,
    };

/// ownSortOf is the order saved element [json] kept of its own ("sort":
/// levels of a column "c", highest first unless "d" is false, and "pin"),
/// or null where it kept none.
OwnSort? ownSortOf(Map<String, dynamic> json) {
  var sort = jsonMap(json["sort"]);
  if (sort == null) return null;
  return (
    levels: jsonList(sort["levels"], (l) {
      var c = jsonNum(jsonMap(l)?["c"]);
      return c == null || c < 0
          ? null
          : (column: c.toInt(), descending: jsonMap(l)?["d"] != false);
    }, most: SheetLink.maxThenBy + 1),
    pinned: sort["pin"] != false,
  );
}

/// sortsAdopted is [doc] with each table's own order ([own], by id) on its
/// view of its sheet (see [withOwnSort]). [doc] itself when nothing moves.
CanvasDocument sortsAdopted(CanvasDocument doc, Map<String, OwnSort> own) {
  if (own.isEmpty) return doc;
  return _mapViews(doc, (e) => _withSort(e, own[e.id]));
}

/// withOwnSort is element [e] with [mine], the order its table kept of its
/// own ([ownSortOf]), on its view, as [sortsAdopted] puts it as a file
/// opens. A preset is read without its canvas, so this is how a table
/// placed from one keeps its order: one viewing no sheet yet is given a
/// view of none, whose order [dataAdopted] keeps as it gives it a sheet.
CanvasElement withOwnSort(CanvasElement e, OwnSort? mine) {
  if (mine == null || e is! TableElement) return e;
  var viewed = e.sheet == null
      ? e.withLink(SheetLink("", CellRange.of(e.rows.length, e.columnCount)))
      : e;
  var sorted = _withSort(viewed, mine);
  return identical(sorted, viewed) ? e : sorted;
}

/// _withSort is [e] with order [mine] on its view, which owns the order so
/// a refresh keeps it: its first level the view's sort column, the rest its
/// levels after, its pinned first column the view's numbering. A view that
/// sorts already keeps its own order; [e] itself when nothing moves.
CanvasElement _withSort(CanvasElement e, OwnSort? mine) {
  var link = linkOf(e);
  if (e is! TableElement || link == null || mine == null) return e;
  if (link.sortBy != null) return e;
  var sorted = _orderOn(link, mine.levels, pinned: mine.pinned);
  return sorted == null ? e : withLink(e, sorted);
}

/// _orderOn is [link] ordered by [levels], first to last, its first column
/// kept in place where [pinned]; null where no level names one of its
/// range's columns. A level past its range's last column sorted nothing and
/// is left out.
SheetLink? _orderOn(SheetLink link, List<SortLevel> levels,
    {required bool pinned}) {
  var kept = [
    for (var l in levels)
      if (l.column < link.range.cols) l
  ];
  if (kept.isEmpty) return null;
  return link.copyWith(
      sortBy: kept.first.column,
      descending: kept.first.descending,
      thenBy: kept.skip(1).toList(),
      numbering: pinned);
}

/// sourcesAdopted is [doc] with each element's own source ([own], by id)
/// on the sheet it views, which owns the connection so every view follows
/// one refresh; the source's columns arranged to arrive where the element
/// reads them. Where that sheet is connected to another source (or a view
/// before it put a different one there), or is made from another, or the
/// element's range does not start at its top (where a refresh writes), the
/// element is given a copy of the sheet of its own, from its range's first
/// row: its own source is what each of its refreshes read. [doc] itself
/// when nothing moves.
CanvasDocument sourcesAdopted(CanvasDocument doc, Map<String, OwnSource> own) {
  if (own.isEmpty) return doc;
  var sheets = {for (var s in doc.sheets) s.id: s};
  var names = {for (var s in doc.sheets) s.name};
  var relinked = <String, SheetLink>{};
  for (var e in doc.everyElement()) {
    var link = linkOf(e);
    var sheet = sheets[link?.sheet];
    var mine = own[e.id];
    if (link == null || sheet == null || mine == null) continue;
    var (source, from) = _arranged(e, link, mine);
    var free = sheet.made == null &&
        (!sheet.source.on ||
            jsonEncode(sheet.source.toJson()) == jsonEncode(source.toJson()));
    if (free && link.range.r0 == 0) {
      sheets[sheet.id] = sheet.copyWith(source: source);
      continue;
    }
    var id = unusedName("${sheet.id}-${e.id}", sheets.keys.toSet(), join: "-");
    var name = unusedName(sheet.name, names);
    names.add(name);
    sheets[id] = DataSheet.fromJson({
      ...sheet.toJson(),
      "id": id,
      "name": name,
      "cells": sheet.cells.sublist(math.min(from, sheet.cells.length)),
      if (from > 0) ...{"formats": const {}, "rules": const []},
      "made": null,
      "source": source.toJson(),
    })!;
    relinked[e.id] = link.copyWith(
        sheet: id,
        range: CellRange(link.range.r0 - from, link.range.c0,
            link.range.r1 - from, link.range.c1));
  }
  var next = doc.copyWith(sheets: [...sheets.values]);
  return relinked.isEmpty
      ? next
      : _mapViews(
          next,
          (e) => switch (relinked[e.id]) {
                var link? => withLink(e, link),
                null => e,
              });
}

/// _arranged is [own] as the sheet [e] views through [link] is to hold it,
/// and the row its copy of the sheet starts from if it needs one: a
/// table's columns are the source's in order from its range's first; a
/// chart's labels and series are the columns it drew ("cat" and "vals"),
/// the rest after them, and what it kept of the rows the source's. A
/// column of the sheet the element reads that the source did not fill is
/// kept as it is (SourceColumn.keep).
(DataSource, int) _arranged(CanvasElement e, SheetLink link, OwnSource own) {
  var (source, drew) = own;
  var c0 = link.range.c0;
  var columns = source.columns;
  var at = <int, int>{
    if (e is TableElement)
      for (var i = 0; i < columns.length; i++) c0 + i: i,
  };
  if (e is ChartElement) {
    var cat = jsonInt(drew?["cat"], 0);
    var vals = drew == null
        ? const [1]
        : [
            if (drew["vals"] case List raw)
              for (var v in raw)
                if (v is num) v.toInt(),
          ];
    at[c0 + link.labels] = cat;
    for (var (i, p) in link.series.indexed) {
      if (i < vals.length) at.putIfAbsent(c0 + p, () => vals[i]);
    }
    at.removeWhere((_, c) => c < 0 || c >= columns.length);
    source = source.copyWith(
        most: jsonInt(drew?["max"], 0).clamp(0, DataSheet.maxCells),
        interval: jsonSpec(drew?["interval"], SourceInterval.fromJson,
            const SourceInterval()));
  }
  var width = at.keys.fold(0, (n, p) => math.max(n, p + 1));
  // A place no column of the source fills is null.
  var order = [
    for (var p = 0; p < width; p++) at[p],
    for (var c = 0; c < columns.length; c++)
      if (!at.containsValue(c)) c,
  ];
  var match = source.matchColumn;
  return (
    source.copyWith(
        columns: [
          for (var c in order)
            c == null ? const SourceColumn(keep: true) : columns[c]
        ],
        // A matching column the old order lacks reads as matching by
        // position, as an unreadable one does.
        matchColumn: match != null && order.contains(match)
            ? order.indexOf(match)
            : null),
    link.range.r0
  );
}

/// sheetFromSource is [sheet] filled with [rows] (a refresh's, header first)
/// under [source], written from A1. The sheet's own columns past them stay,
/// matched row by row on the source's match column (else its first), so a
/// note beside a team stays with it; columns marked keep likewise. With
/// [keepHeads] (already connected) its headings stay over the source's.
DataSheet sheetFromSource(
    DataSheet sheet, List<List<String>> rows, DataSource source,
    {bool keepHeads = false}) {
  var before = sheet.cells;
  var after = keepColumns(before, rows, source);
  if (keepHeads) after = keepHeaders(before, after);
  var width = after.fold(0, (n, r) => math.max(n, r.length));
  var own = before.isEmpty ? 0 : before.first.length - width;
  if (own > 0) {
    var at = source.namingColumn;
    String key(List<String> r) =>
        at < r.length ? r[at].trim().toLowerCase() : "";
    var was = {
      for (var r in before.skip(1))
        if (key(r).isNotEmpty) key(r): r
    };
    List<String> rest(List<String>? r) => [
          for (var c = width; c < width + own; c++)
            r != null && c < r.length ? r[c] : ""
        ];
    after = [
      for (var (i, row) in after.indexed)
        [
          ...row,
          ...List.filled(width - row.length, ""),
          ...rest(i == 0 ? before.first : was[key(row)]),
        ]
    ];
  }
  return sheet.copyWith(cells: DataSheet.capped(after), source: source);
}

/// changedCells is every cell reading differently in [after] than [before].
Set<(int, int)> changedCells(
    List<List<String>> before, List<List<String>> after) {
  String at(List<List<String>> g, int r, int c) =>
      r < g.length && c < g[r].length ? g[r][c] : "";
  var out = <(int, int)>{};
  var rows = math.max(before.length, after.length);
  for (var r = 0; r < rows; r++) {
    var cols = math.max(r < before.length ? before[r].length : 0,
        r < after.length ? after[r].length : 0);
    for (var c = 0; c < cols; c++) {
      if (at(before, r, c) != at(after, r, c)) out.add((r, c));
    }
  }
  return out;
}

/// viewsRegrown is [doc] with every view of sheet [id] that showed the whole
/// of [was] showing [now], so a refresh's added or lost rows are seen.
CanvasDocument viewsRegrown(
        CanvasDocument doc, String id, CellRange was, CellRange now) =>
    was == now
        ? doc
        : _mapViews(doc, (e) {
            var link = linkOf(e);
            if (link == null || link.sheet != id || link.range != was) {
              return e;
            }
            return withLink(e, link.copyWith(range: now));
          });

/// _placesIn reads "1-3, 16-19" as the places it names.
Set<int> _placesIn(String spec) {
  var out = <int>{};
  for (var part in spec.split(",")) {
    var m = _placesPart.firstMatch(part);
    if (m == null) continue;
    var a = int.tryParse(m.group(1)!), b = int.tryParse(m.group(2) ?? "");
    if (a == null) continue;
    b ??= a;
    // A part names at most a thousand places, whichever way it runs.
    var lo = math.min(a, b), hi = math.min(math.max(a, b), lo + 999);
    for (var i = lo; i <= hi; i++) {
      out.add(i);
    }
  }
  return out;
}

final _placesPart = RegExp(r"^\s*(\d+)\s*(?:-\s*(\d+))?\s*$");

/// _resultColours are the colours a column of results is given, as a form
/// guide's boxes are: a win green, a draw grey, a loss red.
const Map<String, Color> _resultColours = {
  "w": Color(0xFF2FE08A),
  "d": Color(0xFFC9D6EA),
  "l": Color(0xFFE8645A),
};

/// _scaleColour is where [v] sits between [lo] and [hi], from red to green.
Color _scaleColour(double v, double lo, double hi) {
  var t = hi == lo ? 1.0 : ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
  return Color.lerp(_resultColours["l"], _resultColours["w"], t)!;
}

/// _chartedData is a chart reading its rows as only a chart can (see
/// SheetLink.charted). With it, the numbers of any column of the range, one
/// per category, to rank.
(ChartShown, List<double> Function(int col)) _chartedData(
    DataSheet sheet, SheetLink link, ChartData was, ChartType type) {
  var charted = _Charted(sheet, link, type);
  return charted.lines ? charted.byLine(was) : charted.byLabel(was);
}

/// _Item is a label and the rows it stands for.
typedef _Item = (String, List<int>);

/// _Charted is a chart's rows read as only a chart can: one date at a time,
/// same-label rows together, a line per word of a column, places picked,
/// marks coloured by a column.
class _Charted {
  final DataSheet sheet;
  final SheetLink link;

  /// rows is the rows charted: those [SheetLink.where] keeps, at the date
  /// shown ([at]) where the chart shows one at a time.
  late final List<int> rows;
  late final String at;

  /// colourBy is the column the marks are coloured by, if any; [lines],
  /// whether the chart draws a line for each of its words.
  late final int? colourBy;
  late final bool lines;

  /// keys is each label, in order; subs each word a line is drawn for; and
  /// groups the rows of each label and word, keyed by [_key].
  final keys = <String>[], subs = <String>[];
  final groups = <String, List<int>>{};

  _Charted(this.sheet, this.link, ChartType type) {
    var g = link.range;
    var rows = viewRows(
        sheet,
        SheetLink(link.sheet, g,
            whereColumn: link.whereColumn, where: link.where));
    // One date at a time: the one asked for, else the last.
    var at = "";
    if (link.through case var t? when t < g.cols) {
      var dates = <String>[];
      for (var r in rows) {
        var d = shown(r, t);
        if (!dates.contains(d)) dates.add(d);
      }
      at = dates.contains(link.at) ? link.at : dates.lastOrNull ?? "";
      rows = [
        for (var r in rows)
          if (shown(r, t) == at) r
      ];
    }
    this.rows = rows;
    this.at = at;
    var by = switch (link.colourBy) {
      var c? when c < g.cols => c,
      _ => null,
    };
    colourBy = by;
    lines = by != null &&
        words(by) &&
        (type == ChartType.line || type == ChartType.area);
    for (var r in rows) {
      var k = shown(r, link.labels);
      var sub = lines ? shown(r, by!) : "";
      if (!keys.contains(k)) keys.add(k);
      if (lines && !subs.contains(sub)) subs.add(sub);
      (groups[_key(k, sub)] ??= []).add(r);
    }
  }

  static String _key(String label, String sub) => "$label\u0000$sub";

  String shown(int r, int col) => sheetShown(sheet, r, link.range.c0 + col);

  /// words is whether column [col] holds words more than numbers.
  bool words(int col) {
    var seen = 0, text = 0;
    for (var r in rows) {
      var v = sheetValue(sheet, r, link.range.c0 + col);
      if (v == null || v == "") continue;
      seen++;
      if (v is! double) text++;
    }
    return seen > 0 && text * 2 >= seen;
  }

  /// valueOf is column [col]'s number for rows [rs]: grouped as the link
  /// asks, else the last row's.
  double valueOf(List<int> rs, int col) {
    var v = [for (var r in rs) _chartNumber(sheet, r, link.range.c0 + col)];
    return link.group?.apply(v) ?? (v.isEmpty ? double.nan : v.last);
  }

  /// byLine is the chart drawn a line per word of [colourBy].
  (ChartShown, List<double> Function(int col)) byLine(ChartData was) {
    var col = link.series.firstOrNull;
    var series = [
      for (var (i, sub) in subs.indexed)
        () {
          var values = [
            for (var k in keys)
              col == null || groups[_key(k, sub)] == null
                  ? double.nan
                  : valueOf(groups[_key(k, sub)]!, col)
          ];
          return i < was.series.length && was.series[i].name == sub
              ? was.series[i].copyWith(values: values)
              : ChartSeries(
                  name: sub,
                  // Past six lines they start grey, so a highlight shows.
                  color: subs.length > 6
                      ? const Color(0x88C9D6EA)
                      : chartPalette[i % chartPalette.length],
                  values: values);
        }(),
    ];
    List<double> lineValues(int c) => [
          for (var k in keys)
            valueOf([
              for (var sub in subs) ...?groups[_key(k, sub)],
            ], c)
        ];
    return (
      (
        data: ChartData(categories: keys, series: series),
        reading: ChartReading(
            at: at,
            // A few lines are named at their ends; many wait for a highlight.
            named: series.length <= 6
                ? [for (var i = 0; i < series.length; i++) i]
                : const []),
      ),
      lineValues
    );
  }

  /// byLabel is the chart drawn a mark per label.
  (ChartShown, List<double> Function(int col)) byLabel(ChartData was) {
    var (shownItems, rest) = _placed();
    List<double> columnValues(int col) => [
          for (var it in shownItems)
            it == null ? double.nan : valueOf(it.$2, col),
          if (rest.isNotEmpty)
            rest.fold(0.0, (a, it) {
              var v = valueOf(it.$2, col);
              return v.isNaN ? a : a + v;
            }),
        ];
    var (marks, groupWords) = _coloured(shownItems, rest, columnValues);
    return (
      (
        data: ChartData(
          categories: [
            for (var it in shownItems) it?.$1 ?? "…",
            if (rest.isNotEmpty) "All others",
          ],
          series: _columnSeries(sheet, link, was, columnValues),
        ),
        reading: ChartReading(
            categoryColours:
                marks.isEmpty || rest.isEmpty ? marks : [...marks, null],
            groups: groupWords,
            at: at),
      ),
      columnValues
    );
  }

  /// _placed is the labels shown, in order of a column if asked, the first
  /// or last few or those named, a null for a gap between; and those after
  /// the top, added up as one more (SheetLink.others).
  (List<_Item?>, List<_Item>) _placed() {
    var items = [for (var k in keys) (k, groups[_key(k, "")]!)];
    if (link.sortBy case var by?) {
      // A gap (NaN) sorts as a blank does: last, whichever way.
      items = sortedCells(items, (it) {
        var v = valueOf(it.$2, by);
        return v.isNaN ? null : v;
      }, descending: link.descending);
    }
    var placed = [for (var (i, it) in items.indexed) (i + 1, it)];
    if (link.top > 0 && placed.length > link.top) {
      placed = link.bottom
          ? placed.sublist(placed.length - link.top)
          : placed.sublist(0, link.top);
    }
    var wanted = _placesIn(link.places);
    if (wanted.isNotEmpty) {
      placed = [
        for (var p in placed)
          if (wanted.contains(p.$1)) p
      ];
    }
    var rest =
        link.others && link.top > 0 && !link.bottom && items.length > link.top
            ? items.sublist(link.top)
            : const <_Item>[];
    var shownItems = <_Item?>[];
    for (var (i, p) in placed.indexed) {
      if (link.gap &&
          wanted.isNotEmpty &&
          i > 0 &&
          p.$1 != placed[i - 1].$1 + 1) {
        shownItems.add(null);
      }
      shownItems.add(p.$2);
    }
    return (shownItems, rest);
  }

  /// _coloured is each mark's colour where a column colours them -- words a
  /// colour each (results as a form guide's), numbers a scale -- and, for
  /// words, each mark's word.
  (List<Color?>, List<String>) _coloured(List<_Item?> shownItems,
      List<_Item> rest, List<double> Function(int col) columnValues) {
    var by = colourBy;
    if (by == null) return (<Color?>[], <String>[]);
    if (!words(by)) {
      var v = columnValues(by);
      var real = [
        for (var x in v)
          if (!x.isNaN) x
      ];
      var lo = real.isEmpty ? 0.0 : real.reduce(math.min);
      var hi = real.isEmpty ? 0.0 : real.reduce(math.max);
      return (
        [for (var x in v) x.isNaN ? null : _scaleColour(x, lo, hi)],
        <String>[]
      );
    }
    var seen = <String>[];
    for (var r in rows) {
      var w = shown(r, by);
      if (!seen.contains(w)) seen.add(w);
    }
    return (
      [
        for (var it in shownItems)
          if (it == null)
            null
          else
            () {
              var w = shown(it.$2.last, by);
              return _resultColours[w.trim().toLowerCase()] ??
                  chartPalette[seen.indexOf(w) % chartPalette.length];
            }(),
      ],
      [
        for (var it in shownItems)
          it == null ? "" : shown(it.$2.last, by).trim(),
        if (rest.isNotEmpty) "",
      ]
    );
  }
}

/// _binnedData is a histogram (SheetLink.bins): the first series' numbers
/// counted into equal ranges, a column a range.
ChartData _binnedData(DataSheet sheet, SheetLink link, ChartData was) {
  var g = link.range.clippedTo(sheet.used), c = g.c0 + link.series.first;
  var values = [
    for (var r = g.r0 + 1; r <= g.r1; r++)
      if (sheetValue(sheet, r, c) case double v) v
  ];
  if (values.isEmpty) return const ChartData();
  var lo = values.reduce(math.min), hi = values.reduce(math.max);
  var n = link.bins.clamp(1, 60);
  if (hi - lo <= 0) hi = lo + 1;
  var width = (hi - lo) / n;
  var counts = List.filled(n, 0.0);
  for (var v in values) {
    counts[((v - lo) / width).floor().clamp(0, n - 1)]++;
  }
  String at(double v) => numText(v, places: 2);
  var name = sheetShown(sheet, g.r0, c);
  return ChartData(
    categories: [
      for (var i = 0; i < n; i++)
        "${at(lo + width * i)}–${at(lo + width * (i + 1))}"
    ],
    series: [
      was.series.isNotEmpty
          ? was.series.first.copyWith(name: "How many: $name", values: counts)
          : ChartSeries(
              name: "How many: $name",
              color: chartPalette.first,
              values: counts),
    ],
  );
}

/// _spotlit is row [r]'s look where a cell names the spotlit one, else null.
SheetCellLook? _spotlit(DataSheet sheet, int r, CellRange g) {
  var who = sheet.spotlight.trim().toLowerCase();
  if (who.isEmpty) return null;
  for (var c = g.c0; c <= g.c1; c++) {
    if (sheetShown(sheet, r, c).trim().toLowerCase() == who) {
      return SheetCellLook(fill: sheet.spotlightColour.withValues(alpha: 0.35));
    }
  }
  return null;
}

/// _splitData is a chart split by a column (SheetLink.split): a small
/// chart of the rows of each word of it -- Arsenal's, Chelsea's -- in the
/// sheet's order, at most thirty; the highlights pick out panels, ranked by
/// where each ends. The first panel's numbers stand in for the chart's own.
ChartShown _splitData(DataSheet sheet, SheetLink link, int split, ChartData was,
    ChartType type, List<ChartHighlight> highlights) {
  var g = link.range.clippedTo(sheet.used);
  var names = <String>[];
  for (var r = g.r0 + 1; r <= g.r1 && names.length < 30; r++) {
    var v = sheetShown(sheet, r, g.c0 + split);
    if (v.trim().isNotEmpty && !names.contains(v)) names.add(v);
  }
  var inner = link.copyWith(split: null, whereColumn: split);
  var panels = [
    for (var n in names)
      if (chartDataOf(sheet, inner.copyWith(where: n), was, type: type)
          case (:var data, :var reading))
        ChartPanel(n, data, reading: reading),
  ];
  if (panels.isEmpty) {
    return (data: const ChartData(), reading: const ChartReading());
  }
  double end(ChartData d) => d.series.isEmpty
      ? double.nan
      : d.series.first.values
          .lastWhere((v) => !v.isNaN, orElse: () => double.nan);
  if (highlights.any((h) => !h.off)) {
    var lit = marksOf(
        highlights,
        names,
        (_) => [for (var p in panels) end(p.data)],
        (i) => panels[i].data.series.isEmpty
            ? chartPalette.first
            : panels[i].data.series.first.color);
    panels = [
      for (var (i, p) in panels.indexed)
        ChartPanel(p.name, p.data, reading: p.reading, colour: lit[i]),
    ];
  }
  var first = panels.first;
  return (
    data: first.data,
    reading: first.reading.copyWith(panels: panels, categoryColours: const []),
  );
}

/// _sameReading is whether two readings draw the same: their colours, names
/// at the lines' ends, groups, points' names, date and panels.
bool _sameReading(ChartReading a, ChartReading b) =>
    listEquals(a.categoryColours, b.categoryColours) &&
    listEquals(a.named, b.named) &&
    listEquals(a.groups, b.groups) &&
    listEquals(a.pointNames, b.pointNames) &&
    a.at == b.at &&
    _samePanels(a.panels, b.panels);

bool _samePanels(List<ChartPanel> a, List<ChartPanel> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].name != b[i].name ||
        a[i].colour != b[i].colour ||
        !sameData(a[i].data, b[i].data)) {
      return false;
    }
  }
  return true;
}

/// chartLights is [highlights] with [sheet]'s spotlight last, so it wins.
List<ChartHighlight> chartLights(
        List<ChartHighlight> highlights, DataSheet sheet) =>
    [
      ...highlights,
      if (sheet.spotlight.isNotEmpty)
        ChartHighlight(who: sheet.spotlight, colour: sheet.spotlightColour),
    ];
