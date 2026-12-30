import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/canvas_audio_fake.dart';
import 'support/data_studio.dart';
import 'support/studio_sweep.dart';

// canvas_studio_table_test.dart is every control of the Data Studio's
// Table tab pressed once: the whole table's panel, the header's, a
// column's, a row's, a cell's, several rows', a style's and a new style's.
// Each panel is swept (studio_sweep.dart): a control that changes neither
// the table nor what the panel shows, or throws, is named. What the
// controls draw is canvas_table_design_test.

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and the stage of the review that puts it right:
/// skipped until then.
const _failingYet = <String, String>{
  "the header's words and a column's words open and shut apart":
      "C13 stage 2: both sections are remembered as \"table.words\"",
  "a sorted table's row tabs say which row of the sheet each is":
      "C13 stage 2: a row tab counts down the sheet's range, not the rows "
          "the view shows",
  "a style lines its words up every way the cell can, and from the top":
      "C13 stage 2: \"Lined up\" lists left, centre and right by hand, and "
          "the Table tab has no vertical choice",
};

/// _wrongYet are controls a sweep finds wrong today, by panel and control,
/// with the stage that puts each right; a sweep must find exactly these.
const _wrongYet = <String, Map<String, String>>{
  // A colour field a third of a line wide: its "any colour" button
  // overflows its swatch as it opens (C13 stage 3, the Studio kit shared).
  "header": {
    "tableHeaderInk":
        "throws A RenderFlex overflowed by 6.0 pixels on the right."
  },
  "table": {
    "tableCellInk": "throws A RenderFlex overflowed by 6.0 pixels on the right."
  },
};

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
];

final _range = CellRange.of(league.length, league.first.length);

void main() {
  setUp(() => CanvasSection.openAll = true);
  tearDown(() => CanvasSection.openAll = false);
  late CanvasController c;
  TableElement table() => c.document.elementById("t1") as TableElement;

  Future<void> studio(WidgetTester tester,
      {SheetLink? link,
      String style = "",
      List<List<String>> rows = league,
      List<TableRule> rules = rules}) async {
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
    expect(table().rules, hasLength(rules.length), reason: "nothing made");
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
      ...rules,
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
      rules[0].copyWith(
          look:
              const TableCellStyle(weight: 700, align: TextAlignSpec.justify)),
      rules[1],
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
