import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/presets/data_presets.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_files.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_formula.dart'
    show textFormat;
import 'package:bruig/plugin_system/canvas/model/tabular_text.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_charts_design.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_connect.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_grid.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_reshape.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_sheet_find.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_studio_side.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_table_design.dart';
import 'package:bruig/plugin_system/canvas/ui/studio_controls.dart';
import 'package:bruig/theming_system/theme_manager.dart';

// data_studio.dart is the Data Studio: the canvas's sheets given the whole
// page, as Calc lays a workbook out. Tools, name box and formula bar across
// the top; the sheet (data_grid.dart) with its tabs and a status bar; on
// the right, the Data element picked, drawn as on the page, with its
// siblings and settings. Every change goes through the controller, so the
// canvas follows at once and each is a step to undo.

class DataStudio extends StatefulWidget {
  final CanvasController controller;
  final String sheetId;
  final VoidCallback onDone;
  const DataStudio(
      {required this.controller,
      required this.sheetId,
      required this.onDone,
      super.key});

  @override
  State<DataStudio> createState() => _DataStudioState();
}

/// _paper is whether the sheet is drawn on Calc's paper or in the app's
/// theme, kept while the app runs.
bool _paper = true;

/// _DataStudioTab is the sheet, or a table's or chart's design.
enum _DataStudioTab { sheet, table, charts }

/// _Asking is what the tabs bar asks to be sure of: removing this sheet,
/// or tidying away every sheet nothing shows.
enum _Asking { remove, tidy }

class _DataStudioState extends State<DataStudio> {
  CanvasController get c => widget.controller;
  late String _sheet = widget.sheetId;
  DataSel _sel = const DataSel.at(0, 0);
  String? _view;

  /// _chartFromGallery opens the Charts tab on its gallery once, after the
  /// empty tab's button made the sheet's first chart.
  bool _chartFromGallery = false;
  final GlobalKey<DataGridState> _grid = GlobalKey();
  final FocusNode _gridFocus = FocusNode();
  final TextEditingController _formula = TextEditingController();
  final FocusNode _formulaFocus = FocusNode();
  final TextEditingController _name = TextEditingController();
  final FocusNode _nameFocus = FocusNode();
  String? _renaming;

  /// _asking is what the tabs bar wants confirmed; null, nothing.
  _Asking? _asking;
  final TextEditingController _rename = TextEditingController();
  String _said = "";
  _DataStudioTab _tab = _DataStudioTab.sheet;

  // Connect data (data_connect.dart): steps in the side panel, the grid
  // previewing; after a refresh the changed cells light up briefly.
  bool _connecting = false;
  bool _editingSource = false;

  /// _preview is what Connect would put in the sheet, as a sheet made once
  /// a preview: the grid redraws a new sheet whole.
  DataSheet? _preview;
  Set<(int, int)> _flash = const {};
  Timer? _flashing;

