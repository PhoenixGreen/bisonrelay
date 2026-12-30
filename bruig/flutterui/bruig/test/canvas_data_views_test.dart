import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/export/epub_layers.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_files.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/element_settings.dart';

import 'support/canvas_app.dart';
import 'support/canvas_audio_fake.dart';
import 'support/data_samples.dart';
import 'support/data_studio.dart';

// canvas_data_views_test.dart is each Data element's own view of its sheet
// (the owner's plan: "the table shows all 20 clubs, the chart the top 5") --
// sorted, filtered and cut to its top without changing the sheet, typing in
// it still reaching the right row -- and the sheet's colour rules (data
// bars, scales, highlights) as the tables showing it draw them.

const league = [
  ["Club", "W", "D", "Pts"],
  ["Chelsea", "12", "4", "40"],
  ["Arsenal", "14", "4", "46"],
  ["Spurs", "8", "5", "29"],
  ["Liverpool", "13", "5", "44"],
];

CanvasDocument docOf(
    {SheetLink? table, SheetLink? chart, List<SheetRule> rules = const []}) {
  var s = DataSheet(id: "s", name: "League", cells: league, rules: rules);
  return dataSynced(
      const CanvasDocument(),
      CanvasDocument(sheets: [
        s
      ], elements: [
        TableElement(const ElementBase(id: "t"),
            sheet: table ?? SheetLink("s", s.used)),
        ChartElement(const ElementBase(id: "c"),
            sheet: chart ?? SheetLink("s", s.used, series: [3])),
      ]));
}

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and when it is put right: skipped until then.
const _failingYet = <String, String>{};

