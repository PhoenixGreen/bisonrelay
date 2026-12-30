import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_grid.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_sheet_find.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_table_design.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/canvas_audio_fake.dart';
import 'support/data_studio.dart';

// canvas_studio_sheet_test.dart is the Data Studio's Sheet tab where the
// other Studio tests do not press: its sort and decimals, Redo, how the
// grid is shown, the sheet's folder and size, the grid's ends following it
// as it scrolls, and the Table tab's way to make or pick a table. Each is
// pressed as a person would and the sheet or view read after.
// canvas_data_studio_test is the rest of the Studio.

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and the stage of the review that puts it right:
/// skipped until then.
const _failingYet = <String, String>{
  "a money format in a sign the menu lacks is shown as itself":
      "C13 stage 3: the format menu's string keys name only \$, £ and €",
  "a sheet shown only on the master or by a Cast member is in use":
      "C13 stage 2: sheetUses walks the scenes, not everyElement",
};

const league = [
  ["Club", "W", "D", "GD", "Pts"],
  ["Arsenal", "14", "4", "28", "46"],
  ["Liverpool", "13", "5", "25", "44"],
  ["Chelsea", "12", "4", "17", "40"],
];

final _range = CellRange.of(league.length, league.first.length);

CanvasDocument _opened({bool table = true, bool twoTables = false}) =>
    CanvasDocument.fromJson(CanvasDocument(sheets: [
      const DataSheet(id: "league", name: "League", cells: league),
    ], elements: [
      if (table)
        TableElement(
            const ElementBase(
                id: "t1", name: "League", width: 500, height: 220),
            rows: league,
            sheet: SheetLink("league", _range)),
      if (twoTables)
        TableElement(
            const ElementBase(id: "t2", name: "Top", width: 500, height: 220),
            rows: league,
            sheet: SheetLink("league", _range)),
      ChartElement(
          const ElementBase(id: "c1", name: "Points", width: 500, height: 300),
          sheet: SheetLink("league", _range, series: [4])),
    ]).toJson());

