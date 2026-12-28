import 'dart:math' as math;
import 'package:bruig/plugin_system/canvas/ui/data/data_connect.dart';
import 'package:bruig/models/snackbar.dart';
import 'package:bruig/plugin_system/canvas/canvas_preferences.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_source_interval.dart';
import 'package:bruig/plugin_system/canvas/model/presets/data_presets.dart';
import 'package:bruig/plugin_system/canvas/model/decimal_dates.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_numbers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_api_keys.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_data.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_row_names.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_network.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:file_picker/file_picker.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

// data_source_settings.dart is the "where do these numbers come from" panel
// for tables and charts: preset, competition, Refresh. It edits the source
// of the sheet the element views, so every view of that sheet follows it,
// and a refresh is the sheet's (SheetRefreshButton). The preset's address,
// rows path and columns stay visible for whatever it misses.

/// viewSource is the source of the sheet [e] views, or none.
DataSource viewSource(CanvasController controller, CanvasElement e) =>
    controller.sheetById(linkOf(e)?.sheet ?? "")?.source ?? const DataSource();

/// dataSourceSection is a table's Data section, whole, as its heading's
/// Refresh works shut and must know whether one is running.
Widget dataSourceSection(
        BuildContext context,
        CanvasController controller,
        TableElement e,
        SettingsWrite write,
        VoidCallback begin,
        VoidCallback commit) =>
    _DataSourcePanel(
      target: _TableTarget(e, controller, write, begin, commit),
      key: ValueKey("source-${e.id}"),
    );

/// sourceRefreshButton is the Refresh of the sheet [e] views, for a heading
/// of its panel; null while the sheet has no source, unless [whenOff].
Widget? sourceRefreshButton(CanvasController controller, CanvasElement e,
    {bool whenOff = false}) {
  if (!viewSource(controller, e).on && !whenOff) return null;
  return SheetRefreshButton(
      key: ValueKey("refresh-${e.id}"),
      controller: controller,
      sheetId: linkOf(e)?.sheet ?? "",
      noun: e is ChartElement ? "chart" : "table");
}

/// chartSourceSection is the same panel on a chart, deliberately, as two
/// copies would drift; only what the element reads of it differs
/// ([_Target]).
Widget chartSourceSection(
        BuildContext context,
        CanvasController controller,
        ChartElement e,
        SettingsWrite write,
        VoidCallback begin,
        VoidCallback commit) =>
    _DataSourcePanel(
      target: _ChartTarget(e, controller, write, begin, commit),
      key: ValueKey("source-${e.id}"),
    );

/// _Target is the element whose sheet's source is edited: a table shows
/// the source's columns as they come; a chart picks columns and thins
/// thousands of points.
abstract class _Target {
  final CanvasController controller;
  final SettingsWrite write;
  final VoidCallback begin;
  final VoidCallback commit;

  _Target(this.controller, this.write, this.begin, this.commit);

  CanvasElement get element;

  /// sheetId is the sheet the element views, which holds the source.
  String? get sheetId => linkOf(element)?.sheet;

  DataSource get source => viewSource(controller, element);

  /// chart is which presets are offered and which extra controls shown.
  bool get chart;

  /// remember prefixes the open sections' keys, so table and chart differ.
  String get remember;

  /// noun is what tooltips call the thing being filled.
  String get noun;

  /// label is the heading: a chart's Data section is already its numbers.
  String get label;

  /// setSource writes the recipe back, fetching nothing.
  void setSource(DataSource next) {
    begin();
    putSource(next);
    commit();
  }

  /// typeSource writes while typing, one change closed by [commit].
  void typeSource(DataSource next) {
    begin();
    putSource(next);
  }

  /// putSource writes the source onto the element's sheet, making it one
  /// first when it has none, in the change already begun.
  void putSource(DataSource next) {
    if (sheetId ?? controller.sheetFor(element.id) case var id?) {
      controller.setSheetSource(id, next);
    }
  }

  /// choosePreset applies a recipe and what it implies, with [fromRows] in
  /// the same change.
  void choosePreset(DataPreset preset, String choice, {bool? fromRows});

  /// picturesMatter is whether a column can hold a picture kept across a
  /// refresh: a table's badge, yes; on a chart the switches do nothing.
  bool get picturesMatter => true;

  /// moveColumn shifts a column of the source and of its sheet, and all
  /// that names it by number with it.
  void moveColumn(int from, int to) => _columns(
      (id) => controller.moveSheetColumn(id, from, to),
      (c) => movedIndex(c, from, to));

  /// removeColumn removes one, likewise.
  void removeColumn(int at) => _columns(
      (id) => controller.deleteSheetColumns(id, at),
      (c) => indexAfterRemoval(c, at));

  void _columns(void Function(String id) change, int? Function(int c) to) {
    var id = sheetId;
    if (id == null) return;
    begin();
    change(id);
    columnsFollowed(to);
    commit();
  }

  /// columnsFollowed writes what of the element itself names a column by
  /// number, once the sheet's columns moved as [to] says.
  void columnsFollowed(int? Function(int c) to) {}

  /// extras are the element's own controls (a chart's drawn columns and
  /// point count). [lastAll] is the sheet's last refresh, not saved:
  /// thousands of rows in every canvas are not worth it.
  List<Widget> extras(FetchedRows? lastAll, List<String> fields) => const [];
}

/// _TableTarget is a table filling itself in.
class _TableTarget extends _Target {
  @override
  final TableElement element;

