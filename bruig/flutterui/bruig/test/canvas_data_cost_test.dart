import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart'
    show keptMadeForTest;
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_charts_design.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_editor_shell.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/canvas_app.dart';
import 'support/canvas_audio_fake.dart';
import 'support/canvas_sidebar_host.dart';
import 'support/data_studio.dart';

// canvas_data_cost_test.dart holds the Data Studio and the data panels to
// work sized by what is on the screen, not by the data: a canvas's sheet
// tabs and finder build the sheets in view, the Charts tab's frames draw
// its stage alone and read none of its columns again, the Table tab finds
// a part under the pointer by search, and a panel's cell editor holds a
// table's first rows. Counted where the code lets a test see the work
// (widgets built, answers worked out); timed, the fastest of three, where
// it does not, the budget three times what it takes now and far below
// what it took when every row was summed again for every part.

/// _sheets is [n] one-cell sheets, made directly rather than read, as the
/// reader keeps only the first DataSheet.maxSheets.
CanvasDocument _sheets(int n) => CanvasDocument(sheets: [
      for (var i = 0; i < n; i++)
        DataSheet(id: "s$i", name: "Sheet $i", cells: const [
          ["1"]
        ]),
    ]);

/// _built is how many widgets keyed starting [prefix] are built.
int _built(String prefix) => find
    .byWidgetPredicate((w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith(prefix))
    .evaluate()
    .length;

void main() {
  late CanvasController c;

  CanvasController open(CanvasDocument doc) {
    c = CanvasController(doc, audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    return c;
  }

  testWidgets(
      "the Studio's sheet tabs and finder build the sheets in view, not all "
      "10,000",
      semanticsEnabled: false, (tester) async {
    open(_sheets(10000));
    await pumpDataStudio(tester, c, scale: 1);
    expect(_built("dataStudioTab-s"), inInclusiveRange(1, 60));
    await tester.tap(find.byKey(const ValueKey("dataStudioSheets")));
    await tester.pump();
    expect(_built("dataStudioFound-"), inInclusiveRange(1, 30));
  });

  group("the Charts tab", () {
    /// dated is a chart through a sheet of [rows] dates, so it previews.
    CanvasDocument dated(int rows) => CanvasDocument(sheets: [
          DataSheet(id: "w", name: "Weeks", cells: [
            ["Week", "Club", "Pts"],
            for (var r = 0; r < rows; r++)
              [
                "2026-01-${(r % 28 + 1).toString().padLeft(2, "0")}",
                "C$r",
                "$r"
              ],
          ]),
        ], elements: [
          ChartElement(const ElementBase(id: "c", width: 500, height: 300),
              sheet: SheetLink("w", CellRange.of(rows + 1, 3),
                  labels: 1, series: const [2], through: 0)),
        ]);

    testWidgets("a frame of its preview builds its stage, not the tab",
        semanticsEnabled: false, (tester) async {
      open(CanvasDocument.fromJson(dated(40).toJson()));
      await pumpDataStudio(tester, c, view: "c", tab: "charts", scale: 1);
      await tester.tap(find.byKey(const ValueKey("chartsPreview")));
      await tester.pump(const Duration(milliseconds: 16));
      var rebuilt = 0;
      debugOnRebuildDirtyWidget = (_, __) => rebuilt++;
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      debugOnRebuildDirtyWidget = null;
      expect(find.text("Playing…"), findsOneWidget);
      // The stage's builder, its painter's box and the scrollbar it moves:
      // a handful a frame, where the tab built again is hundreds.
      expect(rebuilt, lessThanOrEqualTo(5 * 4));
      await tester.pumpAndSettle();
    });

    testWidgets("built again, it reads none of its columns again",
        semanticsEnabled: false, (tester) async {
      open(CanvasDocument.fromJson(dated(400).toJson()));
      await pumpDataStudio(tester, c, view: "c", tab: "charts", scale: 1);
      var made = keptMadeForTest;
      tester
          .state<ChartsDesignState>(find.byType(ChartsDesign))
          .setState(() {});
      await tester.pump();
      expect(keptMadeForTest - made, 0);
    });
  });

  testWidgets(
      "a pointer over the Table tab's stage finds the part under it by search",
      semanticsEnabled: false, (tester) async {
    const rows = 20000;
    var sheet = DataSheet(id: "l", name: "Long", cells: [
      ["Name"],
      for (var r = 0; r < rows; r++) ["N$r"],
    ]);
    open(CanvasDocument.fromJson(CanvasDocument(sheets: [
      sheet
    ], elements: [
      TableElement(const ElementBase(id: "t", width: 400, height: 600),
          sheet: SheetLink("l", CellRange.of(rows + 1, 1))),
    ]).toJson()));
    await pumpDataStudio(tester, c, view: "t", tab: "table", scale: 1);
    var stage = tester.getRect(find.byKey(const ValueKey("tableDesignStage")));
    var mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: stage.topLeft);
    var fastest = 1 << 30;
    for (var run = 0; run < 3; run++) {
      var watch = Stopwatch()..start();
      for (var i = 0; i < 20; i++) {
        await mouse.moveTo(Offset(stage.left + 10 + i * 15,
            stage.top + 40 + (i * 29 + run * 7) % (stage.height - 60)));
        await tester.pump();
      }
      if (watch.elapsedMilliseconds < fastest) {
        fastest = watch.elapsedMilliseconds;
      }
    }
    // About 850 ms now; 12.8 s when each part's place was a sum of the rows
    // before it and every row had a tab.
    debugPrint("20 moves over a $rows-row table's stage: $fastest ms");
    expect(fastest, lessThan(3000));
  });

  group("a panel's cell editor", () {
    setUp(forgetDataEditorsForTest);
    tearDown(forgetDataEditorsForTest);

    /// panel shows [e]'s settings with its cells in the grid, beside
    /// [sheets].
    Future<void> grid(WidgetTester tester, CanvasElement e,
        {List<DataSheet> sheets = const []}) async {
      open(CanvasDocument(sheets: sheets, elements: [e]));
      CanvasSection.openAll = true;
      addTearDown(() => CanvasSection.openAll = false);
      c.selectOnly(e.id);
      setTestScreen(tester, const Size(1400, 2400));
      await tester.pumpWidget(canvasApp(settingsSidebar(c)));
      await tester.pump();
      var toGrid = byTip(e is TableElement
          ? "Edit the cells in a grid"
          : "Edit the numbers in a table");
      // An earlier test in the same run may have left grid mode kept on
      // disk: then the editor opens on the grid already.
      if (toGrid.evaluate().isEmpty) return;
      await tester.ensureVisible(toGrid);
      await tester.tap(toGrid);
      await tester.pump();
    }

    var thousand = [
      [for (var col = 0; col < 8; col++) "Head $col"],
      for (var r = 0; r < 1000; r++)
        [for (var col = 0; col < 8; col++) "${r * 7 + col}"],
    ];

    testWidgets(
        "a 1,000-row table's grid builds the rows in view, the rest in the "
        "Data Studio",
        semanticsEnabled: false, (tester) async {
      await grid(
          tester,
          TableElement(const ElementBase(id: "t", width: 400, height: 260),
              rows: thousand));
      // Eight cells a row, for the rows its box shows, not 8,008.
      expect(find.byType(CanvasGridCell).evaluate().length, lessThan(8 * 60));
      expect(find.text("The first 200 of 1,001 rows."), findsOneWidget);
      var rest = find.byKey(const ValueKey("dataEditorRestOpen"));
      await tester.ensureVisible(rest);
      await tester.tap(rest);
      await tester.pump();
      expect(c.dataStudio.value, isNotNull);
      expect(c.dataStudioView, "t");
    });

    testWidgets(
        "in a canvas full of sheets, a table of none offers no way to the "
        "Data Studio, which has no room to make it one",
        semanticsEnabled: false, (tester) async {
      await grid(
          tester,
          TableElement(const ElementBase(id: "t", width: 400, height: 260),
              rows: thousand),
          sheets: [
            for (var i = 0; i < DataSheet.maxSheets; i++)
              DataSheet(id: "s$i", cells: const [
                ["1"]
              ]),
          ]);
      expect(find.text("The first 200 of 1,001 rows."), findsOneWidget);
      expect(find.byKey(const ValueKey("dataEditorRestOpen")), findsNothing);
    });

    testWidgets("typed as text, the rows held are replaced and the rest kept",
        semanticsEnabled: false, (tester) async {
      await grid(
          tester,
          TableElement(const ElementBase(id: "t", width: 400, height: 260),
              rows: thousand));
      var toText = byTip("Edit the cells as pasted text");
      await tester.tap(toText);
      await tester.pump();
      var box = tester.widget<CanvasGridCell>(find.byType(CanvasGridCell));
      expect(box.value.split("\n"), hasLength(200));
      box.onChanged("A, B");
      var rows = (c.document.elementById("t") as TableElement).rows;
      expect(rows, hasLength(1 + 801));
      expect(rows.first, ["A", "B"]);
      expect(rows.last, thousand.last);
    });

    testWidgets(
        "a 1,000-row chart's grid builds the rows in view, typed text keeps "
        "the rest",
        semanticsEnabled: false, (tester) async {
      await grid(
          tester,
          ChartElement(const ElementBase(id: "c", width: 400, height: 260),
              data: ChartData(categories: [
                for (var r = 0; r < 1000; r++) "R$r"
              ], series: [
                ChartSeries(
                    name: "Pts",
                    color: const Color(0xFF3D7EFF),
                    values: [for (var r = 0; r < 1000; r++) r.toDouble()]),
              ])));
      // A name and a number a row, for the rows in view, not 2,000.
      expect(find.byType(CanvasGridCell).evaluate().length, lessThan(2 * 60));
      expect(find.text("The first 200 of 1,000 rows."), findsOneWidget);
      await tester.tap(byTip("Raw table"));
      await tester.pump();
      var box = tester.widget<CanvasGridCell>(
          find.byWidgetPredicate((w) => w is CanvasGridCell && w.multiline));
      box.onChanged("\tPts\nFirst\t5");
      var data = (c.document.elementById("c") as ChartElement).data;
      expect(data.categories, hasLength(1 + 800));
      expect(data.categories.take(2), ["First", "R200"]);
      expect(data.series.single.values.take(2), [5, 200]);
    });
  });

  testWidgets(
      "a chart of 1,000 categories offers the first 200 in a menu, the rest "
      "found by typing",
      semanticsEnabled: false, (tester) async {
    open(CanvasDocument.fromJson(CanvasDocument(sheets: [
      DataSheet(id: "l", name: "Long", cells: [
        ["Name", "Value"],
        for (var r = 0; r < 1000; r++) ["N$r", "${r % 97}"],
      ]),
    ], elements: [
      ChartElement(const ElementBase(id: "c", width: 500, height: 300),
          sheet: SheetLink("l", CellRange.of(1001, 2), series: const [1])),
    ]).toJson()));
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);
    await pumpDataStudio(tester, c,
        view: "c", tab: "charts", size: const Size(1600, 4000), scale: 1);
    await tester.tap(find.byKey(const ValueKey("chartsAddHighlightOne")));
    await tester.pumpAndSettle();
    var menu = find.byKey(const ValueKey("chartsWho"));
    List<String?> offered() => [
          for (var item in tester
              .widget<DropdownButton<String>>(find.descendant(
                  of: menu, matching: find.byType(DropdownButton<String>)))
              .items!)
            item.value
        ];
    expect(offered(), hasLength(lessThanOrEqualTo(201)));
    expect(offered(), isNot(contains("N999")));
    await tester.enterText(find.byKey(const ValueKey("chartsWhoFind")), "N999");
    await tester.pumpAndSettle();
    expect(offered(), contains("N999"));
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text("N999").last);
    await tester.pumpAndSettle();
    expect((c.document.elementById("c") as ChartElement).highlights.single.who,
        "N999");
  });

  testWidgets("a pie of 20 slices offers the first 8 slices' colours",
      semanticsEnabled: false, (tester) async {
    open(CanvasDocument(elements: [
      ChartElement(const ElementBase(id: "c", width: 400, height: 300),
          type: ChartType.pie,
          data: ChartData(categories: [
            for (var r = 0; r < 20; r++) "S$r"
          ], series: [
            ChartSeries(
                name: "Share",
                color: const Color(0xFF3D7EFF),
                values: [for (var r = 0; r < 20; r++) r + 1.0]),
          ])),
    ]));
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);
    c.selectOnly("c");
    setTestScreen(tester, const Size(1400, 2400));
    await tester.pumpWidget(canvasApp(settingsSidebar(c)));
    await tester.pump();
    expect(_built("chartSlice"), 8 + 1, reason: "eight and their row");
    expect(find.byKey(const ValueKey("chartSlice7")), findsOneWidget);
    expect(find.byKey(const ValueKey("chartSlice8")), findsNothing);
  });
}