void main() {
  setUp(() => CanvasSection.openAll = true);
  tearDown(() => CanvasSection.openAll = false);
  late CanvasController c;
  DataSheet sheet() => c.document.sheets.single;

  Future<void> studio(WidgetTester tester, {CanvasDocument? doc}) async {
    c = CanvasController(doc ?? _opened(), audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    await pumpDataStudio(tester, c, view: "t1");
  }

  Offset cellAt(WidgetTester tester, int r, int col) =>
      tester.getTopLeft(find.byType(DataGrid)) +
      Offset(dataHeaderWidth + col * dataColumnWidth + dataColumnWidth / 2,
          dataRowHeight + r * dataRowHeight + dataRowHeight / 2);

  /// select picks the cells from [r0], [c0] down [down] rows by shift and
  /// arrows, as a person does.
  Future<void> select(WidgetTester tester, int r0, int c0, int down) async {
    await tester.tapAt(cellAt(tester, r0, c0));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    for (var i = 0; i < down; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pump();
  }

  /// box types [text] into the side's box [key] and presses Enter.
  Future<void> box(WidgetTester tester, String key, String text) async {
    var field = find.descendant(
        of: find.byKey(ValueKey(key)), matching: find.byType(TextField));
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets(
      "the tools: largest first, more decimals, Redo; the selection named "
      "over the side",
      semanticsEnabled: false, (tester) async {
    await studio(tester);
    await select(tester, 1, 2, 2);
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey("dataStudioSelectionName")))
            .data,
        "C2:C4");
    await pressKey(tester, "dataStudioSortDown");
    expect([for (var r = 1; r < 4; r++) sheet().raw(r, 2)], ["5", "4", "4"]);

    await tester.tapAt(cellAt(tester, 1, 1));
    await tester.pump();
    await pressKey(tester, "dataStudioMore");
    expect(sheet().formatAt(1, 1)?.places, 1);

    c.undo();
    await tester.pumpAndSettle();
    expect(sheet().formatAt(1, 1)?.places ?? 0, 0);
    await pressKey(tester, "dataStudioRedo");
    expect(sheet().formatAt(1, 1)?.places, 1);
  });

  testWidgets(
      "the grid shown in the theme or on paper; the sheet's folder and "
      "columns",
      semanticsEnabled: false, (tester) async {
    await studio(tester);
    DataGridLook look() => tester.widget<DataGrid>(find.byType(DataGrid)).look;
    expect(look(), same(DataGridLook.calc));
    await pressKey(tester, "studioPill-dataStudioLook-false");
    expect(look(), isNot(same(DataGridLook.calc)));
    // Kept for the sitting, so put back for the tests after.
    await pressKey(tester, "studioPill-dataStudioLook-true");
    expect(look(), same(DataGridLook.calc));

    await box(tester, "dataStudioSheetFolder", "Football");
    expect(sheet().folder, "Football");
    await box(tester, "dataStudioSheetColumns", "30");
    expect(sheet().shownColumns, 30);
  });

  testWidgets("the grid's ends follow it as it scrolls",
      semanticsEnabled: false, (tester) async {
    await studio(tester);
    var columns = find.byKey(const ValueKey("dataGridColumnEnds"));
    var rows = find.byKey(const ValueKey("dataGridRowEnds"));
    var across = tester.getTopLeft(columns).dx;
    var down = tester.getTopLeft(rows).dy;
    // Scrolled both ways, as a wheel or a trackpad does.
    for (var view in tester.widgetList<SingleChildScrollView>(find.descendant(
        of: find.byType(DataGrid),
        matching: find.byType(SingleChildScrollView)))) {
      view.controller!.position.jumpTo(100);
    }
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(columns).dx, lessThan(across));
    expect(tester.getTopLeft(rows).dy, lessThan(down));
  });

  testWidgets("the Table tab makes a table of the sheet where there is none",
      semanticsEnabled: false, (tester) async {
    c = CanvasController(_opened(table: false), audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    await pumpDataStudio(tester, c, view: "c1", tab: "table");
    expect(c.document.elements.whereType<TableElement>(), isEmpty);
    await pressKey(tester, "dataStudioTableMake");
    var made = c.document.elements.whereType<TableElement>().single;
    expect(made.sheet!.sheet, "league");
    expect(
        tester.widget<TableDesign>(find.byType(TableDesign)).table.id, made.id);
  });

  testWidgets("and picks among several", semanticsEnabled: false,
      (tester) async {
    c = CanvasController(_opened(twoTables: true), audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    await pumpDataStudio(tester, c, view: "t1", tab: "table");
    String shown() =>
        tester.widget<TableDesign>(find.byType(TableDesign)).table.id;
    expect(shown(), "t1");
    await pressKey(tester, "dataStudioTablePick-t2");
    expect(shown(), "t2");
  });

  testWidgets("a money format in a sign the menu lacks is shown as itself",
      skip: _failingYet.containsKey(
          "a money format in a sign the menu lacks is shown as itself"),
      semanticsEnabled: false, (tester) async {
    var doc = _opened();
    doc = doc.copyWith(sheets: [
      doc.sheets.single.copyWith(columnFormats: {
        4: const CellFormat(CellFormatKind.money, symbol: "¥"),
      }),
    ]);
    await studio(tester, doc: doc);
    await tester.tapAt(cellAt(tester, 1, 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey("dataStudioFormat")),
            matching: find.textContaining("¥")),
        findsOneWidget);
  });

  test("a sheet shown only on the master or by a Cast member is in use",
      skip: _failingYet.containsKey(
          "a sheet shown only on the master or by a Cast member is in use"),
      () {
    TableElement view(String id, String sheet) =>
        TableElement(ElementBase(id: id),
            rows: league, sheet: SheetLink(sheet, _range));
    var doc = CanvasDocument(
        sheets: const [
          DataSheet(id: "a", cells: league),
          DataSheet(id: "b", cells: league),
          DataSheet(id: "k", cells: league),
        ],
        elements: [
          view("here", "a"),
        ],
        masterOn: true,
        master: CanvasScene(id: "master", elements: [view("m", "b")]),
        cast: [view("k1", "k")]);
    expect(viewsOf(doc, "b"), hasLength(1));
    expect(sheetUses(doc)["b"]!.views, 1, reason: "the master's table");
    expect(viewsOf(doc, "k"), hasLength(1));
    expect(sheetUses(doc)["k"]!.views, 1, reason: "the Cast member");
    // Editing the master, the page's own are still its scene's.
    var editing = CanvasController(doc);
    addTearDown(editing.dispose);
    editing.showMaster();
    expect(editing.document.editingMaster, isTrue);
    for (var id in ["a", "b"]) {
      expect(sheetUses(editing.document)[id]!.views,
          viewsOf(editing.document, id).length,
          reason: id);
    }
  });
}
