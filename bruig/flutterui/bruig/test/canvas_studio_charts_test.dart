import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/model/mix.dart';
import 'package:bruig/plugin_system/canvas/model/speech_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_charts_design.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/canvas_audio_fake.dart';
import 'support/data_studio.dart';
import 'support/studio_sweep.dart';

// canvas_studio_charts_test.dart is every control of the Data Studio's
// Charts tab pressed once: the whole chart's panel and each part's, a
// mark's, a highlight's and each kind of note's, the settings only some
// kinds have, the slots, the board and the gallery. Each panel is swept
// (studio_sweep.dart): a control that changes neither the chart nor what
// the panel shows, or throws, is named. The slots, the board and the
// gallery are pressed one by one, each checked for what it should change.
// What a part's controls draw is canvas_charts_design_test.

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and what puts it right:
/// skipped until then.
const _failingYet = <String, String>{};

/// _wrongYet are controls a sweep finds wrong today, by panel and control,
/// with the stage that puts each right; a sweep must find exactly these.
const _wrongYet = <String, Map<String, String>>{};

const league = [
  ["Club", "Last", "GD", "Pts"],
  ["Arsenal", "W", "28", "46"],
  ["Liverpool", "D", "25", "44"],
  ["Chelsea", "L", "17", "40"],
  ["Spurs", "W", "9", "33"],
];

final _range = CellRange.of(league.length, league.first.length);

