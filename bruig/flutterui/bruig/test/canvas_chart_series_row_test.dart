import 'package:bruig/components/paint_spec.dart';
import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/data/chart_data_editor.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

// canvas_chart_series_row_test.dart is the list of series under a chart's
// grid: which one is which, and where the rest of each one's settings live.
//
// The row is read far more often than it is changed. What anybody scans the
// list for is which series is which -- the name, the colour, the kind of
// drawing -- and laying every setting beside those buried the answer in a
// thicket: three series with five controls each is fifteen controls to look
// past. So the row carries what identifies a series, and the rest is behind
// that series' own button.
//
// The arrival offset is the exception and stays on the row: it is the one
// setting that is about this series *against the others*, set by looking down
// the column and comparing, which cannot be done one flyout at a time.
//
// Every labelled control reserves the caption's height above itself whether
// it has words in it or not, which is what puts a row of them on one
// baseline. A control put beside them has to reserve the same.
//
// The first series drawn a given way leads it: it owns the chart's own
// setting, and every other series drawn that way follows it. So the leading
// series' controls write the chart's value -- and if that series also
// carried an override of its own, the override went on winning: the panel
// wrote, nothing changed, and the switch read as dead.

void main() {
  Future<void> show(WidgetTester tester, ChartData data,
      {ChartType type = ChartType.line,
      ChartStyleDefaults style = const ChartStyleDefaults(),
      bool animated = false,
      double width = 240}) async {
    setTestScreen(tester, Size(width * 3, 1400));
    await tester.pumpWidget(MaterialApp(
      home: ChangeNotifierProvider(
        create: (_) => ThemeNotifier(doLoad: false),
        child: Scaffold(
          body: SingleChildScrollView(
            child: CanvasControlScope(
              maxWidth: width,
              child: SizedBox(
                width: width,
                child: ChartDataEditor(
                  data: data,
                  chartType: type,
                  style: style,
                  animated: animated,
                  onChanged: (_) {},
                  onCommit: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  double topOf(WidgetTester tester, Finder what) =>
      tester.getRect(what.first).top;

  testWidgets("the name stands on the line the dropdown is on",
      semanticsEnabled: false, (tester) async {
    await show(tester, ChartData.parse("Cat\tTreasury in\nx\t10"));

    // Both are ordinary labelled controls now -- the name was a table cell
    // wrapped in a caption by hand, which is a second place to get the
    // caption's height right -- so their boxes start at the same line.
    var drawn = topOf(tester, find.byType(CanvasDropdown<ChartType?>));
    var name = topOf(tester, find.byKey(const ValueKey("seriesName0")));
    expect(name, closeTo(drawn, 0.5));
  });

  testWidgets("colour sits on that line too, at the end of it",
      semanticsEnabled: false, (tester) async {
    await show(tester, ChartData.parse("Cat\tTreasury in\nx\t10"));

    var drawn = tester.getRect(find.byType(CanvasDropdown<ChartType?>));
    var colour = tester.getRect(find.byType(CanvasColorButton));
    expect(colour.top, closeTo(drawn.top, 0.5));
    expect(colour.left, greaterThan(drawn.left));
  });

  testWidgets("and the row fits a sidebar without wrapping",
      semanticsEnabled: false, (tester) async {
    await show(tester, ChartData.parse("Cat\tTreasury in\nx\t10"));
    var drawn = tester.getRect(find.byType(CanvasDropdown<ChartType?>));
    var colour = tester.getRect(find.byType(CanvasColorButton));
    expect(colour.right, lessThanOrEqualTo(240));
    expect(colour.top, closeTo(drawn.top, 0.5));
  });

  group("the rest of a series' settings", () {
    testWidgets("are behind a button", semanticsEnabled: false, (tester) async {
      await show(tester, ChartData.parse("Cat\tTreasury in\nx\t10"));
      expect(find.byKey(const ValueKey("seriesWidth0")), findsNothing);

      await tester.tap(find.byKey(const ValueKey("seriesMore0")));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("seriesWidth0")), findsOneWidget);
      expect(find.text("Width"), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey("seriesMore0")));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("seriesWidth0")), findsNothing,
          reason: "and the button shuts them again");
    });

    testWidgets("open from a button that is on the row's own line",
        semanticsEnabled: false, (tester) async {
      // A button reserves the caption's height itself. Reserving it a second
      // time on the way in put it a caption lower than everything beside it,
      // far enough that the middle of the button was empty space.
      await show(tester, ChartData.parse("Cat\tTreasury in\nx\t10"));
      var more = tester.getRect(find.byKey(const ValueKey("seriesMore0")));
      var colour = tester.getRect(find.byType(CanvasColorButton));
      expect(more.center.dy, closeTo(colour.center.dy, 2));
    });

    testWidgets("open on what the series is actually drawn at",
        semanticsEnabled: false, (tester) async {
      // Never a bare nought that has to be decoded: a series takes the
      // chart's own width until it is given one of its own.
      await show(tester, ChartData.parse("Cat\tTreasury in\nx\t10"),
          style: const ChartStyleDefaults(width: 6));
      await tester.tap(find.byKey(const ValueKey("seriesMore0")));
      await tester.pumpAndSettle();
      expect(find.text("6.0"), findsOneWidget);
    });

    testWidgets("are the ones that belong to how it is drawn",
        semanticsEnabled: false, (tester) async {
      // A set of bars has no thickness and a line has no corners, and a
      // control that does nothing is indistinguishable from a broken one.
      await show(tester, ChartData.parse("Cat\tTreasury in\nx\t10"),
          type: ChartType.bar);
      await tester.tap(find.byKey(const ValueKey("seriesMore0")));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("seriesCorner0")), findsOneWidget);
      expect(find.byKey(const ValueKey("seriesWidth0")), findsNothing);
    });

    testWidgets("and a series with nothing to set has no button",
        semanticsEnabled: false, (tester) async {
      // A slice of a pie is neither drawn with a line nor shaped like a bar,
      // and a button that opens an empty flyout is worse than no button.
      await show(tester, ChartData.parse("Cat\tTreasury in\nx\t10"),
          type: ChartType.pie);
      expect(find.byKey(const ValueKey("seriesMore0")), findsNothing);
    });

    testWidgets("one series' settings do not open another's",
        semanticsEnabled: false, (tester) async {
      await show(tester, ChartData.parse("Cat\tOne\tTwo\nx\t10\t4"));
      await tester.tap(find.byKey(const ValueKey("seriesMore1")));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("seriesWidth1")), findsOneWidget);
      expect(find.byKey(const ValueKey("seriesWidth0")), findsNothing);
    });
  });

  testWidgets("the offset stays out on the row", semanticsEnabled: false,
      (tester) async {
    // It is the one setting about this series against the others, set by
    // looking down the column and comparing.
    await show(tester, ChartData.parse("Cat\tOne\tTwo\nx\t10\t4"),
        animated: true);
    expect(find.byKey(const ValueKey("seriesDelay1")), findsOneWidget);
    expect(find.byKey(const ValueKey("seriesDelay0")), findsNothing,
        reason: "the first series is what the rest are offset against");
  });

  testWidgets("series are further apart than the controls within one",
      semanticsEnabled: false, (tester) async {
    await show(tester, ChartData.parse("Cat\tOne\tTwo\tThree\nx\t10\t4\t7"));

    var one = topOf(tester, find.byKey(const ValueKey("seriesName1")));
    var two = topOf(tester, find.byKey(const ValueKey("seriesName2")));
    var drawn = topOf(tester, find.byType(CanvasDropdown<ChartType?>).at(1));
    expect(two - one, greaterThan((one - drawn) * 2),
        reason: "a series reads as one block, not as loose controls");
  });

  testWidgets("no gradient controls beside the swatch", semanticsEnabled: false,
      (tester) async {
    var data = ChartData.parse("Cat\tTreasury in\nx\t10");
    data = ChartData(categories: data.categories, series: [
      data.series.single
          .copyWith(gradient: const GradientSpec(to: Color(0xFFFF3DAA))),
    ]);
    await show(tester, data);

    // The second colour is chosen in the picker. Four controls beside every
    // swatch is four controls for something most series never use.
    expect(find.byKey(const ValueKey("seriesGradient0")), findsNothing);
    expect(find.byKey(const ValueKey("seriesRadial0")), findsNothing);
    expect(find.byType(CanvasColorButton), findsOneWidget);
  });

  Future<CanvasController> panel(WidgetTester tester, ChartData data) async {
    var element = ChartElement(
      const ElementBase(id: "c", width: 400, height: 300),
      data: data,
    );
    var controller =
        CanvasController(const CanvasDocument().addElement(element));
    addTearDown(controller.dispose);
    controller.selectOnly("c");

    setTestScreen(tester, const Size(1400, 900));
    await tester.pumpWidget(canvasApp(settingsSidebar(controller)));
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> press(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  testWidgets("its Smooth switch works even when it carried its own",
      semanticsEnabled: false, (tester) async {
    // A line series given smooth: true by hand -- which is what a chart built
    // from a file or a preset looks like -- and which also happens to be the
    // first line on the chart, so it leads.
    var controller = await panel(
      tester,
      const ChartData(
        categories: ["a", "b", "c"],
        series: [
          ChartSeries(
              name: "Bars", color: Color(0xFF30E0A0), values: [1, 2, 3]),
          ChartSeries(
            name: "Received",
            color: Color(0xFFEAE6DA),
            values: [3, 2, 1],
            type: ChartType.line,
            smooth: true,
            points: true,
          ),
        ],
      ),
    );

    ChartElement chart() => controller.document.elements.single as ChartElement;
    expect(chart().data.series[1].smoothOn(chart().smooth), isTrue);

    await press(tester, find.byKey(const ValueKey("seriesMore1")));
    await press(tester, find.byKey(const ValueKey("seriesSmooth1")));

    // What the reader asked for is what the chart draws. Before, the panel
    // wrote the chart's own setting and the series' override went on winning.
    expect(chart().data.series[1].smoothOn(chart().smooth), isFalse,
        reason: "the switch has to change what is drawn");
    expect(chart().smooth, isFalse, reason: "and the chart's own with it");
    expect(chart().data.series[1].smooth, isNull,
        reason: "the leading series gives back its override rather than "
            "shadowing the value it just wrote");
  });

  testWidgets("and Points the same way", semanticsEnabled: false,
      (tester) async {
    var controller = await panel(
      tester,
      const ChartData(
        categories: ["a", "b"],
        series: [
          ChartSeries(
            name: "Received",
            color: Color(0xFFEAE6DA),
            values: [3, 2],
            type: ChartType.line,
            points: true,
            pointSize: 4,
          ),
        ],
      ),
    );

    ChartElement chart() => controller.document.elements.single as ChartElement;
    await press(tester, find.byKey(const ValueKey("seriesMore0")));
    await press(tester, find.byKey(const ValueKey("seriesPoints0")));

    expect(chart().data.series[0].pointsOn(chart().showPoints), isFalse);
    expect(chart().data.series[0].points, isNull);
    expect(chart().data.series[0].pointSize, isNull,
        reason: "every drawing override goes back, not only the one pressed");
  });

  testWidgets("a series that does not lead keeps its own",
      semanticsEnabled: false, (tester) async {
    // The overrides exist to differ from the leader, so the second line's
    // controls write its own and leave the chart alone.
    var controller = await panel(
      tester,
      const ChartData(
        categories: ["a", "b"],
        series: [
          ChartSeries(
              name: "One",
              color: Color(0xFFEAE6DA),
              values: [3, 2],
              type: ChartType.line),
          ChartSeries(
              name: "Two",
              color: Color(0xFFE8546B),
              values: [1, 2],
              type: ChartType.line),
        ],
      ),
    );

    ChartElement chart() => controller.document.elements.single as ChartElement;
    var was = chart().smooth;

    await press(tester, find.byKey(const ValueKey("seriesMore1")));
    await press(tester, find.byKey(const ValueKey("seriesSmooth1")));

    expect(chart().data.series[1].smooth, isNot(isNull));
    expect(chart().smooth, was, reason: "the chart's own is not touched");
    expect(chart().data.series[0].smooth, isNull, reason: "nor the leader's");
  });
}