  _TableTarget(
      this.element, super.controller, super.write, super.begin, super.commit);

  @override
  bool get chart => false;

  @override
  String get remember => "tableSource";

  @override
  String get noun => "table";

  @override
  String get label => "Data";

  @override
  void choosePreset(DataPreset preset, String choice, {bool? fromRows}) {
    // A preset brings its hidden badge and position columns.
    begin();
    putSource(preset.applyTo(source, choice).copyWith(fromRows: fromRows));
    write((freshOf(controller, element) ?? element)
        .copyWith(hiddenHeaders: preset.hiddenHeaders));
    commit();
  }

  @override
  void columnsFollowed(int? Function(int c) to) {
    var e = freshOf(controller, element);
    if (e == null) return;
    var c0 = e.sheet?.range.c0 ?? 0;
    write(e.copyWith(hiddenHeaders: [
      for (var h in e.hiddenHeaders)
        if (to(h + c0) case var m?) m - c0,
    ]));
  }
}

/// _ChartTarget is a chart drawing its sheet's fetched numbers: which of the
/// source's columns are its labels and series is its link's.
class _ChartTarget extends _Target {
  @override
  final ChartElement element;

  _ChartTarget(
      this.element, super.controller, super.write, super.begin, super.commit);

  @override
  bool get chart => true;

  @override
  String get remember => "chartSource";

  @override
  String get noun => "chart";

  @override
  String get label => "Data source";

  @override
  bool get picturesMatter => false;

  /// _c0 is the sheet column the chart's range starts at: a source's column
  /// c is the sheet's, and the link's c - _c0.
  int get _c0 => element.sheet?.range.c0 ?? 0;

  @override
  void choosePreset(DataPreset preset, String choice, {bool? fromRows}) {
    // A chart preset brings its axis, series and point count, and its
    // drawing: open, high, low and close are candlesticks.
    begin();
    putSource(preset.applyTo(source, choice).copyWith(fromRows: fromRows));
    var e = freshOf(controller, element) ?? element;
    var c0 = e.sheet?.range.c0 ?? 0;
    write(e.copyWith(
      sheet: e.sheet?.copyWith(
          labels: preset.chartCategory - c0,
          series: [for (var v in preset.chartValues) v - c0]),
      type: preset.chartType,
    ));
    commit();
  }

