import 'dart:convert';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_charts_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/canvas_audio_fake.dart';

// canvas_chart_reading_test.dart is how a chart reads its sheet in the
// Charts tab's ways (prototype v6): rows with the same label brought
// together, one date at a time, a line for each word of a column, places
// picked with a gap, marks coloured by a column; and highlights -- top N,
// one, a rule, the rest faded -- worked into the marks the painters draw.

const weeks = [
  ["Date", "Team", "Result", "Scored", "Points"],
  ["16 Aug", "Arsenal", "W", "2", "3"],
  ["16 Aug", "Chelsea", "D", "1", "1"],
  ["16 Aug", "Spurs", "L", "0", "0"],
  ["23 Aug", "Arsenal", "D", "1", "4"],
  ["23 Aug", "Chelsea", "W", "3", "4"],
  ["23 Aug", "Spurs", "W", "2", "3"],
];

const league = [
  ["Team", "Last", "GD", "Points"],
  ["Man City", "W", "5", "9"],
  ["Arsenal", "W", "5", "9"],
  ["Hull", "D", "3", "7"],
  ["Chelsea", "L", "1", "6"],
  ["Brentford", "D", "3", "5"],
  ["Fulham", "L", "-4", "0"],
];

DataSheet sheetOf(List<List<String>> cells) => DataSheet(id: "s", cells: cells);

ChartShown read(List<List<String>> cells, SheetLink link,
        {ChartType type = ChartType.bar,
        List<ChartHighlight> highlights = const []}) =>
    chartDataOf(sheetOf(cells), link, const ChartData(),
        type: type, highlights: highlights);

SheetLink linkOf(List<List<String>> cells,
        {required int labels, required List<int> series}) =>
    SheetLink("s", CellRange(0, 0, cells.length - 1, cells.first.length - 1),
        labels: labels, series: series);

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and when it is put right: skipped until then.
const _failingYet = <String, String>{};

