import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_palette.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/table_design.dart';
import 'package:bruig/plugin_system/canvas/model/table_presets.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/canvas_audio_fake.dart';
import 'support/canvas_panel_helpers.dart';
import 'support/data_studio.dart';
import 'support/studio_sweep.dart';
import 'support/table_samples.dart';

// canvas_table_design_test.dart is the Data Studio's Table tab, a design
// view where cells, rows, columns or the table are picked and offered what
// suits them: a table's rules shown as named styles -- what each reaches,
// what it looks like, whether it does anything -- and the table clicked
// part by part, a style made, changed, switched off and taken away, each
// one step to undo; and every control of the tab's panels pressed once.

const league = [
  ["Club", "W", "D", "GD", "Pts"],
  ["Arsenal", "14", "4", "28", "46"],
  ["Liverpool", "13", "5", "25", "44"],
  ["Chelsea", "12", "4", "17", "40"],
];

const rules = [
  TableRule(column: "Pts", rows: ">1", look: TableCellStyle(weight: 700)),
  TableRule(
      match: "Chelsea", look: TableCellStyle(background: Color(0xFFE8645A))),
  TableRule(
      column: "GD",
      match: "99",
      look: TableCellStyle(textColor: Color(0xFF2FE08A))),
];

TableElement table0() => const TableElement(
    ElementBase(id: "t1", name: "League", width: 500, height: 220),
    rows: league,
    rules: rules);

CanvasDocument opened() =>
    CanvasDocument.fromJson(CanvasDocument(elements: [table0()]).toJson());

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and what puts it right:
/// skipped until then.
const _failingYet = <String, String>{};

/// _wrongYet are controls a sweep finds wrong today, by panel and control,
/// with the stage that puts each right; a sweep must find exactly these.
const _wrongYet = <String, Map<String, String>>{};

const _sweptRules = [
  TableRule(column: "Pts", rows: ">1", look: TableCellStyle(weight: 700)),
  TableRule(
      match: "Chelsea", look: TableCellStyle(background: Color(0xFFE8645A))),
];

final _range = CellRange.of(league.length, league.first.length);

