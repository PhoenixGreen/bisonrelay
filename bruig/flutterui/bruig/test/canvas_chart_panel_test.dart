import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bruig/models/snackbar.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/presets/data_presets.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/data/chart_data_editor.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/canvas_app.dart';
import 'support/canvas_panel_helpers.dart';
import 'support/canvas_sidebar_host.dart';
import 'support/data_studio.dart';

// canvas_chart_panel_test.dart is every keyed control of a chart's element
// panel that the other chart tests do not press: the quick strip, the axis
// writing, the ring's hole, the pictogram, the numbers' words, a series'
// band and dots, and the source's series rows. Each is pressed as a person
// would and the chart read after, as a control wired to nothing passes
// every model test there is. canvas_editor_data_test is the rest of the
// panel.

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and the stage of the review that puts it right:
/// skipped until then.
const _failingYet = <String, String>{
  "a leading series' corner, set while it has its own, is the chart's":
      "C13 stage 2: writeStyle writes the style, then the data against the "
          "element from before it",
  "a dashed leading line keeps its dashes and band when its width changes":
      "C13 stage 2: the override's clear resets the line and band too",
  "a chart's type changed in the quick strip keeps its estimates":
      "C13 stage 2: the type change rebuilds ChartData without estimated",
  "slices are offered only where the way draws them":
      "C13 stage 1: the Slices row is offered by !hasAxes, not coloursDrawn",
  "the from-rows hint names one of the rows in the singular":
      "C13 stage 2: the plural is stripped with r\"s\\\$\", which never matches",
  "the fixed-lists hint names the option by its label":
      "C13 stage 2: the hint says \"Whatever is in the chart\"",
  "a number typed past a short series' end leaves holes before it":
      "C13 stage 2: the gap is filled with noughts",
};

const _bars = ChartData(categories: [
  "North",
  "South",
  "East"
], series: [
  ChartSeries(name: "Sales", color: Color(0xFF3D7EFF), values: [4, 7, 5]),
]);

const _lines = ChartData(categories: [
  "Jan",
  "Feb",
  "Mar"
], series: [
  ChartSeries(name: "This year", color: Color(0xFF3D7EFF), values: [4, 7, 5]),
  ChartSeries(name: "Last year", color: Color(0xFFF2B33D), values: [3, 5, 6]),
]);

