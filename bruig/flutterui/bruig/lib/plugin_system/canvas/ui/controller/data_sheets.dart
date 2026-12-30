part of '../canvas_controller.dart';

// Part of CanvasController: the canvas's sheets (data_sheet.dart) as the
// Data Studio edits them, and the Studio's opening. Each change is one undo
// step, and every view of a sheet follows it in the same step
// (data_sync.dart); the views themselves are data_views.dart's.

extension CanvasDataSheets on CanvasController {
  DataSheet? sheetById(String id) => _document.sheetById(id);

  /// takeSheetsLeftOut is, once, how many sheets the canvas opened had
  /// past what a canvas holds (DataSheet.maxSheets), left out as it was
  /// read: for the Data Studio to say so. Nought after that.
  int takeSheetsLeftOut() {
    var n = _sheetsLeftOut;
    _sheetsLeftOut = 0;
    return n;
  }

  void setSheet(DataSheet sheet) => apply(_document.copyWith(sheets: [
        for (var s in _document.sheets) s.id == sheet.id ? sheet : s,
      ]));

  /// setSheetCells writes [rows] into sheet [id] from row [r], column [c].
  void setSheetCells(String id, int r, int c, List<List<String>> rows) {
    var s = sheetById(id);
    if (s != null) setSheet(s.withBlock(r, c, rows));
  }

  /// pasteSheetCells writes [rows] into sheet [id] as setSheetCells does,
  /// and where the paste grows the sheet, grows every table and chart that
  /// showed it whole, in the same step: data pasted over a new Data
  /// element's sample is then seen whole, as after a refresh.
  void pasteSheetCells(String id, int r, int c, List<List<String>> rows) {
    var s = sheetById(id);
    if (s == null) return;
    var next = s.withBlock(r, c, rows);
    var doc = _document.copyWith(sheets: [
      for (var x in _document.sheets) x.id == id ? next : x,
    ]);
    apply(viewsRegrown(doc, id, s.used, next.used));
  }

  void clearSheetCells(String id, CellRange range) =>
      setSheetCells(id, range.r0, range.c0, [
        for (var r = 0; r < range.rows; r++) List.filled(range.cols, ""),
      ]);

  /// addSheet puts a new sheet holding [cells] in the canvas and returns
  /// its id.
  String addSheet({String? name, List<List<String>> cells = const []}) {
    var ids = {for (var s in _document.sheets) s.id};
    var names = {for (var s in _document.sheets) s.name};
    var n = _document.sheets.length + 1;
    while (ids.contains("sheet$n") || names.contains("Sheet $n")) {
      n++;
    }
    var id = "sheet$n";
    var free = unusedName(
        (name ?? "").trim().isEmpty ? "Sheet $n" : name!.trim(), names);
    apply(_document.copyWith(sheets: [
      ..._document.sheets,
      DataSheet(id: id, name: free, cells: cells),
    ]));
    return id;
  }

  /// addMadeSheet puts in a new sheet made from another as [made] says
  /// (sheet_reshape.dart), named for what it is, and returns its id. It
  /// follows its source from then on. None ("") in a canvas whose sheets
  /// are full (sheetsFull).
  String addMadeSheet(SheetMade made) {
    var from = sheetById(made.from);
    if (from == null || sheetsFull) return "";
    var other = made.kind == ReshapeKind.join ? sheetById(made.other) : null;
    var mine = _interaction == null;
    if (mine) beginInteraction();
    var id = addSheet(
        name: made.says(from, other), cells: reshaped(made, from, other));
    var s = sheetById(id)!;
    setSheet(s.copyWith(made: made));
    if (mine) endInteraction();
    return id;
  }

  /// sheetFor is the id of the sheet element [id] views, one made from its
  /// own data (see dataAdopted) when it views none; null with no element.
  String? sheetFor(String id) {
    var e = _document.elementById(id);
    if (e == null) return null;
    if (sheetById(linkOf(e)?.sheet ?? "") == null) {
      apply(dataAdopted(_document));
    }
    return linkOf(_document.elementById(id) ?? e)?.sheet;
  }

  /// setSheetSource connects sheet [id] to [source] (or, typed, disconnects
  /// it, keeping the numbers it has), fetching nothing.
  void setSheetSource(String id, DataSource source) {
    var s = sheetById(id);
    if (s != null) setSheet(s.copyWith(source: source));
  }

  /// receiveSheet puts what a refresh of [source] brought ([rows], header
  /// first) into sheet [id] as one undo step, every table and chart that
  /// showed it whole resized to fit, and returns the cells that changed. A
  /// view's order is its own (SheetLink.sortBy), so a refresh keeps it.
  Set<(int, int)> receiveSheet(
      String id, List<List<String>> rows, DataSource source) {
    var s = sheetById(id);
    if (s == null) return const {};
    var next = sheetFromSource(s, rows, source, keepHeads: s.source.on);
    var doc = _document.copyWith(sheets: [
      for (var x in _document.sheets) x.id == id ? next : x,
    ]);
    var mine = _interaction == null;
    if (mine) beginInteraction();
    apply(viewsRegrown(doc, id, s.used, next.used));
    if (mine) endInteraction();
    return changedCells(s.cells, sheetById(id)?.cells ?? next.cells);
  }