  @override
  List<Widget> extras(FetchedRows? lastAll, List<String> fields) {
    var columns = source.columns;
    var sheetLink = element.sheet;
    void setSheetLink(SheetLink next) {
      begin();
      write(element.copyWith(sheet: next));
      commit();
    }

    var axis = (sheetLink?.labels ?? 0) + _c0;
    var drawn = [for (var s in sheetLink?.series ?? const <int>[]) s + _c0];
    var interval = source.interval;
    void keep(DataSource next) => _keep(next, lastAll);
    (int, String) named(int c) =>
        (c, columns[c].header.isEmpty ? "Column ${c + 1}" : columns[c].header);

    // A date axis, from the column's format, gives an interval meaning.
    var axisIsDate =
        axis >= 0 && axis < columns.length && columns[axis].date.isNotEmpty;

    return [
      // The sheet columns it draws (data_sheet.dart), live.
      if (sheetLink case var link?)
        if (controller.sheetById(link.sheet) case var sheet?) ...[
          CanvasControlGroup(label: "Labels", children: [
            CanvasDropdown<int>(
              key: const ValueKey("chartSheetLabels"),
              label: "From column",
              value: link.labels.clamp(0, link.range.cols - 1),
              width: 148,
              options: [
                for (var c = 0; c < link.range.cols; c++)
                  (c, sheetColumnName(sheet, link, c)),
              ],
              onChanged: (c) => setSheetLink(link.copyWith(labels: c, series: [
                for (var x in link.series)
                  if (x != c) x
              ])),
            ),
          ]),
          CanvasControlGroup(label: "Values", children: [
            for (var c = 0; c < link.range.cols; c++)
              if (c != link.labels)
                CanvasToggle(
                  key: ValueKey("chartSheetSeries-$c"),
                  label: sheetColumnName(sheet, link, c),
                  value: link.series.contains(c),
                  onChanged: (v) => setSheetLink(link.copyWith(series: [
                    for (var i = 0; i < link.range.cols; i++)
                      if (i == c ? v : link.series.contains(i)) i,
                  ])),
                ),
            CanvasHint("Each column you choose becomes a series, named by its "
                "heading. The chart reads the sheet "
                "\"${sheet.name}\" (${link.range.a1}), so a table of it "
                "and this chart always agree."),
          ]),
        ],
      // A row per series and its source; a field with no column adds one.
      CanvasControlGroup(label: "Series data", children: [
        CanvasDropdown<int>(
          key: const ValueKey("chartAxisColumn"),
          label: _axisLabel(element.type),
          value: axis,
          width: 168,
          options: [for (var c = 0; c < columns.length; c++) named(c)],
          onChanged: (v) {
            if (sheetLink != null) {
              setSheetLink(sheetLink.copyWith(labels: v - _c0));
            }
          },
        ),
        for (var (i, c) in drawn.indexed) ...[
          const CanvasLineBreak(),
          _seriesPicker(
            index: i,
            column: c,
            columns: columns,
            fields: fields,
            onChanged: (next) => _bindSeries(i, next, fields),
          ),
          // This series' figure style, on its source row.
          CanvasDropdown<NumberStyle?>(
            key: ValueKey("chartSeriesNumbers$i"),
            label: "Shown as",
            value: i < element.data.series.length
                ? element.data.series[i].numbers?.style
                : null,
            width: 94,
            // The name alone: at this width the example is cut.
            options: [
              (null, "As the chart"),
              for (var style in NumberStyle.values) (style, style.label),
            ],
            onChanged: (style) => _writeSeriesStyle(i, style),
          ),
          CanvasIconButton(
            key: ValueKey("chartSeriesRemove$i"),
            icon: Icons.close,
            tooltip: "Take this series off the chart",
            onPressed: drawn.length <= 1 || sheetLink == null
                ? null
                : () => setSheetLink(sheetLink.copyWith(series: [
                      for (var (j, v) in sheetLink.series.indexed)
                        if (j != i) v,
                    ])),
          ),
        ],
        const CanvasLineBreak(),
        CanvasIconButton(
          key: const ValueKey("chartSeriesAdd"),
          icon: Icons.add,
          tooltip: "Draw another of the source's columns as a second series",
          onPressed: () => _bindSeries(
              drawn.length, _nextFree(axis, drawn, columns), fields),
        ),
        const CanvasHint("One row per series. Each says which of the source's "
            "columns it is drawn from, and the column's name is the series' "
            "name — so a chart of Market cap is labelled Market cap without "
            "typing it. Anything the last refresh turned out to hold is "
            "offered even where the mapping has no column for it yet; "
            "choosing one adds the column."),
        const CanvasLineBreak(),
        // Readings on chosen dates, for a date axis.
        if (axisIsDate) ...[
          CanvasDropdown<IntervalUnit>(
            label: "A reading",
            value: interval.unit,
            width: 132,
            options: [for (var u in IntervalUnit.values) (u, u.label)],
            onChanged: (u) =>
                keep(source.copyWith(interval: interval.copyWith(unit: u))),
          ),
          if (interval.on) ...[
            CanvasNumberField(
              label: "Every",
              // The unit, so it reads "A reading — Yearly. Every — 2 years."
              suffix: _unitWords(interval.unit, interval.every),
              value: interval.every.toDouble(),
              min: 1,
              max: 99,
              decimals: 0,
              width: 52,
              onChanged: (v) => keep(source.copyWith(
                  interval: interval.copyWith(every: v.round()))),
              onCommit: commit,
            ),
            // The anchor: a yearly reading on 7 February compares with last
            // year's; one from wherever the data begins does not.
            if (interval.unit.hasMonth)
              CanvasDropdown<int>(
                label: "In",
                value: interval.month,
                width: 112,
                options: [
                  for (var (i, m) in monthNames.indexed) (i + 1, m),
                ],
                onChanged: (v) => keep(
                    source.copyWith(interval: interval.copyWith(month: v))),
              ),
            if (interval.unit.hasDay)
              CanvasNumberField(
                label: "On the",
                value: interval.day.toDouble(),
                min: 1,
                max: 31,
                decimals: 0,
                width: 52,
                onChanged: (v) => keep(source.copyWith(
                    interval: interval.copyWith(day: v.round()))),
                onCommit: commit,
              ),
            if (interval.unit.hasWeekday)
              CanvasDropdown<int>(
                label: "On",
                value: interval.weekday,
                width: 112,
                options: const [
                  (DateTime.monday, "Monday"),
                  (DateTime.tuesday, "Tuesday"),
                  (DateTime.wednesday, "Wednesday"),
                  (DateTime.thursday, "Thursday"),
                  (DateTime.friday, "Friday"),
                  (DateTime.saturday, "Saturday"),
                  (DateTime.sunday, "Sunday"),
                ],
                onChanged: (v) => keep(
                    source.copyWith(interval: interval.copyWith(weekday: v))),
              ),
            // Sum or not: daily transactions add up; block times do not.
            CanvasDropdown<IntervalPick>(
              label: "Each one is",
              value: interval.how,
              width: 168,
              options: [for (var p in IntervalPick.values) (p, p.label)],
              onChanged: (p) =>
                  keep(source.copyWith(interval: interval.copyWith(how: p))),
            ),
            CanvasHint("${_intervalWords(interval)}. "
                "${interval.how.combines ? "Every row in the period goes "
                    "into it — added up suits a count, like transactions in a "
                    "day; averaged suits a rate or a level, like the time "
                    "between blocks or a price, where adding them up would "
                    "mean nothing." : "The row nearest each date is the "
                    "reading — a real one, not an average."} "
                "Nothing is drawn where the data has a gap."),
          ] else
            const CanvasHint(
                "Every point draws them all, thinned to Most points below if "
                "there are more of them than a canvas can show."),
        ],
        if (!interval.on)
          CanvasNumberField(
            label: "Most points",
            value: source.most.toDouble(),
            min: 0,
            max: 2000,
            decimals: 0,
            width: 66,
            onChanged: (v) => keep(source.copyWith(most: v.round())),
            onCommit: commit,
          ),
        if (!interval.on)
          const CanvasHint(
              "A daily series going back years is thousands of points, and a "
              "canvas is a few inches wide: drawn in full it is a grey smear. "
              "Most points keeps that many, evenly spread, ending on the "
              "latest — they are real readings, not an average. Zero draws "
              "every one."),
      ]),
    ];
  }

  /// _bindSeries points series [index] at [column], adding it if missing;
  /// see [bindSeries].
  void _bindSeries(int index, int column, List<String> fields) {
    begin();
    bindSeries(controller, element, write, index, column, fields);
    commit();
  }

  /// _writeSeriesStyle writes or reverts a series' figure style; null goes
  /// through writtenLikeChart, as plain copyWith keeps a null's old value.
  void _writeSeriesStyle(int index, NumberStyle? style) {
    if (index >= element.data.series.length) return;
    var out = [...element.data.series];
    out[index] = out[index].copyWith(
        numbers: style == null ? null : element.numbers.copyWith(style: style),
        writtenLikeChart: style == null);
    begin();
    write(element.copyWith(
        data: ChartData(categories: element.data.categories, series: out)));
    commit();
  }

  /// _nextFree is an undrawn column for a new series, else the last.
  int _nextFree(int axis, List<int> drawn, List<SourceColumn> columns) {
    for (var c = 0; c < columns.length; c++) {
      if (c != axis && !drawn.contains(c)) return c;
    }
    return columns.isEmpty ? 0 : columns.length - 1;
  }

  /// _keep changes how many of the rows the source keeps, the sheet kept
  /// again from [lastAll] at once where there is a last refresh, else on
  /// the next.
  void _keep(DataSource next, FetchedRows? lastAll) {
    var id = sheetId;
    if (id == null) return;
    begin();
    if (lastAll == null) {
      putSource(next);
    } else {
      controller.receiveSheet(id, next.kept(lastAll.rows, lastAll.raw), next);
    }
    commit();
  }
}

