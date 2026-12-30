import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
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
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_reshape.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_grid.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_sheet_find.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_table_design.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/ui/element_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/canvas_app.dart';
import 'support/canvas_audio_fake.dart';
import 'support/data_studio.dart';

// canvas_data_studio_test.dart is the Data Studio (Table and Chart are one
// Data element, built in a full-screen studio like Calc): its sheet typed
// into, pasted, cleared and sorted; rows and columns put in and taken out,
// the views of the sheet following -- a chart's columns with them; sheets
// added and named; tables and charts put down from a selection; the picked
// one's own settings beside it; the Sheet tab's tools; and sheets made from
// another (long, wide, grouped, joined).

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and what puts it right: skipped until then.
const _failingYet = <String, String>{};

const league = [
  ["Club", "W", "D", "GD", "Pts"],
  ["Arsenal", "14", "4", "28", "46"],
  ["Liverpool", "13", "5", "25", "44"],
  ["Chelsea", "12", "4", "17", "40"],
];

final _range = CellRange.of(league.length, league.first.length);

CanvasDocument opened() => CanvasDocument.fromJson(CanvasDocument(sheets: [
      const DataSheet(id: "league", name: "League", cells: league),
    ], elements: [
      TableElement(
          const ElementBase(id: "t1", name: "League", width: 500, height: 220),
          rows: league,
          sheet: SheetLink("league", _range)),
      ChartElement(
          const ElementBase(id: "c1", name: "Points", width: 500, height: 300),
          sheet: SheetLink("league", _range, series: [3, 4])),
    ]).toJson());

/// _Picker answers a pick with one file's name and bytes, as a person
/// choosing it would.
/// _says is whether the studio says something starting [words].
bool _says(WidgetTester tester, String words) => tester
    .widgetList<Text>(find.byType(Text))
    .any((t) => (t.data ?? "").startsWith(words));

class _Picker extends FilePicker {
  final String name;
  final List<int> bytes;
  _Picker(this.name, String text) : bytes = utf8.encode(text);

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult([
        PlatformFile(
            name: name, size: bytes.length, bytes: Uint8List.fromList(bytes)),
      ]);
}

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

List<List<String>> cellsOf(String tsv) =>
    [for (var l in tsv.trim().split("\n")) l.split("\t")];

const wide = """Season\tArsenal\tChelsea
2024\t74\t69
2025\t79\t66""";

