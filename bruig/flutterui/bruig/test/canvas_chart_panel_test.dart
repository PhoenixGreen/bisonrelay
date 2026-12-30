import 'dart:ui' as ui;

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
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/data/chart_data_editor.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/theming_system/theme_manager.dart';

import 'support/canvas_app.dart';
import 'support/canvas_panel_helpers.dart';
import 'support/canvas_sidebar_host.dart';
import 'support/data_studio.dart';

// canvas_chart_panel_test.dart is every keyed control of a chart's element
// panel that the other chart tests do not press: the quick strip, the axis
// writing, the ring's hole, the pictogram, the numbers' words, a series'
// band and dots, and the source's series rows; and each series' own
// drawing settings, and which series leads its kind. Each is pressed as a
// person would and the chart read after, as a control wired to nothing
// passes every model test there is. canvas_editor_data_test is the rest of
// the panel.

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and what puts it right:
/// skipped until then.
const _failingYet = <String, String>{};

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
          .widgetList<CanvasDropdown<String?>>(
              find.byType(CanvasDropdown<String?>))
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
  _seriesStyle();
}

/// _seriesStyle is where a chart's drawing settings live: on the series
/// they draw, behind that series' own button, so a set of bars with a line
/// over it has each half's settings on its own half. A series no one has
/// set is drawn like the first series drawn the same way: that one writes
/// the chart's own setting, and every other series drawn alike reads it
/// until it is given one of its own, so there is always a sensible answer
/// and never a series that has to be set up from scratch.
void _seriesStyle() {
  group("a series drawn like the first one", () {
    test("follows it", () {
      const plain = ChartSeries(name: "A", color: Colors.blue, values: [1]);
      expect(plain.cornerOn(6), 6);
      expect(plain.smoothOn(true), isTrue);
      expect(plain.pointsOn(true), isTrue);
      expect(plain.pointSizeOn(3), 3);
      expect(
          plain.pointColorOn(const Color(0xFF00FF00)), const Color(0xFF00FF00));
    });

    test("and stops following once it has its own", () {
      const own = ChartSeries(
        name: "A",
        color: Colors.blue,
        values: [1],
        corner: 0,
        smooth: false,
        points: false,
        pointSize: 0,
      );
      // Every one of these has a meaningful zero -- a corner of nought is a
      // square bar, points off is points off -- which is why "mine" is null
      // and not a sentinel.
      expect(own.cornerOn(6), 0);
      expect(own.smoothOn(true), isFalse);
      expect(own.pointsOn(true), isFalse);
      expect(own.pointSizeOn(3), 0);
    });

    test("and a saved file only carries what was actually set", () {
      const plain = ChartSeries(name: "A", color: Colors.blue, values: [1]);
      var json = plain.toJson();
      expect(json.containsKey("corner"), isFalse);
      expect(json.containsKey("smooth"), isFalse);

      var own = plain.copyWith(corner: 0, smooth: true, pointSize: 5);
      var back = ChartSeries.fromJson(own.toJson(), 0);
      expect(back.corner, 0);
      expect(back.smooth, isTrue);
      expect(back.pointSize, 5);
      expect(back.points, isNull, reason: "untouched, so still following");
    });
  });

  group("the series that leads its kind", () {
    late ChartData? wroteData;
    late ChartStyleDefaults? wroteStyle;

    Future<void> show(
      WidgetTester tester,
      ChartData data, {
      ChartType type = ChartType.bar,
      ChartStyleDefaults style = const ChartStyleDefaults(),
    }) async {
      wroteData = null;
      wroteStyle = null;
      setTestScreen(tester, const Size(1200, 1800));
      await tester.pumpWidget(MaterialApp(
        home: ChangeNotifierProvider(
          create: (_) => ThemeNotifier(doLoad: false),
          child: Scaffold(
            body: SingleChildScrollView(
              child: CanvasControlScope(
                maxWidth: 380,
                child: SizedBox(
                  width: 380,
                  child: ChartDataEditor(
                    data: data,
                    chartType: type,
                    style: style,
                    onChanged: (d) => wroteData = d,
                    onStyleChanged: (s, d) {
                      wroteStyle = s;
                      wroteData = d ?? wroteData;
                    },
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

    Future<void> open(WidgetTester tester, int i) async {
      await tester.tap(find.byKey(ValueKey("seriesMore$i")));
      await tester.pumpAndSettle();
    }

    void set(WidgetTester tester, String key, double value) => tester
        .widget<CanvasNumberField>(find.byKey(ValueKey(key)))
        .onChanged(value);

    testWidgets("writes the chart's own setting, so the rest follow it",
        semanticsEnabled: false, (tester) async {
      await show(tester, ChartData.parse("Cat\tOne\tTwo\nx\t10\t4"));
      await open(tester, 0);
      set(tester, "seriesCorner0", 12);

      expect(wroteStyle?.corner, 12);
      expect(wroteData, isNull,
          reason: "nothing of its own: this is the chart's answer now");
    });

    testWidgets("while the ones behind it keep their own",
        semanticsEnabled: false, (tester) async {
      await show(tester, ChartData.parse("Cat\tOne\tTwo\nx\t10\t4"));
      await open(tester, 1);
      set(tester, "seriesCorner1", 12);

      expect(wroteStyle, isNull, reason: "the first set of bars is untouched");
      expect(wroteData?.series[1].corner, 12);
      expect(wroteData?.series[0].corner, isNull);
    });

    testWidgets("and a second series opens on what it inherits",
        semanticsEnabled: false, (tester) async {
      await show(tester, ChartData.parse("Cat\tOne\tTwo\nx\t10\t4"),
          style: const ChartStyleDefaults(corner: 9));
      await open(tester, 1);
      expect(
          tester
              .widget<CanvasNumberField>(
                  find.byKey(const ValueKey("seriesCorner1")))
              .value,
          9,
          reason: "never a bare nought that has to be decoded");
    });

    testWidgets("is worked out per kind of drawing, not per position",
        semanticsEnabled: false, (tester) async {
      // The commonest interesting chart: a set of bars with a line over it.
      // The line is the second series and the first line, so it is the one
      // that answers for lines.
      var data = ChartData.parse("Cat\tBars\tLine\nx\t10\t4");
      data = ChartData(categories: data.categories, series: [
        data.series[0],
        data.series[1].copyWith(type: ChartType.line),
      ]);
      await show(tester, data);

      await open(tester, 1);
      set(tester, "seriesWidth1", 7);
      expect(wroteStyle?.width, 7, reason: "it leads the lines");
      expect(wroteData, isNull);
    });

    testWidgets("so the first set of bars still answers for the bars",
        semanticsEnabled: false, (tester) async {
      var data = ChartData.parse("Cat\tBars\tLine\nx\t10\t4");
      data = ChartData(categories: data.categories, series: [
        data.series[0],
        data.series[1].copyWith(type: ChartType.line),
      ]);
      await show(tester, data);

      await open(tester, 0);
      set(tester, "seriesCorner0", 3);
      expect(wroteStyle?.corner, 3);
    });

    testWidgets("spacing is only on the bars that lead",
        semanticsEnabled: false, (tester) async {
      // The bars all stand in the same slots, so how wide those slots are is
      // one number for the chart -- not one per series that would quietly
      // overrule the others.
      await show(tester, ChartData.parse("Cat\tOne\tTwo\nx\t10\t4"));
      await open(tester, 0);
      await open(tester, 1);
      expect(find.byKey(const ValueKey("seriesGap0")), findsOneWidget);
      expect(find.byKey(const ValueKey("seriesGap1")), findsNothing);
      expect(find.byKey(const ValueKey("seriesCorner1")), findsOneWidget);
    });
  });

  group("and the drawing follows the series, not the chart", () {
    // The wiring the settings are worth nothing without: a per-series answer
    // the painter never reads is a control that does nothing, which is
    // indistinguishable from a broken one.
    const size = Rect.fromLTWH(0, 0, 200, 160);

    ChartElement lined(List<ChartSeries> series) => ChartElement(
          const ElementBase(id: "c", width: 200, height: 160),
          type: ChartType.line,
          showLegend: false,
          showXLabels: false,
          showYLabels: false,
          showGrid: false,
          data: ChartData(categories: const ["a", "b", "c"], series: series),
        );

    const blue = Color(0xFF3D7EFF);
    const amber = Color(0xFFFFB020);

    /// amberInk counts the pixels of the second series' colour.
    Future<int> amberInk(ChartElement e) async {
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.drawRect(size, Paint()..color = const Color(0xFF000000));
      paintChart(canvas, size, e);
      var image = await recorder.endRecording().toImage(200, 160);
      var bytes = (await image.toByteData())!;
      var n = 0;
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        var p = bytes.getUint32(i);
        var r = (p >> 24) & 0xFF, g = (p >> 16) & 0xFF, b = (p >> 8) & 0xFF;
        if (r > 0x90 && g > 0x70 && b < 0x80) n++;
      }
      image.dispose();
      return n;
    }

    testWidgets("one series can be dotted while the other is not",
        semanticsEnabled: false, (tester) async {
      late int following, own;
      await tester.runAsync(() async {
        const first = ChartSeries(name: "a", color: blue, values: [50, 90, 50]);
        const second =
            ChartSeries(name: "b", color: amber, values: [20, 60, 20]);
        following = await amberInk(lined(const [first, second]));
        own = await amberInk(
            lined([first, second.copyWith(points: true, pointSize: 5)]));
      });
      expect(own, greaterThan(following),
          reason: "the dots are on the series that asked for them");
    });

    testWidgets("and one can be thicker than the other",
        semanticsEnabled: false, (tester) async {
      late int thin, thick;
      await tester.runAsync(() async {
        const first = ChartSeries(name: "a", color: blue, values: [50, 90, 50]);
        const second =
            ChartSeries(name: "b", color: amber, values: [20, 60, 20]);
        thin = await amberInk(lined(const [first, second]));
        thick = await amberInk(lined([first, second.copyWith(width: 9)]));
      });
      expect(thick, greaterThan(thin));
    });
  });
}