String _summary(DataSource source) {
  if (!source.on) return "Typed in";
  var preset = presetById(source.preset);
  var name = preset?.label ?? source.kind.label;
  if (source.fetchedAt == null) return name;
  return "$name · ${DateFormat("d MMM, HH:mm").format(source.fetchedAt!.toLocal())}";
}

class _DataSourcePanel extends StatefulWidget {
  final _Target target;

  const _DataSourcePanel({
    required this.target,
    super.key,
  });

  @override
  State<_DataSourcePanel> createState() => _DataSourcePanelState();
}

class _DataSourcePanelState extends State<_DataSourcePanel> {
  /// _last is the sheet's last refresh this sitting, not saved.
  FetchedRows? get _last => target.controller.lastFetched[target.sheetId];

  /// _hasKey is whether a key is saved for this host; it is never shown.
  bool _hasKey = false;
  String _forHost = "";

  _Target get target => widget.target;
  DataSource get source => target.source;

  @override
  void initState() {
    super.initState();
    _checkKey();
  }

  @override
  void didUpdateWidget(_DataSourcePanel old) {
    super.didUpdateWidget(old);
    if (source.host != _forHost) _checkKey();
  }

  Future<void> _checkKey() async {
    var host = source.host;
    var has = await CanvasApiKeys.has(host);
    if (mounted) {
      setState(() {
        _hasKey = has;
        _forHost = host;
      });
    }
  }

  void _set(DataSource next) => target.setSource(next);

  Future<void> _pickFile() async {
    var chosen = await FilePicker.platform.pickFiles(
      dialogTitle: "Choose a JSON file",
      type: FileType.custom,
      allowedExtensions: const ["json", "txt"],
    );
    var path = chosen?.files.firstOrNull?.path;
    if (path == null) return;
    await dataFiles.allow(path);
    _set(source.copyWith(kind: DataKind.file, path: path));
  }