void main() {
  group("styles in words", () {
    test("what each reaches and looks like, and a name from both", () {
      var t = table0();
      expect(ruleReach(t, t.rules[0]), "Pts column · every row");
      expect(ruleName(t, 0), "Pts · bold");
      expect(ruleName(t, 1), "“Chelsea” · red box");
      expect(ruleName(t, 2), "“99” in GD · green words");
      var named = t.copyWith(rules: [rules[0].copyWith(name: "Points bold")]);
      expect(ruleName(named, 0), "Points bold");
    });

    test("a rule that only sets the words' height in the cell says so", () {
      var t = table0().copyWith(rules: const [
        TableRule(
            column: "Pts",
            look: TableCellStyle(verticalAlign: VerticalAlignSpec.top))
      ]);
      expect(ruleName(t, 0), "Pts · to the top");
    });

    test("a style that finds nothing, or shows nothing, is said to", () {
      var t = table0();
      expect(ruleIdle(t, t.rules[0]), isNull);
      expect(ruleIdle(t, t.rules[2]), "“99” is nowhere it looks");
      expect(ruleIdle(t, const TableRule(column: "Pts")),
          "It changes nothing you can see");
      expect(ruleIdle(t, const TableRule(rows: "40")), "It reaches no cells");
    });

    test("rows as words, the header counted as row 1", () {
      expect(spanWords("", "row", header: true), "every row");
      expect(spanWords("1", "row", header: true), "the header");
      expect(spanWords(">1", "row", header: true), "every row but the header");
      expect(spanWords("19:21", "row", header: true), "18th to 20th");
      expect(spanWords("6", "row", header: true), "5th");
      expect(spanWords("4:6", "column"), "columns 4–6");
      expect(spanWords("x", "row"), contains("can't be read"));
      expect([
        for (var n in [1, 2, 3, 4, 11, 12, 13, 21, 22, 101])
          spanWords("${n + 1}", "row", header: true)
      ], [
        "1st",
        "2nd",
        "3rd",
        "4th",
        "11th",
        "12th",
        "13th",
        "21st",
        "22nd",
        "101st"
      ]);
    });

    test("the styles on a cell in the order they apply; grouped", () {
      var t = table0();
      expect(rulesAt(t, 3, 4), [0]);
      expect(rulesAt(t, 3, 0), [1]);
      expect(rulesAt(t, 0, 4), isEmpty, reason: "the header is not >1");
      expect(rulesOnColumn(t, 4), [0]);
      expect(rulesOnRow(t, 3), [0, 1]);
      expect(ruleCells(t, t.rules[1]), [(3, 0)]);
      expect([for (var (n, i) in ruleGroups(t)) "$n $i"],
          ["Columns [0, 2]", "Words anywhere [1]"]);
    });

    // Each part of a look the full table's rules set, set alone: named and
    // shown, or one of the parts that change nothing on their own. A new
    // part fails here until it is put in words or said to be one of those.
    test("every part of a look is put in words, or changes nothing alone", () {
      var looks = [
        for (var r
            in jsonDecode(jsonEncode(fullTable(table0()).props()))["rules"]
                as List)
          (r as Map)["style"] as Map<String, dynamic>
      ];
      var parts = {for (var l in looks) ...l};
      // A border shows only with its colour, width and sides together.
      const border = {"bc", "bw", "sides"};
      const nothingAlone = {"r", "inset", "fill", "minw", "minh", "nx", "ny"};
      // What a rule of [look] alone is called, and whether it shows.
      (String, bool) said(Map<String, dynamic> look) {
        var t = table0()
            .copyWith(rules: [TableRule(look: TableCellStyle.fromJson(look))]);
        return (ruleName(t, 0), ruleIdle(t, t.rules[0]) == null);
      }

      var wrong = <String>[];
      void check(String part, Map<String, dynamic> look, bool shows) {
        var (name, shown) = said(look);
        if (name.endsWith("no change") == shows || shown != shows) {
          wrong.add("$part: “$name”${shown ? "" : ", not shown"}");
        }
      }

      for (var MapEntry(:key, :value) in parts.entries) {
        check(key, {key: value},
            !border.contains(key) && !nothingAlone.contains(key));
      }
      check("a border", {for (var k in border) k: parts[k]}, true);
      expect(wrong, isEmpty);
    });

    test("a switched-off style draws nothing", () {
      var r = rules[1].copyWith(name: "Bottom club", off: true);
      var t = table0();
      expect(t.lookAt(3, 0).style?.background, const Color(0xFFE8645A));
      var off = t.copyWith(rules: [t.rules[0], r, t.rules[2]]);
      expect(off.lookAt(3, 0).style, isNull);
    });
  });

  group("styles that follow, and numbers", () {
    test("a style follows its team when the rows change order", () {
      var t = table0().copyWith(rules: [
        const TableRule(
            keys: ["Liverpool"],
            keyColumn: "Club",
            look: TableCellStyle(background: Color(0xFF2FE08A))),
      ]);
      expect(t.lookAt(2, 1).style?.background, const Color(0xFF2FE08A));
      expect(t.lookAt(1, 1).style, isNull);
      var moved =
          t.copyWith(rows: [league[0], league[2], league[1], league[3]]);
      expect(moved.lookAt(1, 1).style?.background, const Color(0xFF2FE08A));
      expect(moved.lookAt(2, 1).style, isNull);
      expect(
          ruleReach(t, t.rules[0]), "every column · Liverpool, wherever it is");
      expect(ruleName(t, 0), "Liverpool's row · green box");
    });

    test("a number condition reaches only the rows that have it", () {
      var t = table0().copyWith(rules: [
        const TableRule(
            column: "Pts",
            when: TableWhen("Pts", CompareOp.atLeast, 44),
            look: TableCellStyle(weight: 700)),
      ]);
      expect(ruleCells(t, t.rules[0]), [(1, 4), (2, 4)]);
      expect(ruleReach(t, t.rules[0]),
          "Pts column · every row · where Pts is 44 or more");
      expect(ruleName(t, 0), "Pts is 44 or more · bold");
    });

    // A real minus is what a typed "−1" holds: the sort and a number
    // condition read it as the drawing does, a number below nought.
    test("a real minus reads as a minus in the sort and a number condition",
        () {
      var t = table0().copyWith(rows: [
        ["Club", "GD"],
        ["Arsenal", "−5"],
        ["Chelsea", "3"],
        ["Spurs", "−1"],
      ]);
      var sheet = DataSheet(id: "s", name: "S", cells: t.rows);
      var order = viewRows(sheet,
          SheetLink("s", CellRange.of(4, 2), sortBy: 1, descending: false));
      expect([for (var r in order) sheet.raw(r, 1)], ["−5", "−1", "3"]);
      var below = t.copyWith(rules: const [
        TableRule(when: TableWhen("GD", CompareOp.atMost, -1)),
      ]);
      expect({for (var (r, _) in ruleCells(below, below.rules[0])) r}, {1, 3});
    });

    test("a cell reads as a number or a yes however it is written", () {
      for (var (said, n) in [
        ("−3", -3.0),
        ("+3", 3.0),
        ("£1,200", 1200.0),
        ("−\$2.50", -2.5),
        ("45%", 45.0),
        (" 7 ", 7.0),
      ]) {
        expect(tableNumber(said), n, reason: said);
      }
      for (var said in ["Team 2", "3, 5, 8", "1,2", "Infinity", "1e999", ""]) {
        expect(tableNumber(said), isNull, reason: said);
      }
      for (var (said, yes) in [
        ("Yes", true),
        ("✔", true),
        ("on", true),
        ("1", true),
        ("no", false),
        ("✘", false),
        ("off", false),
        ("0", false),
      ]) {
        expect(tableYesNo(said), yes, reason: said);
      }
      expect(tableYesNo("maybe"), isNull);
    });

    test("what a click offers", () {
      var t = table0();
      expect(keyColumnOf(t), 0);
      expect([
        for (var o in reachOptions(t, const TablePart.cell(2, 4))) o.label
      ], [
        "Liverpool's Pts, wherever Liverpool is",
        "Liverpool's row, wherever Liverpool is",
        "The 2nd row, whoever is there",
        "The Pts column",
        "Pts 44 or more",
        "Rows where Pts is 44 or more",
      ]);
      expect(reachOptions(t, const TablePart.cell(2, 4))[4].rule.when,
          const TableWhen("Pts", CompareOp.atLeast, 44),
          reason: "the condition offered is the cell's own number");
      expect([
        for (var o in reachOptions(t, const TablePart.row(1), rows: [1, 2, 3]))
          o.label
      ], [
        "1st to 3rd, whoever is there",
        "Arsenal, Liverpool and Chelsea, wherever they are",
      ]);
      var form = TableElement(const ElementBase(id: "f"), rows: const [
        ["Team", "Form"],
        ["A", "W W L"],
      ]);
      expect(reachOptions(form, const TablePart.cell(1, 1)).map((o) => o.label),
          containsAll(["Every “W” in Form", "Every “L” in Form"]));
    });
  });

  group("the Table tab", () {
    // The sidebar's sections open, as these tests are of what each control
    // does; where they are folded is the sidebar's own test.
    setUp(() => CanvasSection.openAll = true);
    tearDown(() => CanvasSection.openAll = false);
    late CanvasController c;
    TableElement table() => c.document.elementById("t1") as TableElement;

    Future<void> studio(WidgetTester tester, {double scale = 1.25}) async {
      c = CanvasController(opened(), audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      await pumpDataStudio(tester, c, view: "t1", tab: "table", scale: scale);
    }

    /// at is where a cell, a column tab (row -1) or a row tab (col -1) is
    /// on the stage, laid out as the stage lays it out.
    Offset at(WidgetTester tester, int row, int col) {
      var stage = find.byKey(const ValueKey("tableDesignStage"));
      var origin = tester.getTopLeft(stage);
      var width = tester.getSize(stage).width;
      var t = table();
      var rect = Rect.fromLTWH(0, 0, t.width, t.height);
      var k = ((width - 16 * 2 - 22 - 6) / t.width).clamp(0.1, 1.25);
      var w = tableColumnWidths(t, rect), h = tableRowHeights(t, rect);
      double sum(List<double> v, int n) =>
          v.take(math.max(0, n)).fold(0.0, (a, b) => a + b);
      const o = 16.0 + 22 + 6;
      var x = col < 0 ? 16 + 11.0 : o + (sum(w, col) + w[col] / 2) * k;
      var y = row < 0 ? 16 + 11.0 : o + (sum(h, row) + h[row] / 2) * k;
      return origin + Offset(x, y);
    }

    String title(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey("tableDesignTitle")))
        .data!;

    testWidgets("parts clicked: the table, a column, a row, a cell",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      expect(find.byKey(const ValueKey("tableDesignStage")), findsOneWidget);
      expect(title(tester), "League");
      // Every style listed, the idle one marked.
      expect(find.byKey(const ValueKey("tableStyle-0")), findsOneWidget);
      expect(find.byKey(const ValueKey("tableStyleIdle-2")), findsOneWidget);
      expect(find.byKey(const ValueKey("tableStyleIdle-0")), findsNothing);

      await tester.tapAt(at(tester, -1, 4));
      await tester.pumpAndSettle();
      expect(title(tester), "Pts");
      expect(find.byKey(const ValueKey("tableStyle-0")), findsOneWidget);

      await tester.tapAt(at(tester, 3, -1));
      await tester.pumpAndSettle();
      expect(title(tester), "Row 4");

      await tester.tapAt(at(tester, 3, 0));
      await tester.pumpAndSettle();
      expect(title(tester), "Cell A4");
      expect(find.byKey(const ValueKey("tableStyle-1")), findsOneWidget,
          reason: "the Chelsea style is on it");
      expect(find.byKey(const ValueKey("tableStyle-0")), findsNothing);

      // Esc goes up: the cell to its column, the column to the table.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(title(tester), "Club");
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(title(tester), "League");
      expect(tester.takeException(), isNull);
    });

    testWidgets("a style made for a column, changed, switched off, deleted",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      await tester.tapAt(at(tester, -1, 3));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("tableDesignStyleColumn")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("tableReach-0")));
      await tester.pumpAndSettle();
      expect(table().rules.length, 4);
      expect(table().rules[3].column, "GD");
      expect(table().rules[3].rows, ">1");
      expect(title(tester), "GD · gold fill");

      // A fill picked: the GD cells take it, on the canvas too. Its
      // palette opens under it first.
      final field = find.byKey(const ValueKey("tableStyleFill"));
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      final fill = find.byKey(const ValueKey("tableStyleFill-2fe08a"));
      await tester.ensureVisible(fill);
      await tester.tap(fill);
      await tester.pumpAndSettle();
      expect(table().rules[3].look.background, const Color(0xFF2FE08A));
      expect(table().lookAt(1, 3).style?.background, const Color(0xFF2FE08A));
      expect(title(tester), "GD · green fill");

      // Named.
      final name = find.descendant(
          of: find.byKey(const ValueKey("tableStyleName-3")),
          matching: find.byType(TextField));
      await tester.ensureVisible(name);
      await tester.enterText(name, "Goal difference");
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(table().rules[3].name, "Goal difference");

      // Switched off, then on, from the table's list.
      final off = find.byKey(const ValueKey("tableStyleOff"));
      await tester.ensureVisible(off);
      await tester.tap(off);
      await tester.pumpAndSettle();
      expect(table().rules[3].off, isTrue);
      expect(table().lookAt(1, 3).style, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final eye = find.byKey(const ValueKey("tableStyleEye-3"));
      await tester.ensureVisible(eye);
      await tester.tap(eye);
      await tester.pumpAndSettle();
      expect(table().rules[3].off, isFalse);

      // Moved earlier, then deleted; each an undo step.
      await tester.tap(find.byKey(const ValueKey("tableStyle-3")));
      await tester.pumpAndSettle();
      final earlier = find.byKey(const ValueKey("tableStyleEarlier"));
      await tester.ensureVisible(earlier);
      await tester.tap(earlier);
      await tester.pumpAndSettle();
      expect(table().rules[2].name, "Goal difference");
      final delete = find.byKey(const ValueKey("tableStyleDelete"));
      await tester.ensureVisible(delete);
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(table().rules.length, 3);
      c.undo();
      await tester.pumpAndSettle();
      expect(table().rules.length, 4);
      expect(table().rules[2].name, "Goal difference");
      expect(tester.takeException(), isNull);
    });

    testWidgets("the table's own look: a stepper is one step to undo",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      var before = table().cornerRadius;
      await typeNumber(tester, "tableSlider-Corners", "20");
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(table().cornerRadius, isNot(before));
      c.undo();
      await tester.pumpAndSettle();
      expect(table().cornerRadius, before);
    });

    // Everything about the table is in this tab, not the Sheet tab's side
    // panel -- its rows and their order, its
    // header column, outline, columns, typefaces, padding by side, its
    // colours from the canvas, and how it arrives.
    testWidgets("the table's settings moved here: each one does something",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      Future<void> tap(String key) async {
        var f = find.byKey(ValueKey(key));
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      Future<void> pick(String key, String choice) async {
        await tap(key);
        await tester.tap(find.text(choice).last);
        await tester.pumpAndSettle();
      }

      // Its rows: by points, the top three, only where W is over 12.
      await pick("tableRowsSort", "Pts (E)");
      expect(table().sheet!.sortBy, 4);
      await tap("studioPill-tableRowsOrder-false");
      expect(table().sheet!.descending, isFalse);
      // The first column can keep its place while the rows move.
      await tap("studioPill-tableRowsNumbering-true");
      expect(table().sheet!.numbering, isTrue);
      expect(table().rows.skip(1).map((r) => r[0]),
          ["Arsenal", "Liverpool", "Chelsea"],
          reason: "the first column read down the sheet's own rows");
      expect(table().rows[1][4], "40", reason: "Chelsea's points, first");
      await tap("studioPill-tableRowsNumbering-false");
      await tap("studioPill-tableRowsTop-5");
      await typeNumber(tester, "tableRowsHowMany", "3");
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(table().sheet!.top, 3);
      expect(table().rows.skip(1).map((r) => r[0]),
          ["Chelsea", "Liverpool", "Arsenal"]);
      await pick("tableRowsWhere", "W (B)");
      await tester.enterText(find.byKey(const ValueKey("tableRowsIs")), ">12");
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(table().sheet!.where, ">12");
      expect(table().rows.skip(1).map((r) => r[0]), ["Liverpool", "Arsenal"]);
      expect(c.document.sheets.single.cells, hasLength(4),
          reason: "the sheet isn't changed");
      // The look.
      await tap("tableHeaderColumn");
      expect(table().headerColumn, isTrue);
      var outline = table().showOutline;
      await tap("tableOutline");
      expect(table().showOutline, !outline);
      await tap("studioPill-tableColumns-ColumnSizing.even");
      expect(table().evenColumns, isFalse);
      await tap("studioPill-tableColumns-ColumnSizing.fit");
      expect(table().evenColumns, isTrue);
      await pick("tableCellFont", "Georgia");
      expect(table().cellSpec.fontFamily, "Georgia");
      await tap("studioPill-tablePadSides-false");
      expect(table().evenPadding, isFalse);
      expect(find.byKey(const ValueKey("tableSlider-Top")), findsOneWidget);
      await tap("studioPill-tablePadSides-true");
      expect(table().evenPadding, isTrue);
      var before = jsonEncode(table().toJson());
      await tap("tableDesignMatchCanvas");
      expect(jsonEncode(table().toJson()), isNot(before),
          reason: "its colours taken from the canvas");
      // How it arrives.
      await tap("studioPill-tableTurn-${TableTurn.rows}");
      expect(table().turn, TableTurn.rows);
      // The header's typeface, from the header picked.
      await tester.tapAt(at(tester, 0, -1));
      await tester.pumpAndSettle();
      await pick("tableHeaderFont", "Oswald");
      expect(table().headerSpec.fontFamily, "Oswald");
      expect(tester.takeException(), isNull);
    });

    // The six styles, in both tabs.
    testWidgets("a style for the whole table: its header, cells and corners",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      final poster = find.byKey(const ValueKey("dataStyle-Poster"));
      await tester.ensureVisible(poster);
      await tester.pumpAndSettle();
      await tester.tap(poster);
      await tester.pumpAndSettle();
      expect(table().dataStyle, "Poster");
      expect(table().headerFill, const Color(0xFF2667FF));
      expect(table().headerSpec.color, const Color(0xFFFFFFFF));
      expect(table().cornerRadius, 8);
      expect(table().rules, hasLength(rules.length),
          reason: "its own styles stay");
      expect(tester.takeException(), isNull);
    });

    // The cell types beyond words -- small lines, ticks, part-filled
    // circles, up or down, merged repeats -- and headings across.
    test("cells drawn by their column's kind, none written for none", () {
      var t = const TableElement(ElementBase(id: "t", width: 600, height: 300),
          rows: [
            ["Group", "Club", "Form", "TV", "Cover", "Moved"],
            ["TOP", "", "", "", "", ""],
            ["Europe", "Arsenal", "3, 4, 7", "yes", "4", "+2"],
            ["Europe", "Chelsea", "2, 5", "no", "1", "-1"],
            ["Rest", "Spurs", "nothing", "maybe", "?", "0"],
          ],
          columnKinds: {
            0: TableCellKind.merge,
            2: TableCellKind.spark,
            3: TableCellKind.ticks,
            4: TableCellKind.harvey,
            5: TableCellKind.change
          },
          groupRows: true,
          grid: TableGrid.all);
      expect(
          const TableElement(ElementBase(id: "x"))
              .toJson()
              .containsKey("columnKinds"),
          isFalse);
      var recorder = ui.PictureRecorder();
      paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 600, 300), t);
      recorder.endRecording().dispose();
      // What a kind can't read is written instead.
      var canvas = ui.Canvas(ui.PictureRecorder());
      const box = Rect.fromLTWH(0, 0, 80, 20);
      var spec = t.cellSpec;
      expect(
          paintCellKind(canvas, TableCellKind.spark, "3, 4, 7", spec, box, t),
          isTrue);
      expect(
          paintCellKind(canvas, TableCellKind.spark, "nothing", spec, box, t),
          isFalse);
      expect(paintCellKind(canvas, TableCellKind.ticks, "maybe", spec, box, t),
          isFalse);
      expect(
          paintCellKind(canvas, TableCellKind.ticks, "", spec, box, t), isTrue);
      expect(paintCellKind(canvas, TableCellKind.harvey, "?", spec, box, t),
          isFalse);
      expect(paintCellKind(canvas, TableCellKind.change, "-1", spec, box, t),
          isTrue);
    });

    testWidgets("a column's cells shown as ticks; rows as headings across",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      await tester.tapAt(at(tester, -1, 2));
      await tester.pumpAndSettle();
      final kind = find.byKey(const ValueKey("tableColumnKind"));
      await tester.ensureVisible(kind);
      await tester.pumpAndSettle();
      await tester.tap(kind);
      await tester.pumpAndSettle();
      await tester.tap(find.text("Part-filled circles").last);
      await tester.pumpAndSettle();
      expect(table().columnKinds, {2: TableCellKind.harvey});
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final groups =
          find.byKey(const ValueKey("studioPill-tableGroupRows-true"));
      await tester.ensureVisible(groups);
      await tester.pumpAndSettle();
      await tester.tap(groups);
      await tester.pumpAndSettle();
      expect(table().groupRows, isTrue);
      expect(tester.takeException(), isNull);
    });

    // Plans as cards apart, one
    // raised under a ribbon.
    testWidgets("columns as cards: one raised, its ribbon's words",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      final cards = find.byKey(const ValueKey("studioPill-tableCards-true"));
      await tester.ensureVisible(cards);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("tablePicked")), findsNothing);
      await tester.tap(cards);
      await tester.pumpAndSettle();
      expect(table().cards, isTrue);
      final picked = find.byKey(const ValueKey("tablePicked"));
      await tester.ensureVisible(picked);
      await tester.pumpAndSettle();
      await tester.tap(picked);
      await tester.pumpAndSettle();
      await tester.tap(find.text(league.first[2]).last);
      await tester.pumpAndSettle();
      expect(table().picked, 2);
      final ribbon = find.byKey(const ValueKey("tableRibbon"));
      await tester.ensureVisible(ribbon);
      await tester.enterText(
          find.descendant(of: ribbon, matching: find.byType(TextField)),
          "Best value");
      await tester.pumpAndSettle();
      expect(table().ribbon, "Best value");
      expect(tester.takeException(), isNull);
    });

    test("cards are laid out where a click finds them, and drawn", () {
      var t = const TableElement(ElementBase(id: "t", width: 600, height: 300),
          rows: [
            ["", "Basic", "Plus", "Pro"],
            ["Live", "yes", "yes", "yes"],
            ["Replays", "no", "yes", "yes"],
            ["Adverts", "yes", "no", "no"],
          ]);
      expect(t.toJson().containsKey("cards"), isFalse);
      var plans = tableKinds.firstWhere((k) => k.id == "plans");
      var made = presetTable(plans.presets.first, t);
      expect((made.cards, made.picked, made.ribbon), (true, 2, "Most popular"));
      expect(made.columnKinds, {
        1: TableCellKind.ticks,
        2: TableCellKind.ticks,
        3: TableCellKind.ticks
      });
      // Another design takes the cards off.
      expect(presetTable(plans.presets.last, made).cards, isFalse);

      // The columns where the plain table has them; the first row takes in
      // the room over the raised card, so the rows still fill the table.
      const box = Rect.fromLTWH(0, 0, 600, 300);
      expect(tableColumnWidths(made, box), tableColumnWidths(t, box));
      var plain = tableRowHeights(t, box), carded = tableRowHeights(made, box);
      expect(carded.fold(0.0, (a, b) => a + b), closeTo(300, 0.01));
      expect(carded.first, greaterThan(plain.first));
      expect(tableRowHeights(made.copyWith(noPicked: true), box), plain);
      // Its ribbon's words drawn: each style's cards are drawn by the test
      // of every design.
      var full = ui.PictureRecorder();
      paintTable(ui.Canvas(full), box, made);
      full.endRecording().dispose();
      // As small as a gallery's thumbnail: the ribbon's words left out
      // rather than set at a size below nothing (found in the gallery).
      var recorder = ui.PictureRecorder();
      paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 90, 60), made);
      recorder.endRecording().dispose();
    });

    // The Table tab's gallery of designs,
    // drawn with the table's own cells.
    testWidgets("a design from the gallery: a kind, a design, used",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      var before = table().rules.length;
      await tester.tap(find.byKey(const ValueKey("tableDesignGallery")));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("tableKind-league")), findsOneWidget);
      // No yes-and-no column here: Plans' cards can still be drawn, its
      // ticks say what they need.
      await tester.tap(find.byKey(const ValueKey("tableKind-plans")));
      await tester.pumpAndSettle();
      expect(find.textContaining("Needs a column of yes and no"), findsWidgets);
      await tester.tap(find.byKey(const ValueKey("tableGalleryBack")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("tableKind-heat")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("tablePreset-0")));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<Text>(find.byKey(const ValueKey("tableGalleryTitle")))
              .data,
          "Heatmap table · Shaded by column");
      await tester.tap(find.byKey(const ValueKey("tableGalleryApply")));
      await tester.pumpAndSettle();
      expect(table().columnKinds.values.toSet(), {TableCellKind.heat});
      expect(table().rules, hasLength(before), reason: "its own styles kept");
      expect(table().rows, league, reason: "the cells kept");
      // A league design adds its own styles, named; another replaces them.
      await tester.tap(find.byKey(const ValueKey("tableDesignGallery")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("tableKind-league")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("tablePreset-1")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("tableGalleryApply")));
      await tester.pumpAndSettle();
      expect(table().rules.where((r) => r.fromDesign), hasLength(1));
      expect(table().columnKinds, isEmpty, reason: "the heat design replaced");
      c.undo();
      await tester.pumpAndSettle();
      expect(table().columnKinds.values.toSet(), {TableCellKind.heat});
      expect(tester.takeException(), isNull);
    });

    test("a column of ones and noughts is a count, not ticks", () {
      var t = const TableElement(ElementBase(id: "t"), rows: [
        ["Club", "Draws", "Live"],
        ["Arsenal", "1", "on"],
        ["Chelsea", "0", "off"],
        ["Spurs", "1", "on"],
      ]);
      var ticks = tableKinds
          .firstWhere((k) => k.id == "compare")
          .presets
          .firstWhere((p) => p.name == "Ticks");
      expect(presetTable(ticks, t).columnKinds, {2: TableCellKind.ticks});
    });

    test("every design applies to a table of every kind of column, and draws",
        () {
      var t = const TableElement(ElementBase(id: "t", width: 600, height: 300),
          rows: [
            ["Club", "Form", "Live", "Cover", "Moved", "Trend", "Pts"],
            ["Arsenal", "W W D", "yes", "4", "+2", "3, 5, 8", "46"],
            ["Chelsea", "L W W", "no", "2", "-1", "4, 4, 6", "40"],
            ["Spurs", "D L L", "yes", "0", "0", "6, 5, 3", "29"],
          ]);
      var shape = TableShape(t);
      TableElement made(String kind, String name) => presetTable(
          tableKinds
              .firstWhere((k) => k.id == kind)
              .presets
              .firstWhere((p) => p.name == name),
          t);
      // Each design finds the column it is for.
      expect({for (var r in made("league", "With form").rules) r.column},
          {"Form", "Pts"});
      expect(made("compare", "Ticks").columnKinds, {2: TableCellKind.ticks});
      expect(
          made("compare", "How much").columnKinds, {3: TableCellKind.harvey});
      expect(made("charts", "Up and down").columnKinds.keys, contains(4));
      expect(
          made("charts", "Sparklines").columnKinds, {5: TableCellKind.spark});
      expect(made("league", "Newspaper").rules.single.column, "Pts");
      for (var k in tableKinds) {
        for (var p in k.presets) {
          expect(p.needs?.call(shape), isNull, reason: "${k.name} · ${p.name}");
          var made = presetTable(p, t);
          expect(made.rows, t.rows);
          for (var st in dataStyles) {
            var recorder = ui.PictureRecorder();
            paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 600, 300),
                tableInStyle(made, st));
            recorder.endRecording().dispose();
          }
        }
      }
    });

    test("no two designs make the same table of every kind of table", () {
      const b = ElementBase(id: "t");
      var tables = const [
        TableElement(b, rows: [
          ["Club", "Form", "Live", "Cover", "Moved", "Trend", "Pts"],
          ["Arsenal", "W W D", "yes", "4", "+2", "3, 5, 8", "46"],
          ["Chelsea", "L W W", "no", "2", "-1", "4, 4, 6", "40"],
        ]),
        TableElement(b, rows: [
          ["Item", "2024", "2025", "Change"],
          ["Income", "", "", ""],
          ["Sales", "120", "140", "+20"],
          ["Fees", "30", "25", "-5"],
        ]),
        TableElement(b, rows: [
          ["Measure", "Target", "Now", "vs", "Done"],
          ["Sales", "100", "110", "+10", "4"],
          ["Churn", "5", "7", "-2", "1"],
        ]),
      ];
      var made = <String, String>{};
      for (var k in tableKinds) {
        for (var p in k.presets) {
          var key = [
            for (var t in tables) jsonEncode(presetTable(p, t).toJson())
          ].join();
          var name = "${k.name} · ${p.name}";
          expect(made[key], isNull,
              reason: "$name makes what ${made[key]} does");
          made[key] = name;
        }
      }
    });

    test("a style gives its name, and a chart its own ground", () {
      expect(tableInStyle(table0(), dataStyleNamed("Report")!).dataStyle,
          "Report");
      var ch = chartInStyle(const ChartElement(ElementBase(id: "c")),
          dataStyleNamed("Broadcast")!);
      expect(ch.style, "Broadcast");
      expect(ch.ground, const Color(0xFF0B1022));
      expect(
          const ChartElement(ElementBase(id: "c"))
              .toJson()
              .containsKey("panel"),
          isFalse);
    });

    testWidgets("New style by pointing: a team's row that goes with it",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      final add = find.byKey(const ValueKey("tableDesignNewStyle"));
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(title(tester), "New style");
      await tester.tapAt(at(tester, 2, 2));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("tableReach-0")), findsOneWidget);
      // Liverpool's row, following.
      await tester.tap(find.byKey(const ValueKey("tableReach-1")));
      await tester.pumpAndSettle();
      var made = table().rules.last;
      expect(made.keys, ["Liverpool"]);
      expect(made.keyColumn, "Club");
      expect(made.look.background.a, greaterThan(0),
          reason: "it shows at once");
      expect(find.byKey(const ValueKey("tableNewDone")), findsOneWidget);
      // Kept to its place instead, then followed again.
      final keep = find.byKey(const ValueKey("tableStyleKeep"));
      await tester.ensureVisible(keep);
      await tester.tap(keep);
      await tester.pumpAndSettle();
      expect(table().rules.last.keys, isEmpty);
      expect(table().rules.last.rows, "3");
      final follow = find.byKey(const ValueKey("tableStyleFollow"));
      await tester.ensureVisible(follow);
      await tester.tap(follow);
      await tester.pumpAndSettle();
      expect(table().rules.last.keys, ["Liverpool"]);
      final done = find.byKey(const ValueKey("tableNewDone"));
      await tester.ensureVisible(done);
      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(title(tester), "League");
      expect(tester.takeException(), isNull);
    });

    testWidgets("rows picked with shift; a number condition; copy and paste",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      await tester.tapAt(at(tester, 1, -1));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.tapAt(at(tester, 2, -1));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pumpAndSettle();
      expect(title(tester), "2 rows");
      await tester.tap(find.byKey(const ValueKey("tableDesignStyleRows")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey("tableReach-0")));
      await tester.pumpAndSettle();
      expect(table().rules.last.rows, "2:3");
      var made = table().rules.length - 1;

      // A number condition added to it.
      final when = find.byKey(const ValueKey("tableStyleWhenAdd"));
      await tester.ensureVisible(when);
      await tester.tap(when);
      await tester.pumpAndSettle();
      expect(table().rules[made].when?.column, "Pts");
      final value = find.descendant(
          of: find.byKey(ValueKey("tableStyleWhenValue-$made")),
          matching: find.byType(TextField));
      await tester.ensureVisible(value);
      await tester.enterText(value, "45");
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(table().rules[made].when?.value, 45);
      expect(ruleCells(table(), table().rules[made]).map((p) => p.$1).toSet(),
          {1});

      // Its look copied onto the bold Pts style.
      final copy = find.byKey(const ValueKey("tableStyleCopy"));
      await tester.ensureVisible(copy);
      await tester.tap(copy);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey("tableStyle-0"));
      await tester.ensureVisible(first);
      await tester.tap(first);
      await tester.pumpAndSettle();
      final paste = find.byKey(const ValueKey("tableStylePaste"));
      await tester.ensureVisible(paste);
      await tester.tap(paste);
      await tester.pumpAndSettle();
      expect(table().rules[0].look.background,
          table().rules[made].look.background);
      expect(tester.takeException(), isNull);
    });

    testWidgets("a column's edge dragged: it widens, its neighbour narrows",
        semanticsEnabled: false, (tester) async {
      await studio(tester);
      var stage = find.byKey(const ValueKey("tableDesignStage"));
      var t = table();
      var rect = Rect.fromLTWH(0, 0, t.width, t.height);
      var w = tableColumnWidths(t, rect);
      var width = tester.getSize(stage).width;
      var k = ((width - 16 * 2 - 22 - 6) / t.width).clamp(0.1, 1.25);
      var edge = tester.getTopLeft(stage) +
          Offset(16.0 + 22 + 6 + w[0] * k, 16 + 11.0);
      await tester.dragFrom(edge, const Offset(40, 0));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      var after = table().columnWidths;
      expect(after.length, w.length);
      expect(after[0], greaterThan(w[0] + 20));
      expect(after[1], lessThan(w[1] - 20));
      expect(after[2], closeTo(w[2], 0.01));
      c.undo();
      await tester.pumpAndSettle();
      expect(table().columnWidths, isEmpty);
    });

    for (var scale in [0.65, 1.0, 1.5]) {
      testWidgets("nothing overflows at text size $scale",
          semanticsEnabled: false, (tester) async {
        await studio(tester, scale: scale);
        for (var (row, col) in [(-1, 2), (2, -1), (0, -1), (3, 0)]) {
          await tester.tapAt(at(tester, row, col));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey("tableStyle-1")));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey("tableSlider-Nudge down")),
            findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  // A chart in a style titles itself in the style's weight; a table in the
  // same style heads its columns in it too, so the two match on a page.
  test("a table in a style heads its columns in the style's weight", () {
    for (var style in dataStyles) {
      expect(tableInStyle(table0(), style).headerSpec.weight, style.headWeight,
          reason: style.name);
    }
  });

  // jsonDecode reads 1e999 as infinity, and so does a cell's number: the
  // Table tab says either, as it says any other number.
  test("infinity in a cell or a number condition is said, never thrown", () {
    const big = TableWhen("Pts", CompareOp.atLeast, double.infinity);
    expect(whenWords(big), contains("Pts"));
    var t = table0().copyWith(rows: [
      ...league,
      ["Spurs", "1", "1", "1", "Infinity"],
    ], rules: [
      const TableRule(column: "Pts", when: big)
    ]);
    expect(ruleName(t, 0), isNotEmpty);
    expect(ruleReach(t, t.rules[0]), isNotEmpty);
    expect(reachOptions(t, const TablePart.cell(4, 4)), isNotEmpty);
  });

  // Every setting of the full table is dressed by a style or by the
  // canvas's colours, or is one they carry as it was: a new setting fails
  // here until it is said to be one or the other.
  test(
      "a style and the canvas's colours dress a table's colours, carry the rest",
      () {
    Map<String, dynamic> saved(TableElement t) =>
        jsonDecode(jsonEncode(t.props())) as Map<String, dynamic>;
    var full = fullTable(table0());
    var was = saved(full);
    const colours = {
      "headerFill",
      "cellFill",
      "headerFade",
      "cellFade",
      "zebraFill",
      "gridColor",
      "headerSpec",
      "cellSpec",
      "style",
    };
    const carried = {
      "rows",
      "headerRow",
      "headerCol",
      "noOutline",
      "zebra",
      "grid",
      "gridWidth",
      "pad",
      "padTop",
      "padRight",
      "padBottom",
      "padLeft",
      "picScale",
      "cols",
      "headerRatio",
      "rules",
      "hiddenHeaders",
      "anim",
      "turn",
      "columnKinds",
      "groupRows",
      "cards",
      "picked",
      "ribbon",
    };
    // Each way of dressing a table: the settings it dresses, and the
    // tables it makes (a style's in every style, as one may leave a
    // setting as it was).
    var ways = {
      "a style": (
        {...colours, "cr"},
        [for (var s in dataStyles) saved(tableInStyle(full, s))]
      ),
      "the canvas's colours": (
        colours,
        [
          // A light accent, as the full table heads its columns in white.
          saved(tableInColours(
              full, const CanvasColours(Color(0xFF202020), Color(0xFFFFEB3B))))
        ]
      ),
    };
    bool same(Map<String, dynamic> t, String k) =>
        jsonEncode(t[k]) == jsonEncode(was[k]);
    var wrong = <String>[
      for (var k in was.keys)
        if (!colours.contains(k) && k != "cr" && !carried.contains(k))
          "$k: neither dressed nor carried",
      for (var MapEntry(key: way, value: (dresses, made)) in ways.entries) ...[
        for (var k in dresses)
          if (made.every((t) => same(t, k))) "$k left as it was by $way",
        for (var t in made)
          for (var k in was.keys)
            if (!dresses.contains(k) && !same(t, k)) "$k changed by $way",
      ],
    ];
    expect(wrong, isEmpty);
  });

  // Heat, ticks, the ribbon and rises and falls read their colours from
  // the table's data style: matched to the canvas, it has none left.
  test("a table matched to the canvas's colours keeps no data style's", () {
    var styled = tableInStyle(table0(), dataStyleNamed("Broadcast")!);
    var matched = tableInColours(
        styled, const CanvasColours(Color(0xFFEEEEEE), Color(0xFFE91E63)));
    expect(dataStyleNamed(matched.dataStyle), isNull);
  });

  // A design says how the table looks, the next design replaces it: none
  // of the first's choices are left under the second.
  test("a design over another leaves nothing of the first", () {
    const t =
        TableElement(ElementBase(id: "t", width: 600, height: 300), rows: [
      ["Club", "Form", "Live", "Cover", "Moved", "Trend", "Pts"],
      ["Arsenal", "W W D", "yes", "4", "+2", "3, 5, 8", "46"],
      ["Chelsea", "L W W", "no", "2", "-1", "4, 4, 6", "40"],
    ]);
    var designs = [
      for (var k in tableKinds)
        for (var p in k.presets) ("${k.name} · ${p.name}", p)
    ];
    var left = <String>[];
    for (var (first, a) in designs) {
      var over = presetTable(a, t);
      for (var (second, b) in designs) {
        if (jsonEncode(presetTable(b, over).toJson()) !=
            jsonEncode(presetTable(b, t).toJson())) {
          left.add("$second over $first");
        }
      }
    }
    expect(left, isEmpty);
  });

  group("a design's own rules", () {
    const t = TableElement(ElementBase(id: "t"), rows: [
      ["Club", "Pts"],
      ["Arsenal", "46"],
      ["Chelsea", "40"],
    ]);
    TablePreset design(String kind, String name) => tableKinds
        .firstWhere((k) => k.id == kind)
        .presets
        .firstWhere((p) => p.name == name);
    var newspaper = design("league", "Newspaper");
    var podium = design("leaderboard", "Podium");

    test("a person's rule named as a design's stays under the next design", () {
      const mine = TableRule(
          name: "Design: mine",
          column: "Club",
          look: TableCellStyle(weight: 700));
      var made = presetTable(
          podium, presetTable(newspaper, t.copyWith(rules: const [mine])));
      expect(
          made.rules.where((r) => !r.fromDesign).single.name, "Design: mine");
      // Saved and opened again, it is still the person's.
      var again = TableRule.fromJson(jsonDecode(jsonEncode(mine.toJson())));
      expect((again.name, again.fromDesign), ("Design: mine", false));
    });

    test("a design's rule renamed is still the design's: the next replaces it",
        () {
      var made = presetTable(newspaper, t);
      var renamed =
          made.copyWith(rules: [made.rules.single.copyWith(name: "Points")]);
      expect(presetTable(podium, renamed).rules.map((r) => r.name),
          ["The first 3 larger"]);
    });

    test("a design's rule saved says so; an older file's is known by its name",
        () {
      expect(presetTable(newspaper, t).rules.single.toJson()["design"], true);
      expect(const TableRule(name: "Mine").toJson(), isNot(contains("design")));
      var older = TableRule.fromJson(const {
        "name": "Design: Pts in bold",
        "col": "Pts",
        "style": {"weight": 800},
      });
      expect((older.name, older.fromDesign), ("Pts in bold", true));
    });
  });

  // A tinted row follows its club, not its place, so sorting the table
  // moves the tint with the club even where the first column is places.
  test("One club lit follows the club when the table is sorted", () {
    var league = tableKinds.firstWhere((k) => k.id == "league");
    var lit = league.presets.firstWhere((p) => p.name == "One club lit");
    var made = presetTable(
        lit,
        const TableElement(ElementBase(id: "t", width: 400, height: 200),
            rows: [
              ["Pos", "Club", "Pts"],
              ["1", "Arsenal", "46"],
              ["2", "Chelsea", "40"],
              ["3", "Spurs", "29"],
            ]));
    // Its view sorted by points, lowest first, the places kept.
    var sorted = made.copyWith(rows: const [
      ["Pos", "Club", "Pts"],
      ["1", "Spurs", "29"],
      ["2", "Chelsea", "40"],
      ["3", "Arsenal", "46"],
    ]);
    expect(sorted.cell(3, 1), "Arsenal");
    expect(sorted.lookAt(3, 1).style?.background.a, greaterThan(0));
    expect(sorted.lookAt(1, 1).style?.background.a ?? 0, 0);
  });
  _sweeps();
}