  void _flashCells(Set<(int, int)> cells) {
    _flashing?.cancel();
    setState(() => _flash = cells);
    _flashing = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _flash = const {});
    });
  }

  @override
  void initState() {
    super.initState();
    _view = c.dataStudioView;
    // A received canvas's sheets past what a canvas holds: said once.
    if (c.takeSheetsLeftOut() > 0) {
      var most = textFormat(DataSheet.maxSheets.toDouble(), "#,##0");
      _said = "Only the first $most sheets were kept: a canvas holds at "
          "most $most.";
    }
    c.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _gridFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    _flashing?.cancel();
    _gridFocus.dispose();
    _formula.dispose();
    _formulaFocus.dispose();
    _name.dispose();
    _nameFocus.dispose();
    _rename.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  DataSheet? get sheet => c.sheetById(_sheet);

  List<CanvasElement> get _views =>
      viewsBySheet(c.document)[_sheet] ?? const [];

  CanvasElement? get _picked {
    var all = _views;
    return all.where((v) => v.id == _view).firstOrNull ?? all.firstOrNull;
  }

  void _say(String words) => setState(() => _said = words);

  /// _used is the selection's rows clamped to what the sheet holds: a column
  /// picked whole is its used rows.
  CellRange _used(CellRange g) {
    var s = sheet!;
    var used = s.used;
    return CellRange(g.r0, g.c0, math.max(g.r0, math.min(g.r1, used.r1)),
        math.max(g.c0, math.min(g.c1, used.c1)));
  }

  /// _forView is the range a new view of the selection shows: the selection,
  /// or, with one cell picked, the block it is in.
  CellRange _forView() {
    var g = _sel.range;
    if (!_sel.single) return _used(g);
    var s = sheet!;
    if (s.rowCount == 0) return const CellRange(0, 0, 0, 0);
    return s.used;
  }

  void _addView(ElementKind kind) {
    var made = c.addDataView(kind, _sheet, _forView());
    setState(() => _view = made.id);
    _say("A ${kind == ElementKind.chart ? "chart" : "table"} of "
        "${linkOf(made)?.range.a1 ?? ""} is on the canvas.");
  }

  void _sort({required bool descending}) {
    var s = sheet;
    if (s == null) return;
    var g = _used(_sel.range);
    if (g.rows < 2) {
      _say("Select the rows to sort first.");
      return;
    }
    var by = _sel.anchorCol.clamp(g.c0, g.c1);
    // A heading row stays where it is.
    var r0 = g.r0;
    if (sheetValue(s, r0, by) is! double &&
        sheetValue(s, r0 + 1, by) is double) {
      r0++;
    }
    c.sortSheetRows(_sheet, CellRange(r0, g.c0, g.r1, g.c1), by,
        descending: descending);
    _say("Sorted by column ${columnName(by)}, "
        "${descending ? "largest" : "smallest"} first.");
  }

  /// _rowsOrColumns puts [n] rows (or columns) in before [at], or takes them
  /// out from it: the grid's right-click menu on its headers.
  void _rowsOrColumns(
      {required bool rows,
      required bool insert,
      required int at,
      required int n}) {
    if (rows) {
      insert
          ? c.insertSheetRows(_sheet, at, n)
          : c.deleteSheetRows(_sheet, at, n);
    } else {
      insert
          ? c.insertSheetColumns(_sheet, at, n)
          : c.deleteSheetColumns(_sheet, at, n);
    }
    var what = rows
        ? (n == 1 ? "a row" : "$n rows")
        : (n == 1 ? "a column" : "$n columns");
    _say(insert ? "Put in $what." : "Took out $what.");
    _gridFocus.requestFocus();
  }

  /// _resize gives the grid [rows] by [columns], the selection kept in.
  void _resize(int rows, int columns) {
    var s = sheet!;
    var cutting = s.rowCount > rows || s.columnCount > columns;
    c.resizeSheet(_sheet, rows, columns);
    var g = _sel;
    setState(() => _sel = DataSel(
        math.min(g.anchorRow, rows - 1),
        math.min(g.anchorCol, columns - 1),
        math.min(g.focusRow, rows - 1),
        math.min(g.focusCol, columns - 1)));
    _say("The sheet is $rows rows by $columns columns"
        "${cutting ? "; what was past the edge went with them" : ""}.");
  }

  /// _openSheet shows sheet [id] from its first cell, as no table or chart
  /// of it, with nothing asked.
  void _openSheet(String id) => setState(() {
        _sheet = id;
        _sel = const DataSel.at(0, 0);
        _view = null;
        _asking = null;
      });

  /// _import reads a picked CSV, TSV, text or spreadsheet file into a new
  /// sheet.
  Future<void> _import() async {
    var picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ["csv", "tsv", "txt", "xlsx", "ods"],
      withData: true,
    );
    var file = picked?.files.singleOrNull;
    if (file == null || !mounted) return;
    try {
      var bytes = file.bytes ?? await File(file.path!).readAsBytes();
      var read = await _readApart(file.name, bytes);
      if (!mounted) return;
      var ids = c.addReadSheets(read);
      if (ids.isEmpty) {
        _say(DataSheet.fullSays);
        return;
      }
      // Cut as it was read, to the cells the canvas had room for, or to
      // the sheets it had room for.
      var kept = DataSheet.cellCount(
          [for (var id in ids) c.sheetById(id)].whereType<DataSheet>());
      var cut = read.any((s) => s.cut) ||
          ids.length < read.length ||
          kept <
              read.fold(
                  0, (n, s) => n + s.cells.fold(0, (m, r) => m + r.length));
      _openSheet(ids.first);
      _say("Read ${read.length == 1 ? "a sheet" : "${read.length} sheets"} "
          "from ${file.name}"
          "${cut ? ", cut to what a canvas's sheets can hold" : ""}.");
    } on FormatException catch (e) {
      _say(e.message);
    } catch (e) {
      _say("That file couldn't be read: $e");
    }
  }

  Future<void> _export(DataSheet s) async {
    var path = await FilePicker.platform.saveFile(
      dialogTitle: "Export ${s.name} as CSV",
      fileName: "${s.name}.csv",
      type: FileType.custom,
      allowedExtensions: const ["csv"],
    );
    if (path == null || !mounted) return;
    try {
      await File(path).writeAsString(csvOf(s));
      _say("Saved ${path.split(Platform.pathSeparator).last}.");
    } catch (e) {
      _say("It couldn't be saved: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    var s = sheet ?? c.document.sheets.firstOrNull;
    if (s == null) {
      return _noSheets(context);
    }
    if (s.id != _sheet) _sheet = s.id;
    if (!_formulaFocus.hasFocus) {
      _formula.text = s.raw(_sel.anchorRow, _sel.anchorCol);
    }
    if (!_nameFocus.hasFocus) _name.text = _sel.range.a1;
    var picked = _picked;
    var look = _paper ? DataGridLook.calc : DataGridLook.theme(colors);
    if (_tab != _DataStudioTab.sheet) {
      return Material(
        color: colors.surface,
        child: Column(children: [
          _topBar(context, s),
          Divider(height: 1, thickness: 1, color: colors.outlineVariant),
          Expanded(
              child: _tab == _DataStudioTab.table
                  ? _tableTab(context, s)
                  : _chartsTab(context, s)),
        ]),
      );
    }
    return Material(
      color: colors.surface,
      child: Column(children: [
        _topBar(context, s),
        Divider(height: 1, thickness: 1, color: colors.outlineVariant),
        _formulaBar(context, s),
        Divider(height: 1, thickness: 1, color: colors.outlineVariant),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _gridColumn(context, s, picked, look),
            VerticalDivider(
                width: 1, thickness: 1, color: colors.outlineVariant),
            SizedBox(
                width: 380,
                child: _connecting
                    ? _connectPanel(context)
                    : _side(context, s, picked)),
          ]),
        ),
        Divider(height: 1, thickness: 1, color: colors.outlineVariant),
        _status(context, s),
      ]),
    );
  }

  /// _noSheets is the Studio on a canvas with no sheets: make one, or go back.
  Widget _noSheets(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return Material(
        color: colors.surface,
        child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text("This canvas has no sheets yet.",
              style: TextStyle(color: colors.onSurface)),
          const SizedBox(height: 12),
          StudioPill(
              label: "Make one",
              filled: true,
              onTap: () => setState(() => _sheet = c.addSheet())),
          const SizedBox(height: 8),
          StudioPill(label: "Back to the canvas", onTap: widget.onDone),
        ])));
  }

  /// _gridColumn is the Sheet tab's grid (or Connect's preview of what it
  /// will put there) over the sheet tabs.
  Widget _gridColumn(BuildContext context, DataSheet s, CanvasElement? picked,
      DataGridLook look) {
    final colors = ThemeNotifier.of(context).colors;
    return Expanded(
      child: Column(children: [
        if (_preview != null)
          Container(
            key: const ValueKey("dataStudioPreviewBar"),
            width: double.infinity,
            color: colors.primary.withValues(alpha: 0.14),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
                "Preview: what Connect will put in the sheet "
                "(${_preview!.rowCount - 1} rows)",
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface)),
          ),
        Expanded(
          child: _preview != null
              ? DataGrid(
                  key: const ValueKey("dataStudioPreviewGrid"),
                  sheet: _preview!,
                  sel: const DataSel.at(0, 0),
                  look: look,
                  images: c.images,
                  onSelect: (_) {},
                  onEdit: (_, __, ___) {},
                  onPaste: (_, __, ___) {},
                  onClear: (_) {},
                )
              : DataGrid(
                  key: _grid,
                  flash: _flash,
                  sheet: s,
                  sel: _sel,
                  look: look,
                  images: c.images,
                  focusNode: _gridFocus,
                  outlines: [if (picked != null) _outlineOf(picked)],
                  onSelect: (next) => setState(() => _sel = next),
                  onEdit: (r, col, text) => c.setSheetCells(_sheet, r, col, [
                    [text]
                  ]),
                  onPaste: (r, col, rows) {
                    c.pasteSheetCells(_sheet, r, col, rows);
                    _say("Pasted ${rows.length} row"
                        "${rows.length == 1 ? "" : "s"}.");
                  },
                  onClear: (g) => c.clearSheetCells(_sheet, _used(g)),
                  onFill: (from, to) {
                    c.fillSheet(_sheet, from, to);
                    _say("Filled ${to.a1}.");
                  },
                  onUndo: c.undo,
                  onRedo: c.redo,
                  onResize: _resize,
                  onRowsOrColumns: _rowsOrColumns,
                ),
        ),
        _sheetTabs(context),
      ]),
    );
  }

  /// _connectPanel is Connect in place of the side panel, previewing into
  /// the grid until it connects or is cancelled.
  Widget _connectPanel(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return Container(
      color: colors.surfaceContainerLow,
      child: ConnectData(
        key: ValueKey("dataStudioConnect-$_editingSource"),
        controller: c,
        sheetId: _sheet,
        editing: _editingSource,
        onPreview: (rows) => setState(() => _preview = rows == null
            ? null
            : DataSheet(id: "preview", cells: DataSheet.capped(rows))),
        onCancel: () => setState(() {
          _connecting = false;
          _preview = null;
        }),
        onConnected: (id, changed) {
          setState(() {
            _connecting = false;
            _preview = null;
          });
          if (id != _sheet) _openSheet(id);
          _flashCells(changed);
          _say(
              "Connected: ${sourceSays(c.sheetById(id)?.source ?? const DataSource())}.");
        },
      ),
    );
  }

  /// _tableTab is the Table tab: the picked (or first) table's design, a
  /// chip for each of several.
  Widget _tableTab(BuildContext context, DataSheet s) {
    final colors = ThemeNotifier.of(context).colors;
    var tables = _views.whereType<TableElement>().toList();
    if (tables.isEmpty) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text("No table on the canvas shows this sheet.",
            style: TextStyle(color: colors.onSurface)),
        const SizedBox(height: 12),
        StudioPill(
            key: const ValueKey("dataStudioTableMake"),
            label: "+ Table of this sheet",
            filled: true,
            onTap: () {
              var made = c.addDataView(ElementKind.table, _sheet, s.used);
              setState(() => _view = made.id);
            }),
      ]));
    }
    var table = tables.where((v) => v.id == _view).firstOrNull ?? tables.first;
    return Column(children: [
      if (tables.length > 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (var v in tables)
              StudioPill(
                key: ValueKey("dataStudioTablePick-${v.id}"),
                label: "${v.name.isEmpty ? "Table" : v.name} · "
                    "${linkOf(v)!.range.a1}",
                selected: v.id == table.id,
                onTap: () => setState(() => _view = v.id),
              ),
          ]),
        ),
      Expanded(
          child: TableDesign(
              key: const ValueKey("dataStudioTableDesign"),
              controller: c,
              table: table)),
    ]);
  }

  /// _chartsTab is the Charts tab: the chart picked among this sheet's
  /// views, or its first; none, a way to make one.
  Widget _chartsTab(BuildContext context, DataSheet s) {
    final colors = ThemeNotifier.of(context).colors;
    var charts = _views.whereType<ChartElement>().toList();
    if (charts.isEmpty) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text("No chart on the canvas shows this sheet.",
            style: TextStyle(color: colors.onSurface)),
        const SizedBox(height: 12),
        StudioPill(
            key: const ValueKey("dataStudioChartMake"),
            label: "+ Chart of this sheet",
            filled: true,
            onTap: () {
              var made = c.addDataView(ElementKind.chart, _sheet, s.used);
              setState(() {
                _view = startedChart(c, made).id;
                _chartFromGallery = true;
              });
            }),
      ]));
    }
    var chart = charts.where((v) => v.id == _view).firstOrNull ?? charts.first;
    // Read once: the tab's state opens on the gallery when it is made.
    var gallery = _chartFromGallery;
    _chartFromGallery = false;
    return ChartsDesign(
        key: const ValueKey("dataStudioChartsDesign"),
        controller: c,
        sheetId: s.id,
        chart: chart,
        startInGallery: gallery,
        onPickChart: (id) => setState(() => _view = id));
  }

  DataOutline _outlineOf(CanvasElement v) {
    var link = linkOf(v)!;
    if (v is ChartElement) {
      return DataOutline(link.range, StudioInk.chart, columns: {
        link.labels: StudioInk.chart,
        for (var (i, p) in link.series.indexed)
          p: i < v.data.series.length
              ? v.data.series[i].color
              : chartPalette[i % chartPalette.length],
      });
    }
    return DataOutline(link.range, StudioInk.table);
  }

  /// _topBar is the Studio's title, its Sheet, Table and Charts tabs, undo, and
  /// Done back to the canvas.
  Widget _topBar(BuildContext context, DataSheet s) {
    final colors = ThemeNotifier.of(context).colors;
    Widget gap([double w = 4]) => SizedBox(width: w);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        Text("Data Studio",
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: colors.onSurface)),
        gap(12),
        for (var (tab, name) in const [
          (_DataStudioTab.sheet, "Sheet"),
          (_DataStudioTab.table, "Table"),
          (_DataStudioTab.charts, "Charts"),
        ]) ...[
          StudioPill(
              key: ValueKey("dataStudioTab-${tab.name}"),
              label: name,
              selected: _tab == tab,
              onTap: () => setState(() => _tab = tab)),
          gap(),
        ],
        gap(8),
        // The sheet's name is on its tab under the grid; on the other tabs,
        // here. It fills the bar, so Done is at the right.
        Expanded(
          child: _tab == _DataStudioTab.sheet
              ? const SizedBox.shrink()
              : Text(s.name,
                  overflow: TextOverflow.ellipsis,
                  style:
                      TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
        ),
        // Undo and Redo are on the row below on the Sheet tab.
        if (_tab != _DataStudioTab.sheet) ..._undoRedo(),
        gap(12),
        StudioPill(
            key: const ValueKey("dataStudioDone"),
            label: "Done",
            filled: true,
            onTap: widget.onDone),
      ]),
    );
  }

  List<Widget> _undoRedo() => [
        StudioPill(
            key: const ValueKey("dataStudioUndo"),
            label: "",
            icon: Icons.undo,
            tooltip: "Undo (⌘Z)",
            onTap: c.canUndo ? c.undo : null),
        const SizedBox(width: 4),
        StudioPill(
            key: const ValueKey("dataStudioRedo"),
            label: "",
            icon: Icons.redo,
            tooltip: "Redo (⇧⌘Z)",
            onTap: c.canRedo ? c.redo : null),
      ];

  /// _formulaBar is the tools, the cell's box and the formula of the cell
  /// picked.
  Widget _formulaBar(BuildContext context, DataSheet s) {
    final colors = ThemeNotifier.of(context).colors;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      // The tools scroll sideways where the window is short of room (a big
      // text size), the cell's box and formula keeping theirs.
      child: LayoutBuilder(
        builder: (context, room) => Row(children: [
          _tools(room),
          const SizedBox(width: 12),
          _nameBox(context),
          const SizedBox(width: 8),
          Text("fx",
              style: TextStyle(
                  fontStyle: FontStyle.italic,
                  fontFamily: "Georgia",
                  color: colors.onSurfaceVariant)),
          const SizedBox(width: 8),
          _formulaField(context, s),
        ]),
      ),
    );
  }

  /// _cellBox is the outline of the formula bar's two fields.
  InputDecoration _cellBox(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: colors.outlineVariant)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: colors.outlineVariant)),
    );
  }

  /// _tools is undo, redo and the two sorts, scrolling sideways when short
  /// of room.
  Widget _tools(BoxConstraints room) => ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: math.max(0, room.maxWidth - 104 - 48 - 240)),
        child: SingleChildScrollView(
          key: const ValueKey("dataStudioTools"),
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            ..._undoRedo(),
            const SizedBox(width: 12),
            StudioPill(
                key: const ValueKey("dataStudioSortUp"),
                label: "Sort",
                icon: Icons.arrow_upward,
                tooltip: "The selection's rows by this column, smallest first",
                onTap: () => _sort(descending: false)),
            const SizedBox(width: 4),
            StudioPill(
                key: const ValueKey("dataStudioSortDown"),
                label: "Sort",
                icon: Icons.arrow_downward,
                tooltip: "Largest first",
                onTap: () => _sort(descending: true)),
          ]),
        ),
      );

  /// _nameBox is the selection's name, typed to go to a cell or range.
  Widget _nameBox(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return SizedBox(
      width: 104,
      child: TextField(
        key: const ValueKey("dataStudioNameBox"),
        controller: _name,
        focusNode: _nameFocus,
        style: TextStyle(
            fontSize: 12.5, fontFamily: "monospace", color: colors.onSurface),
        decoration: _cellBox(context),
        onSubmitted: (text) {
          var g = CellRange.parse(text);
          if (g == null) {
            _say("Type a cell like B4 or a range like A1:C9.");
          } else {
            setState(() => _sel = DataSel(g.r0, g.c0, g.r1, g.c1));
          }
          _gridFocus.requestFocus();
        },
      ),
    );
  }

  /// _formulaField is the picked cell's value or formula, written to the
  /// cell when submitted.
  Widget _formulaField(BuildContext context, DataSheet s) {
    final colors = ThemeNotifier.of(context).colors;
    return Expanded(
      child: TextField(
        key: const ValueKey("dataStudioFormula"),
        controller: _formula,
        focusNode: _formulaFocus,
        style: TextStyle(
            fontSize: 13, fontFamily: "monospace", color: colors.onSurface),
        decoration: _cellBox(context)
            .copyWith(hintText: "Type a value, or a formula: =SUM(B2:B9)"),
        onSubmitted: (text) {
          if (text != s.raw(_sel.anchorRow, _sel.anchorCol)) {
            c.setSheetCells(_sheet, _sel.anchorRow, _sel.anchorCol, [
              [text]
            ]);
          }
          _gridFocus.requestFocus();
        },
      ),
    );
  }

  /// _rules are the colour rules the menu adds over a range, by name; one
  /// making none clears them.
  static final _rules = <(String, SheetRule? Function(CellRange))>[
    ("Data bars", (g) => SheetRule(g, SheetRuleKind.bars)),
    (
      "Data bars, blue",
      (g) => SheetRule(g, SheetRuleKind.bars, colour: const Color(0xFF4C8DF6))
    ),
    ("Colour scale, red to green", (g) => SheetRule(g, SheetRuleKind.scale)),
    (
      "Colour scale, white to blue",
      (g) => SheetRule(g, SheetRuleKind.scale,
          low: const Color(0xFFFFFFFF), high: const Color(0xFF7FA8F5))
    ),
    (
      "Above average",
      (g) => SheetRule(g, SheetRuleKind.above, colour: const Color(0xFFBFEBD6))
    ),
    (
      "Below average",
      (g) => SheetRule(g, SheetRuleKind.below, colour: const Color(0xFFF6C9C4))
    ),
    (
      "Top 3",
      (g) => SheetRule(g, SheetRuleKind.top,
          colour: const Color(0xFFF7DE8E), value: "3")
    ),
    ("Clear colour rules here", (_) => null),
  ];

  void _setRule(DataSheet s, int which) {
    var g = _used(_sel.range);
    var (name, make) = _rules[which];
    if (make(g) case var rule?) {
      c.addSheetRule(_sheet, rule);
      _say("$name on ${g.a1}.");
    } else {
      c.clearSheetRules(_sheet, g);
      _say("Colour rules taken off ${g.a1}.");
    }
    _gridFocus.requestFocus();
  }

  /// _formats are the number formats the menu offers, each once: a kind,
  /// and for money its sign, the cell's own among them where it has
  /// another.
  static List<((CellFormatKind, String), String)> _formats(CellFormat? f) => [
        ((CellFormatKind.general, ""), "General"),
        ((CellFormatKind.number, ""), "Number 1,234"),
        for (var sign in {
          r"$",
          "£",
          "€",
          if (_moneySign(f) case var own?) own,
        })
          ((CellFormatKind.money, sign), "Money $sign"),
        ((CellFormatKind.percent, ""), "Percent %"),
        ((CellFormatKind.short, ""), "Short 1.2k"),
        ((CellFormatKind.date, ""), "Date 15/11/2026"),
        ((CellFormatKind.text, ""), "Text, as typed"),
      ];

  static String? _moneySign(CellFormat? f) =>
      f?.kind == CellFormatKind.money ? f!.symbol : null;

  /// _formatChosen is [f] as the menu of _formats names it.
  static (CellFormatKind, String) _formatChosen(CellFormat? f) =>
      (f?.kind ?? CellFormatKind.general, _moneySign(f) ?? "");

  /// _formatOf is the format a choice of the menu makes; general, none.
  static CellFormat? _formatOf((CellFormatKind, String) choice) =>
      switch (choice) {
        (CellFormatKind.general, _) => null,
        (CellFormatKind.money, var sign) =>
          CellFormat(CellFormatKind.money, symbol: sign),
        (var kind, _) => CellFormat(kind),
      };

  /// _setFormat gives the selection [f]: whole columns as their columns'.
  void _setFormat(DataSheet s, CellFormat? f) {
    var g = _sel.range;
    var columns = g.r0 == 0 && g.r1 >= s.shownRows - 1;
    c.formatSheetCells(_sheet, columns ? g : _used(g), f, columns: columns);
    _gridFocus.requestFocus();
  }

  /// _sheetTabs is the strip of the sheets' tabs, with the buttons to add, find
  /// and remove one.
  Widget _sheetTabs(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    var sheets = c.document.sheets;
    // Sheets nothing on the canvas shows, left behind when their tables
    // and charts were deleted. One is always kept.
    var views = viewsBySheet(c.document);
    var unused = {
      for (var x in sheets)
        if (views[x.id] == null) x.id
    };
    if (unused.length == sheets.length) unused.remove(_sheet);
    var (ordered, here) = sheetsInOrder(c.document);

    // This page's sheets, a line, then the rest: built as they scroll into
    // view, as a canvas can hold a thousand.
    var rest = here > 0 && here < ordered.length ? 1 : 0;
    return Container(
      height: 36,
      decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          border: Border(top: BorderSide(color: colors.outlineVariant))),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(children: [
        // Every sheet, searched as typed; and the tabs with this page's
        // first (data_sheet_find.dart).
        SheetFinder(document: c.document, current: _sheet, onOpen: _openSheet),
        const SizedBox(width: 6),
        Expanded(
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: ordered.length + rest,
            itemBuilder: (context, i) {
              if (rest == 1 && i == here) {
                return Container(
                    key: const ValueKey("dataStudioTabsRest"),
                    width: 1,
                    margin:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    color: colors.outlineVariant);
              }
              return _sheetTab(
                  context, ordered[rest == 1 && i > here ? i - 1 : i], unused);
            },
          ),
        ),
        if (_asking != null)
          ..._removeAsking(context, sheets, unused)
        else
          ..._sheetButtons(sheets, unused),
      ]),
    );
  }

  /// _sheetTab is one sheet's tab: its name, or a field while renamed; in
  /// italics where nothing on the canvas shows it.
  Widget _sheetTab(BuildContext context, DataSheet sh, Set<String> unused) {
    final colors = ThemeNotifier.of(context).colors;
    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: _renaming == sh.id
          ? SizedBox(
              width: 150,
              child: TextField(
                key: const ValueKey("dataStudioRename"),
                controller: _rename,
                autofocus: true,
                style: TextStyle(fontSize: 12.5, color: colors.onSurface),
                decoration: const InputDecoration(
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                onSubmitted: (v) {
                  c.renameSheet(sh.id, v);
                  setState(() => _renaming = null);
                },
                onTapOutside: (_) {
                  c.renameSheet(sh.id, _rename.text);
                  setState(() => _renaming = null);
                },
              ),
            )
          : GestureDetector(
              key: ValueKey("dataStudioTab-${sh.id}"),
              onTap: () => _openSheet(sh.id),
              onDoubleTap: () => setState(() {
                _renaming = sh.id;
                _rename.text = sh.name;
              }),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: sh.id == _sheet ? colors.surface : Colors.transparent,
                  border: Border.all(
                      color: sh.id == _sheet
                          ? colors.outlineVariant
                          : Colors.transparent),
                  borderRadius:
                      const BorderRadius.vertical(bottom: Radius.circular(6)),
                ),
                child: Text(
                    sh.source.on
                        ? "${sh.name} · ${sourceSays(sh.source)}"
                        : sh.name,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        // Nothing on the canvas shows it: said by its
                        // look, and by Remove unused.
                        fontStyle: unused.contains(sh.id)
                            ? FontStyle.italic
                            : FontStyle.normal,
                        color: sh.id == _sheet
                            ? colors.onSurface
                            : colors.onSurfaceVariant.withValues(
                                alpha: unused.contains(sh.id) ? 0.6 : 1))),
              ),
            ),
    );
  }

  /// _removeAsking is the tab bar asking before sheets are removed.
  List<Widget> _removeAsking(
      BuildContext context, List<DataSheet> sheets, Set<String> unused) {
    final colors = ThemeNotifier.of(context).colors;
    return [
      Flexible(
        child: Text(
            _asking == _Asking.tidy
                ? "Remove ${unused.length} sheet${unused.length == 1 ? "" : "s"} nothing shows?"
                : _views.isEmpty
                    ? "Remove this sheet?"
                    : "Remove this sheet and the ${_views.length} "
                        "table${_views.length == 1 ? "" : "s"} or chart${_views.length == 1 ? "" : "s"} showing it?",
            key: const ValueKey("dataStudioAsking"),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: colors.onSurface)),
      ),
      const SizedBox(width: 8),
      StudioPill(
          key: const ValueKey("dataStudioSure"),
          label: "Remove",
          filled: true,
          onTap: () {
            var tidy = _asking == _Asking.tidy;
            var gone = tidy ? unused : {_sheet};
            var left = [
              for (var x in sheets)
                if (!gone.contains(x.id)) x.id
            ];
            c.removeSheets(gone);
            if (gone.contains(_sheet)) {
              _openSheet(left.first);
            } else {
              setState(() => _asking = null);
            }
            _say(tidy
                ? "Removed ${gone.length} sheet${gone.length == 1 ? "" : "s"} nothing showed."
                : "Sheet removed.");
          }),
      const SizedBox(width: 4),
      StudioPill(
          key: const ValueKey("dataStudioNotSure"),
          label: "Cancel",
          onTap: () => setState(() => _asking = null)),
    ];
  }

  /// _sheetButtons is Remove unused, + Sheet and Remove.
  List<Widget> _sheetButtons(List<DataSheet> sheets, Set<String> unused) => [
        if (unused.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: StudioPill(
                key: const ValueKey("dataStudioTidySheets"),
                label: "Remove unused (${unused.length})",
                tooltip: "Sheets that no table or chart on the canvas "
                    "shows (in italics)",
                onTap: () => setState(() => _asking = _Asking.tidy)),
          ),
        StudioPill(
            key: const ValueKey("dataStudioAddSheet"),
            label: "+ Sheet",
            onTap: () {
              if (c.sheetsFull) {
                _say(DataSheet.fullSays);
              } else {
                _openSheet(c.addSheet());
              }
            }),
        const SizedBox(width: 4),
        StudioPill(
            key: const ValueKey("dataStudioRemoveSheet"),
            label: "Remove",
            tooltip: _views.isEmpty
                ? "Take this sheet out of the canvas"
                : "Take this sheet out, with the tables and charts "
                    "showing it",
            onTap: sheets.length > 1
                ? () {
                    // Nothing in it and nothing showing it: gone at once.
                    var s = c.sheetById(_sheet);
                    if (_views.isEmpty && (s == null || s.rowCount == 0)) {
                      var left = sheets.firstWhere((x) => x.id != _sheet);
                      c.removeSheets({_sheet});
                      _openSheet(left.id);
                    } else {
                      setState(() => _asking = _Asking.remove);
                    }
                  }
                : null),
      ];

  /// _side is the Sheet tab's side panel, all about the sheet (what a table
  /// or chart looks like is for the Table and Charts tabs): the cells picked
  /// and what they add up to, then what shows the sheet, where it comes
  /// from, a new sheet from it, and the sheet itself.
  Widget _side(BuildContext context, DataSheet s, CanvasElement? picked) {
    return StudioSide(
      header: StudioSideHeader(
        icon: Icons.grid_on,
        crumbs: [("Sheet · ${s.name}", null), ("Selection", null)],
        title: _sel.range.a1,
        titleKey: const ValueKey("dataStudioSelectionName"),
      ),
      scrollKey: const ValueKey("dataStudioSide"),
      quick: _selection(context, s),
      body: [
        _shownBySection(context, s, picked),
        _sourceSection(s),
        // A sheet made from this one, or its source (data_reshape.dart).
        _reshapeSection(s),
        _thisSheetSection(s),
      ],
    );
  }

  Widget _shownBySection(
      BuildContext context, DataSheet s, CanvasElement? picked) {
    var views = _views;
    return studioSection(
        remember: "sheet.shown",
        icon: Icons.slideshow_outlined,
        title: "Shown by",
        summary: views.isEmpty
            ? "Nothing on the canvas yet"
            : [
                if (views.whereType<TableElement>().isNotEmpty)
                  "${views.whereType<TableElement>().length} table${views.whereType<TableElement>().length == 1 ? "" : "s"}",
                if (views.whereType<ChartElement>().isNotEmpty)
                  "${views.whereType<ChartElement>().length} chart${views.whereType<ChartElement>().length == 1 ? "" : "s"}",
              ].join(", "),
        open: true,
        children: _madeFrom(context, s, picked));
  }

  /// _sourceSection is Where it comes from: the source's card, or Connect
  /// and Import for a typed sheet.
  Widget _sourceSection(DataSheet s) => studioSection(
          remember: "sheet.source",
          icon: Icons.link,
          title: "Where it comes from",
          summary: s.source.on ? "Connected" : "Typed in here",
          children: [
            studioGroup("", [
              if (s.source.on)
                SizedBox(
                  width: double.infinity,
                  child: SheetSourceCard(
                    controller: c,
                    sheet: s,
                    onEdit: () => setState(() {
                      _connecting = true;
                      _editingSource = true;
                    }),
                    onRefreshed: _flashCells,
                  ),
                )
              else ...[
                studioButtons([
                  studioButton("Connect data",
                      key: const ValueKey("dataStudioConnectData"),
                      icon: Icons.link,
                      tooltip: "Fill this sheet from a web address or a "
                          "file, and refresh it",
                      onPressed: () => setState(() {
                            _connecting = true;
                            _editingSource = false;
                          })),
                  studioButton("Import a file",
                      key: const ValueKey("dataStudioImport"),
                      icon: Icons.file_open_outlined,
                      tooltip: "Sheets from a CSV, XLSX or ODS file: "
                          "values and formulas",
                      onPressed: _import),
                ]),
                const StudioNote("Connected to a web address or a file, "
                    "it can be refreshed."),
              ],
            ]),
          ]);

  Widget _reshapeSection(DataSheet s) {
    var made = s.made;
    return studioSection(
        remember: "sheet.reshape",
        icon: Icons.splitscreen_outlined,
        title: made == null ? "A new sheet from this" : "Made from another",
        summary: made == null
            ? "Long, wide, grouped or joined"
            : "It follows the sheet it is made from",
        open: made != null,
        children: [
          SheetReshapePart(
              key: const ValueKey("dataStudioReshapePart"),
              controller: c,
              sheet: s,
              onOpen: _openSheet),
        ]);
  }

  /// _thisSheetSection is This sheet: name, folder, size, how it is shown
  /// here, and Export CSV.
  Widget _thisSheetSection(DataSheet s) => studioSection(
          remember: "sheet.this",
          icon: Icons.table_rows_outlined,
          title: "This sheet",
          summary: [
            s.name,
            if (s.folder.isNotEmpty) "in ${s.folder}",
            "${s.shownRows} by ${s.shownColumns}",
          ].join(" · "),
          children: [
            studioGroup("", [
              studioRow([
                studioText(
                    key: const ValueKey("dataStudioSheetName"),
                    label: "Name",
                    value: s.name,
                    hint: "Its name",
                    onCommit: (v) => c.renameSheet(s.id, v)),
                // Kept in a folder, for the list of sheets (data_sheet_find).
                studioText(
                    key: const ValueKey("dataStudioSheetFolder"),
                    label: "Folder",
                    value: s.folder,
                    hint: "None",
                    onCommit: (v) {
                      if (v.trim() != s.folder) {
                        c.setSheet(s.copyWith(folder: v.trim()));
                      }
                    }),
              ]),
              studioRow([
                studioText(
                    key: const ValueKey("dataStudioSheetRows"),
                    label: "Rows",
                    value: "${s.shownRows}",
                    onCommit: (v) {
                      var n = int.tryParse(v.trim());
                      if (n != null && n > 0 && n != s.shownRows) {
                        _resize(n, s.shownColumns);
                      }
                    }),
                studioText(
                    key: const ValueKey("dataStudioSheetColumns"),
                    label: "Columns",
                    value: "${s.shownColumns}",
                    onCommit: (v) {
                      var n = int.tryParse(v.trim());
                      if (n != null && n > 0 && n != s.shownColumns) {
                        _resize(s.shownRows, n);
                      }
                    }),
              ]),
              studioSeg<bool>(
                  id: "dataStudioLook",
                  label: "Shown here",
                  value: _paper,
                  options: const [(true, "On paper"), (false, "In the theme")],
                  onChanged: (v) => setState(() => _paper = v)),
              studioButton("Export CSV",
                  key: const ValueKey("dataStudioExport"),
                  icon: Icons.download_outlined,
                  tooltip: "This sheet as a CSV file, as it shows",
                  onPressed: () => _export(s)),
            ]),
          ]);

  /// _totals are the selection's, kept while it and its sheet stay as they
  /// are; a big one is read on a slice a frame (_addMore).
  _Totals? _totals;

  /// _totalsOf is range [g] of [s] added up: kept from the last rebuild
  /// where neither has changed, so a rebuild reads no cell. A selection of
  /// more than [_Totals.slice] cells is read a slice of rows a frame, the
  /// totals showing as they will be once it is done.
  _Totals _totalsOf(DataSheet s, CellRange g) {
    var t = _totals;
    if (t != null && identical(t.sheet, s) && t.range == g) return t;
    t = _totals = _Totals(s, g)..read();
    if (!t.done) _addMore(t);
    return t;
  }

  /// _addMore reads on through [t] after the next frame, until it is done
  /// or other totals have taken its place.
  void _addMore(_Totals t) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_totals, t)) return;
      t.read();
      t.done ? setState(() {}) : _addMore(t);
    });
    SchedulerBinding.instance.scheduleFrame();
  }

  /// _selection is the strip under the header: the picked cells' totals and
  /// how they are written (Calc's Format Cells, Conditional Formatting).
  List<Widget> _selection(BuildContext context, DataSheet s) => [
        _totalsRow(context, s),
        const SizedBox(height: 10),
        // How its numbers are written (Calc's Number Format), and decimals as a
        // stepper, as every number in the sidebars is.
        _numberFormat(context, s),
        const SizedBox(height: 8),
        // Bars, scales and highlights over it, drawn by the tables showing it.
        _caption(context, "Colour rule"),
        studioRow([
          studioDrop<int?>(
              key: const ValueKey("dataStudioRules"),
              value: null,
              options: [
                (null, "Add a colour rule…"),
                for (var (i, (name, _)) in _rules.indexed) (i, name),
              ],
              onChanged: (i) {
                if (i != null) _setRule(s, i);
              }),
        ]),
      ];

  /// _figures is the type of the selection strip's figures: names plain,
  /// values [strong].
  TextStyle _figures(BuildContext context, [bool strong = false]) {
    final colors = ThemeNotifier.of(context).colors;
    return TextStyle(
        fontSize: 12.5,
        fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
        color: strong ? colors.onSurface : colors.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()]);
  }

  /// _caption is a small heading over one of the selection strip's controls.
  Widget _caption(BuildContext context, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(t,
            style: TextStyle(
                fontSize: 11.5,
                color: ThemeNotifier.of(context).colors.onSurfaceVariant)),
      );

  /// _totalsRow is the picked cells' sum, average and count, "…" while they are
  /// still being added.
  Widget _totalsRow(BuildContext context, DataSheet s) {
    final colors = ThemeNotifier.of(context).colors;
    var t = _totalsOf(s, _used(_sel.range));
    String n(double v) => numText(v, places: 6);
    Widget stat(String name, String value, {Key? key}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: colors.outlineVariant)),
          child: Text.rich(
              TextSpan(children: [
                TextSpan(text: "$name ", style: _figures(context)),
                TextSpan(text: value, style: _figures(context, true)),
              ]),
              key: key),
        );
    return Wrap(spacing: 6, runSpacing: 6, children: [
      stat(
          "Sum",
          !t.done
              ? "…"
              : t.numbers == 0
                  ? "–"
                  : n(t.sum),
          key: const ValueKey("dataStudioSum")),
      stat(
          "Average",
          !t.done
              ? "…"
              : t.numbers == 0
                  ? "–"
                  : n(t.sum / t.numbers)),
      stat("Count", t.done ? "${t.count}" : "…"),
    ]);
  }

  /// _numberFormat is how the anchor cell's numbers are written, and its
  /// decimals as a stepper.
  Widget _numberFormat(BuildContext context, DataSheet s) {
    final colors = ThemeNotifier.of(context).colors;
    var format = s.formatAt(_sel.anchorRow, _sel.anchorCol);
    CellFormat stepped(int by) =>
        (format ?? const CellFormat(CellFormatKind.general)).copyWith(
            decimals:
                ((format?.places ?? 0) + by).clamp(0, CellFormat.maxDecimals));
    Widget arrow(Key key, IconData icon, String tip, VoidCallback go) =>
        Tooltip(
          message: tip,
          child: InkWell(
            key: key,
            onTap: go,
            child: SizedBox(
                width: 28,
                height: 32,
                child: Icon(icon, size: 16, color: colors.onSurfaceVariant)),
          ),
        );
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Expanded(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _caption(context, "Numbers in it"),
          studioRow([
            studioDrop<(CellFormatKind, String)>(
                key: const ValueKey("dataStudioFormat"),
                value: _formatChosen(format),
                options: _formats(format),
                onChanged: (k) => _setFormat(s, _formatOf(k))),
          ]),
        ]),
      ),
      const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _caption(context, "Decimals"),
        Container(
          height: 34,
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: colors.outlineVariant)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            arrow(const ValueKey("dataStudioFewer"), Icons.chevron_left,
                "Fewer decimals", () => _setFormat(s, stepped(-1))),
            SizedBox(
              width: 28,
              child: Text("${format?.places ?? 0}",
                  textAlign: TextAlign.center, style: _figures(context, true)),
            ),
            arrow(const ValueKey("dataStudioMore"), Icons.chevron_right,
                "More decimals", () => _setFormat(s, stepped(1))),
          ]),
        ),
      ]),
    ]);
  }

  /// _madeFrom is what shows the sheet: tables or charts put down or taken
  /// off, each with its range, to repoint or open in its tab.
  List<Widget> _madeFrom(
      BuildContext context, DataSheet s, CanvasElement? picked) {
    var views = _views;
    String nameOf(CanvasElement v) => v.name.isEmpty ? v.kind.label : v.name;
    return [
      studioGroup("", [
        if (views.isEmpty)
          const StudioNote("Nothing on the canvas shows this sheet yet. "
              "Select cells and add a table or a chart of them."),
        for (var v in views) ...[
          StudioItem(
            key: ValueKey("dataStudioView-${v.id}"),
            mark: Icon(
                v is ChartElement
                    ? Icons.bar_chart
                    : Icons.table_chart_outlined,
                size: 16),
            title: nameOf(v),
            subtitle: linkOf(v)!.range.a1,
            lit: v.id == picked?.id,
            onTap: () => setState(() => _view = v.id),
          ),
          if (v.id == picked?.id)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: studioButtons([
                studioButton("Use the selection",
                    key: const ValueKey("dataStudioUseSelection"),
                    icon: Icons.select_all,
                    tooltip: "Show ${_forView().a1} instead", onPressed: () {
                  var range = _forView();
                  c.showRange(v, range);
                  _say("${nameOf(v)} shows ${range.a1}.");
                }),
                studioButton("Design it",
                    key: const ValueKey("dataStudioDesign"),
                    icon: Icons.arrow_forward,
                    tooltip: v is ChartElement
                        ? "In the Charts tab"
                        : "In the Table tab",
                    onPressed: () => setState(() => _tab = v is ChartElement
                        ? _DataStudioTab.charts
                        : _DataStudioTab.table)),
                studioButton("Take it off",
                    key: const ValueKey("dataStudioRemoveView"),
                    icon: Icons.remove_circle_outline,
                    tooltip: "Take ${nameOf(v)} off the canvas", onPressed: () {
                  var name = nameOf(v);
                  c.removeDataView(v.id);
                  setState(() => _view = null);
                  _say("$name is off the canvas.");
                }),
              ]),
            ),
        ],
        studioChips([
          (
            "+ Table",
            const ValueKey("dataStudioAddTable"),
            () => _addView(ElementKind.table)
          ),
          (
            "+ Chart",
            const ValueKey("dataStudioAddChart"),
            () => _addView(ElementKind.chart)
          ),
        ]),
      ]),
    ];
  }

  /// _status is the bar under the grid: what the cells picked add up to, and
  /// what on the canvas shows them.
  Widget _status(BuildContext context, DataSheet s) {
    final colors = ThemeNotifier.of(context).colors;
    var using = [
      for (var v in _views)
        if (linkOf(v)!.range.overlaps(_sel.range))
          v.name.isEmpty ? v.kind.label : v.name
    ];
    TextStyle st([bool strong = false]) => TextStyle(
        fontSize: 12,
        fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
        color: strong ? colors.onSurface : colors.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()]);
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(children: [
        Expanded(
          child: Text(_said,
              overflow: TextOverflow.ellipsis,
              style: st().copyWith(color: colors.primary)),
        ),
        Text(
            using.isEmpty
                ? "Not shown on the canvas"
                : "Shown by ${using.join(", ")}",
            style: st()),
      ]),
    );
  }
}