void main() {
  setUp(() => CanvasSection.openAll = true);
  tearDown(() => CanvasSection.openAll = false);
  late CanvasController c;
  ChartElement chart() => c.document.elementById("c1") as ChartElement;
  SheetLink link() => chart().sheet!;

  /// studio opens the Charts tab on a chart of the league drawn as [type]
  /// from [series], tall enough that every section is built.
  Future<void> studio(WidgetTester tester,
      {ChartType type = ChartType.bar,
      ChartWay? way,
      List<int> series = const [3],
      bool second = false,
      bool narrated = false}) async {
    c = CanvasController(
        CanvasDocument.fromJson(CanvasDocument(sheets: [
          const DataSheet(id: "league", name: "League", cells: league),
        ], elements: [
          ChartElement(
              const ElementBase(
                  id: "c1", name: "Points", width: 500, height: 300),
              type: type,
              design: ChartDesign(mode: way?.saved ?? ""),
              sheet: SheetLink("league", _range, series: series)),
          if (second)
            ChartElement(
                const ElementBase(
                    id: "c2", name: "Goals", width: 500, height: 300),
                sheet: SheetLink("league", _range, series: const [2])),
          if (narrated)
            AudioElement(const ElementBase(id: "voice"),
                clip: MediaClip(
                    playlist: const [MediaSource(assetId: "v", name: "Speech")],
                    mix: ChannelMix(
                        speech: SpeechSpec(lines: [
                      SpeechLine("Arsenal lead the way"),
                      SpeechLine("Spurs are fourth"),
                    ])))),
        ]).toJson()),
        audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    // A Studio afresh, where one test opens several.
    await tester.pumpWidget(const SizedBox());
    await pumpDataStudio(tester, c,
        view: "c1", tab: "charts", size: const Size(1600, 4000), scale: 1);
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
  }

  /// sweep presses every control of the panel picked, [kind], but those
  /// [leave] names, and expects only what _wrongYet names wrong.
  Future<List<String>> sweep(WidgetTester tester, String kind,
      {List<String> leave = const [], Future<void> Function()? back}) async {
    var pressed = <String>[];
    var wrong = await sweepPanel(tester, c, "chartsPanel-$kind",
        leave: leave, pressed: pressed, back: back);
    expect(
        wrong,
        {
          for (var MapEntry(:key, :value)
              in (_wrongYet[kind] ?? const <String, String>{}).entries)
            if (!leave.contains(key)) key: value
        },
        reason: kind);
    if (leave.isEmpty) {
      expect(pressed, isNotEmpty, reason: "$kind's panel shows controls");
    }
    return pressed;
  }

  testWidgets(
      "every control of the whole chart's panel and of each part's does "
      "something",
      semanticsEnabled: false, (tester) async {
    await studio(tester);
    await sweep(tester, "chart");
    for (var part in [
      "title",
      "description",
      "legend",
      "plot",
      "xLabels",
      "yLabels",
      "series-0",
    ]) {
      await tap(tester, "chartsPart-$part");
      await sweep(tester, part.split("-").first);
      await tap(tester, "chartsCrumb-0");
    }
  });

  // Bent bars, a radar's shape, a gauge's arc, a pictogram's icons and a
  // sankey's ribbons are marks a click picks, as every other way's are. One
  // Studio over a chart drawn each way, each picked in turn.
  testWidgets(
      "a click on a chart drawn as bent bars, a filled radar, a gauge's arc, "
      "a pictogram's icons or a sankey's flows picks a mark",
      semanticsEnabled: false, (tester) async {
    const ways = [
      ChartWay.radialBarArcs,
      ChartWay.radarFilled,
      ChartWay.gaugeArc,
      ChartWay.pictogramIcons,
      ChartWay.sankeyFlows,
      ChartWay.sankeyMoney,
    ];
    c = CanvasController(
        CanvasDocument.fromJson(CanvasDocument(sheets: [
          const DataSheet(id: "league", name: "League", cells: league),
        ], elements: [
          for (var way in ways)
            ChartElement(
                ElementBase(
                    id: way.name, name: way.name, width: 500, height: 300),
                type: ChartType.values.firstWhere((t) => t.ways.contains(way)),
                design: ChartDesign(mode: way.saved),
                sheet: SheetLink("league", _range, series: const [3])),
        ]).toJson()),
        audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    await pumpDataStudio(tester, c,
        view: ways.first.name,
        tab: "charts",
        size: const Size(1600, 4000),
        scale: 1);
    for (var way in ways) {
      await tap(tester, "chartsPick-${way.name}");
      expect(
          tester.widget<Text>(find.byKey(const ValueKey("chartsTitle"))).data,
          way.name);
      var s = tester.state<ChartsDesignState>(find.byType(ChartsDesign));
      var marks = [
        for (var p in s.parts)
          if (p.kind == ChartPartKind.mark) p
      ];
      expect(marks, isNotEmpty, reason: "${way.name} notes its marks");
      // A point of the first mark that nothing written lies over.
      var mark = marks.first;
      Offset? inside;
      for (var i = 1; i < 24 && inside == null; i++) {
        for (var j = 1; j < 24 && inside == null; j++) {
          var p = mark.rect.topLeft +
              Offset(mark.rect.width * i / 24, mark.rect.height * j / 24);
          var over = s.parts.any((q) =>
              q != mark && q.kind != ChartPartKind.plot && q.contains(p));
          if (mark.contains(p) && !over) inside = p;
        }
      }
      expect(inside, isNotNull,
          reason: "a point of ${way.name}'s mark is free");
      var at = tester.getTopLeft(find.byKey(const ValueKey("chartsStage"))) +
          s.stageAt(inside!);
      // First its series, then the mark itself.
      for (var i = 0;
          i < 2 &&
              find.byKey(const ValueKey("chartsPanel-mark")).evaluate().isEmpty;
          i++) {
        await tester.tapAt(at);
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey("chartsPanel-mark")), findsOneWidget,
          reason: way.name);
    }
  });

  testWidgets("every control of a mark's, a highlight's and each note's panel",
      semanticsEnabled: false, (tester) async {
    await studio(tester);
    // A bar, clicked twice: its series, then itself. First, before a note
    // lies over the bars.
    var s = tester.state<ChartsDesignState>(find.byType(ChartsDesign));
    var bar =
        s.parts.firstWhere((p) => p.kind == ChartPartKind.mark && p.index == 1);
    var at = tester.getTopLeft(find.byKey(const ValueKey("chartsStage"))) +
        s.stageOffsetOf(bar);
    Future<void> toMark() async {
      for (var i = 0;
          i < 2 &&
              find.byKey(const ValueKey("chartsPanel-mark")).evaluate().isEmpty;
          i++) {
        await tester.tapAt(at);
        await tester.pumpAndSettle();
      }
    }

    await toMark();
    await sweep(tester, "mark", back: toMark);
    await tap(tester, "chartsCrumb-0");
    // Each Add opens what it adds.
    await pressKey(tester, "chartsAddHighlight");
    await sweep(tester, "highlight");
    await tap(tester, "chartsCrumb-0");
    var common = <String>[];
    for (var add in [
      "chartsAddAverage",
      "chartsAddBand",
      "chartsAddCallout",
      "chartsAddArrow",
      "chartsAddBracket",
    ]) {
      await pressKey(tester, add);
      common.addAll(await sweep(tester, "note", leave: common));
      await tap(tester, "chartsCrumb-0");
    }
    expect(c.document.elementById("c1"), isA<ChartElement>());
    expect(chart().notes, hasLength(5));
  });

  testWidgets(
      "what a shown legend, candles, a highlight above a number and a line "
      "at one add each does something; an eye hides; a style takes the page",
      semanticsEnabled: false, (tester) async {
    await studio(tester);
    c.replaceElement(chart().copyWith(showLegend: true, style: "Broadcast"));
    await tester.pumpAndSettle();
    await tap(tester, "chartsPart-legend");
    var common = await sweep(tester, "legend");
    expect(common, containsAll(["studioSeg-chartsLegendPlace"]));
    await tap(tester, "chartsCrumb-0");

    // A number's field takes only a number: typed below.
    Future<void> type(String key, String text) async {
      await tester.enterText(
          find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(EditableText)),
          text);
      await tester.pump(const Duration(milliseconds: 500));
    }

    await pressKey(tester, "chartsAddHighlightRule");
    common.addAll(
        await sweep(tester, "highlight", leave: [...common, "chartsValue-0"]));
    await type("chartsValue-0", "41");
    expect(chart().highlights.single.value, 41);
    await tap(tester, "chartsCrumb-0");
    await pressKey(tester, "chartsAddAverage");
    await pressKey(tester, "studioPill-chartsNoteAt-false");
    common.addAll(
        await sweep(tester, "note", leave: [...common, "chartsNoteValue-0"]));
    await type("chartsNoteValue-0", "42");
    expect(chart().notes.single.value, 42);
    await tap(tester, "chartsCrumb-0");

    await pressKey(tester, "chartsHighlightEye-0");
    expect(chart().highlights.single.off, isTrue);
    await pressKey(tester, "chartsNoteEye-0");
    expect(chart().notes.single.off, isTrue);
    var page = c.document.toJson().toString();
    await pressKey(tester, "chartsStylePage");
    expect(c.document.toJson().toString(), isNot(page));
    c.undo();
    expect(c.document.toJson().toString(), page, reason: "one step");

    await studio(tester, type: ChartType.candlestick, series: const [1, 2, 3]);
    await tap(tester, "chartsPart-series-0");
    common.addAll(await sweep(tester, "series", leave: common));
    expect(common, containsAll(["chartsRise", "chartsFall"]));
  });

  testWidgets("every control only some kinds have, and each kind's series",
      semanticsEnabled: false, (tester) async {
    var common = <String>[];
    for (var (type, series) in [
      (ChartType.line, [2, 3]),
      (ChartType.pie, [3]),
      (ChartType.donut, [3]),
      (ChartType.gauge, [3]),
      (ChartType.pictogram, [3]),
      (ChartType.timeline, [3]),
    ]) {
      await studio(tester, type: type, series: series);
      common.addAll(await sweep(tester, "chart", leave: common));
      await tap(tester, "chartsPart-series-0");
      common.addAll(await sweep(tester, "series", leave: common));
    }
    // A line's own, a pie's shape, a ring's hole, a pictogram's icon and
    // a timeline's spacing each were among them.
    expect(
        common,
        containsAll([
          "studioSeg-chartsSmooth",
          "studioSeg-chartsHalf",
          "studioSeg-chartsGaps",
          "chartsSlider-Hole",
          "chartsPictoShape",
          "chartsEven",
        ]));
  });

  testWidgets("steps from the narration, a step for each line",
      semanticsEnabled: false, (tester) async {
    await studio(tester, narrated: true);
    await pressKey(tester, "chartsStorySteps");
    expect(chart().steps, hasLength(2));
  });

  testWidgets("each slot writes what the chart reads", semanticsEnabled: false,
      (tester) async {
    await studio(tester);
    Future<void> changes(String key, Object? Function() read) async {
      var was = read();
      await pressKey(tester, key);
      expect(read(), isNot(was), reason: "$key changed nothing");
    }

    await changes("chartsLabels", () => link().labels);
    await pickFrom(tester, "chartsLabels", "Club");
    await changes("chartsGroup", () => link().group);
    await pickFrom(tester, "chartsGroup", "each row");
    await pickFrom(tester, "chartsAddValue", "GD");
    expect(link().series, [3, 2]);
    await tap(tester, "chartsRemove-GD");
    expect(link().series, [3]);
    await changes("chartsColourBy", () => link().colourBy);
    await changes("chartsSplit", () => link().split);
    await pickFrom(tester, "chartsSplit", "One chart");
    await changes("chartsThrough", () => link().through);
    await changes("chartsAt", () => link().at);
    await pickFrom(tester, "chartsRows", "Top");
    expect(link().top, 5);
    await changes("chartsTopN", () => link().top);
    await pickFrom(tester, "chartsRows", "Places");
    expect(link().places, "1-3");
    await changes("chartsPlaces", () => link().places);
    await changes("chartsGap", () => link().gap);
    await changes("chartsSort", () => link().sortBy);
    await changes("chartsDescending", () => link().descending);
    await pickFrom(tester, "chartsType", ChartType.line.label);
    expect(chart().type, ChartType.line);
  });

  testWidgets(
      "the Kind slot sets the chart's type with its first series following",
      skip: _failingYet.containsKey(
          "the Kind slot sets the chart's type with its first series following"),
      semanticsEnabled: false, (tester) async {
    await studio(tester, type: ChartType.line, series: [2, 3]);
    // The first series pinned to bars, as moving a bar series first leaves
    // it.
    c.replaceElement(chart().copyWith(
        data: chart().data.copyWith(series: [
      chart().data.series[0].copyWith(type: ChartType.bar),
      chart().data.series[1],
    ])));
    await tester.pumpAndSettle();
    expect(chart().data.series[0].type, ChartType.bar);
    await pickFrom(tester, "chartsType", ChartType.area.label);
    expect(chart().type, ChartType.area);
    expect(chart().data.series[0].type, isNull,
        reason: "as the panel's type does: the first series follows");
  });

  testWidgets("Steps can go back to automatic in the Studio as in the panel",
      skip: _failingYet.containsKey(
          "Steps can go back to automatic in the Studio as in the panel"),
      semanticsEnabled: false, (tester) async {
    await studio(tester);
    expect(chart().axisSteps, 0, reason: "automatic, the chart's own choice");
    await tap(tester, "chartsPart-yLabels");
    var steps = tester.widget<CanvasStepper>(
        find.byKey(const ValueKey("chartsSlider-Steps")));
    expect(steps.value, 0, reason: "it shows what the chart is set to");
    expect(steps.min, 0, reason: "nought, automatic, can be chosen again");
  });

  testWidgets(
      "the board: each view together, a layout, a chart picked; a column "
      "offered to a slot",
      semanticsEnabled: false, (tester) async {
    await studio(tester, second: true);
    await tap(tester, "chartsBoard");
    expect(find.byKey(const ValueKey("chartsBoardGrid")), findsOneWidget);
    var layout = find.byKey(const ValueKey("chartsLayout"));
    Object? laidOut() => (tester.widget(layout) as dynamic).value;
    var was = laidOut();
    await pressKey(tester, "chartsLayout");
    expect(laidOut(), isNot(was));
    await tap(tester, "chartsBoard");
    expect(find.byKey(const ValueKey("chartsBoardGrid")), findsNothing);
    await tap(tester, "chartsPick-c2");
    String title() =>
        tester.widget<Text>(find.byKey(const ValueKey("chartsTitle"))).data!;
    expect(title(), "Goals");
    await tap(tester, "chartsPick-c1");
    expect(title(), "Points");
    // A column clicked: where it can go.
    for (var (put, read) in [
      ("chartsPutLabels", () => link().labels),
      ("chartsPutThrough", () => link().through),
      ("chartsPutSplit", () => link().split),
    ]) {
      await tap(tester, "chartsColumn-1");
      expect(find.byKey(const ValueKey("chartsOffer")), findsOneWidget);
      var before = read();
      await tap(tester, put);
      expect(read(), 1, reason: put);
      expect(before, isNot(1));
      c.undo();
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
      "the gallery: searched, by use, a kind's designs and back, a design "
      "replayed, and cancelled",
      semanticsEnabled: false, (tester) async {
    await studio(tester);
    var before = c.document.toJson().toString();
    await tap(tester, "chartsNew");
    int kinds() => find
        .byWidgetPredicate((w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith("chartsKind-"))
        .evaluate()
        .length;
    expect(find.byKey(const ValueKey("chartsKindSays-bar")), findsOneWidget,
        reason: "each kind says how it fits the columns");
    var all = kinds();
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey("chartsGallerySearch")),
            matching: find.byType(EditableText)),
        "spider");
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("chartsKind-radar")), findsOneWidget);
    expect(kinds(), lessThan(all));
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey("chartsGallerySearch")),
            matching: find.byType(EditableText)),
        "");
    await tester.pumpAndSettle();
    expect(kinds(), all);
    var use = find
        .byWidgetPredicate((w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith("chartsGalleryUse-") &&
            (w.key as ValueKey<String>).value != "chartsGalleryUse-all")
        .first;
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(kinds(), lessThan(all));
    await tap(tester, "chartsGalleryUse-all");
    await tap(tester, "chartsKind-bar");
    expect(find.byKey(const ValueKey("chartsGalleryPresets")), findsOneWidget);
    await tap(tester, "chartsGalleryBack");
    expect(find.byKey(const ValueKey("chartsGalleryPresets")), findsNothing);
    await tap(tester, "chartsKind-bar");
    await tap(tester, "chartsPreset-0");
    await tester.tap(find.byKey(const ValueKey("chartsGalleryReplay")));
    await tester.pump(const Duration(milliseconds: 100));
    var preview = tester.state<ChartsDesignState>(find.byType(ChartsDesign));
    expect(preview.mounted, isTrue);
    await tester.pumpAndSettle();
    await tap(tester, "chartsGalleryCancel");
    expect(find.byKey(const ValueKey("chartsGallery")), findsNothing);
    expect(c.document.toJson().toString(), before, reason: "nothing was made");
  });
}