void main() {
  // The sidebars' sections open, as these tests are of what each control
  // does; where they are folded is the sidebar's own test.
  setUp(() => CanvasSection.openAll = true);
  tearDown(() => CanvasSection.openAll = false);
  group("rows and columns", () {
    test("a column taken out of a chart's series lets that series go", () {
      var doc = opened();
      var id = doc.sheets.single.id;
      var next = columnsDeleted(doc, id, 3, 1); // GD
      var ch = next.elementById("c1") as ChartElement;
      expect(ch.sheet!.range, const CellRange(0, 0, 3, 3));
      expect(ch.sheet!.series, [3], reason: "Pts, where it is now");
      expect(next.sheets.single.cells.first, ["Club", "W", "D", "Pts"]);
    });

    test("a column put in before a series moves it; the range grows", () {
      var doc = opened();
      var next = columnsInserted(doc, doc.sheets.single.id, 1, 2);
      var ch = next.elementById("c1") as ChartElement;
      expect(ch.sheet!.range, const CellRange(0, 0, 3, 6));
      expect(ch.sheet!.labels, 0);
      expect(ch.sheet!.series, [5, 6]);
      var t = next.elementById("t1") as TableElement;
      expect(t.sheet!.range.cols, 7);
    });

    test("rows put in inside a range grow it, before it move it", () {
      var doc = opened();
      var id = doc.sheets.single.id;
      var inside = rowsInserted(doc, id, 2, 1);
      expect((inside.elementById("t1") as TableElement).sheet!.range,
          const CellRange(0, 0, 4, 4));
      var before = rowsInserted(doc, id, 0, 2);
      expect((before.elementById("t1") as TableElement).sheet!.range,
          const CellRange(2, 0, 5, 4));
      var gone = rowsDeleted(doc, id, 1, 2);
      expect((gone.elementById("t1") as TableElement).sheet!.range,
          const CellRange(0, 0, 1, 4));
    });

    test("rows sorted by a column: numbers by value, blanks last, stable", () {
      var doc = opened();
      var id = doc.sheets.single.id;
      var next = rowsSorted(doc, id, const CellRange(1, 0, 3, 4), 3); // GD
      expect([for (var r in next.sheets.single.cells.skip(1)) r[0]],
          ["Chelsea", "Liverpool", "Arsenal"]);
    });
  });

  group("the studio", () {
    late CanvasController c;

    Future<void> studio(WidgetTester tester) async {
      c = CanvasController(opened(), audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      await pumpDataStudio(tester, c, view: "c1");
    }

    Offset cellAt(WidgetTester tester, int r, int col) =>
        tester.getTopLeft(find.byType(DataGrid)) +
        Offset(dataHeaderWidth + col * dataColumnWidth + dataColumnWidth / 2,
            dataRowHeight + r * dataRowHeight + dataRowHeight / 2);
    Offset columnLetter(WidgetTester tester, int col) =>
        tester.getTopLeft(find.byType(DataGrid)) +
        Offset(dataHeaderWidth + col * dataColumnWidth + dataColumnWidth / 2,
            dataRowHeight / 2);
    Offset rowNumber(WidgetTester tester, int r) =>
        tester.getTopLeft(find.byType(DataGrid)) +
        Offset(dataHeaderWidth / 2,
            dataRowHeight + r * dataRowHeight + dataRowHeight / 2);
    DataSheet sheet() => c.document.sheets.single;
    ChartElement chart() => c.document.elementById("c1") as ChartElement;
    TableElement table() => c.document.elementById("t1") as TableElement;

    testWidgets(
        "a cell clicked and typed into: the sheet, the table and the chart",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      await tester.tapAt(cellAt(tester, 1, 4));
      await tester.pump();
      expect(
          tester
              .widget<TextField>(
                  find.byKey(const ValueKey("dataStudioNameBox")))
              .controller!
              .text,
          "E2");
      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.pump();
      expect(find.byKey(const ValueKey("dataGridEditor")), findsOneWidget,
          reason: "typing starts editing, as in Calc");
      await tester.enterText(
          find.byKey(const ValueKey("dataGridEditor")), "50");
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(sheet().raw(1, 4), "50");
      expect(table().rows[1][4], "50");
      expect(chart().data.series[1].values.first, 50);
      // Moved down a row by Enter; shift-arrows extend; the sum of two.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pump();
      expect(
          tester
              .widget<Text>(find.byKey(const ValueKey("dataStudioSum")))
              .textSpan!
              .toPlainText(),
          "Sum 84");
      // The formula bar writes the anchor.
      await tester.enterText(
          find.byKey(const ValueKey("dataStudioFormula")), "45");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(sheet().raw(2, 4), "45");
      // Delete clears the selection; Undo brings it back.
      await tester.tapAt(cellAt(tester, 3, 4));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(sheet().raw(3, 4), "");
      c.undo();
      await tester.pumpAndSettle();
      expect(sheet().raw(3, 4), "40");
    });

    testWidgets(
        "a formula typed shows its answer; a column given Money; the fill "
        "handle carries a series on",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      // A total under Pts.
      await tester.tapAt(cellAt(tester, 4, 4));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      await tester.enterText(
          find.byKey(const ValueKey("dataGridEditor")), "=SUM(E2:E4)");
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(sheet().raw(4, 4), "=SUM(E2:E4)");
      expect(sheetShown(sheet(), 4, 4), "130");
      // Column B (W) as money, picked by its letter.
      await tester.tapAt(tester.getTopLeft(find.byType(DataGrid)) +
          const Offset(
              dataHeaderWidth + dataColumnWidth * 1.5, dataRowHeight / 2));
      await tester.pump();
      await tester
          .ensureVisible(find.byKey(const ValueKey("dataStudioFormat")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("dataStudioFormat")));
      await tester.pumpAndSettle();
      await tester.tap(find.text(r"Money $").last);
      await tester.pumpAndSettle();
      expect(sheet().columnFormats[1]?.kind, CellFormatKind.money);
      expect(table().rows[1][1], r"$14.00");
      expect(sheetValue(sheet(), 1, 1), 14,
          reason: "still a number underneath");
      // Fewer decimals.
      await tester.tap(find.byKey(const ValueKey("dataStudioFewer")));
      await tester.pumpAndSettle();
      expect(table().rows[1][1], r"$14.0");
      // A series down column G: 1, 2, then the handle dragged two rows on.
      c.setSheetCells(c.document.sheets.single.id, 0, 6, [
        ["1"],
        ["2"]
      ]);
      await tester.pumpAndSettle();
      await tester.tapAt(cellAt(tester, 0, 6));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pump();
      var corner = tester.getTopLeft(find.byType(DataGrid)) +
          const Offset(dataHeaderWidth + 7 * dataColumnWidth,
              dataRowHeight + 2 * dataRowHeight);
      var g = await tester.startGesture(corner, kind: PointerDeviceKind.mouse);
      await g.moveTo(corner + const Offset(0, dataRowHeight * 1.5));
      await tester.pump();
      await g.moveTo(corner + const Offset(-8, dataRowHeight * 1.6));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect([for (var r = 0; r < 4; r++) sheet().raw(r, 6)],
          ["1", "2", "3", "4"]);
    });

    // On a Mac the grid bounces past its top and left edges, and the offset
    // goes negative: the cells painter must not take the first row drawn to
    // be row -3 ("RangeError ... Not in inclusive range 0..3: -3").
    testWidgets("dragged past its top-left corner on a Mac: bounces, no error",
        semanticsEnabled: false, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await studio(tester);
        // As a trackpad flick leaves it: past both edges, bouncing back.
        for (var view in tester.widgetList<SingleChildScrollView>(
            find.descendant(
                of: find.byType(DataGrid),
                matching: find.byType(SingleChildScrollView)))) {
          view.controller!.position.jumpTo(-61);
        }
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull, reason: "past the edge");
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: "bouncing back");
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets("pasted from a spreadsheet: tab-separated rows, put in place",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      await tester.tapAt(cellAt(tester, 4, 0));
      await tester.pump();
      tester
          .state<DataGridState>(find.byType(DataGrid))
          .pasteText("Spurs\t8\t5\t4\t29\nBrighton\t7\t7\t3\t28\n");
      await tester.pumpAndSettle();
      expect(sheet().cells.sublist(4), [
        ["Spurs", "8", "5", "4", "29"],
        ["Brighton", "7", "7", "3", "28"],
      ]);
    });

    testWidgets(
        "＋ Chart puts a chart of the selection on the canvas; a series' "
        "column deleted lets it go",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      var before = c.document.elements.length;
      await tester.tapAt(cellAt(tester, 0, 0));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey("dataStudioAddChart")));
      await tester.pumpAndSettle();
      expect(c.document.elements.length, before + 1);
      var made = c.document.elements.last as ChartElement;
      expect(made.sheet!.range, const CellRange(0, 0, 3, 1));
      expect(made.data.categories, ["Arsenal", "Liverpool", "Chelsea"]);
      expect(made.data.series.single.name, "W");
      expect(find.byKey(ValueKey("dataStudioView-${made.id}")), findsOneWidget);
      // GD (column D) taken out, from its letter's right-click menu: the
      // Points chart lets that series go.
      await tester.tapAt(columnLetter(tester, 3),
          buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("dataGridMenu-delete")));
      await tester.pumpAndSettle();
      expect([for (var s in chart().data.series) s.name], ["Pts"]);
      expect(table().rows.first, ["Club", "W", "D", "Pts"]);
    });

    // Rows and columns are added or taken at the ends of the row numbers and
    // column letters, as − and + with a box for how many; 40 rows to start. Rows and columns put in or taken
    // out where the selection is: the headers' right-click menu.
    testWidgets("the grid's ends: 40 rows to start, more or fewer by a number",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      expect(find.byKey(const ValueKey("dataStudioRowIn")), findsNothing);
      expect(sheet().shownRows, 40);
      expect(sheet().shownColumns, 26);
      // Scrolled to the grid's end, where the ends are (they follow the
      // grid's scrolling, from outside its scroll view).
      Future<void> toEnd() async {
        for (var view in tester.widgetList<SingleChildScrollView>(
            find.descendant(
                of: find.byType(DataGrid),
                matching: find.byType(SingleChildScrollView)))) {
          var p = view.controller!.position;
          p.jumpTo(p.maxScrollExtent);
        }
        await tester.pumpAndSettle();
      }

      Future<void> press(String key) async {
        await toEnd();
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
      }

      await toEnd();

      await tester.enterText(
          find.byKey(const ValueKey("dataGridRowStep")), "5");
      await press("dataGridRowsMore");
      expect(sheet().gridRows, 45);
      await press("dataGridColumnsMore");
      expect(sheet().gridColumns, 27);
      await press("dataGridColumnsLess");
      expect(sheet().gridColumns, 26);
      // Fewer than are typed in: what was past the edge goes, in one undo.
      await tester.enterText(
          find.byKey(const ValueKey("dataGridRowStep")), "42");
      await press("dataGridRowsLess");
      expect(sheet().gridRows, 3);
      expect(sheet().rowCount, 3, reason: "Chelsea's row went");
      expect(table().rows, hasLength(3));
      c.undo();
      await tester.pumpAndSettle();
      expect(sheet().gridRows, 45);
      expect(sheet().rowCount, 4);
      // Saved with the canvas, and only where it isn't the usual size.
      expect(DataSheet.fromJson(sheet().toJson())!.gridRows, 45);
      expect(const DataSheet(id: "x").toJson().containsKey("gridRows"), false);
      expect(tester.takeException(), isNull);
    });

    testWidgets("a row number's menu puts rows in above and below; deletes",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      Future<void> menu(int r, String choice) async {
        await tester.tapAt(rowNumber(tester, r),
            buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey("dataGridMenu-$choice")));
        await tester.pumpAndSettle();
      }

      await menu(1, "before");
      expect(sheet().raw(2, 0), "Arsenal");
      expect(sheet().raw(1, 0), "");
      await menu(2, "after");
      expect(sheet().raw(3, 0), "");
      expect(sheet().raw(4, 0), "Liverpool");
      await menu(1, "delete");
      expect(sheet().raw(1, 0), "Arsenal");
      // A column letter's: in to the left.
      await tester.tapAt(columnLetter(tester, 0),
          buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("dataGridMenu-before")));
      await tester.pumpAndSettle();
      expect(sheet().raw(0, 1), "Club");
      expect(tester.takeException(), isNull);
    });

    // The Sheet tab's side panel is about the sheet; what a
    // table or chart looks like is the Table and Charts tabs'.
    testWidgets(
        "the side is the sheet's: its data, itself, the selection, what is "
        "made from it",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      double top(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
      // In the sidebar's order: the
      // selection's strip first, then what shows the sheet, where it comes
      // from, and the sheet itself; no view's own settings.
      expect(top("dataStudioSum"), lessThan(top("dataStudioFormat")));
      expect(top("dataStudioFormat"), lessThan(top("dataStudioView-c1")));
      expect(top("dataStudioView-c1"), lessThan(top("dataStudioAddTable")));
      expect(top("dataStudioAddTable"), lessThan(top("dataStudioConnectData")));
      expect(
          top("dataStudioConnectData"), lessThan(top("dataStudioSheetName")));
      expect(find.byKey(const ValueKey("dataView")), findsNothing);
      // A view picked: what can be done with it, beside it.
      await tester.tap(find.byKey(const ValueKey("dataStudioView-c1")));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: find.byKey(const ValueKey("dataStudioSide")),
              matching: find.byKey(const ValueKey("dataStudioRemoveView"))),
          findsOneWidget);
      // Sort, Undo and Redo on the row below the bar, with the formula; the
      // bar itself the tabs and Done.
      double middle(String key) =>
          tester.getCenter(find.byKey(ValueKey(key))).dy;
      expect(
          middle("dataStudioSortUp"), closeTo(middle("dataStudioFormula"), 4),
          reason: "same row");
      expect(top("dataStudioUndo"), greaterThan(top("dataStudioDone")));
      expect(middle("dataStudioConnectData"),
          greaterThan(middle("dataStudioFormula")),
          reason: "Connect data is in the side panel now");

      Future<void> tap(String key) async {
        var at = find.byKey(ValueKey(key));
        await tester.ensureVisible(at);
        await tester.pumpAndSettle();
        await tester.tap(at);
        await tester.pumpAndSettle();
      }

      // Renamed, and sized, from This sheet.
      await tester.enterText(
          find.byKey(const ValueKey("dataStudioSheetName")), "League");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(sheet().name, "League");
      await tester.enterText(
          find.byKey(const ValueKey("dataStudioSheetRows")), "60");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(sheet().gridRows, 60);
      // The table picked: pointed at the selection instead, then off to the
      // Table tab to be designed.
      await tap("dataStudioView-t1");
      await tester.tapAt(cellAt(tester, 0, 0));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pump();
      await tap("dataStudioUseSelection");
      expect(table().sheet!.range, const CellRange(0, 0, 2, 1));
      expect(table().rows, [
        ["Club", "W"],
        ["Arsenal", "14"],
        ["Liverpool", "13"]
      ]);
      await tap("dataStudioDesign");
      expect(
          find.byKey(const ValueKey("dataStudioTableDesign")), findsOneWidget);
      await tap("dataStudioTab-sheet");
      // Taken off the canvas, and undone.
      await tap("dataStudioView-t1");
      await tap("dataStudioRemoveView");
      expect(c.document.elementById("t1"), isNull);
      expect(find.byKey(const ValueKey("dataStudioView-t1")), findsNothing);
      c.undo();
      await tester.pumpAndSettle();
      expect(c.document.elementById("t1"), isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets("nothing overflows at text sizes 0.65 and 1.5, 1280 wide",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      const sizes = [Size(1280, 800)];
      const scales = [0.65, 1.5];
      await sweepSizes(tester, sizes: sizes, scales: scales);
      await tester.tap(find.byKey(const ValueKey("dataStudioView-t1")));
      await tester.pumpAndSettle();
      await sweepSizes(tester, sizes: sizes, scales: scales);
    });

    // Sheets left behind by deleted tables must not pile up, and a sheet
    // something shows can still be removed.
    testWidgets(
        "a sheet removed with what shows it; sheets nothing shows tidied away",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      Future<void> tap(String key) async {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
      }

      // Two more sheets; nothing shows them, so they're offered to tidy.
      await tap("dataStudioAddSheet");
      await tap("dataStudioAddSheet");
      expect(c.document.sheets, hasLength(3));
      expect(find.text("Remove unused (2)"), findsOneWidget);
      await tap("dataStudioTidySheets");
      expect(find.byKey(const ValueKey("dataStudioAsking")), findsOneWidget);
      await tap("dataStudioNotSure");
      expect(c.document.sheets, hasLength(3), reason: "cancelled");
      await tap("dataStudioTidySheets");
      await tap("dataStudioSure");
      expect(c.document.sheets, hasLength(1));
      expect(find.byKey(const ValueKey("dataStudioTidySheets")), findsNothing);
      // The league sheet, which the table and chart show: with another
      // sheet to go to, it can go, and they with it -- once asked.
      await tap("dataStudioAddSheet");
      // A tab waits to see whether a tap is a double tap (which renames).
      await tester.tap(
          find.byKey(ValueKey("dataStudioTab-${c.document.sheets.first.id}")));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tap("dataStudioRemoveSheet");
      expect(
          tester
              .widget<Text>(find.byKey(const ValueKey("dataStudioAsking")))
              .data,
          contains("2 tables or charts"));
      await tap("dataStudioSure");
      expect(c.document.sheets, hasLength(1));
      expect(c.document.elementById("t1"), isNull);
      expect(c.document.elementById("c1"), isNull);
      c.undo();
      await tester.pumpAndSettle();
      expect(c.document.sheets, hasLength(2));
      expect(c.document.elementById("c1"), isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets("sheets added, named and taken out again",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      expect(find.byKey(const ValueKey("dataStudioImport")), findsOneWidget);
      expect(find.byKey(const ValueKey("dataStudioExport")), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey("dataStudioAddSheet")));
      await tester.pumpAndSettle();
      expect(c.document.sheets, hasLength(2));
      var id = c.document.sheets.last.id;
      await tester.tap(find.byKey(ValueKey("dataStudioTab-$id")));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(ValueKey("dataStudioTab-$id")));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey("dataStudioRename")), "Fixtures");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(c.document.sheets.last.name, "Fixtures");
      // Empty and shown nowhere: it can be taken out again.
      await tester.tap(find.byKey(const ValueKey("dataStudioRemoveSheet")));
      await tester.pumpAndSettle();
      expect(c.document.sheets, hasLength(1));
    });

    testWidgets(
        "a canvas read with more than 1,000 sheets says once that the first "
        "1,000 were kept",
        semanticsEnabled: false, (tester) async {
      var ctl = CanvasController(
          CanvasDocument.fromJson({
            "sheets": [
              for (var i = 0; i < DataSheet.maxSheets + 1; i++)
                {
                  "id": "s$i",
                  "cells": [
                    ["$i"]
                  ]
                },
            ],
          }),
          audioEngine: FakeEngine({}));
      addTearDown(ctl.dispose);
      const said = "Only the first 1,000 sheets were kept: a canvas holds at "
          "most 1,000.";
      await pumpDataStudio(tester, ctl);
      expect(find.text(said), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pumpDataStudio(tester, ctl);
      expect(find.text(said), findsNothing);
      // Full: a file read says there is no room, and adds nothing.
      FilePicker.platform = _Picker("More.csv", "Home\nArsenal");
      await tester.tap(find.byKey(const ValueKey("dataStudioImport")));
      const full = "A canvas holds at most 1,000 sheets";
      for (var i = 0; i < 100 && !_says(tester, full); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(_says(tester, full), isTrue);
      expect(ctl.document.sheets, hasLength(DataSheet.maxSheets));
      // A sheet added by hand is refused in the same words.
      await tester.pumpWidget(const SizedBox());
      await pumpDataStudio(tester, ctl);
      await tester.tap(find.byKey(const ValueKey("dataStudioAddSheet")));
      await tester.pump();
      expect(_says(tester, full), isTrue);
      expect(ctl.document.sheets, hasLength(DataSheet.maxSheets));
    });

    testWidgets("the quick settings' Data Studio button opens it",
        semanticsEnabled: false, (tester) async {
      setTestScreen(tester, const Size(600, 2400));
      var ctl = CanvasController(opened(), audioEngine: FakeEngine({}));
      addTearDown(ctl.dispose);
      ctl.selectOnly("t1");
      await tester.pumpWidget(canvasApp(SingleChildScrollView(
          child: SizedBox(
              width: 340,
              child: Builder(
                  builder: (context) => CanvasControlScope(
                      maxWidth: 300,
                      child: Column(
                          children: elementSettings(
                              context, ctl, ctl.selected!))))))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("dataOpenStudio")));
      await tester.pumpAndSettle();
      expect(ctl.dataStudio.value, ctl.document.sheets.single.id);
      expect(ctl.dataStudioView, "t1");
    });

    // A file is read apart from the UI thread, which a large one would
    // stand still for most of a second.
    testWidgets("a picked file is read into a sheet; one that isn't says so",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      // Until the studio says [said], or two seconds have gone.
      Future<void> import(String name, String text, String said) async {
        FilePicker.platform = _Picker(name, text);
        await tester
            .ensureVisible(find.byKey(const ValueKey("dataStudioImport")));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey("dataStudioImport")));
        for (var i = 0; i < 100 && !_says(tester, said); i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump();
        }
      }

      await import("Fixtures.csv", "Home,Away\nArsenal,Spurs", "Read a sheet");
      expect(c.document.sheets.last.cells, [
        ["Home", "Away"],
        ["Arsenal", "Spurs"],
      ]);
      expect(find.textContaining("Read a sheet from Fixtures.csv"),
          findsOneWidget);
      await import("Broken.xlsx", "not a zip", "That isn't");
      expect(find.text("That isn't an XLSX file."), findsOneWidget);
      expect(c.document.sheets, hasLength(2));
    });
  });

  // A new Data element's first steps, as making a whole canvas of charts
  // takes them.
  group("a new Data element's first steps", () {
    const form = [
      ["Pos", "Club", "Pts", "Form"],
      ["1", "Arsenal", "46", "W W D W W"],
      ["2", "Liverpool", "44", "W D W W L"],
      ["3", "Man United", "31", "L W L W D"],
    ];

    test("the rows are named by the club, not its form or its code", () {
      var s = const DataSheet(id: "s", cells: form);
      var g = const CellRange(0, 0, 3, 3);
      expect(namingColumn(s, g), 1);
      expect(namingScore(s, g, 3), lessThan(namingScore(s, g, 1)));
      expect(namingScore(s, g, 2), 0, reason: "numbers name nothing");
      var codes = const DataSheet(id: "c", cells: [
        ["Code", "Club"],
        ["ARS", "Arsenal"],
        ["LIV", "Liverpool"],
      ]);
      expect(namingColumn(codes, const CellRange(0, 0, 2, 1)), 1);
    });

    test("a paste that grows the sheet grows the views that showed it all", () {
      var c =
          CanvasController(const CanvasDocument(), audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      c.addElement(newElement(ElementKind.table, c.document));
      var t = c.document.elements.last as TableElement;
      var id = t.sheet!.sheet;
      c.pasteSheetCells(id, 0, 0, form);
      var grown = c.document.elementById(t.id) as TableElement;
      expect(grown.sheet!.range, const CellRange(0, 0, 3, 3));
      expect(grown.rows.first, form.first);
      c.undo();
      expect((c.document.elementById(t.id) as TableElement).sheet!.range,
          t.sheet!.range,
          reason: "one step");
    });

    testWidgets(
        "the first chart is chosen from the gallery, and takes its own place",
        semanticsEnabled: false, (tester) async {
      var c =
          CanvasController(const CanvasDocument(), audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      c.addElement(newElement(ElementKind.table, c.document));
      var t = c.document.elements.last as TableElement;
      c.pasteSheetCells(t.sheet!.sheet, 0, 0, form);
      await pumpDataStudio(tester, c,
          sheet: t.sheet!.sheet, view: t.id, scale: 1);
      await tester.tap(find.text("Charts").first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("dataStudioChartMake")));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("chartsGallery")), findsOneWidget,
          reason: "straight to the designs");
      List<ChartElement> charts() =>
          c.document.elements.whereType<ChartElement>().toList();
      expect(charts().single.sheet!.labels, 1, reason: "Club, not Form");
      await tester.tap(find.byKey(const ValueKey("chartsKind-horizontalBar")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("chartsPreset-0")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("chartsGalleryStart")));
      await tester.pumpAndSettle();
      expect(charts(), hasLength(1), reason: "in the starter's place");
      expect(charts().single.type, ChartType.horizontalBar);
      // Its arrival laid on the timeline: a preset with no keyframes to
      // time it would draw nothing different.
      expect(charts().single.animation.on, isTrue);
      expect(ownSpan(charts().single, MotionKind.arrive, 24), isNotNull);
      // Later, + New chart adds one beside it.
      await tester.tap(find.byKey(const ValueKey("chartsNew")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("chartsKind-bar")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("chartsPreset-0")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("chartsGalleryStart")));
      await tester.pumpAndSettle();
      expect(charts(), hasLength(2));
      expect(tester.takeException(), isNull);
    });
  });

  // A canvas with a sheet a scene -- the Charts canvas had 46 -- has a way through them.
  group("many sheets", () {
    CanvasController many() {
      var c =
          CanvasController(const CanvasDocument(), audioEngine: FakeEngine({}));
      for (var i = 0; i < 4; i++) {
        if (i > 0) c.addScene();
        var id = c.addSheet(name: "Sheet for scene ${i + 1}", cells: const [
          ["A", "B"],
          ["x", "1"],
        ]);
        c.addDataView(ElementKind.table, id, c.sheetById(id)!.used);
      }
      c.addSheet(name: "Nobody's", cells: const [
        ["A"]
      ]);
      c.goToScene(2);
      return c;
    }

    test("what shows each sheet, and this page's sheets first", () {
      var c = many();
      addTearDown(c.dispose);
      var uses = sheetUses(c.document);
      var third = c.document.sheets[2];
      expect(uses[third.id]!.views, 1);
      expect(uses[third.id]!.scenes, [3]);
      expect(usesSay(uses[c.document.sheets.last.id]!), "Nothing shows it");
      var (ordered, here) = sheetsInOrder(c.document);
      expect(here, 1);
      expect(ordered.first.id, third.id, reason: "this page's first");
    });

    testWidgets("found by its name, and opened", semanticsEnabled: false,
        (tester) async {
      var c = many();
      addTearDown(c.dispose);
      await pumpDataStudio(tester, c, scale: 1);
      // This page's sheet, then a line, then the rest.
      expect(find.byKey(const ValueKey("dataStudioTabsRest")), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey("dataStudioSheets")));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey("dataStudioFindSheet")), "scene 4");
      await tester.pumpAndSettle();
      var fourth = c.document.sheets[3];
      expect(find.byKey(ValueKey("dataStudioFound-${c.document.sheets[0].id}")),
          findsNothing);
      // Kept in a folder: saved, and found by it too.
      c.setSheet(fourth.copyWith(folder: "Away games"));
      expect(DataSheet.fromJson(c.sheetById(fourth.id)!.toJson())!.folder,
          "Away games");
      await tester.enterText(
          find.byKey(const ValueKey("dataStudioFindSheet")), "away");
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("dataStudioFolder-Away games")),
          findsOneWidget);
      await tester.tap(find.byKey(ValueKey("dataStudioFound-${fourth.id}")));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TextField>(find.descendant(
                  of: find.byKey(const ValueKey("dataStudioSheetName")),
                  matching: find.byType(TextField)))
              .controller!
              .text,
          "Sheet for scene 4");
      expect(tester.takeException(), isNull);
    });
  });
  _sheetTools();
  _reshape();
}