/// _Totals is what a range of a sheet adds up to: its numbers' [sum], how
/// many [numbers] and how many filled cells ([count]). Read [slice] cells
/// (whole rows) at a time, so the Studio can read a big one between
/// frames.
class _Totals {
  final DataSheet sheet;
  final CellRange range;
  double sum = 0;
  int numbers = 0, count = 0;
  int _row;
  _Totals(this.sheet, this.range) : _row = range.r0;

  static const slice = 50000;

  bool get done => _row > range.r1;

  /// read reads on by whole rows until a [slice] of cells has been read.
  void read() {
    var left = slice;
    while (!done && left > 0) {
      for (var col = range.c0; col <= range.c1; col++) {
        var v = sheetValue(sheet, _row, col);
        if (v == null || v == "") continue;
        count++;
        if (v is double) {
          numbers++;
          sum += v;
        }
      }
      left -= range.cols;
      _row++;
    }
  }
}

/// _Box is a small text box that writes what was typed when Enter is
/// pressed or it is left, showing [text] again otherwise.
/// _readApart is [readSheets] run off the UI thread: a workbook of 200,000
/// cells takes most of a second to read. Top-level, so that only the name
/// and bytes are sent to the other thread.
Future<List<ReadSheet>> _readApart(String name, List<int> bytes) =>
    Isolate.run(() => readSheets(name, bytes));
