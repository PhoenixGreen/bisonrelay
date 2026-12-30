import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/chart_play.dart';
import 'package:bruig/plugin_system/canvas/model/chart_presets.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/table_presets.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';

// canvas_chart_presets_test.dart is the Charts tab's gallery as a model:
// every kind reads ticked columns or says what it needs; every starting
// design builds a chart from them and draws in every style; each design
// made from a sheet's ticked columns as the gallery makes it, and what a
// column's contents say it is.

const weeks = [
  ["Week", "Club", "Pts", "GD", "Won", "Drawn", "Lost"],
  ["1", "Arsenal", "3", "2", "1", "0", "0"],
  ["1", "Chelsea", "1", "0", "0", "1", "0"],
  ["1", "Spurs", "0", "-1", "0", "0", "1"],
  ["2", "Arsenal", "6", "4", "2", "0", "0"],
  ["2", "Chelsea", "4", "1", "1", "1", "0"],
  ["2", "Spurs", "3", "0", "1", "0", "1"],
];

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and when it is put right: skipped until then.
const _failingYet = <String, String>{};

List<List<String>> cellsOf(String tsv) =>
    [for (var l in tsv.trim().split("\n")) l.split("\t")];

/// made is [kind]'s design [name] from [tsv] with [ticks] ticked, as the
/// gallery makes it.
ChartElement? made(ChartType kind, String name, String tsv, List<String> ticks,
    {double width = 480, double height = 300}) {
  var sheet = DataSheet(id: "s", cells: cellsOf(tsv));
  var range = sheet.used;
  var head = sheet.cells.first;
  var p = picksFrom(sheet, range, [for (var t in ticks) head.indexOf(t)]);
  var k = chartKinds.firstWhere((k) => k.type == kind);
  var preset = k.presets.firstWhere((p) => p.name == name);
  return presetChart(k, preset, p,
      ChartElement(ElementBase(id: "c", width: width, height: height)));
}

Future<ByteData> drawn(ChartElement e) async {
  var rec = ui.PictureRecorder();
  paintChart(ui.Canvas(rec), Rect.fromLTWH(0, 0, e.width, e.height), e);
  var image =
      await rec.endRecording().toImage(e.width.round(), e.height.round());
  return (await image.toByteData())!;
}

const seasonsTsv = """Season\tArsenal\tLiverpool\tChelsea
2023\t89\t82\t63
2024\t74\t84\t69
2025\t79\t88\t66""";

const weeksTsv = """Week\tClub\tPts
1\tArsenal\t3
1\tChelsea\t1
2\tArsenal\t6
2\tChelsea\t4""";