  @override
  Widget build(BuildContext context) {
    var preset = presetById(source.preset);
    var allowed = context.watch<CanvasPreferences>().allowFetching;

    // Its own flat section, the refresh on its heading.
    var flat = CanvasCards.on(context);
    var where = boxed(
      context,
      CanvasExpander(
        label: target.label,
        remember: target.remember,
        flat: flat,
        trailing: _summary(source),
        // On the heading: one press refreshes, and shows the last update.
        // Unkeyed: the section holding this panel has the keyed one.
        action: SheetRefreshButton(
            controller: target.controller,
            sheetId: target.sheetId ?? "",
            noun: target.noun),
        children: [
          ..._sourceControls(context, preset, allowed),
        ],
      ),
    );

    // The mapping is its own sections, hidden while numbers are typed.
    if (source.kind == DataKind.typed && source.columns.isEmpty) {
      return where;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        where,
        boxed(
          context,
          CanvasExpander(
            label: "Columns",
            remember: "${target.remember}Columns",
            trailing: "${source.columns.length}",
            children: _columnControls(preset),
          ),
        ),
      ],
    );
  }

  /// _fieldNames is the refresh's fields plus the preset's.
  List<String> _fieldNames(DataPreset? preset) => <String>{
        ...?preset?.fields,
        ...?_last?.fields,
      }.toList()
        ..sort();

  /// _sourceControls is the preset, address or file, and key.
  List<Widget> _sourceControls(
      BuildContext context, DataPreset? preset, bool allowed) {
    return [
      CanvasControlGroup(label: "Source", children: [
        CanvasDropdown<String>(
          label: "Preset",
          value: source.preset,
          width: 168,
          options: [
            ("", "None — set it up myself"),
            for (var p in presetsFor(chart: target.chart)) (p.id, p.label),
          ],
          onChanged: (id) {
            var chosen = presetById(id);
            if (chosen == null) {
              _set(source.copyWith(preset: ""));
              return;
            }
            target.choosePreset(chosen, chosen.choices.first.$1);
          },
        ),
        if (preset != null)
          CanvasDropdown<String>(
            label: preset.choiceLabel,
            value: source.fromRows && preset.choiceFromRows
                ? _fromRows
                : _choiceOf(preset, source),
            width: 168,
            options: [
              ...preset.choices,
              // Whatever the element has rows for, beside the presets' sets.
              if (preset.choiceFromRows)
                (
                  _fromRows,
                  "Choose ${preset.choiceLabel.toLowerCase()} "
                      "for the ${target.noun}"
                ),
            ],
            // Through the preset, as the choice sets the mapping too.
            onChanged: (code) {
              if (code == _fromRows) {
                // The address waits for a refresh, or it goes stale.
                _set(source.copyWith(fromRows: true));
                return;
              }
              // One write, not two: see _Target.choosePreset.
              target.choosePreset(preset, code, fromRows: false);
            },
          ),
        // With this off, renaming a row does not change what is fetched.
        if (preset != null && !source.fromRows && preset.choiceFromRows)
          CanvasHint(
              "The ${preset.choiceLabel.toLowerCase()} above are fixed lists: "
              "a refresh asks for those, whatever the ${target.noun} says. To "
              "choose your own, pick “Whatever is in the ${target.noun}” — "
              "then the rows decide, and renaming one changes what is asked "
              "for."),
        // Ask the source what it has: the built-in list is short and
        // sometimes wrong (Firo is "zcoin"). Kept for next time.
        if (preset != null && preset.namesAddress.isNotEmpty && source.fromRows)
          _LookUpNames(preset: preset, noun: preset.choiceLabel.toLowerCase()),
        if (preset != null && source.fromRows && preset.choiceFromRows)
          CanvasHint(
              "The ${target.noun} says what to ask for: one ${preset.choiceLabel.toLowerCase().replaceAll(RegExp(r"s\$"), "")} per row, read from the "
              "first column. Add a row and refresh to add one, delete a row "
              "to drop it. Names are matched loosely — “Bitcoin Cash” finds "
              "bitcoin-cash — and anything that cannot be found is named "
              "rather than quietly left out."),
        CanvasDropdown<DataKind>(
          label: "From",
          value: source.kind,
          width: 128,
          options: [for (var k in DataKind.values) (k, k.label)],
          onChanged: (k) => _set(source.copyWith(kind: k)),
        ),
      ]),
      if (preset != null) CanvasHint(preset.note),

      // What this element does with arriving rows; empty for a table.
      ...target.extras(_last, _fieldNames(preset)),

      if (source.kind == DataKind.file)
        CanvasControlGroup(label: "File", children: [
          CanvasTextField(
            label: "Path",
            value: source.path,
            width: 240,
            onChanged: (v) => target.typeSource(source.copyWith(path: v)),
            onCommit: target.commit,
          ),
          CanvasIconButton(
            icon: Icons.folder_open_outlined,
            tooltip: "Choose a file",
            onPressed: _pickFile,
          ),
          const CanvasHint(
              "Whatever collects the data — a browser, curl, something "
              "on a schedule — writes JSON here, and Refresh reads it. No "
              "connection is made by this app."),
        ]),

      if (source.kind == DataKind.url) ...[
        CanvasControlGroup(label: "Address", children: [
          CanvasTextField(
            label: "URL",
            value: source.path,
            width: 240,
            onChanged: (v) => target.typeSource(source.copyWith(path: v)),
            onCommit: target.commit,
          ),
        ]),
        // The group's caption says whether there is a key.
        CanvasControlGroup(label: _hasKey ? "Key active" : "Key", children: [
          _KeyField(host: source.host, saved: _hasKey, onSaved: _checkKey),
          CanvasHint(_hasKey
              ? "A key is saved for ${source.host}. It is kept on this "
                  "machine and never written into the canvas, so a canvas you "
                  "send carries the ${target.noun} and not your key."
              : "Kept on this machine, never written into the canvas."),
        ]),
        if (!allowed)
          const CanvasHint("Fetching is switched off. Turn on "
              "\"${CanvasPreferences.allowFetchingLabel}\" in Settings > "
              "Plugins > Canvas. It is off to begin with because a fetch "
              "from here does not go through the proxy in Settings."),
      ],
    ];
  }

  /// _columnControls is the mapping: which field in which column.
  List<Widget> _columnControls(DataPreset? preset) {
    var fields = _fieldNames(preset);
    return [
      CanvasControlGroup(label: "Rows", children: [
        CanvasTextField(
          label: "Path to the list",
          value: source.rowsPath,
          width: 200,
          onChanged: (v) => target.typeSource(source.copyWith(rowsPath: v)),
          onCommit: target.commit,
        ),
        const CanvasHint("A dotted route into the JSON — \"standings.0.table\" "
            "means the table of the first standings. Leave it empty when "
            "the document is itself a list."),
      ]),
      for (var i = 0; i < source.columns.length; i++)
        _oneColumn(i, source.columns[i], fields, preset),
      CanvasControlGroup(label: "Add", hideCaption: true, children: [
        CanvasIconButton(
          icon: Icons.add,
          tooltip: "Add a column to the mapping",
          onPressed: () => _set(source
              .copyWith(columns: [...source.columns, const SourceColumn()])),
        ),
        // A custom field is a column with a recipe, added here.
        CanvasIconButton(
          icon: Icons.functions,
          tooltip: "Add a column built from other fields",
          onPressed: () => _set(source.copyWith(columns: [
            ...source.columns,
            SourceColumn(
                header: "New field",
                template: "{${fields.isEmpty ? "" : fields.first}}"),
          ])),
        ),
      ]),
      if (target.picturesMatter)
        CanvasControlGroup(label: "Keeping your own", children: [
          CanvasDropdown<int>(
            label: "Rows are matched by",
            value: source.matchColumn,
            width: 168,
            options: [
              (-1, "Their position"),
              for (var c = 0; c < source.columns.length; c++)
                (c, _columnName(c)),
            ],
            onChanged: (v) => _set(source.copyWith(matchColumn: v)),
          ),
          const CanvasHint(
              "\"Keep mine\" leaves a column exactly as you filled it in "
              "— club badges you chose yourself, a note against each row — "
              "while everything else is replaced. Match the rows by the "
              "team's name rather than by their position, or a club that "
              "climbs two places will inherit somebody else's badge."),
        ]),
    ];
  }

  /// _columnName is what a column is called in a list of them.
  String _columnName(int i) {
    if (i < 0 || i >= source.columns.length) return "Column ${i + 1}";
    var header = source.columns[i].header.trim();
    return header.isEmpty ? "Column ${i + 1}" : header;
  }

  /// _oneColumn is a column as an opening line (a league table has a dozen
  /// of six settings each), remembered by name so it stays open when moved.
  Widget _oneColumn(
      int i, SourceColumn column, List<String> fields, DataPreset? preset) {
    // "builds": the cell is a recipe, with no field to choose. "custom": it
    // is laid out as one, including a preset-filled column (the form guide).
    var builds = column.template.isNotEmpty;
    var custom = _isCustom(column, preset);
    return CanvasExpander(
      label: _columnName(i),
      remember: "${target.remember}Col:"
          "${column.header.isEmpty ? "$i" : column.header}",
      trailing:
          custom ? column.template : (column.path.isEmpty ? "—" : column.path),
      children: [
        CanvasControlGroup(label: "Field", hideCaption: true, children: [
          CanvasTextField(
            label: "Header",
            value: column.header,
            width: 110,
            onChanged: (v) => _setColumn(i, column.copyWith(header: v)),
            onCommit: target.commit,
          ),
          // A path list keeping the column's setting even if no longer sent.
          if (fields.isNotEmpty && !builds)
            CanvasDropdown<String>(
              label: "Field",
              value: column.path,
              width: 150,
              options: [
                if (!fields.contains(column.path))
                  (
                    column.path,
                    column.path.isEmpty
                        ? "—"
                        : "${column.path} (not in the data)"
                  ),
                for (var field in fields) (field, field),
              ],
              onChanged: (v) => _setColumn(i, column.copyWith(path: v)),
            )
          else if (!builds)
            // Before a refresh there is nothing to list: type the path.
            CanvasTextField(
              label: "Path",
              value: column.path,
              width: 130,
              onChanged: (v) => _setColumn(i, column.copyWith(path: v)),
              onCommit: target.commit,
            ),
          // A recipe makes it custom, starting as its field ("{points}").
          CanvasToggle(
            label: "Built from fields",
            value: builds,
            onChanged: (v) => _setColumn(
                i,
                column.copyWith(
                    template: v
                        ? "{${column.path.isEmpty && fields.isNotEmpty ? fields.first : column.path}}"
                        : "")),
          ),
        ]),

        // What a built column is built from.
        if (custom)
          CanvasControlGroup(label: "Built from", children: [
            CanvasTextField(
              label: "",
              value: column.template,
              width: 190,
              onChanged: (v) => _setColumn(i, column.copyWith(template: v)),
              onCommit: target.commit,
            ),
            CanvasNumberField(
              label: "Slots",
              value: column.spread.toDouble(),
              min: 0,
              max: 20,
              decimals: 0,
              width: 56,
              onChanged: (v) =>
                  _setColumn(i, column.copyWith(spread: v.round())),
              onCommit: target.commit,
            ),
            CanvasTextField(
              label: "Divider",
              value: column.divider,
              width: 56,
              onChanged: (v) => _setColumn(i, column.copyWith(divider: v)),
              onCommit: target.commit,
            ),
            CanvasHint(
                "Put a field's name in braces and it is replaced by what is "
                "there — \"{team.tla} ({points})\" gives \"MCI (6)\". Slots "
                "lays a comma-separated value out across that many places, "
                "padded on the left so the newest is always in the same one."
                "${fields.isEmpty ? "" : " Fields: ${fields.join(", ")}."}"),
          ]),

        // Conversions from atoms or epoch seconds, beside the field.
        CanvasControlGroup(label: "As it arrives", children: [
          CanvasNumberField(
            label: "Divide by",
            value: column.divide,
            min: 1,
            max: 1e12,
            decimals: 0,
            width: 84,
            onChanged: (v) =>
                _setColumn(i, column.copyWith(divide: v <= 0 ? 1 : v)),
            onCommit: target.commit,
          ),
          CanvasTextField(
            label: "As a date",
            value: column.date,
            hint: "MMM yy",
            width: 84,
            onChanged: (v) => _setColumn(i, column.copyWith(date: v)),
            onCommit: target.commit,
          ),
          if (target.picturesMatter) ...[
            CanvasToggle(
              label: "A picture",
              value: column.picture,
              onChanged: (v) => _setColumn(i, column.copyWith(picture: v)),
            ),
            CanvasToggle(
              label: "Keep mine",
              value: column.keep,
              onChanged: (v) => _setColumn(i, column.copyWith(keep: v)),
            ),
          ],
          const CanvasHint(
              "Divide by brings a number into the units the chart is drawn in "
              "— a chain counts money in hundred-millionths. As a date reads "
              "the value as a time and writes it out in that format."),
        ]),

        // Column order is table order, so a column can be moved here.
        CanvasControlGroup(label: "This column", children: [
          CanvasIconButton(
            icon: Icons.west,
            tooltip: "Move this column earlier",
            onPressed: i > 0 ? () => target.moveColumn(i, i - 1) : null,
          ),
          CanvasIconButton(
            icon: Icons.east,
            tooltip: "Move this column later",
            onPressed: i < source.columns.length - 1
                ? () => target.moveColumn(i, i + 1)
                : null,
          ),
          CanvasIconButton(
            icon: Icons.delete_outline,
            tooltip: "Remove this column from the mapping",
            onPressed: () => target.removeColumn(i),
          ),
        ]),
      ],
    );
  }

  void _setColumn(int index, SourceColumn column) => _set(source.copyWith(
        columns: [
          for (var i = 0; i < source.columns.length; i++)
            i == index ? column : source.columns[i],
        ],
      ));
}