void main() {
  group("reading as only a chart can", () {
    test("rows with the same label brought together", () {
      var link = linkOf(weeks, labels: 0, series: [3])
          .copyWith(group: Aggregate.total);
      var d = read(weeks, link);
      expect(d.data.categories, ["16 Aug", "23 Aug"]);
      expect(d.data.series.single.values, [3, 6]);
      var most = read(weeks, link.copyWith(group: Aggregate.most));
      expect(most.data.series.single.values, [2, 3]);
      var count = read(weeks, link.copyWith(group: Aggregate.count));
      expect(count.data.series.single.values, [3, 3]);
      expect(link.charted, isTrue);
      expect(link.plain, isFalse);
    });

    test("one date at a time: the last, or the one asked for", () {
      var link = linkOf(weeks, labels: 1, series: [4]).copyWith(through: 0);
      expect(read(weeks, link).data.series.single.values, [4, 4, 3]);
      var first = read(weeks, link.copyWith(at: "16 Aug"));
      expect(first.data.categories, ["Arsenal", "Chelsea", "Spurs"]);
      expect(first.data.series.single.values, [3, 1, 0]);
    });

    test("a line for each word of a column", () {
      var link = linkOf(weeks, labels: 0, series: [4]).copyWith(colourBy: 1);
      var d = read(weeks, link, type: ChartType.line);
      expect(d.data.categories, ["16 Aug", "23 Aug"]);
      expect([for (var s in d.data.series) s.name],
          ["Arsenal", "Chelsea", "Spurs"]);
      expect(d.data.series[1].values, [1, 4]);
      // As bars, the same column colours each bar instead.
      var bars = read(weeks, link.copyWith(group: Aggregate.total));
      expect(bars.data.series.length, 1);
    });

    test("places, with a gap between groups; the bottom few", () {
      var link = linkOf(league, labels: 0, series: [3])
          .copyWith(sortBy: 3, places: "1-2, 5-6");
      var d = read(league, link);
      expect(d.data.categories,
          ["Man City", "Arsenal", "…", "Brentford", "Fulham"]);
      expect(d.data.series.single.values[2].isNaN, isTrue);
      var closed = read(league, link.copyWith(gap: false));
      expect(closed.data.categories,
          ["Man City", "Arsenal", "Brentford", "Fulham"]);
      var bottom = read(
          league,
          linkOf(league, labels: 0, series: [3])
              .copyWith(top: 2, bottom: true));
      expect(bottom.data.categories, ["Brentford", "Fulham"]);
      expect(read(league, link.copyWith(places: "1, 3-4")).data.categories,
          ["Man City", "…", "Hull", "Chelsea"],
          reason: "a place alone beside a run");
    });

    test("coloured by a column: results as a form guide's, numbers a scale",
        () {
      var byResult = read(
          league, linkOf(league, labels: 0, series: [3]).copyWith(colourBy: 1));
      expect(byResult.reading.categoryColours[0], const Color(0xFF2FE08A),
          reason: "a win");
      expect(byResult.reading.categoryColours[2], const Color(0xFFC9D6EA),
          reason: "a draw");
      expect(byResult.reading.categoryColours[3], const Color(0xFFE8645A),
          reason: "a loss");
      var byGd = read(
          league, linkOf(league, labels: 0, series: [3]).copyWith(colourBy: 2));
      expect(byGd.reading.categoryColours[0], const Color(0xFF2FE08A),
          reason: "the most, green");
      expect(byGd.reading.categoryColours[5], const Color(0xFFE8645A),
          reason: "the least, red");
    });

    test("small charts, one per team, on one scale", () {
      var link = linkOf(weeks, labels: 0, series: [4]).copyWith(split: 1);
      var d = read(weeks, link, type: ChartType.line);
      expect([for (var p in d.reading.panels) p.name],
          ["Arsenal", "Chelsea", "Spurs"]);
      expect(d.reading.panels[1].data.categories, ["16 Aug", "23 Aug"]);
      expect(d.reading.panels[1].data.series.single.values, [1, 4]);
      // A highlight lights the panel of the top one by where it ends.
      var lit = read(weeks, link, type: ChartType.line, highlights: const [
        ChartHighlight(reach: ChartReach.top, n: 1, colour: Color(0xFF123456)),
      ]);
      expect([for (var p in lit.reading.panels) p.colour],
          [const Color(0xFF123456), null, null]);
      // Drawn: a panel each, found where it was drawn.
      var parts = <ChartPart>[];
      chartParts = parts;
      var recorder = ui.PictureRecorder();
      paintChart(
          ui.Canvas(recorder),
          const Rect.fromLTWH(0, 0, 600, 400),
          ChartElement(const ElementBase(id: "c", width: 600, height: 400),
              type: ChartType.line, data: lit.data, reading: lit.reading));
      chartParts = null;
      recorder.endRecording().dispose();
      expect(parts.where((p) => p.kind == ChartPartKind.mark), hasLength(3));
    });

    test("lines named at their ends; the date of a race", () {
      var lines = linkOf(weeks, labels: 0, series: [4]).copyWith(colourBy: 1);
      expect(read(weeks, lines, type: ChartType.line).reading.named, [0, 1, 2]);
      var one = read(weeks, lines, type: ChartType.line, highlights: const [
        ChartHighlight(reach: ChartReach.top, n: 1, fade: true),
      ]);
      expect(one.reading.named, [0], reason: "only the line picked out");
      var race = linkOf(weeks, labels: 1, series: [4]).copyWith(through: 0);
      expect(read(weeks, race).reading.at, "23 Aug");
      expect(read(weeks, race.copyWith(at: "16 Aug")).reading.at, "16 Aug");
      var recorder = ui.PictureRecorder();
      paintChart(
          ui.Canvas(recorder),
          const Rect.fromLTWH(0, 0, 600, 400),
          ChartElement(const ElementBase(id: "c", width: 600, height: 400),
              type: ChartType.line, data: one.data, reading: one.reading));
      recorder.endRecording().dispose();
    });
  });

  group("highlights", () {
    var link = linkOf(league, labels: 0, series: [3]);

    test("the top few by a column, in their colour; ties in sheet order", () {
      var d = read(league, link, highlights: const [
        ChartHighlight(reach: ChartReach.top, n: 2, colour: Color(0xFF2FE08A)),
      ]);
      expect(d.reading.categoryColours.take(3), [
        const Color(0xFF2FE08A),
        const Color(0xFF2FE08A),
        null,
      ]);
    });

    test("one picked out, the rest faded; a rule; switched off", () {
      var d = read(league, link, highlights: const [
        ChartHighlight(who: "Chelsea", colour: Color(0xFFF2B33D), fade: true),
      ]);
      expect(d.reading.categoryColours[3], const Color(0xFFF2B33D));
      expect(d.reading.categoryColours[0]!.a, lessThan(0.5),
          reason: "the rest faded");
      var rule = read(league, link, highlights: const [
        ChartHighlight(
            reach: ChartReach.when,
            by: 2,
            op: CompareOp.under,
            value: 0,
            colour: Color(0xFFE8645A)),
      ]);
      expect([for (var m in rule.reading.categoryColours) m != null],
          [false, false, false, false, false, true]);
      var off = read(league, link, highlights: const [
        ChartHighlight(who: "Chelsea", off: true),
      ]);
      expect(off.reading.categoryColours, isEmpty);
    });

    test("on lines, a highlight colours the lines it picks out", () {
      var lines = linkOf(weeks, labels: 0, series: [4]).copyWith(colourBy: 1);
      var d = read(weeks, lines, type: ChartType.line, highlights: const [
        ChartHighlight(reach: ChartReach.top, n: 1, colour: Color(0xFF123456)),
      ]);
      // Arsenal and Chelsea both end on 4: the first in the sheet wins.
      expect(d.data.series[0].color, const Color(0xFF123456));
      expect(d.data.series[1].color, isNot(const Color(0xFF123456)));
    });

    test("highlights go through JSON, and a change is drawn at once", () {
      const h = ChartHighlight(
          name: "Bottom 2",
          reach: ChartReach.bottom,
          n: 2,
          by: 3,
          colour: Color(0xFFE8645A),
          fade: true);

      var doc = CanvasDocument.fromJson(CanvasDocument(elements: [
        ChartElement(const ElementBase(id: "c", width: 400, height: 300),
            data: ChartData(categories: [
              for (var r in league.skip(1)) r[0]
            ], series: [
              ChartSeries(
                  name: "Points",
                  color: const Color(0xFF4C8DF6),
                  values: [for (var r in league.skip(1)) double.parse(r[3])]),
            ])),
      ]).toJson());
      var c = CanvasController(doc, audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      var chart = c.document.elementById("c") as ChartElement;
      expect(chart.reading.categoryColours, isEmpty);
      // Its own sheet has two columns: ranked by its first series.
      c.replaceElement(chart.copyWith(highlights: [h.copyWith(by: -1)]));
      chart = c.document.elementById("c") as ChartElement;
      expect(chart.highlights, [h.copyWith(by: -1)]);
      expect(chart.reading.categoryColours.last, const Color(0xFFE8645A));

      // And drawn: bars, a pie and points take the marks.
      for (var type in [
        ChartType.bar,
        ChartType.pie,
        ChartType.scatter,
        ChartType.lollipop
      ]) {
        var recorder = ui.PictureRecorder();
        paintChart(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 300),
            chart.copyWith(type: type));
        recorder.endRecording().dispose();
      }
    });
  });

  group("notes, the spotlight, and suggestions", () {
    test("a spotlit row: lit in the chart, tinted in the table", () {
      var range = CellRange.of(league.length, league.first.length);
      var doc = CanvasDocument.fromJson(CanvasDocument(sheets: [
        const DataSheet(id: "league", cells: league),
      ], elements: [
        TableElement(const ElementBase(id: "t", width: 400, height: 200),
            rows: league, sheet: SheetLink("league", range)),
        ChartElement(const ElementBase(id: "c", width: 400, height: 300),
            sheet: SheetLink("league", range, series: [3])),
      ]).toJson());
      var c = CanvasController(doc, audioEngine: FakeEngine({}));
      addTearDown(c.dispose);
      var sheet = c.document.sheets.single;
      c.setSheet(sheet.copyWith(spotlight: "Chelsea"));
      var chart = c.document.elementById("c") as ChartElement;
      expect(chart.reading.categoryColours[3], const Color(0xFFF2B33D));
      var table = c.document.elementById("t") as TableElement;
      expect(table.sheetLooks[4].first?.fill, isNotNull,
          reason: "Chelsea's row");
      expect(table.sheetLooks[1].first, isNull);
      var back = DataSheet.fromJson(
          jsonDecode(jsonEncode(c.document.sheets.single.toJson())));
      expect(back!.spotlight, "Chelsea");
      c.setSheet(c.document.sheets.single.copyWith(spotlight: ""));
      expect(
          (c.document.elementById("c") as ChartElement).reading.categoryColours,
          isEmpty);
    });

    test("what columns hold, and what they suggest", () {
      var sheet = sheetOf(weeks);
      var range = CellRange(0, 0, weeks.length - 1, weeks.first.length - 1);
      expect(columnKinds(sheet, range), [
        ColumnKind.dates,
        ColumnKind.names,
        ColumnKind.names,
        ColumnKind.numbers,
        ColumnKind.numbers,
      ]);
      expect([
        for (var i in chartIdeas(sheet, range, [0, 1, 4])) i.name
      ], [
        "Race through Date",
        "A line per Team",
        "A small chart for each Team",
        "Total each Date",
        "Points per Team, the most",
      ]);
      var race = chartIdeas(sheet, range, [0, 1, 4]).first;
      expect(race.link.through, 0);
      var data =
          race.preview(sheet, ChartElement(const ElementBase(id: "x"))).data;
      expect(data.categories, ["Arsenal", "Chelsea", "Spurs"]);
      expect(data.series.single.values, [4, 4, 3]);

      var lsheet = sheetOf(league);
      var lrange = CellRange(0, 0, league.length - 1, 3);
      expect([
        for (var i in chartIdeas(lsheet, lrange, [0, 3])) i.name
      ], [
        "Ranked bars",
        "Columns",
        "Lollipop",
        "Donut"
      ]);
      expect([
        for (var i in chartIdeas(lsheet, lrange, [2, 3])) i.name
      ], [
        "Scatter",
        "Side by side",
        "Slope"
      ]);
      expect(chartIdeas(lsheet, lrange, [0]), isEmpty,
          reason: "no numbers, nothing to draw");
    });
  });

  // A received canvas's places can be anything: a range written backwards
  // is the same places, and no more of them, as one written forwards.
  var name = "places named backwards are read as quickly as forwards; a "
      "20-digit place does not throw";
  test(name, () {
    var link = linkOf(league, labels: 0, series: [3]).copyWith(sortBy: 3);
    expect(read(league, link.copyWith(places: "6-1, 4")).data.categories,
        read(league, link.copyWith(places: "1-6")).data.categories);
    var w = Stopwatch()..start();
    read(league, link.copyWith(places: "5000000-1, 4000000-1"));
    w.stop();
    expect(w.elapsed, lessThan(const Duration(milliseconds: 200)));
    expect(() => read(league, link.copyWith(places: "12345678901234567890")),
        returnsNormally);
  }, skip: _failingYet[name]);

  // A chart's highlight and a table's style test a number by the same
  // comparisons, and save each as the symbol it has always been saved as.
  test(
      "a highlight's rule and a table style's rule compare alike, saved as "
      "their symbols", () {
    var labels = ["1", "2", "3"];
    List<double> values(int by) => const [1, 2, 3];
    var symbols = <String>[];
    for (var op in CompareOp.values) {
      var lit = litOf(
          [ChartHighlight(reach: ChartReach.when, op: op, value: 2)],
          labels,
          values);
      var reached = {
        for (var i = 0; i < 3; i++)
          if (TableRule(when: TableWhen("N", op, 2))
              .reachesRow(i, ["N"], (_) => labels[i]))
            i
      };
      expect(reached, lit, reason: op.symbol);
      expect(lit, {
        for (var i = 0; i < 3; i++)
          if (op.holds(values(0)[i], 2)) i
      });
      var saved = ChartHighlight(reach: ChartReach.when, op: op).toJson();
      symbols.add(saved["op"] as String);
      expect(ChartHighlight.fromJson(saved)!.op, op);
      var when = TableWhen("N", op, 2).toJson();
      expect(when["op"], op.symbol);
      expect(TableWhen.fromJson(when)!.op, op);
    }
    expect(symbols, [">=", "<=", ">", "<", "="]);
    expect(ChartHighlight.fromJson({"op": "!="})!.op, CompareOp.atLeast);
    expect(TableWhen.fromJson({"op": "!="})!.op, CompareOp.atLeast);
  });
}