void main() {
  var sheet = const DataSheet(id: "s", cells: weeks);
  var range = const CellRange(0, 0, 6, 6);
  Picks picks(List<int> cols) =>
      picksOf(sheet, range, cols, const [2, 3, 4, 5, 6], const [0], const [1]);
  const like = ChartElement(ElementBase(id: "c", width: 480, height: 300));

  test("each kind reads the ticked columns, or says what it needs", () {
    var one = picks([1, 2]);
    expect(
        chartKinds
            .firstWhere((k) => k.type == ChartType.horizontalBar)
            .reads(one),
        isNotNull);
    expect(chartKinds.firstWhere((k) => k.type == ChartType.scatter).reads(one),
        isNull,
        reason: "a scatter needs two numbers");
    expect(chartKinds.firstWhere((k) => k.type == ChartType.line).reads(one),
        isNull,
        reason: "a line needs a date");
    var timed = picks([0, 1, 2]);
    var line =
        chartKinds.firstWhere((k) => k.type == ChartType.line).reads(timed)!;
    expect(line.labels, 0);
    expect(line.colourBy, 1, reason: "a line per club");
    for (var k in chartKinds) {
      expect(k.columnsWanted, isNotEmpty);
      expect(k.presets, isNotEmpty);
    }
  });

  test("every design builds from the columns and draws in every style", () {
    var all = picks([0, 1, 2, 3, 4, 5, 6]);
    var made = 0;
    for (var k in chartKinds) {
      for (var pr in k.presets) {
        var chart = presetChart(k, pr, all, like);
        if (chart == null) continue;
        made++;
        expect(chart.type, isNotNull);
        for (var st in [null, ...dataStyles]) {
          var c = st == null ? chart : chartInStyle(chart, st);
          var recorder = ui.PictureRecorder();
          paintChart(
              ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 480, 300), c,
              reveal: 0.4);
          recorder.endRecording().dispose();
        }
      }
    }
    expect(made, greaterThan(60));
  });

  test("a race needs a date column; with one it plays through it", () {
    var bars = chartKinds.firstWhere((k) => k.type == ChartType.horizontalBar);
    var race = bars.presets.firstWhere((p) => p.plays);
    expect(race.needs!(picks([1, 2])), "a date column");
    var chart = presetChart(bars, race, picks([0, 1, 2]), like)!;
    expect(chart.sheet!.through, 0);
    expect(chart.play, greaterThan(0));
  });

  test("an extra changes the design; a style keeps it", () {
    var cols = chartKinds.firstWhere((k) => k.type == ChartType.bar);
    var chart = presetChart(cols, cols.presets.first, picks([1, 2]), like,
        mods: {ChartModifier.average, ChartModifier.highlight})!;
    expect(chart.notes.single.kind, ChartNoteKind.line);
    expect(chart.highlights, hasLength(1));
    var styled = chartInStyle(chart, dataStyleNamed("Minimal")!);
    expect(styled.notes, chart.notes);
    expect(styled.sheet, chart.sheet);
    expect(styled.sliceColors, isEmpty, reason: "columns keep one colour");
  });

  test("a chart's design: saved only when set, and drawn", () {
    var d = const ChartDesign(track: true, labelsAbove: true, half: true);
    var c =
        const ChartElement(ElementBase(id: "c"), type: ChartType.horizontalBar)
            .copyWith(design: d);
    expect(c.toJson()["design"], d.toJson());
    expect(
        const ChartElement(ElementBase(id: "c")).toJson().containsKey("design"),
        isFalse);
    // Every switch drawn, on the types it means something for.
    var all = picksOf(sheet, range, [0, 1, 2, 3, 4], const [2, 3, 4, 5, 6],
        const [0], const [1]);
    for (var type in [
      ChartType.bar,
      ChartType.horizontalBar,
      ChartType.line,
      ChartType.scatter,
      ChartType.pie,
      ChartType.donut
    ]) {
      var kind = chartKinds.firstWhere((k) => k.type == type);
      var chart = presetChart(kind, kind.presets.first, all, like);
      if (chart == null) continue;
      var on = chart.copyWith(
          showValues: true,
          design: const ChartDesign(
              track: true,
              valuesInside: true,
              labelsAbove: true,
              step: true,
              quadrants: true,
              trend: true,
              connect: true,
              half: true,
              gaps: true));
      var recorder = ui.PictureRecorder();
      paintChart(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 480, 300), on);
      recorder.endRecording().dispose();
    }
  });

  // The research's nine new kinds, each with its ways.
  test("the new kinds: in the gallery, their ways saved", () {
    var added = [
      ChartType.diverging,
      ChartType.dumbbell,
      ChartType.waterfall,
      ChartType.heatmap,
      ChartType.bigNumber,
      ChartType.beeswarm,
      ChartType.parliament,
      ChartType.tileMap,
      ChartType.pyramid,
    ];
    for (var t in added) {
      var kind = chartKinds.firstWhere((k) => k.type == t);
      expect(kind.newBadge, isTrue);
      expect(t.ways, isNotEmpty);
    }
    expect(ChartWay.of(ChartType.dumbbell, ""), ChartWay.dumbbellGap);
    expect(ChartWay.of(ChartType.dumbbell, "arrows"), ChartWay.dumbbellArrows);
    expect(ChartWay.of(ChartType.dumbbell, "nonsense"), ChartWay.dumbbellGap,
        reason: "a way this build does not know is the type's first");
  });

  // The research's motion rules: a line drawn steadily, bars easing out
  // without overshooting, staggered a little.
  test("designs arrive by the motion rules", () {
    var all = picksOf(
        sheet, range, [0, 1, 2], const [2, 3, 4, 5, 6], const [0], const [1]);
    for (var k in chartKinds) {
      for (var pr in k.presets) {
        var chart = presetChart(k, pr, all, like);
        if (chart == null || !chart.animation.on) continue;
        var a = chart.animation;
        expect(
            a.ease,
            isNot(
                anyOf(ChartEase.overshoot, ChartEase.bounce, ChartEase.spring)),
            reason: "${k.type.label} · ${pr.name}: no overshoot on data marks");
        if (a.preset == ChartAnimationPreset.drawOn) {
          expect(a.ease, ChartEase.linear,
              reason: "${k.type.label} · ${pr.name}");
        }
      }
    }
  });

  // A design is picked by its name in the gallery.
  test("no two designs of a kind share a name; nor do two of a table", () {
    for (var k in chartKinds) {
      var names = [for (var p in k.presets) p.name];
      expect(names.toSet(), hasLength(names.length), reason: k.type.label);
    }
    for (var k in tableKinds) {
      var names = [for (var p in k.presets) p.name];
      expect(names.toSet(), hasLength(names.length), reason: k.name);
    }
  });

  var name = "no two designs of a kind make the same chart";
  test(name, () {
    var all = picks([0, 1, 2, 3, 4, 5, 6]);
    var same = <String>[];
    for (var k in chartKinds) {
      var made = <String, String>{};
      for (var pr in k.presets) {
        var chart = presetChart(k, pr, all, like);
        if (chart == null) continue;
        var saved = jsonEncode(chart.toJson());
        if (made[saved] case var first?) {
          same.add("${k.type.label}: ${pr.name} is $first");
        }
        made[saved] = pr.name;
      }
    }
    expect(same, isEmpty);
  }, skip: _failingYet[name]);

  // A way named wrongly is drawn as the kind's first, and nothing says so.
  test("every design draws its kind in one of the kind's own ways", () {
    var all = picks([0, 1, 2, 3, 4, 5, 6]);
    var wrong = <String>[];
    for (var k in chartKinds) {
      var ways = [for (var w in k.type.ways) w.saved];
      for (var pr in k.presets) {
        var mode = presetChart(k, pr, all, like)?.design.mode ?? "";
        if (mode.isNotEmpty && !ways.contains(mode)) {
          wrong.add("${k.type.label}: ${pr.name} draws \"$mode\"");
        }
      }
    }
    expect(wrong, isEmpty);
    expect({for (var k in chartKinds) k.type}, ChartType.values.toSet(),
        reason: "a kind in the gallery for every type");
  });

  // At rest, each way is drawn by canvas_chart_type_test.dart.
  test("every way of every kind draws arriving", () {
    var all = picksOf(sheet, range, [0, 1, 2, 3, 4, 5, 6],
        const [2, 3, 4, 5, 6], const [0], const [1]);
    for (var k in chartKinds) {
      var ways = k.type.ways;
      if (ways.isEmpty) continue;
      for (var pr in k.presets) {
        var chart = presetChart(k, pr, all, like);
        if (chart == null) continue;
        for (var w in ways) {
          var c = chart.copyWith(design: chart.design.copyWith(mode: w.saved));
          var recorder = ui.PictureRecorder();
          paintChart(
              ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 480, 300), c,
              reveal: 0.4);
          recorder.endRecording().dispose();
        }
      }
    }
  });

  test("the top five and everyone else; a histogram's counts", () {
    var link = const SheetLink("s", CellRange(0, 0, 6, 6),
        labels: 1, series: [2], sortBy: 2, top: 2, others: true);
    var d = chartDataOf(sheet, link, const ChartData());
    expect(d.data.categories.last, "All others");
    expect(d.data.categories, hasLength(3));
    var shown = d.data.series.single.values;
    // Each club once (its latest points): Arsenal 6, Chelsea 4, and Spurs'
    // 3 as everyone else.
    expect(d.data.categories.take(2), ["Arsenal", "Chelsea"]);
    expect(shown, [6, 4, 3], reason: "nothing lost");
    var bins = chartDataOf(
        sheet,
        link.copyWith(top: 0, others: false, bins: 3, sortBy: null),
        const ChartData());
    expect(bins.data.categories, hasLength(3));
    expect(bins.data.series.single.values.fold(0.0, (a, b) => a + b), 6);
  });

  // A flow as where the money goes, bubbles in groups, a radar against
  // another.
  test("the last designs: money, groups and against another", () async {
    ChartPreset named(ChartType t, String n) => chartKinds
        .firstWhere((k) => k.type == t)
        .presets
        .firstWhere((p) => p.name == n);
    expect(
        named(ChartType.sankey, "Where the money goes")
            .apply(like, picks([2]))
            .design
            .mode,
        "money");
    expect(
        named(ChartType.radar, "Against another")
            .apply(like, picks([2]))
            .design
            .mode,
        "compare");
    var groups = named(ChartType.bubbles, "In groups");
    // Grouped by a second column of names, else a cluster a column of
    // numbers; with neither, it says what it needs.
    var byName =
        picksOf(sheet, range, [1, 0, 2], const [2], const [], const [1, 0]);
    expect(groups.needs!(byName), isNull);
    expect(
        groups.needs!(
            picksOf(sheet, range, [1, 2], const [2], const [], const [1])),
        isNotNull);

    // A colour-by column of words: each bubble's group.
    var clubs = const DataSheet(id: "g", cells: [
      ["Club", "Group", "Pts"],
      ["Arsenal", "Top four", "74"],
      ["City", "Top four", "71"],
      ["Spurs", "Chasing", "52"],
    ]);
    var d = chartDataOf(
        clubs,
        const SheetLink("g", CellRange(0, 0, 3, 2),
            labels: 0, series: [2], colourBy: 1),
        const ChartData());
    expect(d.reading.groups, ["Top four", "Top four", "Chasing"]);
    expect(d.reading.categoryColours.toSet(), hasLength(2),
        reason: "a colour a group");

    Future<Set<int>> colours(ChartElement e) async {
      var recorder = ui.PictureRecorder();
      paintChart(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 480, 300), e);
      var image = await recorder.endRecording().toImage(480, 300);
      var b = (await image.toByteData())!;
      return {
        for (var i = 0; i < b.lengthInBytes; i += 4)
          if (b.getUint8(i + 3) == 255) b.getUint32(i)
      };
    }

    int rgba(Color c) =>
        ((c.r * 255).round() << 24) |
        ((c.g * 255).round() << 16) |
        ((c.b * 255).round() << 8) |
        255;
    var flow = like.copyWith(
        type: ChartType.sankey,
        showXLabels: false,
        data: ChartData.parse(
            "Flow\tGBP\nTickets > Revenue\t110\nTV > Revenue\t260\nRevenue > Wages\t330\nRevenue > Profit\t40"));
    // Profit's node in the accent; drawn a colour a node, nothing is.
    const accent = Color(0xFFF2B33D);
    await expectLater(
        colours(flow.copyWith(design: const ChartDesign(mode: "money"))),
        completion(contains(rgba(accent))));
    await expectLater(colours(flow), completion(isNot(contains(rgba(accent)))));
  });

  // The gallery ranks kinds by how well they suit the ticked columns, and says why.
  test("how well a kind suits the columns ticked, and why", () {
    DataSheet sheetOf(String tsv) => DataSheet(
        id: "f", cells: [for (var l in tsv.split("\n")) l.split("\t")]);
    Picks pick(DataSheet s, {List<int> names = const [0]}) =>
        picksOf(s, s.used, [0, 1], const [1], const [], names);
    KindFit fit(ChartType t, DataSheet s) =>
        kindFit(chartKinds.firstWhere((k) => k.type == t), pick(s));
    var eight = sheetOf("Club\tPts\n"
        "${[for (var i = 0; i < 8; i++) "C$i\t${20 - i}"].join("\n")}");
    expect(fit(ChartType.horizontalBar, eight).score, 1);
    expect(fit(ChartType.pie, eight).poor, isTrue);
    expect(fit(ChartType.pie, eight).why, contains("8 parts"));
    expect(fit(ChartType.gauge, eight).why, contains("first of 8"));
    expect(fit(ChartType.funnel, eight).score, 1, reason: "they fall");
    var rising = sheetOf("Stage\tN\nA\t1\nB\t5\nC\t9");
    expect(fit(ChartType.funnel, rising).poor, isTrue);
    expect(fit(ChartType.tileMap, eight).why, contains("grid"));
    var signed = sheetOf("Club\tChange\nA\t5\nB\t-3\nC\t2");
    expect(fit(ChartType.pie, signed).why, contains("below zero"));
    expect(fit(ChartType.diverging, signed).score, 1);
  });

  // The gallery asks every kind of the same ticked columns on each build.
  test("every kind's fit reads each ticked column once between them", () {
    var rows = [
      ["Club", "Week", "Pts", "GD", "About", "Group"],
      for (var r = 0; r < 5000; r++)
        [
          "Club $r",
          "2024-01-${(r % 28 + 1).toString().padLeft(2, "0")}",
          "${r * 3 % 71}",
          "${r % 13 - 6}",
          "a longer line of words about club $r",
          "G${r % 4}",
        ],
    ];
    var big = DataSheet(id: "b", cells: rows);
    Picks ticked() => picksOf(big, big.used, [0, 1, 2, 3, 4, 5], const [2, 3],
        const [1], const [0, 4, 5]);
    void fitAll() {
      var p = ticked();
      for (var k in chartKinds) {
        if (k.reads(p) != null) kindFit(k, p);
      }
    }

    fitAll();
    // The fastest of three tries: a busy machine slows one try, not all.
    Duration? best;
    for (var t = 0; t < 3; t++) {
      var clock = Stopwatch()..start();
      fitAll();
      if (best == null || clock.elapsed < best) best = clock.elapsed;
    }
    // Each kind read its columns again: 60 ms over 5,000 rows.
    expect(best, lessThan(const Duration(milliseconds: 35)));
  });
  _madeFromTicks();
}