/// _axisLabel says which axis the categories run along: the bottom for
/// most, the side for horizontal bars, round the middle for a pie.
String _axisLabel(ChartType type) => switch (type) {
      ChartType.horizontalBar => "Along the y axis",
      ChartType.radar => "One per spoke",
      ChartType.pie ||
      ChartType.donut ||
      ChartType.radialBar =>
        "One per slice",
      ChartType.waffle => "One per colour",
      _ => "Along the x axis",
    };

/// _unitWords is an interval's unit as a word: "year", "2 years".
String _unitWords(IntervalUnit unit, int many) {
  var word = switch (unit) {
    IntervalUnit.none => "point",
    IntervalUnit.day => "day",
    IntervalUnit.week => "week",
    IntervalUnit.month => "month",
    IntervalUnit.quarter => "quarter",
    IntervalUnit.year => "year",
  };
  return many == 1 ? word : "${word}s";
}

/// _ordinal is a day of the month as said: 1st, 2nd, 7th.
String _ordinal(int day) {
  if (day >= 11 && day <= 13) return "${day}th";
  return switch (day % 10) {
    1 => "${day}st",
    2 => "${day}nd",
    3 => "${day}rd",
    _ => "${day}th",
  };
}

/// _intervalWords says an interval in words: "One reading a year, on 7
/// February" rather than "unit: year, month: 2, day: 7".
String _intervalWords(SourceInterval interval) {
  var how = interval.every == 1
      ? "a ${_unitWords(interval.unit, 1)}"
      : "every ${interval.every} ${_unitWords(interval.unit, interval.every)}";
  var on = switch (interval.unit) {
    IntervalUnit.year =>
      ", on ${interval.day} ${monthNames[interval.month - 1]}",
    IntervalUnit.month ||
    IntervalUnit.quarter =>
      ", on the ${_ordinal(interval.day)}",
    IntervalUnit.week => ", on a ${dayNames[interval.weekday - 1]}",
    _ => "",
  };
  return "One reading $how$on";
}