/// _sheetTools is the Sheet tab where the tests above do not press: its sort
/// and decimals, Redo, how the grid is shown, the sheet's folder and size,
/// the grid's ends following it as it scrolls, and the Table tab's way to
/// make or pick a table. Each is pressed as a person would and the sheet or
/// view read after.
void _sheetTools() {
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

/// _reshape is a sheet made from another: long, wide, grouped and joined;
/// made again when its source changes, its charts with it.
void _reshape() {
  var source = DataSheet(id: "w", name: "Points", cells: cellsOf(wide));

  test("wide to long, and long back to wide", () {
    var long =
        reshaped(const SheetMade("w", ReshapeKind.long, keep: [0]), source);
    expect(long, [
      ["Season", "Series", "Value"],
      ["2024", "Arsenal", "74"],
      ["2024", "Chelsea", "69"],
      ["2025", "Arsenal", "79"],
      ["2025", "Chelsea", "66"],
    ]);
    var back = reshaped(
        const SheetMade("l", ReshapeKind.wide, rows: 0, columns: 1, value: 2),
        DataSheet(id: "l", cells: long));
    expect(back, source.cells);
  });

  test("wide from several value columns: a column a word for each", () {
    var long = DataSheet(id: "l", cells: [
      ["Season", "Club", "Pts", "GD"],
      ["2024", "Arsenal", "74", "28"],
      ["2025", "Arsenal", "79", "35"],
    ]);
    var m = const SheetMade("l", ReshapeKind.wide,
        rows: 0, columns: 1, value: 2, values: [2, 3]);
    expect(reshaped(m, long), [
      ["Season", "Arsenal · Pts", "Arsenal · GD"],
      ["2024", "74", "28"],
      ["2025", "79", "35"],
    ]);
  });

  test("grouped: added up, averaged, counted", () {
    var s = DataSheet(
        id: "g",
        cells: cellsOf("Club\tGroup\tPts\nA\tTop\t9\nB\tTop\t7\nC\tRest\t4"));
    expect(reshaped(const SheetMade("g", ReshapeKind.group, by: 1), s), [
      ["Group", "Pts"],
      ["Top", "16"],
      ["Rest", "4"],
    ]);
    expect(
        reshaped(
            const SheetMade("g", ReshapeKind.group,
                by: 1, how: Aggregate.average),
            s)[1],
        ["Top", "8"]);
    expect(
        reshaped(
            const SheetMade("g", ReshapeKind.group,
                by: 1, how: Aggregate.count),
            s),
        [
          ["Group", "Count"],
          ["Top", "2"],
          ["Rest", "1"],
        ]);
  });

  // A group with no number in a column has nothing to add up: blank, as a
  // pivot shows it and a chart of the same rows draws a gap, not a nought.
  test("a group with no numbers in a column comes to a blank", () {
    var s = DataSheet(
        id: "g", cells: cellsOf("Club\tGroup\tPts\nA\tTop\t\nB\tLow\t3"));
    for (var how in [
      Aggregate.total,
      Aggregate.average,
      Aggregate.most,
      Aggregate.least
    ]) {
      expect(
          reshaped(SheetMade("g", ReshapeKind.group, by: 1, how: how), s),
          [
            ["Group", "Pts"],
            ["Top", ""],
            ["Low", "3"],
          ],
          reason: how.name);
    }
  });

  // Written as any cell holding a number is, to two decimals: no lone
  // point, and a total past every number blank rather than a throw.
  test("a group's number is written as a cell holds one", () {
    var s = DataSheet(
        id: "g",
        cells: cellsOf("Club\tGroup\tPts\nA\tTop\t2.001\nB\tTop\t0\n"
            "C\tBig\t1e308\nD\tBig\t1e308"));
    expect(reshaped(const SheetMade("g", ReshapeKind.group, by: 1), s), [
      ["Group", "Pts"],
      ["Top", "2"],
      ["Big", ""],
    ]);
  });

  test("joined on a column, case and spaces aside", () {
    var crests = DataSheet(
        id: "c",
        cells: cellsOf("Club\tCity\narsenal \tLondon\nChelsea\tLondon"));
    var clubs =
        DataSheet(id: "p", cells: cellsOf("Club\tPts\nArsenal\t79\nSpurs\t52"));
    expect(
        reshaped(
            const SheetMade("p", ReshapeKind.join,
                other: "c", on: 0, otherOn: 0),
            clubs,
            crests),
        [
          ["Club", "Pts", "City"],
          ["Arsenal", "79", "London"],
          ["Spurs", "52", ""],
        ]);
  });

  test("a made sheet follows its source, and its chart with it; saved", () {
    var c = CanvasController(CanvasDocument(sheets: [source]),
        audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    var id = c.addMadeSheet(const SheetMade("w", ReshapeKind.long, keep: [0]));
    expect(c.sheetById(id)!.name, "Points, a row a value");
    var made = c.sheetById(id)!;
    c.addDataView(ElementKind.chart, id, made.used);
    c.setSheetCells("w", 1, 1, [
      ["80"]
    ]);
    expect(c.sheetById(id)!.cells[1], ["2024", "Arsenal", "80"]);
    var chart = c.document.elements.whereType<ChartElement>().single;
    expect(chart.data.series.expand((s) => s.values), contains(80));
    c.undo();
    expect(c.sheetById(id)!.cells[1][2], "74", reason: "one step with it");
    var back =
        DataSheet.fromJson(jsonDecode(jsonEncode(c.sheetById(id)!.toJson())))!;
    expect(back.made, c.sheetById(id)!.made);
    // Stopped, it keeps its cells and follows no more.
    c.setSheet(c.sheetById(id)!.copyWith(unmade: true));
    c.setSheetCells("w", 1, 1, [
      ["99"]
    ]);
    expect(c.sheetById(id)!.cells[1][2], "74");
  });

  testWidgets("made in the Studio: a long sheet from a wide one, opened",
      semanticsEnabled: false, (tester) async {
    var c = CanvasController(CanvasDocument(sheets: [source]),
        audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    await pumpDataStudio(tester, c,
        sheet: "w", size: const Size(1600, 1400), scale: 1);
    final make = find.byKey(const ValueKey("dataStudioReshapeMake"));
    await tester.ensureVisible(make);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey("dataStudioReshapeSize")))
            .data,
        "4 rows by 3 columns");
    await tester.tap(make);
    await tester.pumpAndSettle();
    expect(c.document.sheets, hasLength(2));
    expect(find.byKey(const ValueKey("dataStudioMadeFrom")), findsOneWidget,
        reason: "the new sheet is shown, saying what it is made from");
    expect(tester.takeException(), isNull);
  });

  var name = "";

  // A long sheet, a row a club a season, and another to join it with.
  var long = DataSheet(id: "l", name: "Long", cells: [
    ["Season", "Club", "Pts", "GD"],
    ["2024", "Arsenal", "74", "40"],
    ["2024", "Chelsea", "69", "20"],
    ["2025", "Arsenal", "79", "45"],
  ]);
  var grounds = DataSheet(id: "g", name: "Grounds", cells: [
    ["Team", "Ground"],
    ["Arsenal", "Emirates"],
    ["Chelsea", "Bridge"],
  ]);

  Future<CanvasController> reshaping(WidgetTester tester) async {
    var c = CanvasController(CanvasDocument(sheets: [long, grounds]),
        audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    await pumpDataStudio(tester, c,
        sheet: "l", size: const Size(1600, 1400), scale: 1);
    return c;
  }

  Future<SheetMade> make(WidgetTester tester, CanvasController c) async {
    await pressKey(tester, "dataStudioReshapeMake");
    var made = c.document.sheets.last.made!;
    // The new sheet is shown; back to the long one.
    await pressKey(tester, "dataStudioMadeOpen");
    return made;
  }

  Future<void> shape(WidgetTester tester, ReshapeKind k) =>
      pressKey(tester, "studioPill-dataStudioReshape-$k");

  testWidgets(
      "made in the Studio: long, wide, grouped and joined, each as chosen",
      semanticsEnabled: false, (tester) async {
    var c = await reshaping(tester);
    await pressKey(tester, "dataStudioReshapeKeep-1");
    expect((await make(tester, c)).keep, isNot(contains(1)));

    await shape(tester, ReshapeKind.wide);
    await pickFrom(tester, "dataStudioReshapeColumns", "Season");
    await pressKey(tester, "dataStudioReshapeValue-2");
    expect(
        find.byKey(const ValueKey("dataStudioReshapePreview")), findsOneWidget);
    var wide = await make(tester, c);
    expect((wide.kind, wide.rows, wide.columns), (ReshapeKind.wide, 1, 0));
    expect(wide.values, [2, 3]);

    await shape(tester, ReshapeKind.group);
    await pickFrom(tester, "dataStudioReshapeBy", "Season");
    await pickFrom(tester, "dataStudioReshapeHow", "Averaged");
    var group = await make(tester, c);
    expect((group.kind, group.by, group.how),
        (ReshapeKind.group, 0, Aggregate.average));

    await shape(tester, ReshapeKind.join);
    await pickFrom(tester, "dataStudioReshapeOther", "Grounds");
    await pickFrom(tester, "dataStudioReshapeOn", "Club");
    await pickFrom(tester, "dataStudioReshapeOtherOn", "Team");
    await pressKey(tester, "dataStudioReshapeMake");
    var join = c.document.sheets.last.made!;
    expect((join.kind, join.other, join.on, join.otherOn),
        (ReshapeKind.join, "g", 1, 0));
    expect(c.document.sheets.last.cells[1], contains("Emirates"));
    // Stopped, a made sheet keeps its cells and says no more where from.
    await pressKey(tester, "dataStudioMadeStop");
    expect(c.document.sheets.last.made, isNull);
    expect(c.document.sheets.last.cells[1], contains("Emirates"));
    expect(find.byKey(const ValueKey("dataStudioMadeFrom")), findsNothing);
    expect(tester.takeException(), isNull);
  });

  name = "made wide in the Studio: a column picked for the rows is no longer "
      "a value";
  testWidgets(name,
      skip: _failingYet.containsKey(name),
      semanticsEnabled: false, (tester) async {
    var c = await reshaping(tester);
    await shape(tester, ReshapeKind.wide);
    await pickFrom(tester, "dataStudioReshapeColumns", "Season");
    await pressKey(tester, "dataStudioReshapeValue-2");
    await pickFrom(tester, "dataStudioReshapeRows", "GD");
    expect((await make(tester, c)).values, [2]);
  });

  name =
      "a column put in a pivot's source: it goes on reading the same columns";
  test(name, () {
    var long = DataSheet(id: "l", name: "Long", cells: [
      ["Season", "Club", "Pts"],
      ["2024", "Arsenal", "74"],
      ["2024", "Chelsea", "69"],
      ["2025", "Arsenal", "79"],
    ]);
    var c = CanvasController(CanvasDocument(sheets: [long]),
        audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    var id = c.addMadeSheet(
        const SheetMade("l", ReshapeKind.wide, rows: 0, columns: 1, value: 2));
    var before = c.sheetById(id)!.cells;
    expect(before.first, ["Season", "Arsenal", "Chelsea"]);
    c.insertSheetColumns("l", 1);
    expect(c.sheetById(id)!.cells, before, reason: "a column before Club");
    c.insertSheetColumns("l", 0);
    expect(c.sheetById(id)!.cells, before, reason: "a column before all");
  }, skip: _failingYet[name]);

  // A 25% cell holds 0.25: grouped, a quarter and a half are three
  // quarters, whatever the column is written as.
  name = "grouped by a column in percent: the values grouped, not the shown "
      "text";
  test(name, () {
    var shares = DataSheet(
        id: "p",
        cells: cellsOf("Club\tGroup\tShare\nA\tTop\t0.25\nB\tTop\t0.5"),
        columnFormats: const {2: CellFormat(CellFormatKind.percent)});
    expect(reshaped(const SheetMade("p", ReshapeKind.group, by: 1), shares), [
      ["Group", "Share"],
      ["Top", "0.75"],
    ]);
  }, skip: _failingYet[name]);

  name = "a made sheet past a sheet's cells is held to them as it is made";
  test(name, () {
    var long = DataSheet(id: "l", cells: [
      ["Row", "Column", "Value"],
      for (var i = 0; i < 1500; i++) ["r$i", "c$i", "1"],
    ]);
    var c = CanvasController(CanvasDocument(sheets: [long]),
        audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    var id = c.addMadeSheet(
        const SheetMade("l", ReshapeKind.wide, rows: 0, columns: 1, value: 2));
    var count = c.sheetById(id)!.cells.fold(0, (n, r) => n + r.length);
    expect(count, lessThanOrEqualTo(DataSheet.maxCells));
  }, skip: _failingYet[name]);

  // A newer build's way of making a sheet, opened here: the sheet keeps
  // what it was saved with rather than being remade some other way.
  test("a made sheet of a kind this build does not know keeps its cells", () {
    var s = DataSheet.fromJson({
      "id": "m",
      "cells": [
        ["Club", "Pts"]
      ],
      "made": {"from": "l", "kind": "spiral"},
    })!;
    expect(s.made, isNull);
    expect(s.cells, [
      ["Club", "Pts"]
    ]);
  });
}