/// _madeFromTicks is each design made from a sheet's ticked columns, and
/// what a column's contents say it is.
void _madeFromTicks() {
  test("weeks, seasons and years are when; a group in runs is a name", () {
    List<ColumnKind> kindsOf(String tsv) {
      var s = DataSheet(id: "s", cells: cellsOf(tsv));
      return sheetColumnKinds(s, s.used);
    }

    ColumnKind kindOf(String tsv, int c) => kindsOf(tsv)[c];

    expect(
        kindsOf("Date\tTeam\tResult\tScored\tPoints\n"
            "16 Aug\tArsenal\tW\t2\t3\n16 Aug\tChelsea\tD\t1\t1\n"
            "23 Aug\tArsenal\tD\t1\t4\n23 Aug\tChelsea\tW\t3\t4"),
        [
          ColumnKind.dates,
          ColumnKind.names,
          ColumnKind.names,
          ColumnKind.numbers,
          ColumnKind.numbers,
        ],
        reason: "a column for each thing it can hold");
    expect(kindOf("Club\tMatchday\nA\t80\nB\t130", 1), ColumnKind.numbers,
        reason: "a date word over numbers too big for it");
    expect(kindOf("Club\tWeek\nA\t1\nB\t2", 1), ColumnKind.dates);
    expect(kindOf("Club\tSeason\nA\t2024\nB\t2025", 1), ColumnKind.dates);

    expect(kindOf(seasonsTsv, 0), ColumnKind.dates, reason: "Season 2023…");
    expect(kindOf(weeksTsv, 0), ColumnKind.dates, reason: "Week 1, 1, 2, 2");
    expect(kindOf("Event\tYear\nLaunch\t2016\nDEX\t2020", 1), ColumnKind.dates,
        reason: "years, whatever the heading");
    expect(kindOf("Club\tDays injured\nA\t3\nB\t12", 1), ColumnKind.numbers,
        reason: "a heading that only holds a date word");
    expect(kindOf("Club\tGroup\tPts\nA\tTop\t9\nB\tTop\t8\nC\tRest\t5", 1),
        ColumnKind.names,
        reason: "runs of words that aren't dates are groups");
    expect(
        kindOf("When\tN\nJan 5\t1\nJan 5\t2\nJan 12\t3", 0), ColumnKind.dates,
        reason: "runs of dates are still dates");
  });

  test("a line of a wide sheet: a line a column, named, the top three lit",
      () async {
    var lines = made(ChartType.line, "Editorial lines", seasonsTsv,
        ["Season", "Arsenal", "Liverpool", "Chelsea"])!;
    expect(lines.data.series, hasLength(3));
    expect(lines.reading.named, [0, 1, 2]);
    var lit = made(ChartType.line, "Top three lit", seasonsTsv,
        ["Season", "Arsenal", "Liverpool", "Chelsea"])!;
    expect(lit.data.series, hasLength(3));
    expect(lit.data.series.map((s) => s.color.a), everyElement(greaterThan(0)));
    var area =
        made(ChartType.area, "Filled area", seasonsTsv, ["Season", "Arsenal"])!;
    expect(area.data.categories, ["2023", "2024", "2025"]);
  });

  test("a timeline placed by the years its events happened", () {
    var t = made(ChartType.timeline, "Along a line",
        "Event\tYear\nLaunch\t2016\nDEX\t2020", ["Event", "Year"])!;
    expect(t.data.categories, ["Launch", "DEX"]);
    expect(t.data.series.single.values, [2016, 2020]);
  });

  test("a ranking of a long sheet shows each name once, as at the last date",
      () {
    var bars = made(ChartType.horizontalBar, "Ranked list", weeksTsv,
        ["Week", "Club", "Pts"])!;
    expect(bars.data.categories, ["Arsenal", "Chelsea"]);
    expect(bars.data.series.single.values, [6, 4]);
  });

  test("paired small charts keep their pairs", () {
    var c = made(ChartType.groupedBar, "Small charts",
        "Club\tHome\tAway\nA\t3\t2\nB\t4\t1", ["Club", "Home", "Away"])!;
    expect(c.type, ChartType.groupedBar);
  });

  test("a scatter's points named by the names ticked", () {
    var c = made(
        ChartType.scatter,
        "Labelled points",
        "Club\tWages\tPts\nArsenal\t235\t79\nSpurs\t200\t52",
        ["Club", "Wages", "Pts"])!;
    expect(c.sheet!.pointNames, 0);
    expect(c.reading.pointNames, ["Arsenal", "Spurs"]);
  });

  test("a needle gauge of one value reads it against a hundred", () async {
    var g = made(ChartType.gauge, "Needle over bands", "Vote\tYes\nDCP\t84",
        ["Vote", "Yes"])!;
    var a = await drawn(g);
    var b = await drawn(g.copyWith(
        data: g.data.copyWith(series: [
      g.data.series.single.copyWith(values: [100])
    ])));
    expect(a.buffer.asUint8List(), isNot(b.buffer.asUint8List()),
        reason: "84 is not drawn as the whole");
  });

  test("a radar's leader picked out, the others faded", () {
    var r = made(
        ChartType.radar,
        "Leader against the rest",
        "Measure\tA\tB\tC\nPace\t90\t50\t60\nPassing\t80\t60\t55\n"
            "Shooting\t70\t40\t50",
        ["Measure", "A", "B", "C"])!;
    expect(r.data.series[0].color.a, greaterThan(r.data.series[1].color.a));
  });

  test("an up-and-down treemap reads its change; a calendar needs days", () {
    var t = made(
        ChartType.treemap,
        "Up and down",
        "Area\tSize\tChange\nWages\t330\t6\nTransfers\t120\t-12",
        ["Area", "Size", "Change"])!;
    expect(t.data.series, hasLength(2));
    expect(
        made(ChartType.heatmap, "Calendar", "Club\tAug\tSep\nA\t1\t2\nB\t3\t4",
            ["Club", "Aug", "Sep"]),
        isNull);
  });

  test("bullet rows of different sizes each on their own scale", () async {
    var b = made(
        ChartType.bullet,
        "Against target",
        "Measure\tActual\tTarget\nTickets\t41000\t45000\nDebuts\t4\t3",
        ["Measure", "Actual", "Target"])!;
    // Drawn again with no debuts: on the tickets' scale the 4 was a
    // sliver, so the two were all but the same; on its own, its bar shows.
    var a = (await drawn(b)).buffer.asUint8List();
    var none = (await drawn(b.copyWith(
            data: b.data.copyWith(series: [
      b.data.series[0].copyWith(values: [41000, 0]),
      b.data.series[1],
    ]))))
        .buffer
        .asUint8List();
    var differ = 0;
    for (var i = 0; i < a.length; i += 4) {
      if (a[i] != none[i] || a[i + 1] != none[i + 1]) differ++;
    }
    expect(differ, greaterThan(b.width * 10));
  });

  test("whole numbers stay whole part-way through a race or an arrival", () {
    var a = ChartData.parse("Club\tPts\nArsenal\t3\nSpurs\t1");
    var b = ChartData.parse("Club\tPts\nArsenal\t9\nSpurs\t4");
    const none = ChartReading();
    var mid = const ChartElement(ElementBase(id: "c")).withShown(
        chartBlend((data: a, reading: none), (data: b, reading: none), 0.55));
    expect(formatSeries(mid, 0, mid.data.valueAt(0, 0)), "6");
    var counting = const ChartElement(ElementBase(id: "c")).copyWith(data: b);
    expect(formatSeries(counting, 0, 9 * 0.37), "3");
    var decimals = const ChartElement(ElementBase(id: "c"))
        .copyWith(data: ChartData.parse("Year\tDCR\n2016\t2.1\n2017\t5.8"));
    expect(formatSeries(decimals, 0, 2.1), "2.1");
  });
}