/// rowsMissingFrom is what was asked for by name and did not come back,
/// matched on the loose key ("Bitcoin Cash" as bitcoin-cash). The message
/// names them, and the refresh keeps their rows.
List<String> rowsMissingFrom(
    List<String> wanted, List<List<String>> rows, int matchColumn,
    {String Function(String)? idOf}) {
  if (wanted.isEmpty) return const [];
  var at = matchColumn < 0 ? 0 : matchColumn;
  var key = idOf ?? asRowKey;
  var came = <String>{
    for (var row in rows)
      if (at < row.length) key(row[at]),
  };
  // Rows name the coin and the key is the id, nearly always one word; where
  // a source files it otherwise, this says so.
  return [
    for (var key in wanted)
      if (!came.contains(key)) key,
  ];
}

/// _fromRows is the "ask for the element's rows" choice; no real code.
const String _fromRows = "\u0000rows";

/// _choiceOf is which preset choice the current address is.
String _choiceOf(DataPreset preset, DataSource source) {
  for (var (code, _) in preset.choices) {
    if (source.path == preset.address(code)) return code;
  }
  return preset.choices.first.$1;
}

/// _KeyField takes and saves an API key, never showing one back. It keeps
/// its own text, as a CanvasTextField resets to its (empty) bound value on
/// rebuild; a button saves, so a half-pasted key is not half saved.
class _KeyField extends StatefulWidget {
  final String host;

  /// saved is whether a key exists for this host; it is never shown.
  final bool saved;

  final VoidCallback onSaved;

  const _KeyField(
      {required this.host, required this.saved, required this.onSaved});

  @override
  State<_KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<_KeyField> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await CanvasApiKeys.write(widget.host, _text.text);
    _text.clear();
    widget.onSaved();
  }

  /// _buttonRoom is the save button's width beside the field.
  static const double _buttonRoom = 40;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      // In the unbounded settings band the field takes a fixed width.
      builder: (context, constraints) {
        var room = constraints.maxWidth.isFinite
            ? constraints.maxWidth - _buttonRoom
            : 190.0;
        return Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: math.max(60, math.min(190, room)),
            height: controlHeight,
            child: TextField(
              controller: _text,
              obscureText: true,
              style: const TextStyle(fontSize: 12),
              decoration: InputDecoration(
                isDense: true,
                hintText: widget.saved ? "Replace it" : "Paste it here",
                hintStyle: const TextStyle(fontSize: 11),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _save(),
            ),
          ),
          CanvasIconButton(
            icon: Icons.save_outlined,
            tooltip: "Save this key on this machine",
            onPressed: _save,
          ),
        ]);
      },
    );
  }
}

