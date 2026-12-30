import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/chart_play.dart';
import 'package:bruig/plugin_system/canvas/model/chart_words.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_glides.dart';
import 'package:bruig/plugin_system/canvas/render/chart_morph.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';

import 'support/canvas_audio_fake.dart';

// canvas_chart_play_test.dart is a chart in motion and its live words:
// words in braces worked out from the numbers, whole ones kept whole
// part-way; a chart part-way between two dates, bars between their places;
// playing through its dates without a stop, and through its steps, each
// held then eased into the next. Steps moved on by the timeline's marks or
// by the scenes instead of their own pace; a chart gliding to new numbers
// in the editor; lines sliding between places; its series arriving one
// after another; and a chart arriving out of the one before it.

const weeks = [
  ["Date", "Team", "Points"],
  ["16 Aug", "Arsenal", "3"],
  ["16 Aug", "Chelsea", "1"],
  ["16 Aug", "Spurs", "0"],
  ["23 Aug", "Arsenal", "4"],
  ["23 Aug", "Chelsea", "4"],
  ["23 Aug", "Spurs", "6"],
];

const sheet = DataSheet(id: "s", cells: weeks);
final range = CellRange(0, 0, weeks.length - 1, 2);
final race =
    SheetLink("s", range, labels: 1, series: [2], through: 0, sortBy: 2);

ChartShown read(SheetLink link) => chartDataOf(sheet, link, const ChartData());