/// _sweeps presses every control of the Table tab once: the whole table's
/// panel, the header's, a column's, a row's, a cell's, several rows', a
/// style's and a new style's. Each panel is swept (studio_sweep.dart): a
/// control that changes neither the table nor what the panel shows, or
/// throws, is named.
void _sweeps() {
  setUp(() => CanvasSection.openAll = true);
  tearDown(() => CanvasSection.openAll = false);
  late CanvasController c;
  TableElement table() => c.document.elementById("t1") as TableElement;

  Future<void> studio(WidgetTester tester,
      {SheetLink? link,
      String style = "",
      List<List<String>> rows = league,
      List<TableRule> rules = _sweptRules}) async {
    c = CanvasController(
        CanvasDocument.fromJson(CanvasDocument(sheets: [
          const DataSheet(id: "league", name: "League", cells: league),
        ], elements: [
          TableElement(
              const ElementBase(
                  id: "t1", name: "League", width: 500, height: 220),
              rows: rows,
              rules: rules,
              dataStyle: style,
              sheet: link ?? SheetLink("league", _range)),
        ]).toJson()),
        audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    await pumpDataStudio(tester, c,
        view: "t1", tab: "table", size: const Size(1600, 3200), scale: 1);
  }

  /// at is where a cell, a column tab (row -1) or a row tab (col -1) is
  /// on the stage, laid out as the stage lays it out.
  Offset at(WidgetTester tester, int row, int col) {
    var stage = find.byKey(const ValueKey("tableDesignStage"));
    var origin = tester.getTopLeft(stage);
    var width = tester.getSize(stage).width;
    var t = table();
    var rect = Rect.fromLTWH(0, 0, t.width, t.height);
    var k = ((width - 16 * 2 - 22 - 6) / t.width).clamp(0.1, 1.25);
    var w = tableColumnWidths(t, rect), h = tableRowHeights(t, rect);
    double sum(List<double> v, int n) =>
        v.take(math.max(0, n)).fold(0.0, (a, b) => a + b);
    const o = 16.0 + 22 + 6;
    var x = col < 0 ? 16 + 11.0 : o + (sum(w, col) + w[col] / 2) * k;
    var y = row < 0 ? 16 + 11.0 : o + (sum(h, row) + h[row] / 2) * k;
    return origin + Offset(x, y);
  }

  Future<void> click(WidgetTester tester, int row, int col) async {
    await tester.tapAt(at(tester, row, col));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    var found = find.byKey(ValueKey(key));
    await tester.ensureVisible(found);
    await tester.pumpAndSettle();
    await tester.tap(found);
    await tester.pumpAndSettle();
  }

  Future<void> sweep(WidgetTester tester, String panel,
      {List<String> leave = const [], Future<void> Function()? back}) async {
    var pressed = <String>[];
    var wrong = await sweepPanel(tester, c, "tableDesignPanel-$panel",
        leave: leave, pressed: pressed, back: back);
    expect(
        wrong,
        {
          for (var MapEntry(:key, :value)
              in (_wrongYet[panel] ?? const <String, String>{}).entries)
            if (!leave.contains(key)) key: value
        },
        reason: panel);
    expect(pressed, isNotEmpty, reason: "$panel's panel shows controls");
  }

  testWidgets(
      "every control of the whole table's panel, the header's, a column's, "
      "a row's and a cell's does something",
      semanticsEnabled: false, (tester) async {
    await studio(tester);
    // Off, the header row has no panel of its own: pressed last. A new
    // style is the second test's.
    Future<void> whole() => tap(tester, "tableDesignCrumb-0");
    await sweep(tester, "table",
        leave: ["tableHeaderRow", "tableDesignNewStyle"], back: whole);
    await click(tester, 0, -1);
    await sweep(tester, "header", back: () => click(tester, 0, -1));
    await click(tester, -1, 4);
    await sweep(tester, "column", back: () => click(tester, -1, 4));
    await click(tester, 2, -1);
    await sweep(tester, "row", back: () => click(tester, 2, -1));
    // A bold Pts cell: one a style reaches. Copying shows nothing but
    // Paste, pressed below.
    await click(tester, 2, 4);
    await sweep(tester, "cell",
        leave: ["tableCellCopy"], back: () => click(tester, 2, 4));
    await pressKey(tester, "tableCellCopy");
    await tap(tester, "tableDesignCrumb-0");
    await tap(tester, "tableStyle-1");
    await pressKey(tester, "tableStylePaste");
    expect(table().rules[1].look.weight, 700);
    await tap(tester, "tableDesignCrumb-0");
    var was = table().headerRow;
    await pressKey(tester, "tableHeaderRow");
    expect(table().headerRow, !was);
  });

  testWidgets(
      "every control of several rows', a style's and a new style's panel",
      semanticsEnabled: false, (tester) async {
    await studio(tester);
    Future<void> rows() async {
      await tester.tapAt(at(tester, 1, -1));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.tapAt(at(tester, 2, -1));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pumpAndSettle();
    }

    await rows();
    await sweep(tester, "rows", back: rows);
    await tap(tester, "tableDesignCrumb-0");
    Future<void> style() => tap(tester, "tableStyle-0");
    await style();
    // Copy changes nothing to see but Paste: pressed together below.
    const copying = ["tableStyleCopy", "tableStylePaste"];
    await sweep(tester, "style", leave: copying, back: style);
    // A condition, then the rest it shows.
    await pressKey(tester, "tableStyleWhenAdd");
    await sweep(tester, "style",
        leave: [...copying, "tableStyleWhenAdd", "tableStyleWhenValue"],
        back: style);
    // Words are not a number: only a number is taken.
    await tester.enterText(
        find.descendant(
            of: find.byWidgetPredicate((w) =>
                w.key is ValueKey<String> &&
                (w.key as ValueKey<String>)
                    .value
                    .startsWith("tableStyleWhenValue")),
            matching: find.byType(EditableText)),
        "41");
    await tester.pump(const Duration(milliseconds: 500));
    expect([for (var r in table().rules) r.when?.value], contains(41));
    await tap(tester, "tableDesignCrumb-0");
    await style();
    await pressKey(tester, "tableStyleCopy");
    await tap(tester, "tableDesignCrumb-0");
    await tap(tester, "tableStyle-1");
    await pressKey(tester, "tableStylePaste");
    await tester.pump(const Duration(milliseconds: 500));
    expect(table().rules[1].look.toJson(), table().rules[0].look.toJson());
    await tap(tester, "tableDesignCrumb-0");
    await pressKey(tester, "tableDesignNewStyle");
    expect(find.byKey(const ValueKey("tableDesignPanel-new")), findsOneWidget,
        reason: "New style points first");
    await pressKey(tester, "tableNewCancel");
    await click(tester, -1, 3);
    await tap(tester, "tableDesignStyleColumn");
    expect(find.byKey(const ValueKey("tableReach-0")), findsOneWidget);
    await pressKey(tester, "tableNewRepoint");
    expect(find.byKey(const ValueKey("tableReach-0")), findsNothing,
        reason: "pointing again: the offers go until something is clicked");
    await pressKey(tester, "tableNewCancel");
    expect(find.byKey(const ValueKey("tableDesignPanel-new")), findsNothing);
    expect(table().rules, hasLength(_sweptRules.length),
        reason: "nothing made");
  });

  testWidgets(
      "a sorted table in a style, and a style kept to some rows, boxed and "
      "keyed: what they add each does something; a design looked at and let "
      "go",
      semanticsEnabled: false, (tester) async {
    await studio(tester,
        link: SheetLink("league", _range, sortBy: 4),
        style: "Broadcast",
        rules: [
          const TableRule(
              column: "Club",
              rows: "2-3",
              keys: ["Arsenal"],
              keyColumn: "Club",
              look: TableCellStyle(
                  borderColor: Color(0xFF000000), borderWidth: 1)),
        ]);
    Future<void> whole() async {
      if (find.byKey(const ValueKey("tableDesignCrumb-0")).evaluate().isEmpty) {
        return;
      }
      await tap(tester, "tableDesignCrumb-0");
    }

    await sweep(tester, "table",
        leave: ["tableHeaderRow", "tableDesignNewStyle"], back: whole);
    Future<void> style() async {
      await whole();
      await tap(tester, "tableStyle-0");
    }

    await style();
    for (var k in [
      "tableStyleKeys-0",
      "tableStyleRowsText-0",
      "tableStyleSides"
    ]) {
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
    await sweep(tester, "style",
        leave: ["tableStyleCopy", "tableStylePaste"], back: style);

    await whole();
    var was = c.document.toJson().toString();
    await tap(tester, "tableDesignGallery");
    await tap(tester, "tableKind-heat");
    expect(find.byKey(const ValueKey("tableGalleryPresets")), findsOneWidget);
    await tap(tester, "tablePreset-0");
    expect(find.byKey(const ValueKey("tableGalleryPreview")), findsOneWidget);
    await pressKey(tester, "tableGalleryCancel");
    expect(find.byKey(const ValueKey("tableGallery")), findsNothing);
    expect(c.document.toJson().toString(), was, reason: "only looked at");
  });

  testWidgets("the header's words and a column's words open and shut apart",
      skip: _failingYet.containsKey(
          "the header's words and a column's words open and shut apart"),
      semanticsEnabled: false, (tester) async {
    // Two word styles on one column gather as its "Its words".
    await studio(tester, rules: [
      ..._sweptRules,
      const TableRule(
          column: "Club",
          match: "Arsenal",
          look: TableCellStyle(background: Color(0xFF2FE08A))),
      const TableRule(
          column: "Club",
          match: "Liverpool",
          look: TableCellStyle(background: Color(0xFFE8645A))),
    ]);
    String remembered(String title) => tester
        .widget<CanvasSection>(find
            .ancestor(
                of: find.textContaining(title),
                matching: find.byType(CanvasSection))
            .first)
        .remember;
    var header = remembered("Header words");
    await click(tester, -1, 0);
    expect(remembered("Its words"), isNot(header));
  });

  testWidgets("a sorted table's row tabs say which row of the sheet each is",
      skip: _failingYet.containsKey(
          "a sorted table's row tabs say which row of the sheet each is"),
      semanticsEnabled: false, (tester) async {
    // Smallest Pts first: Chelsea, the sheet's fourth row, is drawn first.
    await studio(tester,
        link: SheetLink("league", _range, sortBy: 4, descending: false),
        rows: [league[0], league[3], league[2], league[1]]);
    await click(tester, 1, -1);
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey("tableDesignTitle")))
            .data,
        "Row 4");
  });

  testWidgets(
      "a style lines its words up every way the cell can, and from the top",
      skip: _failingYet.containsKey(
          "a style lines its words up every way the cell can, and from the top"),
      semanticsEnabled: false, (tester) async {
    await studio(tester, rules: [
      _sweptRules[0].copyWith(
          look:
              const TableCellStyle(weight: 700, align: TextAlignSpec.justify)),
      _sweptRules[1],
    ]);
    await tap(tester, "tableStyle-0");
    expect(find.byKey(const ValueKey("studioPill-tableStyleAlign-justify")),
        findsOneWidget,
        reason: "a justified look shows its choice");
    expect(find.byKey(const ValueKey("studioSeg-tableStyleVertical")),
        findsOneWidget,
        reason: "where in the cell's height, as the element panel has");
  });
}