/// _isCustom is whether a column builds its cell (template, spread, or
/// preset-filled path), so its layout settings are always listed.
bool _isCustom(SourceColumn column, DataPreset? preset) =>
    column.template.isNotEmpty ||
    column.spread > 0 ||
    (preset?.derived.contains(column.path) ?? false);

/// bindSeries draws series [index] of [chart] from its sheet's source
/// column [column], through [write]. Past the source's columns it is a new
/// field's column, added to the source and named after it; below zero is
/// typed, the series no longer drawn from the source.
void bindSeries(CanvasController c, ChartElement chart, SettingsWrite write,
    int index, int column, List<String> fields) {
  var link = chart.sheet;
  var sheet = link == null ? null : c.sheetById(link.sheet);
  if (link == null || sheet == null) return;
  var source = sheet.source;
  var at = column;
  if (at >= source.columns.length) {
    var spare = spareFields(source.columns, fields);
    var which = at - source.columns.length;
    if (which < 0 || which >= spare.length) return;
    var path = spare[which];
    at = source.columns.length;
    c.setSheetSource(
        sheet.id,
        source.copyWith(columns: [
          ...source.columns,
          SourceColumn(header: path, path: path)
        ]));
  }
  var p = at < 0 ? -1 : at - link.range.c0;
  var next = <int>[
    for (var (i, s) in link.series.indexed) i == index ? p : s,
    if (index >= link.series.length) p,
  ]..removeWhere((s) => s < 0);
  write((freshOf(c, chart) ?? chart)
      .copyWith(sheet: link.copyWith(series: next)));
}

/// spareFields are the refresh's paths with no column, in offer order, so
/// the list and "the third spare one" agree.
List<String> spareFields(List<SourceColumn> columns, List<String> fields) => [
      for (var field in fields)
        if (!columns.any((c) => c.path == field || c.template == field)) field,
    ];

/// _seriesPicker is one series and its source, for the chart's Data
/// settings; picking one of [fields] adds a column.
Widget _seriesPicker({
  required int index,
  required int column,
  required List<SourceColumn> columns,
  required List<String> fields,
  required void Function(int column) onChanged,
}) {
  var spare = spareFields(columns, fields);
  return CanvasDropdown<int>(
    key: ValueKey("chartSeriesColumn$index"),
    label: "Series ${index + 1}",
    // A field with no column is numbered past the mapping's end in list
    // order, so the value names both the field and its new column.
    value: column,
    // Narrow, so the row fits one line in a narrow sidebar.
    width: 94,
    options: [
      for (var (c, source) in columns.indexed)
        (c, source.header.isEmpty ? "Column ${c + 1}" : source.header),
      for (var (i, field) in spare.indexed) (columns.length + i, field),
    ],
    onChanged: onChanged,
  );
}

/// _LookUpNames asks a source for all it has, once, tracking the request.
class _LookUpNames extends StatefulWidget {
  final DataPreset preset;
  final String noun;

  const _LookUpNames({required this.preset, required this.noun});

  @override
  State<_LookUpNames> createState() => _LookUpNamesState();
}

class _LookUpNamesState extends State<_LookUpNames> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Whatever an earlier sitting fetched, so the list is there unasked.
    CanvasRowNames.load(widget.preset.id).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    var known = CanvasRowNames.known(widget.preset.id)?.length ?? 0;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      CanvasIconButton(
        key: const ValueKey("lookUpNames"),
        icon: _busy ? Icons.hourglass_empty : Icons.travel_explore_outlined,
        tooltip: known > 0
            ? "Look up the ${widget.noun} again — $known known"
            : "Look up every one of the ${widget.noun} this source has",
        onPressed: _busy ? null : _look,
      ),
      CanvasHint(known > 0
          ? "$known ${widget.noun} known, so typing one offers it and asks "
              "for it by the name the source files it under."
          : "Until this is pressed, typing a row offers a short built-in "
              "list. Pressing it asks the source for everything it has — one "
              "request, kept for next time — after which every name it knows "
              "is offered and spelled the way it files it."),
    ]);
  }

  Future<void> _look() async {
    var snackbar = SnackBarModel.of(context);
    var allowed = context.read<CanvasPreferences>().allowFetching;
    if (!allowed) {
      snackbar.error("Fetching is switched off. Turn it on in Settings > "
          "Plugins > Canvas.");
      return;
    }
    setState(() => _busy = true);
    try {
      var proxied = await networkIsProxied();
      if (proxied) {
        if (!mounted) return;
        snackbar.error("This app is set to reach the network through a "
            "proxy, which a fetch from the canvas cannot use.");
        return;
      }
      var found = await CanvasRowNames.fetch(widget.preset,
          (url) => fetchJsonAt(url, allowFetching: allowed, proxied: proxied));
      if (!mounted) return;
      if (found == null) {
        snackbar.error("The list of ${widget.noun} could not be read.");
        return;
      }
      snackbar.success("$found ${widget.noun} known.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// sheetColumnName is column [c]'s heading, or its letter.
String sheetColumnName(DataSheet sheet, SheetLink link, int c) {
  var heading = sheetShown(sheet, link.range.r0, link.range.c0 + c).trim();
  var letter = columnName(link.range.c0 + c);
  return heading.isEmpty ? "Column $letter" : "$heading ($letter)";
}