void main() {
  group("a view's own rows", () {
    test("sorted, cut to its top, filtered: the sheet left as it is", () {
      var doc = docOf(
          table: const SheetLink("s", CellRange(0, 0, 4, 3), sortBy: 3, top: 3),
          chart: const SheetLink("s", CellRange(0, 0, 4, 3),
              series: [3], whereColumn: 1, where: ">12"));
      var t = doc.elementById("t") as TableElement;
      expect([for (var r in t.rows) r[0]],
          ["Club", "Arsenal", "Liverpool", "Chelsea"]);
      var ch = doc.elementById("c") as ChartElement;
      expect(ch.data.categories, ["Arsenal", "Liverpool"]);
      expect(doc.sheets.single.cells, league, reason: "the sheet unchanged");
      var smallest = viewRows(
          doc.sheets.single,
          const SheetLink("s", CellRange(0, 0, 4, 3),
              sortBy: 3, descending: false, top: 2));
      expect(smallest, [3, 1], reason: "Spurs, Chelsea");
    });

    test("typed into in its own order: into the sheet row it shows", () {
      var c = CanvasController(
          docOf(
              table: const SheetLink("s", CellRange(0, 0, 4, 3),
                  sortBy: 3, top: 3)),
          audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      var t = c.document.elementById("t") as TableElement;
      var rows = [
        for (var r in t.rows) [...r]
      ];
      rows[1][3] = "47"; // Arsenal, shown first
      c.replaceElement(t.copyWith(rows: rows));
      expect(c.document.sheets.single.raw(2, 3), "47",
          reason: "Arsenal's row in the sheet, not the sheet's first");
      expect(c.document.sheets.single.raw(1, 3), "40");
    });

    test("kept in the file, every field of it", () {
      var link = fullLink("s", const CellRange(0, 0, 4, 3));
      var json = jsonDecode(jsonEncode(link.toJson())) as Map<String, dynamic>;
      // Each field set away from its default writes a key of its own: the
      // sheet and range, and twenty more.
      expect(json, hasLength(22));
      var back = SheetLink.fromJson(json)!;
      expect(back, link);
      expect(back.hashCode, link.hashCode);
      // Each key left out reads as another view: equality misses no field.
      for (var key in json.keys.skip(2)) {
        var without = SheetLink.fromJson({...json}..remove(key))!;
        expect(without, isNot(link), reason: key);
      }
    });
  });

  group("colour rules", () {
    test("bars, scales and highlights, worked out from the range", () {
      var s = const DataSheet(id: "s", cells: league, rules: [
        SheetRule(CellRange(1, 3, 4, 3), SheetRuleKind.bars),
        SheetRule(CellRange(1, 1, 4, 1), SheetRuleKind.scale),
        SheetRule(CellRange(1, 2, 4, 2), SheetRuleKind.above),
        SheetRule(CellRange(1, 0, 4, 0), SheetRuleKind.equal, value: "Arsenal"),
      ]);
      expect(sheetLook(s, 2, 3)!.bar, 1, reason: "the largest, a full bar");
      expect(sheetLook(s, 3, 3)!.bar, closeTo(29 / 46, 1e-9));
      expect(sheetLook(s, 3, 1)!.fill,
          const SheetRule(CellRange(0, 0, 0, 0), SheetRuleKind.scale).low,
          reason: "the smallest W at the low end");
      expect(sheetLook(s, 3, 2)?.fill, isNotNull, reason: "5 is above 4.5");
      expect(sheetLook(s, 1, 2), isNull);
      expect(sheetLook(s, 2, 0)?.fill, isNotNull);
      expect(sheetLook(s, 0, 3), isNull, reason: "the heading is outside");
      var top = DataSheet(id: "s", cells: league, rules: const [
        SheetRule(CellRange(1, 3, 4, 3), SheetRuleKind.top, value: "2"),
      ]);
      expect([for (var r = 1; r <= 4; r++) sheetLook(top, r, 3) != null],
          [false, true, false, true]);
    });

    test("a table shows them, cell by cell; opened again, it still does", () {
      var doc = docOf(rules: const [
        SheetRule(CellRange(1, 3, 4, 3), SheetRuleKind.bars),
      ]);
      var t = doc.elementById("t") as TableElement;
      expect(t.sheetLookAt(2, 3)?.bar, 1);
      expect(t.sheetLookAt(0, 3), isNull);
      var opened = CanvasDocument.fromJson(doc.toJson());
      expect(
          (opened.elementById("t") as TableElement).sheetLookAt(2, 3)?.bar, 1,
          reason: "made again from the sheet's rules on opening");
      expect(opened.sheets.single.rules.single.kind, SheetRuleKind.bars);
    });

    test("they move with rows put in", () {
      var doc = docOf(rules: const [
        SheetRule(CellRange(1, 3, 4, 3), SheetRuleKind.bars),
      ]);
      var next = rowsInserted(doc, "s", 0, 2);
      expect(
          next.sheets.single.rules.single.range, const CellRange(3, 3, 6, 3));
    });
  });

  group("in the settings and the studio", () {
    Widget app(Widget child) => canvasApp(child);

    /// rowsShown is the table's settings, with its Rows shown.
    Future<CanvasController> rowsShown(WidgetTester tester) async {
      setTestTextScale(tester, 1.25);
      setTestScreen(tester, const Size(600, 3000));
      var c = CanvasController(docOf(), audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      c.selectOnly("t");
      await tester.pumpWidget(app(ListenableBuilder(
        listenable: c,
        builder: (context, _) => SingleChildScrollView(
          child: SizedBox(
            width: 340,
            child: CanvasControlScope(
              maxWidth: 300,
              child: Column(children: elementSettings(context, c, c.selected!)),
            ),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      return c;
    }

    Future<void> pick(WidgetTester tester, String key, String option) async {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    List<String> clubs(CanvasController c) => [
          for (var r in (c.document.elementById("t") as TableElement).rows) r[0]
        ];

    testWidgets("Rows shown: sorted by Pts, the top 3", (tester) async {
      var c = await rowsShown(tester);
      await pick(tester, "dataRowsSort", "Pts (D)");
      await pick(tester, "dataRowsTop", "The top 3");
      expect(clubs(c), ["Club", "Arsenal", "Liverpool", "Chelsea"]);
      expect(c.document.sheets.single.cells, league);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        "Rows shown: smallest first, ties by another column, positions kept, "
        "only the rows that match",
        semanticsEnabled: false, (tester) async {
      var c = await rowsShown(tester);
      SheetLink link() => (c.document.elementById("t") as TableElement).sheet!;
      await pick(tester, "dataRowsSort", "D (C)");
      await tester.tap(find.byKey(const ValueKey("dataRowsOrder-false")));
      await tester.pumpAndSettle();
      expect(link().descending, isFalse);
      // Chelsea and Arsenal draw 4 each: wins put them in order.
      await pick(tester, "dataRowsThen-0", "W (B)");
      expect(link().thenBy, [(column: 1, descending: true)]);
      expect(clubs(c), ["Club", "Arsenal", "Chelsea", "Liverpool", "Spurs"]);
      await tester.tap(find.byKey(const ValueKey("dataRowsThenOrder-0-false")));
      await tester.pumpAndSettle();
      expect(clubs(c), ["Club", "Chelsea", "Arsenal", "Spurs", "Liverpool"]);
      expect(find.byKey(const ValueKey("dataRowsThen-1")), findsOneWidget,
          reason: "a level more once one is chosen");
      var numbered = link().numbering;
      await pressKey(tester, "dataRowsNumbering");
      expect(link().numbering, !numbered);
      // On, the first column stays 1, 2, 3 as its rows move: of clubs, off.
      await pressKey(tester, "dataRowsNumbering");
      await pick(tester, "dataRowsWhere", "Club (A)");
      await tester.enterText(find.byKey(const ValueKey("dataRowsIs")), "Spurs");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(link().where, "Spurs");
      expect(clubs(c), ["Club", "Spurs"]);
      expect(c.document.sheets.single.cells, league,
          reason: "the sheet as it was");
    });

    testWidgets("the studio's colour rules: data bars on the selection",
        (tester) async {
      var c = CanvasController(docOf(), audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      await pumpDataStudio(tester, c, sheet: "s", view: "t", scale: 1);
      await tester.enterText(
          find.byKey(const ValueKey("dataStudioNameBox")), "D2:D5");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("dataStudioRules")));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Data bars").last);
      await tester.pumpAndSettle();
      expect(c.document.sheets.single.rules.single.range,
          const CellRange(1, 3, 4, 3));
      expect((c.document.elementById("t") as TableElement).sheetLookAt(2, 3),
          isNotNull);
      await tester.tap(find.byKey(const ValueKey("dataStudioRules")));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Clear colour rules here").last);
      await tester.pumpAndSettle();
      expect(c.document.sheets.single.rules, isEmpty);
    });
  });

  group("files and books", () {
    test("sheets read from a file: named apart, one change to undo", () {
      var c = CanvasController(docOf(), audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      var ids = c.addReadSheets(const [
        ReadSheet("League", [
          ["a"]
        ]),
        ReadSheet("Fixtures", [
          ["b"]
        ]),
      ]);
      expect(ids, hasLength(2));
      expect(c.document.sheets.map((s) => s.name),
          ["League", "League 2", "Fixtures"]);
      c.undo();
      expect(c.document.sheets, hasLength(1));
    });

    test("in a book: a sorted, cut, colour-ruled table is drawn as it shows",
        () async {
      var doc = CanvasDocument.fromJson(docOf(
          table: const SheetLink("s", CellRange(0, 0, 4, 3), sortBy: 3, top: 3),
          rules: const [
            SheetRule(CellRange(1, 3, 4, 3), SheetRuleKind.bars),
          ]).toJson());
      var t = doc.elementById("t") as TableElement;
      expect(t.rows.length, 4);
      expect(t.sheetLookAt(1, 3)?.bar, 1, reason: "Arsenal first, a full bar");
      // A page that doesn't move is one picture of it, drawn from this
      // element as it is here; built, it doesn't fail on it.
      var built =
          await buildEpubStage(doc, 0, pixels: 1, width: 1280, height: 720);
      if (built != null) {
        expect(built.stage.layers.any((l) => l.id == "t"), isTrue);
      }
    });
  });

  group("what a view can be asked for", () {
    var name = "sorted on a column holding an error: it goes last, either way";
    test(name, () {
      var s = DataSheet(id: "s", cells: const [
        ["Club", "Pts"],
        ["Arsenal", "3"],
        ["Chelsea", "=1/0"],
        ["Spurs", "1"],
        ["Hull", "2"],
      ]);
      for (var descending in [true, false]) {
        var doc = dataSynced(
            const CanvasDocument(),
            CanvasDocument(sheets: [
              s
            ], elements: [
              TableElement(const ElementBase(id: "t"),
                  sheet: SheetLink("s", s.used,
                      sortBy: 1, descending: descending)),
            ]));
        var rows = (doc.elementById("t") as TableElement).rows;
        expect(
            [for (var r in rows.skip(1)) r.first],
            descending
                ? ["Arsenal", "Hull", "Spurs", "Chelsea"]
                : ["Spurs", "Hull", "Arsenal", "Chelsea"],
            reason: descending ? "largest first" : "smallest first");
      }
    }, skip: _failingYet[name]);

    // A received canvas can name any range: the cells past the sheet's last
    // are empty, and nothing should be worked out for them.
    name = "a table and a chart of a range far past the sheet are made "
        "quickly, of the sheet's cells";
    test(name, () {
      var s = DataSheet(id: "s", name: "League", cells: league);
      var far = CellRange.parse("A1:XFD100000")!;
      for (var view in <CanvasElement>[
        TableElement(const ElementBase(id: "v"), sheet: SheetLink("s", far)),
        ChartElement(const ElementBase(id: "v"),
            sheet: SheetLink("s", far, series: const [3])),
      ]) {
        var w = Stopwatch()..start();
        var doc = dataSynced(const CanvasDocument(),
            CanvasDocument(sheets: [s], elements: [view]));
        w.stop();
        expect(w.elapsed, lessThan(const Duration(seconds: 1)),
            reason: view.kind.name);
        if (doc.elementById("v") case TableElement t) {
          expect(t.rows.first, league.first, reason: "the sheet's columns");
        }
      }
    }, skip: _failingYet[name]);

    // An average a rule colours by is the same for every cell it reaches.
    test("a large table under an above-average rule is coloured quickly", () {
      var cells = [
        ["Club", "Pts"],
        for (var i = 0; i < 20000; i++) ["Club $i", "${i % 97}"],
      ];
      var s = DataSheet(id: "s", cells: cells, rules: [
        SheetRule(CellRange.of(cells.length, 2), SheetRuleKind.above),
      ]);
      var w = Stopwatch()..start();
      var doc = dataSynced(
          const CanvasDocument(),
          CanvasDocument(sheets: [
            s
          ], elements: [
            TableElement(const ElementBase(id: "t"),
                sheet: SheetLink("s", s.used))
          ]));
      w.stop();
      expect(w.elapsed, lessThan(const Duration(milliseconds: 500)));
      var looks = (doc.elementById("t") as TableElement).sheetLooks;
      expect(looks[96 + 1][1]?.fill, isNotNull, reason: "96 is above average");
      expect(looks[1][1], isNull, reason: "0 is below");
    });
  });
}
