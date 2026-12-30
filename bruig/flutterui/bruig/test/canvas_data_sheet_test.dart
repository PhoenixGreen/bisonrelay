import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_files.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/element_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/elements_panel.dart';

import 'support/canvas_app.dart';
import 'support/canvas_audio_fake.dart';

// canvas_data_sheet_test.dart is the Data element's sheets (the owner, 2026-11-15:
// Table and Chart made one Data element, its data in sheets): a table and a
// chart viewing one sheet stay in step whichever is changed, in every
// scene; old canvases' tables and charts get sheets of their own on
// opening, a chart that read a table viewing that table's sheet.

const league = [
  ["Club", "W", "D", "Pts"],
  ["Arsenal", "14", "4", "46"],
  ["Liverpool", "13", "5", "44"],
  ["Chelsea", "12", "4", "40"],
];

/// _range is all of [league]: what a table of it and a chart of it view.
const _range = CellRange(0, 0, 3, 3);

TableElement table(String id, {List<List<String>> rows = league}) =>
    TableElement(ElementBase(id: id, name: "League", width: 400, height: 200),
        rows: rows);

Widget _app(Widget child) => canvasApp(child);

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and when it is put right: skipped until then.
const _failingYet = <String, String>{};

void main() {
  // the owner, 2026-11-17: a league's position stays 1, 2, 3 while the clubs are
  // sorted by points (the old table Order's "Keep the numbering", for a
  // table showing a sheet).
  group("a numbered first column", () {
    const table = [
      ["Pos", "Club", "Pts"],
      ["1", "Arsenal", "10"],
      ["2", "Chelsea", "30"],
      ["3", "Spurs", "20"],
    ];
    var link = const SheetLink("s", CellRange(0, 0, 3, 2), sortBy: 2);
    // What [t] shows of [sheet] as a canvas holding both opens.
    TableElement shown(TableElement t, DataSheet sheet) =>
        dataRefreshed(CanvasDocument(sheets: [sheet]).addElement(t))
            .elementById("t") as TableElement;

    test("keeps its place while the rows move; saved", () {
      var sheet = const DataSheet(id: "s", cells: table);
      var t = TableElement(const ElementBase(id: "t"),
          sheet: link.copyWith(numbering: true));
      expect(shown(t, sheet).rows.skip(1).map((r) => "${r[0]} ${r[1]}"),
          ["1 Chelsea", "2 Spurs", "3 Arsenal"]);
      var plain = shown(t.copyWith(sheet: link), sheet);
      expect(plain.rows[1][0], "2", reason: "moving with its row");
      expect(
          SheetLink.fromJson(link.copyWith(numbering: true).toJson())!
              .numbering,
          isTrue);
      expect(link.toJson().containsKey("numbering"), isFalse);
    });

    test("a cell typed in it isn't written back over another row's place", () {
      var t = shown(
          TableElement(const ElementBase(id: "t"),
              sheet: link.copyWith(numbering: true)),
          const DataSheet(id: "s", cells: table));
      var c = CanvasController(
          const CanvasDocument(sheets: [DataSheet(id: "s", cells: table)])
              .addElement(t),
          audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      var now = c.document.elementById("t") as TableElement;
      expect(now.rows[1][1], "Chelsea");
      // Chelsea's points changed, in the table.
      var rows = [
        for (var r in now.rows) [...r]
      ];
      rows[1][2] = "31";
      c.replaceElement(now.copyWith(rows: rows));
      var sheet = c.document.sheets.single;
      expect(sheet.raw(2, 2), "31", reason: "Chelsea's row");
      expect([for (var r = 1; r <= 3; r++) sheet.raw(r, 0)], ["1", "2", "3"],
          reason: "the positions stay where they were in the sheet");
    });
  });

  group("sheets", () {
    test("ranges read and written as a spreadsheet does", () {
      expect(columnName(0), "A");
      expect(columnName(25), "Z");
      expect(columnName(26), "AA");
      expect(cellAt("B4"), (3, 1));
      expect(cellAt(r"$AA$10"), (9, 26));
      expect(CellRange.parse("c3:a1"), const CellRange(0, 0, 2, 2));
      expect(CellRange.parse("A1:H9")!.a1, "A1:H9");
      expect(CellRange.parse("nope"), isNull);
    });

    test("a block written grows the sheet, clears what it left, and keeps", () {
      var s = const DataSheet(id: "s", cells: [
        ["a", "b", "c"],
        ["1", "2", "3"],
      ]);
      var t = s.withBlock(
          0,
          0,
          [
            ["x"]
          ],
          clear: const CellRange(0, 0, 1, 2));
      expect(
          t.cells,
          [
            ["x"]
          ],
          reason: "the rest of the old range emptied, empty ends trimmed");
      var u = s.withCell(3, 4, "far");
      expect(u.rowCount, 4);
      expect(u.raw(3, 4), "far");
      expect(u.raw(2, 0), "");
      var back = DataSheet.fromJson(u.toJson())!;
      expect(back.cells, u.cells);
      expect(back.name, u.name);
    });
  });

  group("old canvases", () {
    test("a table gets a sheet, and a chart of its own gets one, its gaps kept",
        () {
      var doc = CanvasDocument(elements: [
        table("t1"),
        ChartElement(const ElementBase(id: "c2", name: "Price"),
            xAxisLabel: "Month",
            data: const ChartData(categories: [
              "Jan",
              "Feb",
              "Mar"
            ], series: [
              ChartSeries(
                  name: "USD",
                  color: Color(0xFF4C8DF6),
                  values: [14.2, double.nan, 17])
            ])),
      ]);
      var opened = CanvasDocument.fromJson(doc.toJson());
      expect(opened.sheets, hasLength(2));
      var t = opened.elementById("t1") as TableElement;
      var c2 = opened.elementById("c2") as ChartElement;
      expect(t.sheet!.range, const CellRange(0, 0, 3, 3));
      expect(t.rows, league, reason: "nothing it shows changed");
      var s2 = opened.sheets.firstWhere((s) => s.id == c2.sheet!.sheet);
      expect(s2.name, "Price");
      expect(s2.cells.first, ["Month", "USD"]);
      expect(c2.data.series.single.values[1].isNaN, isTrue,
          reason: "a gap stays a gap");
      expect(c2.data.series.single.values[0], 14.2);
      // Opened again: nothing more to do.
      var again = CanvasDocument.fromJson(opened.toJson());
      expect(again.sheets, hasLength(2));
      expect(identical(dataAdopted(again), again), isTrue);
    });
  });

  group("kept in step", () {
    late CanvasController c;
    setUp(() {
      c = CanvasController(
          CanvasDocument.fromJson(CanvasDocument(sheets: [
            const DataSheet(id: "league", cells: league),
          ], elements: [
            table("t1").copyWith(sheet: const SheetLink("league", _range)),
            ChartElement(const ElementBase(id: "c1"),
                sheet: const SheetLink("league", _range, series: [3])),
          ]).toJson()),
          audioEngine: FakeEngine({}));
    });
    tearDown(() => c.dispose());
    TableElement t() => c.document.elementById("t1") as TableElement;
    ChartElement ch() => c.document.elementById("c1") as ChartElement;

    test("a cell typed in the table changes the chart, in one undo step", () {
      var rows = [
        for (var r in t().rows) [...r]
      ];
      rows[1][3] = "50";
      c.replaceElement(t().copyWith(rows: rows));
      expect(c.document.sheets.single.raw(1, 3), "50");
      expect(ch().data.series.single.values.first, 50,
          reason: "the owner: typing in the table didn't change the chart");
      c.undo();
      expect(c.document.sheets.single.raw(1, 3), "46");
      expect(ch().data.series.single.values.first, 46);
    });

    test("the chart's own numbers changed: into the sheet, and the table", () {
      var s = ch().data.series.single;
      c.replaceElement(ch().copyWith(
          data: ch().data.copyWith(series: [
        s.copyWith(values: [46, 44, 41])
      ])));
      expect(t().rows[3][3], "41");
    });

    test("a row added to the table grows its range, and the chart's", () {
      c.replaceElement(t().copyWith(rows: [
        ...t().rows,
        ["Spurs", "8", "5", "29"]
      ]));
      expect(t().sheet!.range, const CellRange(0, 0, 4, 3));
      expect(c.document.sheets.single.raw(4, 0), "Spurs");
      // The chart views its own range; widened to it, it shows the row.
      c.replaceElement(
          ch().copyWith(sheet: ch().sheet!.copyWith(range: t().sheet!.range)));
      expect(ch().data.categories.last, "Spurs");
      expect(ch().data.series.single.values.last, 29);
    });

    test("a series added to the chart takes the next column of the sheet", () {
      c.replaceElement(ch().copyWith(
          data: ch().data.copyWith(series: [
        ...ch().data.series,
        const ChartSeries(
            name: "GD", color: Color(0xFF2ED6A1), values: [28, 25, 17]),
      ])));
      expect(ch().sheet!.series, [3, 4]);
      expect(c.document.sheets.single.raw(0, 4), "GD");
      expect(c.document.sheets.single.raw(2, 4), "25");
    });

    test("the sheet changed: every view of it, in every scene, follows", () {
      c.duplicateScene(0);
      expect(c.document.allScenes, hasLength(2));
      var sheet = c.document.sheets.single;
      c.apply(c.document.copyWith(sheets: [sheet.withCell(2, 3, "45")]));
      // Here (the copy, its own ids, viewing the same sheet)...
      var here = c.document.elements;
      expect(here.whereType<ChartElement>().single.data.series.single.values[1],
          45);
      expect(here.whereType<TableElement>().single.rows[2][3], "45");
      var other = c.document.allScenes.firstWhere(
          (s) => !identical(s, c.document.allScenes[c.document.at]));
      var copies = other.elements.whereType<ChartElement>();
      expect(copies.single.data.series.single.values[1], 45,
          reason: "the other scene's copy too");
    });

    test("a table added with no sheet is given one", () {
      c.addElement(table("t2", rows: const [
        ["A", "B"],
        ["1", "2"]
      ]));
      var t2 = c.document.elementById("t2") as TableElement;
      expect(t2.sheet, isNotNull);
      expect(c.document.sheets, hasLength(2));
      expect(c.document.sheets.last.cells, [
        ["A", "B"],
        ["1", "2"]
      ]);
    });
  });

  group("in its settings", () {
    Future<CanvasController> panel(WidgetTester tester) async {
      // At the owner's larger text size: View and Sheet share a row.
      setTestTextScale(tester, 1.25);
      setTestScreen(tester, const Size(600, 2400));
      var c =
          CanvasController(const CanvasDocument(), audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(Row(children: [
        SizedBox(width: 200, child: CanvasElementsPanel(controller: c)),
        Expanded(
          child: ListenableBuilder(
            listenable: c,
            builder: (context, _) => SingleChildScrollView(
              child: SizedBox(
                width: 340,
                child: CanvasControlScope(
                  maxWidth: 300,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: c.selected == null
                          ? const []
                          : elementSettings(context, c, c.selected!)),
                ),
              ),
            ),
          ),
        ),
      ])));
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets(
        "the Data chip puts down a table of a sheet; View makes it a chart of "
        "the same sheet, its columns of numbers drawn", (tester) async {
      var c = await panel(tester);
      expect(find.text("Chart"), findsNothing, reason: "one chip, not two");
      await tester.tap(find.text("Data"));
      await tester.pumpAndSettle();
      var t = c.document.elements.whereType<TableElement>().single;
      expect(t.sheet, isNotNull);
      expect(c.document.sheets.single.cells, t.rows);
      expect(find.byKey(const ValueKey("dataSheet")), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey("dataView-chart")));
      await tester.pumpAndSettle();
      var ch = c.document.elements.single as ChartElement;
      expect(ch.id, t.id, reason: "the same element, in its place");
      expect(ch.sheet!.sheet, t.sheet!.sheet);
      expect(ch.data.categories, ["First", "Second", "Third"]);
      expect([for (var s in ch.data.series) s.name], ["Value", "Change"]);
      // Its columns picked in its settings: Change taken off.
      if (find.byKey(const ValueKey("chartSheetLabels")).evaluate().isEmpty) {
        await tester.ensureVisible(find.text("Data source"));
        await tester.tap(find.text("Data source"));
        await tester.pumpAndSettle();
      }
      var change = find.byKey(const ValueKey("chartSheetSeries-2"));
      await tester.ensureVisible(change);
      await tester.tap(change);
      await tester.pumpAndSettle();
      ch = c.document.elements.single as ChartElement;
      expect([for (var s in ch.data.series) s.name], ["Value"]);
      // And back: a table again, the whole range.
      await tester.ensureVisible(find.byKey(const ValueKey("dataView-table")));
      await tester.tap(find.byKey(const ValueKey("dataView-table")));
      await tester.pumpAndSettle();
      var back = c.document.elements.single as TableElement;
      expect(back.rows, c.document.sheets.single.cells);
      c.undo();
      expect(c.document.elements.single, isA<ChartElement>());
    });
  });

  group("what a received or edited sheet can do", () {
    // The Data Studio sets 0 to 10 decimals; a received file may say any
    // number, and a sheet is worked out as the canvas opens.
    var name =
        "a cell format received with any number of decimals opens and shows";
    test(name, () {
      for (var decimals in [25, 1000000000]) {
        Map<String, dynamic> saved({bool viewed = false}) => {
              "sheets": [
                {
                  "id": "s",
                  "cells": [
                    ["1.5"]
                  ],
                  "formats": {
                    "A1": {"kind": "number", "decimals": decimals}
                  },
                }
              ],
              if (viewed)
                "elements": [
                  TableElement(const ElementBase(id: "t"),
                          sheet: const SheetLink("s", CellRange(0, 0, 0, 0)))
                      .toJson(),
                ],
            };
        var format =
            CanvasDocument.fromJson(saved()).sheets.single.formatAt(0, 0)!;
        expect(format.places, inInclusiveRange(0, 10), reason: "$decimals");
        var doc = CanvasDocument.fromJson(saved(viewed: true));
        var shown = (doc.elementById("t") as TableElement).rows[0][0];
        expect(shown.length, lessThan(16), reason: "$decimals");
      }
    }, skip: _failingYet[name]);

    test("a canvas read with more than 1,000 sheets keeps the first 1,000", () {
      var doc = CanvasDocument.fromJson({
        "sheets": [
          for (var i = 0; i < DataSheet.maxSheets + 5; i++)
            {
              "id": "s$i",
              "cells": [
                ["$i"]
              ]
            },
        ],
      });
      expect(doc.sheets, hasLength(DataSheet.maxSheets));
      expect(doc.sheets.last.id, "s${DataSheet.maxSheets - 1}");
      expect(doc.sheetsLeftOut, 5);
      expect(CanvasDocument.fromJson(doc.toJson()).sheetsLeftOut, 0);
    });

    test("a table opened in a canvas of 1,000 sheets keeps its own cells", () {
      var doc = dataAdopted(CanvasDocument(sheets: [
        for (var i = 0; i < DataSheet.maxSheets; i++)
          DataSheet(id: "s$i", cells: const [
            ["1"]
          ]),
      ], elements: [
        TableElement(const ElementBase(id: "t"), rows: league),
      ]));
      expect(doc.sheets, hasLength(DataSheet.maxSheets));
      var t = doc.elementById("t") as TableElement;
      expect(t.sheet, isNull);
      expect(t.rows, league);
    });

    test("sheets read into a canvas take only the room left in it", () {
      var c = CanvasController(
          CanvasDocument(sheets: [
            for (var i = 0; i < DataSheet.maxSheets - 1; i++)
              DataSheet(id: "s$i", cells: const [
                ["1"]
              ]),
          ]),
          audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      var ids = c.addReadSheets(const [
        ReadSheet("One", [
          ["1"]
        ]),
        ReadSheet("Two", [
          ["2"]
        ]),
      ]);
      expect(ids, hasLength(1));
      expect(c.document.sheets, hasLength(DataSheet.maxSheets));
      expect(c.addReadSheets(const [ReadSheet("Three", [])]), isEmpty);
    });

    name = "a sheet taken out goes with its views in the Cast, and stays out "
        "when opened again";
    test(name, () {
      var s = DataSheet(id: "s", name: "League", cells: league);
      var c = CanvasController(
          CanvasDocument(sheets: [
            s
          ], elements: [
            TableElement(const ElementBase(id: "t"),
                rows: league, sheet: SheetLink("s", s.used)),
          ], cast: [
            TableElement(const ElementBase(id: "member"),
                rows: league, sheet: SheetLink("s", s.used)),
          ]),
          audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      c.removeSheets({"s"});
      expect(viewsOf(c.document, "s"), isEmpty);
      var reopened = CanvasDocument.fromJson(
          jsonDecode(jsonEncode(c.document.toJson())) as Map<String, dynamic>);
      expect(reopened.sheets, isEmpty);
    }, skip: _failingYet[name]);

    name = "a row or a column put in before a bound cell: the shape goes on "
        "reading it";
    test(name, () {
      var s = DataSheet(id: "s", cells: const [
        ["", "10"],
        ["Before", "29"],
      ]);
      var drawing = VectorElement(const ElementBase(id: "v"), shapes: const [
        VectorShape(paths: [
          VectorPath([VectorNode(0, 0), VectorNode(100, 0)])
        ], bind: VectorBind(sheet: "s", cell: "B2", max: 100)),
      ]);
      var c = CanvasController(
          dataSynced(const CanvasDocument(),
              CanvasDocument(sheets: [s], elements: [drawing])),
          audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      double? value() => (c.document.elementById("v") as VectorElement)
          .shapes!
          .first
          .bind!
          .value;
      expect(value(), 29);
      c.insertSheetRows("s", 0);
      expect(value(), 29, reason: "a row put in above: the same cell");
      c.setSheetCells("s", 2, 1, [
        ["40"]
      ]);
      expect(value(), 40, reason: "the cell it moved to, changed");
      c.insertSheetColumns("s", 0);
      c.setSheetCells("s", 2, 2, [
        ["41"]
      ]);
      expect(value(), 41, reason: "a column put in before it");
    }, skip: _failingYet[name]);
  });

  // A connected sheet's columns are its source's, in order: a column put in
  // among them is one typed by hand, which a refresh leaves be, and one
  // taken out is fetched no more.
  test("a column put in or taken out of a connected sheet: a refresh follows",
      () {
    const source = DataSource(
        kind: DataKind.file,
        path: "/league.json",
        matchColumn: 1,
        columns: [
          SourceColumn(header: "Pos", path: "pos"),
          SourceColumn(header: "Club", path: "name"),
          SourceColumn(header: "Pts", path: "pts"),
        ]);
    List<List<String>> fetched(int pts) => rowsFromJson([
          {"pos": 1, "name": "Arsenal", "pts": pts}
        ], source);
    DataSheet refreshed(DataSheet s, int pts) => sheetFromSource(
        s,
        rowsFromJson([
          {"pos": 1, "name": "Arsenal", "pts": pts}
        ], s.source),
        s.source,
        keepHeads: true);
    var s = sheetFromSource(DataSheet(id: "s"), fetched(79), source);
    var doc = columnsInserted(CanvasDocument(sheets: [s]), "s", 2, 1);
    var typed = doc.sheets.single.withCell(1, 2, "Top");
    expect(refreshed(typed, 80).cells, [
      ["Pos", "Club", "", "Pts"],
      ["1", "Arsenal", "Top", "80"],
    ]);
    expect(typed.source.matchColumn, 1);
    doc = columnsDeleted(CanvasDocument(sheets: [typed]), "s", 0, 1);
    expect(doc.sheets.single.source.matchColumn, 0);
    expect(refreshed(doc.sheets.single, 81).cells, [
      ["Club", "", "Pts"],
      ["Arsenal", "Top", "81"],
    ]);
  });

  // A link's column fields name a column, or none. A file has always left
  // out a field set to none, and an older file may say none as -1: either
  // reads as none and is written again without it, so the saved form is
  // what it was; a column set reads and writes as itself.
  group("a link's column, or none", () {
    for (var (field, read) in <(String, int? Function(SheetLink))>[
      ("sortBy", (l) => l.sortBy),
      ("whereColumn", (l) => l.whereColumn),
      ("colourBy", (l) => l.colourBy),
      ("through", (l) => l.through),
      ("split", (l) => l.split),
      ("pointNames", (l) => l.pointNames),
    ]) {
      test(field, () {
        // whereColumn is kept only with words to meet.
        var where = field == "whereColumn" ? {"where": ">5"} : const {};
        var old = SheetLink.fromJson(
            {"id": "s", "range": "A1:D4", field: -1, ...where})!;
        expect(read(old), isNull, reason: "an older file's -1 is none");
        expect(old.toJson().containsKey(field), isFalse);
        var none = SheetLink.fromJson({"id": "s", "range": "A1:D4"})!;
        expect(read(none), isNull);
        var set = SheetLink.fromJson(
            {"id": "s", "range": "A1:D4", field: 2, ...where})!;
        expect(read(set), 2);
        expect(set.toJson()[field], 2);
        expect(SheetLink.fromJson(set.toJson()), set);
      });
    }
  });

  test("a column put in or taken out moves every column a link names", () {
    var doc = CanvasDocument(sheets: [
      DataSheet(id: "s", cells: const [
        ["A", "B", "C", "D"],
        ["1", "2", "x", "y"],
      ]),
    ], elements: [
      const ChartElement(ElementBase(id: "c"),
          sheet: SheetLink("s", CellRange(0, 0, 1, 3),
              labels: 0, series: [1], sortBy: 1, colourBy: 2, pointNames: 3)),
    ]);
    SheetLink link(CanvasDocument d) =>
        (d.elementById("c") as ChartElement).sheet!;
    var put = link(columnsInserted(doc, "s", 1, 1));
    expect(put.series, [2]);
    expect((put.sortBy, put.colourBy, put.pointNames), (2, 3, 4));
    var gone = link(columnsDeleted(doc, "s", 2, 1));
    expect((gone.sortBy, gone.colourBy, gone.pointNames), (1, null, 2));
  });

  // A colour rule colours its cells: wherever a column of them goes, so
  // does the rule, as its formats do.
  test("colour rules follow their column moved, put in or taken out", () {
    const bars = SheetRule(CellRange(1, 2, 3, 2), SheetRuleKind.bars);
    const scale = SheetRule(CellRange(1, 0, 3, 3), SheetRuleKind.scale);
    var doc = CanvasDocument(sheets: [
      DataSheet(id: "s", cells: [
        for (var r = 0; r < 4; r++) ["a$r", "b$r", "$r", "${r * 2}"]
      ], rules: const [
        bars,
        scale
      ], columnFormats: const {
        2: CellFormat(CellFormatKind.percent)
      }),
    ]);
    List<String> after(CanvasDocument d) => [
          for (var r in d.sheets.single.rules) r.range.a1,
          for (var c in d.sheets.single.columnFormats.keys) "$c",
        ];
    expect(after(columnMoved(doc, "s", 2, 0)), ["A2:A4", "A2:D4", "0"]);
    expect(after(columnMoved(doc, "s", 1, 3)), ["B2:B4", "A2:D4", "1"]);
    expect(after(columnsInserted(doc, "s", 1, 2)), ["E2:E4", "A2:F4", "4"]);
    expect(after(columnsDeleted(doc, "s", 2, 1)), ["A2:C4"]);
  });

  test("a sheet written or refreshed past its cells is held to them", () {
    var rows = [for (var i = 0; i < 2100; i++) List.filled(1000, "1")];
    int count(DataSheet s) => s.cells.fold(0, (n, r) => n + r.length);
    const s = DataSheet(id: "s");
    expect(
        count(s.withBlock(0, 0, rows)), lessThanOrEqualTo(DataSheet.maxCells));
    var source = DataSource(
        kind: DataKind.url,
        path: "https://x",
        columns: [for (var i = 0; i < 1000; i++) const SourceColumn()]);
    expect(count(sheetFromSource(s, rows, source)),
        lessThanOrEqualTo(DataSheet.maxCells));
  });
}
