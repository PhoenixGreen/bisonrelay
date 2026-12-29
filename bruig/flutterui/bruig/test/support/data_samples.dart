import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/data_source_interval.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_reshape.dart';

// data_samples.dart is a canvas's data as it is after use: sheets using
// every field (formats of every kind, rules of every kind, a connected
// source, a sheet made from another by each reshape), and the elements that
// view them with every field of their link set, for tests that should hold
// of all the data a received file can carry.

/// fullLink is a view of [range] of sheet [sheet] with every field set away
/// from its default, so a field its saved form leaves out is noticed.
SheetLink fullLink(String sheet, CellRange range) => SheetLink(sheet, range,
    labels: 1,
    series: const [2, 3],
    sortBy: 2,
    descending: false,
    thenBy: const [
      (column: 1, descending: true),
      (column: 3, descending: false),
    ],
    top: 4,
    whereColumn: 2,
    where: ">1",
    group: Aggregate.total,
    bottom: true,
    places: "1-3, 5",
    gap: false,
    colourBy: 7,
    through: 6,
    at: "16 Aug",
    split: 7,
    numbering: true,
    others: true,
    bins: 4,
    pointNames: 0);

/// _league is a typed sheet's cells: words, numbers, formulas over a cell, a
/// range and another sheet, text kept as text, and TRUE.
const _league = [
  ["Club", "Pts", "Won", "Share", "Wages", "Crowd", "Date", "Form"],
  ["Arsenal", "46", "14", "0.31", "235.5", "60260", "45520", "W"],
  ["Chelsea", "40", "12", "0.27", "=B3*5", "40341", "45527", "D"],
  ["Spurs", "29", "8", "0.19", "200", "=SUM(F2:F3)", "45534", "L"],
  ["Liverpool", "44", "13", "0.23", "=Connected!B2", "61276", "45541", "W"],
  ["Total", "=SUM(B2:B5)", "=AVERAGE(C2:C5)", "'=text", "TRUE", "", "", ""],
];

/// _fullSheet is a typed sheet using every field: a cell format of every
/// kind with decimals (money with its sign, a date its pattern), column
/// formats, a colour rule of every kind, a spotlight, its grid's size and a
/// folder.
DataSheet _fullSheet() => DataSheet(
    id: "league",
    name: "League",
    cells: _league,
    formats: {
      for (var (i, kind) in CellFormatKind.values.indexed)
        cellName(1, i + 1): CellFormat(kind,
            decimals: i % 3 + 1, symbol: "€", date: "d mmm yyyy"),
    },
    columnFormats: const {
      3: CellFormat(CellFormatKind.percent, decimals: 1),
      4: CellFormat(CellFormatKind.money, decimals: 0, symbol: "£"),
      6: CellFormat(CellFormatKind.date, date: "yyyy-mm-dd"),
    },
    rules: [
      for (var (i, kind) in SheetRuleKind.values.indexed)
        SheetRule(CellRange(1, i % 3 + 1, 4, i % 3 + 1), kind,
            colour: Color(0xFF102030 + i * 0x111111),
            low: const Color(0xFF203040),
            high: const Color(0xFF405060),
            value: kind == SheetRuleKind.equal ? "Arsenal" : "${i + 2}"),
    ],
    spotlight: "Arsenal",
    spotlightColour: const Color(0xFF7A3CFF),
    gridRows: 60,
    gridColumns: 30,
    folder: "Football");

/// _fullSource is a source with every field set away from its default, and
/// columns that between them set every column field.
DataSource _fullSource() => DataSource(
      kind: DataKind.url,
      path: "https://example.org/league.json",
      rowsPath: "standings.0.table",
      columns: const [
        SourceColumn(header: "Club", path: "team.name", keep: true),
        SourceColumn(header: "Pts", path: "points", divide: 10),
        SourceColumn(
            header: "Form",
            path: "form",
            spread: 5,
            divider: "|",
            template: "{form} ({points})"),
        SourceColumn(header: "Crest", path: "team.crest", picture: true),
        SourceColumn(header: "Played", path: "date", date: "d MMM"),
      ],
      matchColumn: 0,
      shape: DataShape.columns,
      preset: "football-data",
      fetchedAt: DateTime.utc(2024, 8, 16, 12, 30),
      fromRows: true,
      most: 120,
      interval: const SourceInterval(
          unit: IntervalUnit.week,
          every: 2,
          month: 3,
          day: 9,
          weekday: DateTime.friday,
          how: IntervalPick.total),
    );

/// _madeSamples are, for each ReshapeKind, how a sheet is made from the
/// league with every field set (each kind saves only its own).
List<SheetMade> _madeSamples() => [
      for (var kind in ReshapeKind.values)
        SheetMade("league", kind,
            keep: const [0, 7],
            names: "Measure",
            valuesName: "Amount",
            rows: 7,
            columns: 0,
            value: 1,
            values: const [1, 2],
            by: 7,
            how: Aggregate.average,
            other: "connected",
            on: 0,
            otherOn: 0),
    ];

/// fullDataDocument is a canvas holding [_fullSheet], a sheet connected to
/// [_fullSource], a sheet made from the league by each reshape, a table and
/// a chart viewing the league through [fullLink], and a drawing with a
/// shape bound to one of its cells: its views in step, as after an edit.
CanvasDocument fullDataDocument() {
  var league = _fullSheet();
  var connected = DataSheet(
      id: "connected",
      name: "Connected",
      cells: const [
        ["Club", "Pts", "Form", "Crest", "Played"],
        ["Arsenal", "4.6", "W W D | W", "", "16 Aug"],
        ["Chelsea", "4", "D L W | D", "", "17 Aug"],
      ],
      source: _fullSource());
  var made = [
    for (var m in _madeSamples())
      DataSheet(
          id: "made-${m.kind.name}",
          name: "Made ${m.kind.name}",
          cells: reshaped(m, league, connected),
          made: m),
  ];
  return dataSynced(
      const CanvasDocument(),
      CanvasDocument(sheets: [
        league,
        connected,
        ...made
      ], elements: [
        ...dataSamples().map((s) => s.$2),
        _boundBar(),
      ]));
}

/// dataSamples are (name, element) pairs: a table and a chart viewing
/// [_fullSheet] with every field of their link set.
List<(String, CanvasElement)> dataSamples() {
  var range = _fullSheet().used;
  return [
    (
      "Table, viewing a sheet with every link field",
      TableElement(
          const ElementBase(id: "league-table", width: 480, height: 240),
          sheet: fullLink("league", range)),
    ),
    (
      "Chart, viewing a sheet with every link field",
      ChartElement(
          const ElementBase(id: "league-chart", width: 480, height: 300),
          type: ChartType.line,
          sheet: fullLink("league", range)),
    ),
  ];
}

/// _boundBar is a drawing whose one shape is bound to a cell of
/// [_fullSheet], its length the cell's number.
VectorElement _boundBar() =>
    VectorElement(const ElementBase(id: "league-bar", width: 200, height: 40),
        viewBox: const Rect.fromLTWH(0, 0, 200, 40),
        shapes: [
          VectorShape(
              paths: [
                VectorPath(const [
                  VectorNode(0, 0),
                  VectorNode(200, 0),
                  VectorNode(200, 40),
                  VectorNode(0, 40),
                ], closed: true),
              ],
              fill: const Color(0xFF2ED6A1),
              bind: const VectorBind(
                  sheet: "league",
                  cell: "B2",
                  max: 50,
                  vertical: true,
                  value: 46)),
        ]);