void main() {
  // What the controls do, not where they are folded: every section open.
  setUpAll(() => CanvasSection.openAll = true);
  tearDownAll(() => CanvasSection.openAll = false);

  late CanvasController c;
  ChartElement chart() => c.document.elements.single as ChartElement;

  /// panel shows the settings of a chart drawn as [type] from [data],
  /// shaped by [shape], with every card and "more" group open.
  Future<void> panel(WidgetTester tester,
      {ChartType type = ChartType.bar,
      ChartData data = _bars,
      ChartElement Function(ChartElement)? shape,
      DataSource? source}) async {
    var e = ChartElement(const ElementBase(id: "c", width: 400, height: 300),
        type: type, data: data, title: "Sales");
    if (shape != null) e = shape(e);
    c = CanvasController(const CanvasDocument().addElement(e));
    addTearDown(c.dispose);
    if (source != null) {
      c.apply(dataAdopted(c.document));
      c.setSheetSource(linkOf(c.document.elements.single)!.sheet, source);
    }
    c.selectOnly("c");
    await pumpCanvasApp(tester, designSidebar(c), size: const Size(1400, 2400));
    await openEverything(tester, find.byType(Scaffold));
  }

  /// changes presses [key] and expects [read] of the chart to differ after.
  Future<void> changes(WidgetTester tester, String key,
      Object? Function(ChartElement) read) async {
    var was = read(chart());
    await pressKey(tester, key);
    expect(read(chart()), isNot(was), reason: "$key changed nothing");
  }

  Iterable<String> hints(WidgetTester tester) => tester
      .widgetList<CanvasHint>(find.byType(CanvasHint))
      .map((h) => h.message);

  testWidgets("the quick strip sets the type, the key and the title",
      semanticsEnabled: false, (tester) async {
    await panel(tester);
    await pickFrom(tester, "quickChartType", ChartType.line.label);
    expect(chart().type, ChartType.line);
    await changes(tester, "quickChartLegend", (e) => e.showLegend);
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey("quickChartTitle")),
            matching: find.byType(EditableText)),
        "Takings");
    await tester.pumpAndSettle();
    expect(chart().title, "Takings");
  });

  testWidgets("the axes' writing: titles, labels, sizes, gaps and colours",
      semanticsEnabled: false, (tester) async {
    await panel(tester,
        shape: (e) => e.copyWith(xAxisLabel: "Region", yAxisLabel: "Sold"));
    await changes(tester, "chartAxisTitleColour", (e) => e.axisText.color);
    for (var axis in ["X", "Y"]) {
      await changes(tester, "chart${axis}LabelSize",
          (e) => axis == "X" ? e.xLabelSize : e.yLabelSize);
      await changes(tester, "chart${axis}LabelGap",
          (e) => axis == "X" ? e.xLabelGap : e.yLabelGap);
      await changes(tester, "chart${axis}LabelColour",
          (e) => axis == "X" ? e.xLabelColor : e.yLabelColor);
      await changes(tester, "chartShow${axis}Labels",
          (e) => axis == "X" ? e.showXLabels : e.showYLabels);
      await changes(tester, "chartShow${axis}Title",
          (e) => axis == "X" ? e.showXTitle : e.showYTitle);
    }
    expect(find.byKey(const ValueKey("chartXLabelSize")), findsNothing,
        reason: "a size for labels not drawn is not offered");
  });

  testWidgets("the numbers' words before and after, and the figures' colour",
      semanticsEnabled: false, (tester) async {
    // The figures' colour is with the key's settings, shown with the key.
    await panel(tester, shape: (e) => e.copyWith(showLegend: true));
    await changes(tester, "chartNumbersBefore", (e) => e.numbers.before);
    expect(chart().numbers.before, "Another");
    await changes(tester, "chartNumbersAfter", (e) => e.numbers.after);
    await changes(tester, "chartFigureColour", (e) => e.labelSpec.color);
  });

  testWidgets("a ring's hole and the words in it", semanticsEnabled: false,
      (tester) async {
    await panel(tester, type: ChartType.donut);
    expect(find.byKey(const ValueKey("chartDonutHole")), findsOneWidget);
    await changes(tester, "chartHole", (e) => e.innerRadius);
    await changes(tester, "chartCentreLabel", (e) => e.centreLabel);
  });

  testWidgets("a pictogram's icon and how many", semanticsEnabled: false,
      (tester) async {
    await panel(tester, type: ChartType.pictogram);
    expect(chart().pictoCounted, isTrue, reason: "its first way is icons");
    expect(find.byKey(const ValueKey("chartPictogram")), findsOneWidget);
    await changes(tester, "chartPictoShape", (e) => e.pictoShape);
    await changes(tester, "chartPictoCount", (e) => e.pictoCount);
  });

  testWidgets("a pie's names switch; a gauge says how it reads",
      semanticsEnabled: false, (tester) async {
    await panel(tester, type: ChartType.pie);
    await changes(tester, "chartNames", (e) => e.showXLabels);
    // The hint joins its section's help, so it is read there by its words.
    expect(hints(tester).where((h) => h.contains("the first as a share")),
        isEmpty);
    c.replaceElement(chart().copyWith(type: ChartType.gauge));
    await tester.pumpAndSettle();
    expect(hints(tester).where((h) => h.contains("the first as a share")),
        isNotEmpty);
  });

  testWidgets("a line's band, its dots' size and colour; bars' least height",
      semanticsEnabled: false, (tester) async {
    await panel(tester,
        type: ChartType.line,
        data: _lines,
        shape: (e) => e.copyWith(showPoints: true));
    await pressKey(tester, "seriesMore0");
    await openEverything(tester, find.byType(Scaffold));
    await changes(tester, "seriesBand0", (e) => e.data.series[0].band);
    expect(find.byKey(const ValueKey("seriesBand1")), findsNothing,
        reason: "the last line has none below it to fill to");
    // The leading series writes the chart's own.
    await changes(tester, "seriesPointSize0", (e) => e.pointSize);
    await changes(tester, "seriesPointColour0", (e) => e.pointColor);

    c.replaceElement(chart().copyWith(type: ChartType.bar));
    await tester.pumpAndSettle();
    await changes(tester, "seriesFloor0", (e) => e.barFloor);
  });

  testWidgets(
      "a leading series' corner, set while it has its own, is the chart's",
      skip: _failingYet.containsKey(
          "a leading series' corner, set while it has its own, is the chart's"),
      semanticsEnabled: false, (tester) async {
    await panel(tester,
        shape: (e) => e.copyWith(
            barRadius: 4,
            data: ChartData(categories: _bars.categories, series: [
              _bars.series.single.copyWith(corner: 10),
            ])));
    await pressKey(tester, "seriesMore0");
    tester
        .widget<CanvasNumberField>(find.byKey(const ValueKey("seriesCorner0")))
        .onChanged(20);
    await tester.pumpAndSettle();
    expect(chart().barRadius, 20);
    expect(chart().data.series.single.corner, isNull,
        reason: "leading means its settings are the chart's");
  });

  testWidgets(
      "a dashed leading line keeps its dashes and band when its width changes",
      skip: _failingYet.containsKey(
          "a dashed leading line keeps its dashes and band when its width changes"),
      semanticsEnabled: false, (tester) async {
    await panel(tester,
        type: ChartType.line,
        data: ChartData(categories: _lines.categories, series: [
          _lines.series[0]
              .copyWith(width: 6, lineStyle: ChartLineStyle.dashed, band: true),
          _lines.series[1],
        ]));
    await pressKey(tester, "seriesMore0");
    tester
        .widget<CanvasNumberField>(find.byKey(const ValueKey("seriesWidth0")))
        .onChanged(3);
    await tester.pumpAndSettle();
    expect(chart().strokeWidth, 3);
    expect(chart().data.series[0].lineStyle, ChartLineStyle.dashed,
        reason: "Line is this one's own either way, the hint says");
    expect(chart().data.series[0].band, isTrue);
  });

  testWidgets("a chart's type changed in the quick strip keeps its estimates",
      skip: _failingYet.containsKey(
          "a chart's type changed in the quick strip keeps its estimates"),
      semanticsEnabled: false, (tester) async {
    await panel(tester,
        shape: (e) => e.copyWith(
            data: ChartData(
                categories: _bars.categories,
                series: _bars.series,
                estimated: const [true, false, false])));
    expect(chart().data.estimated, [true, false, false]);
    await pickFrom(tester, "quickChartType", ChartType.line.label);
    expect(chart().type, ChartType.line);
    expect(chart().data.estimated, [true, false, false]);
  });

  testWidgets("slices are offered only where the way draws them",
      skip: _failingYet
          .containsKey("slices are offered only where the way draws them"),
      semanticsEnabled: false, (tester) async {
    // Each of these draws its marks by series, or up and down, or in no
    // colour of its own, so a colour per category changes nothing.
    for (var way in [
      ChartWay.radarFilled,
      ChartWay.radialBarRose,
      ChartWay.treemapMarket,
      ChartWay.slopeRank,
      ChartWay.divergingBars,
      ChartWay.lollipopBig,
      ChartWay.bigNumberHero,
    ]) {
      var type = ChartType.values.firstWhere((t) => t.ways.contains(way));
      if (find.byType(Scaffold).evaluate().isEmpty) {
        await panel(tester, type: type);
      }
      c.replaceElement(chart().copyWith(
          type: type, design: chart().design.copyWith(mode: way.saved)));
      await tester.pumpAndSettle();
      expect(chart().way, way);
      expect(find.byKey(const ValueKey("chartSliceColours")), findsNothing,
          reason: way.name);
    }
  });

  group("the source's series", () {
    var source =
        DataSource(kind: DataKind.file, path: "x.json", columns: const [
      SourceColumn(header: "Region", path: "r"),
      SourceColumn(header: "Sales", path: "s"),
      SourceColumn(header: "Costs", path: "k"),
    ]);

    testWidgets("its axis column, a series' column, style and removal",
        semanticsEnabled: false, (tester) async {
      await panel(tester, source: source);
      c.replaceElement(
          chart().copyWith(sheet: chart().sheet!.copyWith(series: [1, 2])));
      await tester.pumpAndSettle();
      await openEverything(tester, find.byType(Scaffold));
      await changes(tester, "chartSeriesNumbers0",
          (e) => e.data.series[0].numbers?.style);
      await changes(tester, "chartSeriesColumn1", (e) => e.sheet!.series);
      await changes(tester, "chartSeriesRemove1", (e) => e.sheet!.series);
      expect(chart().sheet!.series, hasLength(1));
      expect(
          tester
              .widget<CanvasIconButton>(
                  find.byKey(const ValueKey("chartSeriesRemove0")))
              .onPressed,
          isNull,
          reason: "the last series stays");
      await changes(tester, "chartAxisColumn", (e) => e.sheet!.labels);
    });

    testWidgets("Look up names, with fetching off, says so and asks nothing",
        semanticsEnabled: false, (tester) async {
      await panel(tester,
          source: coinGeckoMarkets
              .applyTo(const DataSource(), coinGeckoMarkets.choices.first.$1)
              .copyWith(fromRows: true));
      await pressKey(tester, "lookUpNames");
      var snacks = Provider.of<SnackBarModel>(
              tester.element(find.byType(Scaffold).first),
              listen: false)
          .snackBars;
      expect(snacks.last.msg, contains("Fetching is switched off"));
    });

    testWidgets("the from-rows hint names one of the rows in the singular",
        skip: _failingYet.containsKey(
            "the from-rows hint names one of the rows in the singular"),
        semanticsEnabled: false, (tester) async {
      await panel(tester,
          source: coinGeckoMarkets
              .applyTo(const DataSource(), coinGeckoMarkets.choices.first.$1)
              .copyWith(fromRows: true));
      var hint = hints(tester).singleWhere((h) => h.contains("per row, read"));
      expect(hint, contains("one coin per row"));
    });

    testWidgets("the fixed-lists hint names the option by its label",
        skip: _failingYet
            .containsKey("the fixed-lists hint names the option by its label"),
        semanticsEnabled: false, (tester) async {
      await panel(tester,
          source: coinGeckoMarkets.applyTo(
              const DataSource(), coinGeckoMarkets.choices.first.$1));
      // The option the hint sends a person to, as the menu words it.
      var choice = tester
          .widgetList<CanvasDropdown<String>>(
              find.byType(CanvasDropdown<String>))
          .singleWhere((d) => d.label == coinGeckoMarkets.choiceLabel);
      var option = choice.options.last.$2;
      var hint = hints(tester).singleWhere((h) => h.contains("fixed lists"));
      expect(hint, contains("“$option”"));
    });
  });

  var name = "a number typed past a short series' end leaves holes before it";
  testWidgets(name,
      skip: _failingYet.containsKey(name),
      semanticsEnabled: false, (tester) async {
    var data = const ChartData(categories: [
      "North",
      "South",
      "East"
    ], series: [
      ChartSeries(name: "Sales", color: Color(0xFF3D7EFF), values: [4]),
    ]);
    await pumpCanvasApp(
        tester,
        SingleChildScrollView(
          child: ChartDataEditor(
              data: data,
              showSeries: false,
              onChanged: (d) => data = d,
              onCommit: () {}),
        ));
    var toTable = find.byTooltip("Edit the numbers in a table");
    if (toTable.evaluate().isNotEmpty) {
      await tester.tap(toTable);
      await tester.pumpAndSettle();
    }
    // East's Sales: the third row's number.
    var east =
        find.ancestor(of: find.text("East"), matching: find.byType(Row)).first;
    tester
        .widgetList<CanvasGridCell>(
            find.descendant(of: east, matching: find.byType(CanvasGridCell)))
        .last
        .onChanged("9");
    var values = data.series.single.values;
    expect(values, hasLength(3));
    expect(values[1].isNaN, isTrue, reason: "a hole, as a cleared cell is");
    expect(values[2], 9);
  });
}
