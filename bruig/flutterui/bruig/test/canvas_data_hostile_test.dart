import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_connect.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_editor_shell.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/canvas_app.dart';
import 'support/canvas_audio_fake.dart';
import 'support/canvas_sidebar_host.dart';
import 'support/data_studio.dart';

// canvas_data_hostile_test.dart is the Data Studio and the data panels
// given the most a received canvas may hold: a hundred thousand sheets, a
// sheet of two million cells, a chart of a hundred thousand categories,
// a table of a thousand rows in its cell grid. Each step a person takes
// on them is timed, and should take under a second. A timeout caps each,
// though it cannot cut short a frame that never ends: they are skipped
// until the stage that bounds them, as some run for minutes today.

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and the stage of the review that puts it right:
/// skipped until then.
const _failingYet = <String, String>{
  "a canvas of 100,000 one-cell sheets: the Studio, its finder and a "
          "table's Sheet menu each open in a second":
      "C13 stage 1: no cap on sheets; the finder builds every row and the "
          "Sheet menu an item a sheet",
  "a 2M-cell sheet in the Studio: opened, a refresh lit, all selected and "
          "a new sheet from it offered, each in a second":
      "C13 stage 1: the reshape preview and the selection's totals read "
          "the whole sheet",
  "the Charts tab on a 2M-cell sheet: a frame of its chart and its "
          "gallery each in a second":
      "C13 stage 1: the Charts tab reads every column's facts as it opens",
  "a chart of 100,000 categories: its highlight's and note's menus and "
          "its Slices row each in a second":
      "C13 stage 1: the menus have an item a category and the Slices row a "
          "button each",
  "a 1,000-row table's panel opens in a second with its cells in a grid":
      "C13 stage 1: the grid builds a text field for every cell",
};

/// _step is the most a step may take, in milliseconds of real time.
const _step = 1000;

const _cap = Timeout(Duration(minutes: 2));

/// timed is how long [step] takes in real time, printed beside [what] so a
/// run shows where the time goes.
Future<int> timed(String what, Future<void> Function() step) async {
  var watch = Stopwatch()..start();
  await step();
  var ms = watch.elapsedMilliseconds;
  debugPrint("$what: $ms ms");
  return ms;
}

