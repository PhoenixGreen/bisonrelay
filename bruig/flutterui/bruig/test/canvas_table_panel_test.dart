import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/presets/data_presets.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/data/table_data_editor.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/canvas_app.dart';
import 'support/canvas_panel_helpers.dart';
import 'support/canvas_sidebar_host.dart';
import 'support/data_studio.dart';

// canvas_table_panel_test.dart is a table's settings in the sidebar: its
// cells, padding, columns, rules, where its numbers come from, and the note
// of a table too big to draw whole. The Data Studio's Table tab is
// canvas_table_design_test.
//
// Built as widgets and used, rather than tested through the controller: a
// control drawn but wired to nothing passes every model test there is. So
// these tap the thing and look at the document.

/// _connect gives [c]'s one element a sheet if it has none, and connects
/// that sheet to [source]: a table's source is its sheet's.
void _connect(CanvasController c, DataSource source) {
  c.apply(dataAdopted(c.document));
  c.setSheetSource(linkOf(c.document.elements.single)!.sheet, source);
}

void main() {
  // What the controls do, not where they are folded: every section open.
  setUpAll(() => CanvasSection.openAll = true);
  tearDownAll(() => CanvasSection.openAll = false);

  Future<void> pump(WidgetTester tester, Widget child) =>
      pumpCanvasApp(tester, child, size: const Size(1400, 900));

  // Past maxDrawnCells, rows are left undrawn (canvas_table_cells_test):
  // the panel says so, or the empty foot of the table looks like a fault.
  // First, with its sections shut: the tests after it choose the cells'
  // grid, which is remembered for a table of this id, and a grid of 8,000
  // cells takes half a minute to build.
  testWidgets("a table too big to draw whole says in its panel how much is",
      semanticsEnabled: false, (tester) async {
    CanvasSection.openAll = false;
    addTearDown(() => CanvasSection.openAll = true);
    var big = TableElement(const ElementBase(id: "t", width: 400, height: 260),
        rows: [
          [for (var c = 0; c < 8; c++) "Head $c"],
          for (var r = 0; r < 1000; r++)
            [for (var c = 0; c < 8; c++) "${r * 7 + c}"],
        ]);
    var controller = CanvasController(const CanvasDocument().addElement(big));
    addTearDown(controller.dispose);
    controller.selectOnly("t");
    await pump(tester, settingsSidebar(controller));
    var note = find.byKey(const ValueKey("tableRowsDrawn"));
    expect(note, findsOneWidget);
    expect(
        find.descendant(
            of: note, matching: find.textContaining("625 of 1001 rows")),
        findsOneWidget);
  });

  group("a table's settings", () {
    Future<CanvasController> panel(WidgetTester tester) async {
      var element = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Team", "Points"],
          ["Hull City", "6"],
        ],
      );
      var controller =
          CanvasController(const CanvasDocument().addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("t");
      await pump(tester, designSidebar(controller));
      return controller;
    }

    TableElement tableIn(CanvasController controller) =>
        controller.document.elements.single as TableElement;

    Future<void> press(WidgetTester tester, Finder what) async {
      await tester.ensureVisible(what);
      await tester.pumpAndSettle();
      await tester.tap(what);
      await tester.pumpAndSettle();
    }

    /// showStyle opens the Style section if it is shut, and hands back what
    /// closes it again.
    ///
    /// Only if, and only what this test opened: an expander remembers whether
    /// it was open and that memory outlives the test, so a blind tap leaves
    /// the next test looking at a panel it did not ask for.
    Future<Future<void> Function()> showStyle(WidgetTester tester) async {
      var open =
          find.byKey(const ValueKey("tablePadding")).evaluate().isNotEmpty;
      if (!open) await press(tester, find.text("STYLE"));
      return () async {
        if (!open) await press(tester, find.text("STYLE"));
      };
    }

    testWidgets("the padding can be asked for a side at a time",
        semanticsEnabled: false, (tester) async {
      // One figure until somebody wants four: almost every table wants the
      // same room on every side.
      var controller = await panel(tester);
      var shut = await showStyle(tester);
      expect(find.byKey(const ValueKey("tablePadding")), findsOneWidget);
      expect(find.byKey(const ValueKey("tablePadTop")), findsNothing);

      await press(tester, find.byKey(const ValueKey("tableSidedPadding")));
      for (var side in ["Top", "Right", "Bottom", "Left"]) {
        expect(find.byKey(ValueKey("tablePad$side")), findsOneWidget);
      }
      // Switched on, nothing has changed yet: each side starts where the one
      // figure left it.
      expect(tableIn(controller).topPad, tableIn(controller).cellPadding);

      await enterValue(tester, find.byKey(const ValueKey("tablePadTop")), "30");
      await tester.pumpAndSettle();
      expect(tableIn(controller).topPad, 30);
      expect(tableIn(controller).leftPad, tableIn(controller).cellPadding,
          reason: "one side, not all of them");

      await press(tester, find.byKey(const ValueKey("tableSidedPadding")));
      expect(tableIn(controller).evenPadding, isTrue);
      expect(find.byKey(const ValueKey("tablePadTop")), findsNothing);
      await shut();
    });

    testWidgets("and the columns can be put back", semanticsEnabled: false,
        (tester) async {
      // A column width is dragged on the table itself, and there was no way
      // back from it.
      var controller = await panel(tester);
      controller.replaceElement(
          tableIn(controller).copyWith(columnWidths: const [0.8, 0.2]));
      await tester.pumpAndSettle();
      var shut = await showStyle(tester);

      var sizing = find.byKey(const ValueKey("tableColumnSizing"));
      expect(sizing, findsOneWidget);
      // Three states, and the third only while the columns are in it: a
      // dragged table is neither of the two a reader can ask for.
      expect(
          tester
              .widget<CanvasDropdown<ColumnSizing>>(sizing)
              .options
              .map((o) => o.$1),
          ColumnSizing.values);

      await press(tester, sizing);
      await press(tester, find.text("All the same").last);
      expect(tableIn(controller).columnWidths, [0.5, 0.5]);

      await press(tester, find.byKey(const ValueKey("tableColumnSizing")));
      await press(tester, find.text("Fit to contents").last);
      expect(tableIn(controller).evenColumns, isTrue);
      expect(
          tester
              .widget<CanvasDropdown<ColumnSizing>>(
                  find.byKey(const ValueKey("tableColumnSizing")))
              .options
              .map((o) => o.$1),
          [ColumnSizing.fit, ColumnSizing.even],
          reason: "nothing is dragged any more, so there is no such state");
      await shut();
    });

    testWidgets("Refresh is on the Table section as well as the Data one",
        semanticsEnabled: false, (tester) async {
      // Where somebody is standing when they want the numbers again: looking
      // at the cells. Sending them to another section to press the same
      // button is asking them to know which section owns the wire.
      var controller = await panel(tester);
      // Nothing to read yet, so no button: a heading does not carry one that
      // could never do anything.
      expect(byTip("Read the data and put it in the table"), findsNothing);

      _connect(
          controller,
          const DataSource(kind: DataKind.file)
              .copyWith(path: "/nowhere/none.json"));
      await tester.pumpAndSettle();

      // One on the Table section and one on the Data section, both saying
      // the same thing.
      expect(byTip("Read the data and put it in the table"), findsNWidgets(2));
    });

    testWidgets("typing a coin offers the coins", semanticsEnabled: false,
        (tester) async {
      // Only where the rows are what the source is asked for, and only in the
      // column that names one: a suggestion against a column of numbers is a
      // list nobody wants over their typing.
      var controller = await panel(tester);
      controller.replaceElement(tableIn(controller).copyWith(
        rows: const [
          ["Coin", "Price"],
          ["", "0"],
        ],
      ));
      _connect(
          controller,
          coinGeckoMarkets
              .applyTo(const DataSource(), coinGeckoMarkets.choices.first.$1)
              .copyWith(fromRows: true));
      await tester.pumpAndSettle();

      var toGrid = byTip("Edit the cells in a grid");
      if (toGrid.evaluate().isNotEmpty) await press(tester, toGrid);

      // The empty cell under the Coin heading.
      var cells = find.byType(CanvasGridCell);
      expect(cells, findsWidgets);
      var named = tester
          .widgetList<CanvasGridCell>(cells)
          .where((cell) => cell.suggestions.isNotEmpty)
          .toList();
      expect(named, isNotEmpty, reason: "the column that names a row");
      expect(named.first.suggestions, contains("Decred"));
      expect(named.length, 1,
          reason: "one cell: the body of the match column, not its heading "
              "and not the column of prices");
    });

    testWidgets("and a table of typed numbers offers none",
        semanticsEnabled: false, (tester) async {
      var controller = await panel(tester);
      await tester.pumpAndSettle();
      var toGrid = byTip("Edit the cells in a grid");
      if (toGrid.evaluate().isNotEmpty) await press(tester, toGrid);
      for (var cell
          in tester.widgetList<CanvasGridCell>(find.byType(CanvasGridCell))) {
        expect(cell.suggestions, isEmpty);
      }
      expect(controller.document.elements, hasLength(1));
    });

    testWidgets("a row and a column can be moved", semanticsEnabled: false,
        (tester) async {
      // Buttons rather than dragging: a row added at the end and wanted
      // second is one press away either way, and a drag inside a grid of text
      // fields has to be told apart from selecting text in one of them.
      var controller = await panel(tester);
      var toGrid = byTip("Edit the cells in a grid");
      if (toGrid.evaluate().isNotEmpty) await press(tester, toGrid);

      expect(tableIn(controller).rows.first.first, "Team");
      await press(tester, byTip("Move this row down").first);
      expect(tableIn(controller).rows.first.first, "Hull City",
          reason: "the header has gone under the row that was below it");

      await press(tester, byTip("Move this column right").first);
      expect(tableIn(controller).rows.first, ["6", "Hull City"]);
    });

    testWidgets("the ends of the table have nowhere further to go",
        semanticsEnabled: false, (tester) async {
      var controller = await panel(tester);
      var toGrid = byTip("Edit the cells in a grid");
      if (toGrid.evaluate().isNotEmpty) await press(tester, toGrid);

      // The first row's "up" and the last row's "down" are there and do
      // nothing, rather than being missing and shuffling the other buttons
      // along by one on every row.
      var up = tester.widget<CanvasIconButton>(find
          .ancestor(
              of: byTip("Move this row up").first,
              matching: find.byType(CanvasIconButton))
          .first);
      expect(up.onPressed, isNull);
      expect(tableIn(controller).rows.first.first, "Team");
    });

    testWidgets("a rule can be added and taken away from the same line",
        semanticsEnabled: false, (tester) async {
      // Adding and removing in the same place, rather than one here and one
      // at the foot of a section that has to be opened first.
      var controller = await panel(tester);
      // In the Special cells fold of its Content.
      await openFold(tester, "tableRules", shows: byTip("Add a rule"));
      expect(byTip("Add a rule"), findsOneWidget);

      await press(tester, byTip("Add a rule"));
      expect(tableIn(controller).rules.length, 1);

      // At the foot of the rule it removes rather than beside Add: one button
      // per rule on one line is fine for two rules and is twenty buttons for
      // twenty.
      expect(byTip("Remove this rule"), findsNothing,
          reason: "the rule is closed");
      await openFold(tester, "tableRule0", shows: byTip("Remove this rule"));
      await press(tester, byTip("Remove this rule"));
      expect(tableIn(controller).rules, isEmpty);
    });

    /// sections is every section's title, in the order they are laid out
    /// down the panel.
    List<String> sections(WidgetTester tester) {
      var found = [
        for (var element in find.byType(CanvasSection).evaluate())
          (
            tester.getTopLeft(find.byWidget(element.widget)).dy,
            (element.widget as CanvasSection).title,
          ),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      return [for (var (_, label) in found) label];
    }

    testWidgets("the cells are a section of their own", semanticsEnabled: false,
        (tester) async {
      // The longest thing in these settings and the least often changed once
      // it is right, so it was pushing everything else off the bottom.
      await panel(tester);
      // A fold of their own, open, at the head of its Content.
      expect(sections(tester), contains("Content"));
      expect(find.text("2 rows, 2 columns"), findsOneWidget);
      expect(find.byType(TableDataEditor), findsOneWidget);
    });

    testWidgets("the presets list says what it is for", semanticsEnabled: false,
        (tester) async {
      // The list is never blank. With nothing saved it offers to save this
      // design -- an empty box at the top of every element's settings says
      // nothing at all -- and nothing to rename or throw away until
      // something has been chosen.
      //
      // Nothing ships with the app any more, so this is what a fresh
      // install shows. What a saved one does is in
      // canvas_element_presets_test, where there is a temp folder to save
      // into.
      await panel(tester);
      var list = find.byKey(const ValueKey("elementPresets"));
      await tester.ensureVisible(list);
      await tester.pumpAndSettle();

      expect(find.text("Save this design"), findsOneWidget);
      expect(find.byKey(const ValueKey("elementPresetSave")), findsOneWidget,
          reason: "and the button that does it");
      expect(find.byKey(const ValueKey("elementPresetRename")), findsNothing);
      expect(find.byKey(const ValueKey("elementPresetRemove")), findsNothing);
    });

    testWidgets("the panel is ordered by what it is about",
        semanticsEnabled: false, (tester) async {
      // The cells, then where they come from -- what the table says -- and
      // only after that how it looks. The look is two sets of type controls
      // and a dozen colour rows, which is what pushed the data off the bottom
      // of the panel. The order is the view's, set with the view.
      await panel(tester);
      // Presets is not among them: it is one uncaptioned line at the top of
      // the panel rather than a section that has to be opened to find one
      // button.
      expect(find.byKey(const ValueKey("elementPresets")), findsOneWidget);
      // The Text panel's sections, and in its Content the cells, where they
      // come from and its special cells, in that order.
      expect(sections(tester), ["Content", "Look", "Layout", "Motion", "More"]);
      double top(String fold) =>
          tester.getTopLeft(find.byKey(ValueKey("expander-$fold"))).dy;
      expect(top("tableCells"), lessThan(top("tableSource")));
      expect(top("tableSource"), lessThan(top("tableRules")));
    });

    testWidgets("the two sets of type controls fold away inside Style",
        semanticsEnabled: false, (tester) async {
      await panel(tester);
      // Inside Style, each a card that folds: listed, but folded away.
      expect(find.text("Cell type"), findsOneWidget);
      expect(find.text("Header type"), findsOneWidget);
      expect(find.text("Weight"), findsNothing,
          reason: "listed, but still folded away");

      await openFold(tester, "tableCellType", shows: find.text("Weight"));
      expect(find.text("Weight"), findsOneWidget);
    });

    testWidgets("the data settings fit a narrow sidebar",
        semanticsEnabled: false, (tester) async {
      // Controls ask CanvasControlScope for their width and are clamped to
      // the column. A raw SizedBox bypasses that, and the key field's did --
      // 190 pixels plus a save button in a sidebar narrower than either,
      // which is an overflow stripe across the panel rather than a field
      // that is merely too wide. It now sizes itself from the room it is
      // actually given.
      var element = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Team", "Points"],
          ["Hull City", "6"],
        ],
      );
      var controller =
          CanvasController(const CanvasDocument().addElement(element));
      addTearDown(controller.dispose);
      _connect(controller, footballData.applyTo(const DataSource(), "PL"));
      controller.selectOnly("t");

      // Constrained here rather than by shrinking the view, which the pump
      // helper sets for itself.
      await pump(
          tester, SizedBox(width: 200, child: designSidebar(controller)));

      // The panel already overflows by 32 pixels at this width with every
      // section shut, and has since before any of this existed -- something
      // in the layers list rather than in these settings. Taken and thrown
      // away here so that this test is about the sections it opens; it is not
      // a licence for a new one, which is what the checks below catch.
      tester.takeException();

      // Where the cells come from, a fold of its Content.
      // Its caption in the rebuilt panel's small capitals.
      await openFold(tester, "tableSource", shows: find.text("KEY"));
      tester.takeException();
      expect(find.text("KEY"), findsOneWidget,
          reason: "the key field only exists once the source is an address, "
              "so without it this test is testing nothing");
      expect(tester.takeException(), isNull);

      await press(
          tester, find.byKey(const ValueKey("expander-tableSourceColumns")));
      expect(tester.takeException(), isNull);

      // Shut again: a fold remembers whether it is open in a static map that
      // outlives one test.
      await press(
          tester, find.byKey(const ValueKey("expander-tableSourceColumns")));
    });

    testWidgets("a table is refreshed from its heading; ordered by Rows shown",
        semanticsEnabled: false, (tester) async {
      // Both without opening anything: pressing a button inside a section
      // means opening it, finding the button, and closing it again, every
      // time.
      var controller = await panel(tester);
      controller
          .replaceElement((tableIn(controller)).copyWith(headerRow: true));
      await tester.pumpAndSettle();

      // A table showing a sheet reads its rows from it at every change: the
      // old Order section, which sorted the table's own rows, is gone, and
      // Rows shown orders it.
      expect(byTip("Put the rows back in this order"), findsNothing);
      expect(find.byKey(const ValueKey("dataRowsSort")), findsOneWidget);
      // Where the numbers come from is the sheet's connection now (Connect
      // data, in the Data Studio): the table says so, with the way there.
      expect(find.byKey(const ValueKey("tableSheetSource")), findsOneWidget);
    });

    testWidgets("a row and a column can be added and taken away",
        semanticsEnabled: false, (tester) async {
      var controller = await panel(tester);
      var toGrid = byTip("Edit the cells in a grid");
      if (toGrid.evaluate().isNotEmpty) await press(tester, toGrid);

      await press(tester, byTip("Add a row"));
      expect(tableIn(controller).rows.length, 3);

      await press(tester, byTip("Add a column"));
      expect(tableIn(controller).columnCount, 3);
      expect(tableIn(controller).rows.every((r) => r.length == 3), isTrue,
          reason: "every row gains the column, or the grid goes ragged");

      await press(tester, byTip("Remove this column").first);
      expect(tableIn(controller).columnCount, 2);

      await press(tester, byTip("Remove this row").first);
      expect(tableIn(controller).rows.length, 2);
    });

    testWidgets(
        "the quick strip, Match the canvas, the arrival, the sides' padding "
        "and a rule's redaction each change the table",
        semanticsEnabled: false, (tester) async {
      var controller = await panel(tester);
      Future<void> changes(
          String key, Object? Function(TableElement) read) async {
        var was = read(tableIn(controller));
        await pressKey(tester, key);
        expect(read(tableIn(controller)), isNot(was),
            reason: "$key changed nothing");
      }

      await changes("quickTableHeader", (t) => t.headerFill);
      await changes("quickTableCells", (t) => t.cellFill);
      await changes("quickTableRules", (t) => t.grid);
      await changes("quickTableZebra", (t) => t.zebra);
      // Dressed in the canvas's colours: after the picks above, a change.
      await changes("tableMatchCanvas", (t) => t.toJson().toString());
      await changes("tableTurn", (t) => t.turn);
      var shut = await showStyle(tester);
      await press(tester, find.byKey(const ValueKey("tableSidedPadding")));
      for (var (side, read) in [
        ("Right", (TableElement t) => t.rightPad),
        ("Bottom", (TableElement t) => t.bottomPad),
        ("Left", (TableElement t) => t.leftPad),
      ]) {
        await changes("tablePad$side", read);
      }
      await press(tester, find.byKey(const ValueKey("tableSidedPadding")));
      await shut();
      await openFold(tester, "tableRules", shows: byTip("Add a rule"));
      await press(tester, byTip("Add a rule"));
      await openFold(tester, "tableRule0",
          shows: find.byKey(const ValueKey("tableRedact0")));
      await changes("tableRedact0", (t) => t.rules.single.look.redact);
      await press(tester, byTip("Remove this rule"));
    });
  });
}
