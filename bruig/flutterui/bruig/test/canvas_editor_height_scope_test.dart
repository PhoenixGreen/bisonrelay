import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/canvas_preferences.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_editor_shell.dart';
import 'package:bruig/plugin_system/canvas/ui/screen/kept_view.dart';
import 'package:bruig/theming_system/theme_manager.dart';

import 'support/canvas_app.dart';

// canvas_editor_height_scope_test.dart is how tall the box round a grid of
// data opens, and whose height it is.
//
// The box grows with its rows, inside a panel that scrolls (eight rows and a
// scrollbar there makes the wheel do whichever of the two the pointer is
// over), and the arithmetic for that has three inputs that pull against each
// other. The height is kept per element: one chart's table dragged taller
// leaves every other chart's as it was, or a chart of three rows has a hole
// under its settings. Grid-or-text is kept per editor, because that is a way
// of working rather than a fact about what is in front of you.

void main() {
  group("how tall the box is", () {
    test("it fits the rows it holds", () {
      expect(editorHeight(wanted: 400), 400);
    });

    test("a height left over from last time is a floor, not the answer", () {
      // One number is shared by every table and saved whenever anybody drags
      // the grip, so a height chosen for a three-row table was making a
      // twenty-row one scroll -- and the way to find out was to drag it,
      // which is the thing that had gone wrong.
      expect(editorHeight(stored: 132, wanted: 500), 500);
      expect(editorHeight(stored: 600, wanted: 300), 600,
          reason: "and a box dragged taller than its rows stays that tall");
    });

    test("a drag in this sitting is obeyed exactly", () {
      // Shorter as well as taller: somebody dragging it down is asking for a
      // small box, and growing back over their hands would be the drag
      // quietly not working.
      expect(editorHeight(dragged: 200, stored: 600, wanted: 900), 200);
      expect(editorHeight(dragged: 800, wanted: 200), 800);
    });

    test("and nothing to go on is the plain default", () {
      expect(editorHeight(), 132);
    });

    test("it stops somewhere, however many rows there are", () {
      // A thousand rows is not a box a sidebar can hold, and past the cap
      // scrolling is the only thing left.
      expect(editorHeight(wanted: 40000), lessThan(2000));
      expect(editorHeight(wanted: 40000), greaterThan(1000),
          reason: "but generous: eight rows and a scrollbar was the bug");
      expect(editorHeight(dragged: 5, wanted: 0), greaterThan(20),
          reason: "and never smaller than a row");
    });
  });

  group("the height a grid opens at", () {
    test("never shorter than a floor, however little is in it", () {
      // A grid of one row is still a grid, with a header and a toolbar.
      expect(editorHeight(wanted: 10), greaterThan(100));
    });
  });

  group("whose height it is", () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<double> show(WidgetTester tester, String scope) async {
      setTestScreen(tester, const Size(600, 1200));
      await tester.pumpWidget(MaterialApp(
        home: ChangeNotifierProvider(
          create: (_) => ThemeNotifier(doLoad: false),
          child: Scaffold(
            body: SingleChildScrollView(
              child: CanvasDataEditorShell(
                remember: "testEditor",
                scope: scope,
                wanted: 140,
                gridTooltip: "grid",
                textTooltip: "text",
                text: (_) => const SizedBox(key: ValueKey("body")),
                grid: (_) => const SizedBox(key: ValueKey("body")),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return tester
          .getRect(find.byKey(const ValueKey("dataEditorBody")))
          .height;
    }

    testWidgets("one element's drag is not every element's height",
        semanticsEnabled: false, (tester) async {
      // The complaint, stated as a test: a chart of twenty rows dragged open
      // left a chart of three with a hole under its settings.
      var first = await show(tester, "chartA");

      // Drag the grip down.
      var grip = find.byKey(const ValueKey("dataEditorGrip"));
      await tester.drag(grip, const Offset(0, 160));
      await tester.pumpAndSettle();
      var dragged =
          tester.getRect(find.byKey(const ValueKey("dataEditorBody"))).height;
      expect(dragged, greaterThan(first + 100), reason: "it did get taller");

      var second = await show(tester, "chartB");
      expect(second, first,
          reason: "another chart opens at its own height, not this one's");
    });
  });

  group("where grid or text and a height are kept", () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    tearDown(forgetDataEditorsForTest);

    Future<void> show(WidgetTester tester, CanvasPreferences prefs) async {
      setTestScreen(tester, const Size(600, 1200));
      await tester.pumpWidget(canvasApp(
          prefs: prefs,
          SingleChildScrollView(
            child: CanvasDataEditorShell(
              remember: CanvasPreferences.tableDataEditor,
              scope: "t1",
              wanted: 140,
              gridTooltip: "grid",
              textTooltip: "text",
              text: (_) => const SizedBox(key: ValueKey("text")),
              grid: (_) => const SizedBox(key: ValueKey("grid")),
            ),
          )));
      await tester.pump();
    }

    testWidgets(
        "in the preferences, the grid by kind and the height by element",
        semanticsEnabled: false, (tester) async {
      var prefs = CanvasPreferences();
      addTearDown(prefs.dispose);
      await show(tester, prefs);
      await tester.tap(find.byTooltip("grid"));
      await tester.pump();
      expect(find.byKey(const ValueKey("grid")), findsOneWidget);
      expect(prefs.dataEditor(CanvasPreferences.tableDataEditor).grid, isTrue);

      var grip = find.byKey(const ValueKey("dataEditorGrip"));
      var gesture = await tester.startGesture(tester.getCenter(grip));
      await gesture.moveBy(const Offset(0, 40));
      await gesture.moveBy(const Offset(0, 40));
      await gesture.up();
      await tester.pump();
      var tall =
          tester.getRect(find.byKey(const ValueKey("dataEditorBody"))).height;
      expect(prefs.dataEditor(CanvasPreferences.tableDataEditor).heights,
          {"t1": tall});
    });

    testWidgets(
        "an editor opens as its preferences hold it, not as another run left "
        "it",
        semanticsEnabled: false, (tester) async {
      var first = CanvasPreferences();
      addTearDown(first.dispose);
      await show(tester, first);
      await tester.tap(find.byTooltip("grid"));
      await tester.pump();
      expect(find.byKey(const ValueKey("grid")), findsOneWidget);

      var next = CanvasPreferences();
      addTearDown(next.dispose);
      await tester.pumpWidget(const SizedBox());
      await show(tester, next);
      expect(find.byKey(const ValueKey("text")), findsOneWidget);
    });

    testWidgets("the page keeps heights only for the open canvas's elements",
        semanticsEnabled: false, (tester) async {
      var prefs = CanvasPreferences();
      addTearDown(prefs.dispose);
      prefs.setDataEditor(CanvasPreferences.tableDataEditor,
          const DataEditorKept(heights: {"t1": 200, "gone": 300}));
      var controller = CanvasController(CanvasDocument(elements: [
        TableElement(const ElementBase(id: "t1", width: 100, height: 60),
            rows: const [
              ["a"]
            ]),
      ]));
      addTearDown(controller.dispose);
      KeptView(controller, prefs)
        ..open()
        ..close();
      expect(prefs.dataEditor(CanvasPreferences.tableDataEditor).heights,
          {"t1": 200});
    });
  });
}