/// frames pumps [n] frames of 16 ms.
Future<void> frames(WidgetTester tester, [int n = 2]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// big is a sheet [rows] by [cols], each cell its own number.
DataSheet big(String id, int rows, int cols) =>
    DataSheet(id: id, name: id, cells: [
      [for (var c = 0; c < cols; c++) "C$c"],
      for (var r = 1; r < rows; r++)
        [for (var c = 0; c < cols; c++) "${r + c}"],
    ]);

void main() {
  late CanvasController c;

  CanvasController open(CanvasDocument doc) {
    // Through the reader, as a received canvas comes.
    c = CanvasController(CanvasDocument.fromJson(doc.toJson()),
        audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    return c;
  }

  var name = "a canvas of 100,000 one-cell sheets: the Studio, its finder "
      "and a table's Sheet menu each open in a second";
  testWidgets(name,
      skip: _failingYet.containsKey(name),
      timeout: _cap,
      semanticsEnabled: false, (tester) async {
    open(CanvasDocument(sheets: [
      for (var i = 0; i < 100000; i++)
        DataSheet(id: "s$i", name: "Sheet $i", cells: const [
          ["1"]
        ]),
    ], elements: [
      TableElement(const ElementBase(id: "t", width: 300, height: 100),
          rows: const [
            ["1"]
          ],
          sheet: SheetLink("s0", CellRange.of(1, 1))),
    ]));
    var times = <int>[
      await timed("Studio open", () => pumpDataStudio(tester, c, scale: 1)),
      await timed("finder open", () async {
        await tester.tap(find.byKey(const ValueKey("dataStudioSheets")));
        await frames(tester);
      }),
    ];
    await tester.pumpWidget(const SizedBox());
    c.selectOnly("t");
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);
    await tester.pumpWidget(canvasApp(settingsSidebar(c)));
    await tester.pump();
    times.add(await timed("Sheet menu open", () async {
      var menu = find.byKey(const ValueKey("dataSheet"));
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await frames(tester);
    }));
    expect(times, everyElement(lessThan(_step)));
  });

  name = "a 2M-cell sheet in the Studio: opened, a refresh lit, all "
      "selected and a new sheet from it offered, each in a second";
  testWidgets(name,
      skip: _failingYet.containsKey(name),
      timeout: _cap,
      semanticsEnabled: false, (tester) async {
    open(CanvasDocument(sheets: [
      big("w", 2000, 1000).copyWith(
          source: const DataSource(kind: DataKind.file, path: "w.json")),
    ]));
    var times = <int>[
      await timed("Studio open", () => pumpDataStudio(tester, c, scale: 1)),
    ];
    var source = find.byKey(const ValueKey("section-studio.sheet.source"));
    await tester.ensureVisible(source);
    await tester.tap(source);
    await frames(tester);
    // Every cell changed, as a whole new answer is.
    var all = {
      for (var r = 0; r < 2000; r++)
        for (var col = 0; col < 1000; col++) (r, col)
    };
    times += [
      await timed("refresh lit", () async {
        tester
            .widget<SheetSourceCard>(find.byType(SheetSourceCard))
            .onRefreshed(all);
        await frames(tester, 10);
      }),
      await timed("select all", () async {
        await tester.tapAt(tester.getCenter(find.byType(Scrollable).first));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
        await frames(tester);
      }),
      await timed("reshape open", () async {
        var head = find.byKey(const ValueKey("section-studio.sheet.reshape"));
        await tester.ensureVisible(head);
        await tester.tap(head);
        await frames(tester);
      }),
    ];
    await tester.pump(const Duration(seconds: 2));
    expect(times, everyElement(lessThan(_step)));
  });

  name = "the Charts tab on a 2M-cell sheet: a frame of its chart and its "
      "gallery each in a second";
  testWidgets(name,
      skip: _failingYet.containsKey(name),
      timeout: _cap,
      semanticsEnabled: false, (tester) async {
    open(CanvasDocument(sheets: [
      big("w", 2000, 1000),
    ], elements: [
      ChartElement(const ElementBase(id: "c", width: 500, height: 300),
          sheet: SheetLink("w", CellRange.of(2000, 1000), series: const [1])),
    ]));
    var times = <int>[
      await timed("Charts tab open", () async {
        await pumpDataStudio(tester, c, view: "c", scale: 1);
        await tester.tap(find.byKey(const ValueKey("dataStudioTab-charts")));
        await tester.pump();
      }),
      await timed("a frame", () => frames(tester, 1)),
      await timed("gallery open", () async {
        await tester.tap(find.byKey(const ValueKey("chartsNew")));
        await frames(tester);
      }),
    ];
    expect(times, everyElement(lessThan(_step)));
  });

  name = "a chart of 100,000 categories: its highlight's and note's menus "
      "and its Slices row each in a second";
  testWidgets(name,
      skip: _failingYet.containsKey(name),
      timeout: _cap,
      semanticsEnabled: false, (tester) async {
    open(CanvasDocument(sheets: [
      DataSheet(id: "l", name: "Long", cells: [
        ["Name", "Value"],
        for (var r = 0; r < 100000; r++) ["N$r", "${r % 97}"],
      ]),
    ], elements: [
      ChartElement(const ElementBase(id: "c", width: 500, height: 300),
          type: ChartType.pie,
          sheet: SheetLink("l", CellRange.of(100001, 2), series: const [1])),
    ]));
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);
    await pumpDataStudio(tester, c,
        view: "c", tab: "charts", size: const Size(1600, 4000), scale: 1);
    Future<void> menu(String key) async {
      var found = find.byKey(ValueKey(key));
      await tester.ensureVisible(found);
      await tester.tap(found);
      await frames(tester);
      await tester.tapAt(const Offset(4, 4));
      await frames(tester);
    }

    var times = <int>[
      await timed("highlight's Which", () async {
        await tester.tap(find.byKey(const ValueKey("chartsAddHighlightOne")));
        await frames(tester);
        await menu("chartsWho");
      }),
    ];
    await tester.tap(find.byKey(const ValueKey("chartsCrumb-0")));
    await frames(tester);
    times.add(await timed("note's On", () async {
      await tester.tap(find.byKey(const ValueKey("chartsAddCallout")));
      await frames(tester);
      await menu("chartsNoteWho-0");
    }));
    await tester.pumpWidget(const SizedBox());
    c.selectOnly("c");
    setTestScreen(tester, const Size(1400, 2400));
    times.add(await timed("Slices row", () async {
      await tester.pumpWidget(canvasApp(settingsSidebar(c)));
      await frames(tester);
    }));
    expect(times, everyElement(lessThan(_step)));
  });

  name = "a 1,000-row table's panel opens in a second with its cells in a "
      "grid";
  testWidgets(name,
      skip: _failingYet.containsKey(name),
      timeout: _cap,
      semanticsEnabled: false, (tester) async {
    forgetDataEditorsForTest();
    addTearDown(forgetDataEditorsForTest);
    open(CanvasDocument(elements: [
      TableElement(const ElementBase(id: "t", width: 400, height: 260), rows: [
        [for (var col = 0; col < 8; col++) "Head $col"],
        for (var r = 0; r < 1000; r++)
          [for (var col = 0; col < 8; col++) "${r * 7 + col}"],
      ]),
    ]));
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);
    c.selectOnly("t");
    // Its cells switched to the grid and the panel taken away before the
    // grid is built: then opened again, as the next table's would be.
    setTestScreen(tester, const Size(1400, 2400));
    await tester.pumpWidget(canvasApp(settingsSidebar(c)));
    await tester.pump();
    var toGrid = byTip("Edit the cells in a grid");
    await tester.ensureVisible(toGrid);
    await tester.tap(toGrid);
    await tester.pumpWidget(const SizedBox());
    var ms = await timed("panel open", () async {
      await tester.pumpWidget(canvasApp(settingsSidebar(c)));
      await frames(tester);
    });
    expect(ms, lessThan(_step));
  });
}