  /// receiveFetched is receiveSheet for a fetch begun when [loads] was
  /// this session's count (CanvasController.loads), with [all] it brought
  /// kept for fetchedFor: null, and nothing put in, where another canvas has
  /// opened since or the session has gone, as the rows are the first
  /// canvas's even where this one has a sheet of the same id.
  Set<(int, int)>? receiveFetched(int loads, String id, List<List<String>> rows,
      DataSource source, FetchedRows all) {
    if (!_stillOn(loads) || sheetById(id) == null) return null;
    _lastFetched[id] = all;
    return receiveSheet(id, rows, source);
  }

  /// fetchedFor is what sheet [id]'s last fetch this sitting brought,
  /// before its source kept some (DataSource.kept), so how many are kept
  /// can change without asking again; null before one.
  FetchedRows? fetchedFor(String id) => _lastFetched[id];

  /// sheetsFull is whether the canvas holds as many sheets as it may
  /// (DataSheet.maxSheets), so no more can be added.
  bool get sheetsFull => _document.sheets.length >= DataSheet.maxSheets;

  /// addReadSheets puts sheets read from a file (sheet_files.dart) in the
  /// canvas as one undo step and returns their ids: as many as there is
  /// room for (DataSheet.maxSheets). Together the canvas's sheets hold no
  /// more than DataSheet.maxDocumentCells: a sheet past what is left is cut
  /// to it.
  List<String> addReadSheets(List<ReadSheet> read) {
    var mine = _interaction == null;
    if (mine) beginInteraction();
    var room = math.max(0, DataSheet.maxSheets - _document.sheets.length);
    var ids = [
      for (var s in read.take(room))
        addSheet(
            name: s.name,
            cells: DataSheet.capped(s.cells,
                most: DataSheet.maxDocumentCells -
                    DataSheet.cellCount(_document.sheets))),
    ];
    if (mine) endInteraction();
    return ids;
  }

  void renameSheet(String id, String name) {
    var s = sheetById(id);
    var n = name.trim();
    if (s != null && n.isNotEmpty && n != s.name) setSheet(s.copyWith(name: n));
  }

  /// removeSheets takes sheets [ids] out of the canvas, with whatever shows
  /// them, as one undo step.
  void removeSheets(Set<String> ids) {
    if (ids.isNotEmpty) apply(sheetsRemoved(_document, ids));
  }

  void insertSheetRows(String id, int at, [int n = 1]) =>
      apply(rowsInserted(_document, id, at, n));
  void deleteSheetRows(String id, int at, [int n = 1]) =>
      apply(rowsDeleted(_document, id, at, n));
  void insertSheetColumns(String id, int at, [int n = 1]) =>
      apply(columnsInserted(_document, id, at, n));
  void deleteSheetColumns(String id, int at, [int n = 1]) =>
      apply(columnsDeleted(_document, id, at, n));
  void moveSheetColumn(String id, int from, int to) =>
      apply(columnMoved(_document, id, from, to));

  /// resizeSheet gives sheet [id] [rows] by [columns]; what is typed past
  /// a new edge goes.
  void resizeSheet(String id, int rows, int columns) =>
      apply(sheetResized(_document, id, rows, columns));

  void sortSheetRows(String id, CellRange rows, int by,
          {bool descending = false}) =>
      apply(rowsSorted(_document, id, rows, by, descending: descending));

  /// fillSheet carries [from] of sheet [id] on over [to] (the fill handle).
  void fillSheet(String id, CellRange from, CellRange to) {
    var s = sheetById(id);
    if (s != null) setSheet(sheetFilled(s, from, to));
  }

  /// formatSheetCells gives [range] of sheet [id] number format [format]
  /// (null for General); where [range] is whole columns, as their columns'.
  void formatSheetCells(String id, CellRange range, CellFormat? format,
      {bool columns = false}) {
    var s = sheetById(id);
    if (s == null) return;
    if (columns) {
      var cols = {...s.columnFormats};
      var cells = {...s.formats};
      for (var c = range.c0; c <= range.c1; c++) {
        format == null ? cols.remove(c) : cols[c] = format;
        // A column's format overrides its cells' own, so they go.
        cells.removeWhere((k, _) => cellAt(k)?.$2 == c);
      }
      setSheet(s.copyWith(columnFormats: cols, formats: cells));
      return;
    }
    var cells = {...s.formats};
    for (var r = range.r0; r <= range.r1; r++) {
      for (var c = range.c0; c <= range.c1; c++) {
        format == null
            ? cells.remove(cellName(r, c))
            : cells[cellName(r, c)] = format;
      }
    }
    setSheet(s.copyWith(formats: cells));
  }

  /// addSheetRule gives sheet [id] colour rule [rule], over any it had
  /// on the same range.
  void addSheetRule(String id, SheetRule rule) {
    var s = sheetById(id);
    if (s == null) return;
    setSheet(s.copyWith(rules: [
      for (var r in s.rules)
        if (r.range != rule.range) r,
      rule,
    ]));
  }

  /// clearSheetRules takes out sheet [id]'s colour rules that reach into
  /// [range].
  void clearSheetRules(String id, CellRange range) {
    var s = sheetById(id);
    if (s == null) return;
    setSheet(s.copyWith(rules: [
      for (var r in s.rules)
        if (!r.range.overlaps(range)) r,
    ]));
  }

  /// openDataStudio gives the page to the Data Studio on sheet [id], with
  /// [view] picked if given.
  void openDataStudio(String id, {String? view}) {
    if (playing) pause();
    dataStudioView = view;
    dataStudio.value = id;
  }

  void closeDataStudio() {
    dataStudio.value = null;
    dataStudioView = null;
  }
}