void main() {
  group("live words", () {
    var data = read(race);

    test("worked out from the numbers drawn", () {
      expect(data.data.categories, ["Spurs", "Arsenal", "Chelsea"]);
      expect(liveWords(data, "{leader by Points} top on {most Points}"),
          "Spurs top on 6");
      expect(liveWords(data, "{last by Points}, {least Points}"), "Chelsea, 4");
      expect(liveWords(data, "{Points of Arsenal}"), "4");
      expect(liveWords(data, "{total of points} in all, {average of Points}"),
          "14 in all, 4.7");
      expect(liveWords(data, "{count} clubs on {date}"), "3 clubs on 23 Aug");
      expect(liveWords(data, "No braces"), "No braces");
      expect(liveWords(data, "{who knows}"), "{?who knows}");
    });

    test("words to offer", () {
      expect([for (var (n, _) in wordChoices(data)) n],
          containsAll(["Date", "Leader", "Most Points", "Points of Spurs"]));
    });
  });

  group("in motion", () {
    test("part-way between two dates: numbers and places between", () {
      var a = read(race.copyWith(at: "16 Aug"));
      var b = read(race.copyWith(at: "23 Aug"));
      expect(a.data.categories, ["Arsenal", "Chelsea", "Spurs"]);
      var half = chartBlend(a, b, 0.5);
      expect(half.data.categories, b.data.categories);
      // Spurs: from 0 in third place to 6 in first.
      expect(half.data.series.single.values.first, 3);
      expect(half.reading.slotAt(0), 1,
          reason: "half way from slot 2 to slot 0");
      // Whole numbers stay whole in the words, part-way.
      expect(liveWords(half, "{Points of Chelsea}"), anyOf("2", "3"));
      expect(chartBlend(a, b, 0), same(a));
      expect(chartBlend(a, b, 1), same(b));
    });

    test("playing through its dates, a second each, without a stop", () {
      var e = ChartElement(const ElementBase(id: "c"),
          type: ChartType.horizontalBar, sheet: race, play: 1);
      expect(playLength(e, sheet), 1, reason: "two dates, a second apart");
      var start = chartPlaying(e, sheet, 0);
      expect(start.reading.at, "16 Aug");
      expect(start.data.categories.first, "Arsenal");
      var mid = chartPlaying(e, sheet, 0.5);
      expect(mid.reading.slots, isNotEmpty, reason: "bars on their way");
      var end = chartPlaying(e, sheet, 5);
      expect(end.reading.at, "23 Aug");
      expect(end.data.categories.first, "Spurs");
      // Still, it is itself.
      expect(chartPlaying(e.copyWith(play: 0), sheet, 1), isA<ChartElement>());
    });

    test("through its steps: each held, then eased into the next", () {
      var link = race.copyWith(through: null);
      var e = ChartElement(const ElementBase(id: "c"),
          sheet: link,
          play: 2,
          title: "Whole league",
          steps: const [
            ChartStep(name: "All", title: "Whole league"),
            ChartStep(
                name: "Top",
                title: "{leader by Points} leads",
                highlights: [
                  ChartHighlight(reach: ChartReach.top, n: 1, fade: true)
                ]),
          ]);
      expect(playLength(e, sheet), 2);
      expect(chartPlaying(e, sheet, 0.5).title, "Whole league");
      expect(chartPlaying(e, sheet, 0.5).reading.categoryColours, isEmpty,
          reason: "held on the first step");
      var second = chartPlaying(e, sheet, 4);
      expect(second.title, "{leader by Points} leads");
      expect(second.highlights, hasLength(1));
      expect(second.reading.categoryColours, isNotEmpty);
    });

    // The step being worked on lives in the chart's own fields, so the
    // Studio edits it as it edits any chart: a step and the chart showing
    // it hold the same title, highlights, notes and date.
    test("a chart shows a step in its own fields, and is that step", () {
      const step = ChartStep(
          name: "Top",
          title: "Top one",
          highlights: [ChartHighlight(reach: ChartReach.top, n: 1)],
          notes: [ChartNote(text: "Average")],
          at: "16 Aug");
      var e = ChartElement(const ElementBase(id: "c"),
          sheet: race, title: "Whole league", steps: const [step]);
      var shown = e.showingStep(step);
      expect(shown.title, step.title);
      expect(shown.highlights, step.highlights);
      expect(shown.notes, step.notes);
      expect(shown.sheet!.at, step.at);
      expect(shown.steps, e.steps, reason: "the rest of the chart as it was");
      expect(shown.asStep(name: "Top"), step);
      expect(const ChartElement(ElementBase(id: "c")).showingStep(step).sheet,
          isNull,
          reason: "no sheet, no date to show");
    });
  });

  group("steps that follow", () {
    var e = ChartElement(const ElementBase(id: "c"),
        sheet: race.copyWith(through: null),
        play: 2,
        title: "Whole league",
        follow: ChartStepsFollow.marks,
        steps: const [
          ChartStep(name: "All", title: "Whole league"),
          ChartStep(
              name: "Top",
              title: "Top one",
              highlights: [ChartHighlight(reach: ChartReach.top, n: 1)]),
          ChartStep(name: "End", title: "The end"),
        ]);

    test("the marks: a step from each mark on", () {
      // Marks at 2s and 5s at 30 frames a second, given out of order.
      expect(stepByMarks([150, 60], 3, 30, 30), (0, double.infinity));
      expect(stepByMarks([150, 60], 3, 75, 30), (1, 0.5));
      expect(stepByMarks([150, 60], 3, 210, 30), (2, 2.0));
      expect(stepByMarks([10, 20, 30, 40], 3, 45, 30).$1, 2,
          reason: "no further than the last step");
      expect(stepByMarks([], 3, 500, 30), (0, double.infinity));
    });

    test("the scenes: a step in each scene it is in", () {
      expect(stepByScenes([1, 3, 4], 3), 1);
      expect(stepByScenes([1, 3, 4], 4), 2);
      expect(stepByScenes([1, 3, 4], 0), 0, reason: "not in it: the first");
    });

    test("eased into a step, then held; not paced by its own clock", () {
      expect(chartPlaying(e, sheet, 4), same(e));
      var held = chartAtStep(e, sheet, 1, 5);
      expect(held.title, "Top one");
      expect(held.reading.categoryColours, isNotEmpty);
      var early = chartAtStep(e, sheet, 1, 0.05);
      expect(early.title, "Whole league", reason: "still most like the first");
      var late = chartAtStep(e, sheet, 1, 0.5);
      expect(late.title, "Top one");
      expect(chartAtStep(e, sheet, 9, 5).title, "The end");
      expect(chartAtStep(e, sheet, 0, 0).title, "Whole league");
    });

    test("its own pace by default, which is not written", () {
      Map<String, dynamic> saved(ChartElement c) =>
          jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>;
      ChartElement read(Map<String, dynamic> json) =>
          elementFromJson(json) as ChartElement;
      var own = e.copyWith(follow: ChartStepsFollow.time);
      expect(own.toJson().containsKey("follow"), isFalse);
      expect(read(saved(own)).follow, ChartStepsFollow.time);
      expect(saved(e)["follow"], "marks", reason: "saved by its name");
      expect(read(saved(e)).follow, ChartStepsFollow.marks);
      expect(read({...saved(e), "follow": "nonsense"}).follow,
          ChartStepsFollow.time,
          reason: "a name this build does not know: its own pace");
    });
  });

  group("gliding to new numbers", () {
    ChartShown points(List<double> v) => (
          data: ChartData(
              categories: const ["A", "B"],
              series: [ChartSeries(name: "P", color: Colors.blue, values: v)]),
          reading: const ChartReading(),
        );
    List<double> values(ChartShown s) => s.data.series.single.values;
    CanvasController opened() {
      var c = CanvasController(
          CanvasDocument.fromJson(CanvasDocument(elements: [
            ChartElement(const ElementBase(id: "c", width: 400, height: 300),
                data: points([1, 2]).data),
          ]).toJson()),
          audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      return c;
    }

    testWidgets("eased frame by frame, then let go", semanticsEnabled: false,
        (tester) async {
      // A frame drawn after [wait], as the stage draws one when asked.
      Future<void> frame([Duration wait = Duration.zero]) async {
        tester.binding.scheduleFrame();
        await tester.pump(wait);
      }

      var asked = 0;
      var glides = ChartGlides(() => asked++);
      glides.start("g", points([0, 10]));
      await frame();
      expect(values(glides.glided("g", points([10, 0]))), [0, 10],
          reason: "the first frame drawn starts it");
      await frame(const Duration(milliseconds: 300));
      var half = values(glides.glided("g", points([10, 0])));
      expect(half[0], inExclusiveRange(0, 10));
      expect(half[1], inExclusiveRange(0, 10));
      await frame();
      expect(asked, greaterThan(0),
          reason: "asks for the next frame while under way");
      await frame(const Duration(seconds: 1));
      expect(values(glides.glided("g", points([10, 0]))), [10, 0]);
      expect(glides.isEmpty, isTrue);
    });

    testWidgets("a change of numbers in the editor starts one, on its canvas",
        semanticsEnabled: false, (tester) async {
      var c = opened(), other = opened();
      var chart = c.document.elementById("c") as ChartElement;
      c.replaceElement(chart.copyWith(title: "Only words"));
      expect(c.chartGlides.isEmpty, isTrue,
          reason: "the same numbers: nothing to ease");
      c.replaceElement(chart.copyWith(data: points([5, 1]).data));
      expect(c.chartGlides.gliding("c"), isTrue);
      expect(values(c.chartGlides.glided("c", points([5, 1]))), [1, 2],
          reason: "from the numbers it had");
      expect(other.chartGlides.isEmpty, isTrue,
          reason: "another canvas's charts are its own");
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets("a chart taken out while gliding leaves no glide behind",
        semanticsEnabled: false, (tester) async {
      var c = opened();
      var chart = c.document.elementById("c") as ChartElement;
      c.replaceElement(chart.copyWith(data: points([5, 1]).data));
      expect(c.chartGlides.gliding("c"), isTrue);
      c.deleteElement("c");
      expect(c.chartGlides.isEmpty, isTrue);
    });
  });

  test("lines slide between places, as bars do", () {
    List<double> xs(ChartData d, [ChartReading r = const ChartReading()]) {
      var parts = chartPartsOf(
          ChartElement(const ElementBase(id: "c", width: 600, height: 400),
              type: ChartType.line, data: d, reading: r),
          const Rect.fromLTWH(0, 0, 600, 400));
      return [
        for (var p in parts.where((p) => p.kind == ChartPartKind.mark))
          p.rect.center.dx
      ];
    }

    var d = ChartData(categories: const [
      "A",
      "B",
      "C"
    ], series: [
      ChartSeries(name: "P", color: Colors.blue, values: const [1, 2, 3]),
    ]);
    var still = xs(d);
    var moving = xs(d, const ChartReading(slots: [0.5, 0.5, 2]));
    expect(moving[0], greaterThan(still[0]));
    expect(moving[1], lessThan(still[1]));
    expect(moving[0], closeTo(moving[1], 0.01), reason: "passing each other");
    expect(moving[2], closeTo(still[2], 0.01));
  });

  group("series in turn", () {
    test("each its share of the arrival, one after another", () {
      expect(seriesInTurnReveal(0.25, 0, 2), closeTo(0.5, 1e-9));
      expect(seriesInTurnReveal(0.25, 1, 2), 0);
      expect(seriesInTurnReveal(0.75, 0, 2), 1);
      expect(seriesInTurnReveal(0.75, 1, 2), closeTo(0.5, 1e-9));
    });

    test("the renderer hands each series its own reveal", () {
      var e = ChartElement(
        const ElementBase(id: "c"),
        data: ChartData.parse("Cat\tA\tB\nx\t1\t2\ny\t3\t4"),
        animation: const ChartAnimation(
            preset: ChartAnimationPreset.grow, seriesInTurn: true),
      );
      var reveal = chartSeriesReveal(e, 0, 24,
          poseAt: (_) =>
              const Keyframe(frame: 0, values: {KeyframeChannel.reveal: 0.25}));
      expect(reveal, [closeTo(0.5, 1e-9), 0]);
      // Together, nothing of its own to hand out.
      expect(
          chartSeriesReveal(
              e.copyWith(animation: e.animation.copyWith(seriesInTurn: false)),
              0,
              24),
          isNull);
    });

    test("kept", () {
      var a = const ChartAnimation(seriesInTurn: true);
      expect(ChartAnimation.fromJson(a.toJson()).seriesInTurn, isTrue);
      expect(
          const ChartAnimation().toJson().containsKey("seriesInTurn"), isFalse);
    });
  });

  test("bars in one scene become a pie in the next", () async {
    var sheet = const DataSheet(id: "s", cells: [
      ["Source", "£m"],
      ["Broadcast", "260"],
      ["Commercial", "190"],
      ["Matchday", "110"],
    ]);
    var c = CanvasController(
        CanvasDocument(sheets: [sheet], frames: 72, frameRate: 24),
        audioEngine: FakeEngine({}));
    addTearDown(c.dispose);
    var link = SheetLink("s", sheet.used, labels: 0, series: const [1]);
    var data = ChartData.parse(
        "Source\t£m\nBroadcast\t260\nCommercial\t190\nMatchday\t110");
    c.addElement(ChartElement(
        const ElementBase(id: "bars", x: 80, y: 80, width: 900, height: 500),
        type: ChartType.bar,
        sheet: link,
        data: data));
    c.addScene();
    c.addElement(ChartElement(
        const ElementBase(id: "pie", x: 300, y: 100, width: 600, height: 520),
        type: ChartType.pie,
        sheet: link,
        data: data));
    c.applyChartAnimation(c.document.elementById("pie") as ChartElement,
        ChartAnimationPreset.morph);
    var doc = c.document;
    var pie = doc.elementById("pie") as ChartElement;
    expect(morphFrom(pie, doc)?.id, "bars");
    Future<List<int>> frame(int f) async {
      var img =
          await renderFrame(doc, frame: doc.startOfScene(1) + f, scale: 0.2);
      return (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!
          .buffer
          .asUint8List();
    }

    var early = await frame(6), late = await frame(60);
    expect(early, isNot(late), reason: "on its way, then the pie");
    // In the first scene there is nothing before it: it fades in.
    c.goToScene(0);
    expect(
        morphFrom(c.document.elementById("bars") as ChartElement, c.document),
        isNull);
  });
}
