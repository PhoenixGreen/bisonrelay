import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_numbers.dart';

import 'support/chart_samples.dart';

// canvas_chart_received_test.dart is a chart read from a file: one with
// every field set reads back as it was written, and one written to break it
// (too many highlights to work out, more numbers than can be drawn, sizes
// and places past any page, words and names this build does not offer) is
// read bounded rather than refused, since a canvas can come from anyone
// (ARCHITECTURE.md, "Saved form").

Map<String, dynamic> _saved(ChartElement e) =>
    jsonDecode(jsonEncode(e.toJson())) as Map<String, dynamic>;

ChartElement _read(Map<String, dynamic> json) =>
    elementFromJson(json) as ChartElement;

/// _numbers and the others below are a part's fields as one value, so two
/// parts compare field by field.
Object? _numbers(ChartNumbers? n) => n == null
    ? null
    : (n.style, n.decimals, n.groupThousands, n.before, n.after);
Object _label(ChartLabel l) => (l.show, l.x, l.y, l.width, l.height);
List<Object?> _series(ChartSeries s) => [
      s.name,
      s.color,
      jsonEncode([for (var v in s.values) v.isNaN ? null : v]),
      s.type,
      _numbers(s.numbers),
      s.gradient,
      s.hidden,
      s.band,
      s.lineStyle,
      s.width,
      s.delay,
      s.corner,
      s.smooth,
      s.points,
      s.pointSize,
      s.pointColor,
      s.backdrop?.toJson(),
    ];

/// _taken are the fields [className]'s constructor in [source] takes.
Set<String> _taken(String source, String className) {
  var from = source.indexOf("const $className(");
  var to = source.indexOf("});", from);
  return {
    for (var m in RegExp(r"this\.(\w+)").allMatches(source, from))
      if (m.start < to) m[1]!,
  };
}

/// _copyWithMisses are the fields of each class in [source] with a
/// copyWith that its copyWith cannot change, by class.
Map<String, Set<String>> _copyWithMisses(String source) => {
      for (var m
          in RegExp(r"\n  (\w+) copyWith\(\{([^}]*)\}\)").allMatches(source))
        m[1]!: _taken(source, m[1]!)
          ..removeAll([
            for (var p in RegExp(r"(\w+)\s*(?:=[^,]*)?,").allMatches(m[2]!))
              p[1]!
          ]),
    };

/// _dataFields are the entries of [_fields] that are the chart's data.
const _dataFields = {"categories", "series", "estimated"};

/// _fields are every field a chart saves, by name, as a value that compares
/// by what it holds. Its sheet is the one left out: see fullChart.
final _fields = <(String, Object? Function(ChartElement))>[
  ("type", (c) => c.type),
  ("categories", (c) => c.data.categories),
  ("series", (c) => [for (var s in c.data.series) _series(s)]),
  ("estimated", (c) => c.data.estimated),
  ("title", (c) => c.title),
  ("description", (c) => c.description),
  ("titleBox", (c) => _label(c.titleBox)),
  ("descriptionBox", (c) => _label(c.descriptionBox)),
  ("body", (c) => (c.body.x, c.body.y, c.body.width, c.body.height)),
  (
    "animation",
    (c) => switch (c.animation) {
          var a => (
              a.preset,
              a.exit,
              a.exitInOrder,
              a.gap,
              a.ease,
              a.seriesInTurn,
              a.loop
            ),
        }
  ),
  (
    "legend",
    (c) => switch (c.legend) {
          var l => (
              l.placement,
              l.vertical,
              l.scale,
              l.spacing,
              l.values,
              l.entryJoin,
              l.x,
              l.y
            ),
        }
  ),
  ("floatingLabels", (c) => c.floatingLabels),
  ("descriptionSpec", (c) => c.descriptionSpec),
  ("xAxisLabel", (c) => c.xAxisLabel),
  ("yAxisLabel", (c) => c.yAxisLabel),
  ("showGrid", (c) => c.showGrid),
  ("showAxes", (c) => c.showAxes),
  ("showXLabels", (c) => c.showXLabels),
  ("showYLabels", (c) => c.showYLabels),
  ("xLabelSize", (c) => c.xLabelSize),
  ("xLabelColor", (c) => c.xLabelColor),
  ("yLabelSize", (c) => c.yLabelSize),
  ("yLabelColor", (c) => c.yLabelColor),
  ("xLabelGap", (c) => c.xLabelGap),
  ("yLabelGap", (c) => c.yLabelGap),
  ("showXTitle", (c) => c.showXTitle),
  ("showYTitle", (c) => c.showYTitle),
  ("showLegend", (c) => c.showLegend),
  ("showValues", (c) => c.showValues),
  ("gridColor", (c) => c.gridColor),
  ("axisColor", (c) => c.axisColor),
  ("riseColor", (c) => c.riseColor),
  ("fallColor", (c) => c.fallColor),
  ("sliceColors", (c) => c.sliceColors),
  ("axisSteps", (c) => c.axisSteps),
  ("logScale", (c) => c.logScale),
  ("numbers", (c) => _numbers(c.numbers)),
  ("axisNumbers", (c) => _numbers(c.axisNumbers)),
  ("axisSpec", (c) => c.axisSpec),
  ("axisGap", (c) => c.axisGap),
  ("box", (c) => c.box),
  ("titleSpec", (c) => c.titleSpec),
  ("labelSpec", (c) => c.labelSpec),
  ("valueSpec", (c) => c.valueSpec),
  ("yMin", (c) => c.yMin),
  ("yMax", (c) => c.yMax),
  ("barGap", (c) => c.barGap),
  ("barRadius", (c) => c.barRadius),
  ("barFloor", (c) => c.barFloor),
  ("innerRadius", (c) => c.innerRadius),
  ("centreLabel", (c) => c.centreLabel),
  ("pictoShape", (c) => c.pictoShape),
  ("pictoCount", (c) => c.pictoCount),
  ("showPoints", (c) => c.showPoints),
  ("pointSize", (c) => c.pointSize),
  ("pointColor", (c) => c.pointColor),
  ("strokeWidth", (c) => c.strokeWidth),
  ("smooth", (c) => c.smooth),
  ("highlights", (c) => c.highlights),
  ("notes", (c) => c.notes),
  ("play", (c) => c.play),
  ("steps", (c) => c.steps),
  ("stepAt", (c) => c.stepAt),
  ("follow", (c) => c.follow),
  ("ground", (c) => c.ground),
  ("style", (c) => c.style),
  ("design", (c) => c.design),
];

void main() {
  var full = fullChart(
      const ChartElement(ElementBase(id: "full", width: 480, height: 300)));

  // A field its saved form leaves out comes back as a new chart's, which
  // the sample never has: each is compared with the sample's and with a
  // new chart's, and the saved form read and saved again is unchanged.
  test("every field a chart saves reads back as it was, and saves the same",
      () {
    var made = const ChartElement(ElementBase(id: "full"));
    var json = _saved(full);
    var back = _read(json);
    expect(jsonEncode(back.toJson()), jsonEncode(json));
    for (var (field, of) in _fields) {
      expect(of(back), equals(of(full)), reason: field);
      expect(of(full), isNot(equals(of(made))), reason: "$field is not set");
    }
    // A field added to a chart or a series is added here, and to the sample.
    var source = File("lib/plugin_system/canvas/model/elements/"
            "chart_element.dart")
        .readAsStringSync();
    // Its reading is worked out from the sheet, and never saved.
    var taken = _taken(source, "ChartElement")
      ..removeAll({"sheet", "data", "reading"});
    expect({for (var (f, _) in _fields) f}..removeAll(_dataFields), taken);
    var dataSource = File("lib/plugin_system/canvas/model/elements/"
            "chart_data.dart")
        .readAsStringSync();
    expect(_series(full.data.series.first),
        hasLength(_taken(dataSource, "ChartSeries").length));
  });

  // A field a copyWith leaves out is quietly kept as it was by every
  // change made through it.
  test("every chart part's copyWith can change each of its fields", () {
    var misses = <String, Set<String>>{};
    for (var file in [
      "chart_animation",
      "chart_data",
      "chart_design",
      "chart_element",
      "chart_highlight",
      "chart_legend",
    ]) {
      var source = File("lib/plugin_system/canvas/model/elements/$file.dart")
          .readAsStringSync();
      for (var MapEntry(:key, :value) in _copyWithMisses(source).entries) {
        if (value.isNotEmpty) misses[key] = value;
      }
    }
    expect(misses, isEmpty);
  });

  // marksOf goes through every row for every highlight, and is worked out
  // as the canvas opens: ten thousand of each must not hold the opening
  // up. Every tenth ranks the rows, as a top or bottom one does.
  test(
      "a chart with ten thousand highlights over ten thousand rows "
      "opens within a second", () {
    const rows = 10000;
    var json = CanvasDocument(sheets: [
      DataSheet(id: "s", name: "Clubs", cells: [
        ["Club", "Pts"],
        for (var i = 0; i < rows; i++) ["Club $i", "${i % 97}"],
      ]),
    ], elements: [
      ChartElement(const ElementBase(id: "c", width: 480, height: 300),
          sheet: const SheetLink("s", CellRange(0, 0, rows, 1), series: [1]),
          highlights: [
            for (var i = 0; i < rows; i++)
              i % 10 == 0
                  ? const ChartHighlight(reach: ChartReach.top, n: 3)
                  : ChartHighlight(who: "Club $i"),
          ]),
    ]).toJson();
    var clock = Stopwatch()..start();
    var chart = CanvasDocument.fromJson(json).elementById("c") as ChartElement;
    expect(chart.data.categories, hasLength(rows));
    expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
  });

  // Each series is cut to as many numbers as can be drawn, but a thousand
  // of them at that length would be laid out on every frame. A tenth of
  // that is sent here, the same list each time.
  test("a chart's numbers are held to a total across its series", () {
    var values = List<double>.filled(100000, 1);
    var data = ChartData.fromJson({
      "categories": const ["A"],
      "series": [
        for (var i = 0; i < 100; i++) {"name": "S$i", "values": values},
      ],
    });
    var kept = data.series.fold(0, (n, s) => n + s.values.length);
    expect(kept, lessThanOrEqualTo(2000000), reason: "of 10,000,000 sent");
  });

  // A length beyond any page, or below nothing where nothing is the least,
  // and a place far outside the chart's box, each come back where a person
  // could have put them.
  test("sizes, gaps and places from a file come back within the page", () {
    var json = _saved(full);
    var failures = <String>[];
    void within(String what, double v, double lo, double hi) {
      if (!v.isFinite || v < lo || v > hi) failures.add("$what: $v");
    }

    for (var bad in [-1e300, 1e300]) {
      Map<String, dynamic> into(Map<String, dynamic> m, List<String> keys) => {
            ...m,
            for (var k in keys) k: bad,
          };
      var series =
          (json["data"]["series"] as List).first as Map<String, dynamic>;
      var c = _read({
        ...into(json, [
          "xLabelGap",
          "yLabelGap",
          "axisGap",
          "barRadius",
          "barFloor",
          "sw",
          "xLabelSize",
          "yLabelSize",
          "barGap",
          "inner",
        ]),
        "titleBox": into(json["titleBox"], ["x", "y", "w", "h"]),
        "body": into(json["body"], ["x", "y", "w", "h"]),
        "legendSpec": into(json["legendSpec"], ["x", "y"]),
        "data": <String, dynamic>{
          ...json["data"],
          "series": [
            into(series, ["width", "corner", "pointSize"]),
          ],
        },
      });
      // Gaps may go below nothing, to bring the values closer.
      within("xLabelGap", c.xLabelGap, -4000, 4000);
      within("yLabelGap", c.yLabelGap, -4000, 4000);
      within("axisGap", c.axisGap, -4000, 4000);
      within("barRadius", c.barRadius, 0, 4000);
      within("barFloor", c.barFloor, 0, 4000);
      within("strokeWidth", c.strokeWidth, 0, 4000);
      within("x labels' size", c.xLabels.fontSize, 1, 4000);
      within("y labels' size", c.yLabels.fontSize, 1, 4000);
      within("barGap", c.barGap, 0, 1);
      within("innerRadius", c.innerRadius, 0, 1);
      for (var (what, v) in [
        ("title x", c.titleBox.x),
        ("title y", c.titleBox.y),
        ("title width", c.titleBox.width),
        ("title height", c.titleBox.height),
        ("body x", c.body.x),
        ("body y", c.body.y),
        ("body width", c.body.width),
        ("body height", c.body.height),
        ("key x", c.legend.x),
        ("key y", c.legend.y),
      ]) {
        within(what, v, -1, 2);
      }
      var s = c.data.series.single;
      within("series width", s.width, 0, 4000);
      within("series corner", s.corner!, 0, 4000);
      within("series point size", s.pointSize!, 0, 4000);
    }
    expect(failures, isEmpty);
  });

  // Every name and word a chart keeps is a label's length at most, however
  // long the file's: they are laid out and compared wherever they show.
  test("names and words from a file come back a label's length at most", () {
    var json = _saved(full);
    var long = "x" * (maxLabelLength * 5);
    Map<String, dynamic> lengthen(Object? m) => {
          for (var MapEntry(:key, :value)
              in (m as Map<String, dynamic>).entries)
            key: switch (key) {
              "name" || "who" || "whom" || "text" || "title" || "at" => long,
              "highlights" || "notes" => [for (var e in value) lengthen(e)],
              _ => value,
            },
        };
    var c = _read({
      ...json,
      "data": {
        ...json["data"],
        "series": [for (var s in json["data"]["series"]) lengthen(s)],
      },
      "highlights": [for (var h in json["highlights"]) lengthen(h)],
      "notes": [for (var n in json["notes"]) lengthen(n)],
      "steps": [for (var st in json["steps"]) lengthen(st)],
    });
    var words = [
      for (var s in c.data.series) s.name,
      for (var h in [
        ...c.highlights,
        for (var st in c.steps) ...st.highlights
      ]) ...[h.name, h.who],
      for (var n in [...c.notes, for (var st in c.steps) ...st.notes]) ...[
        n.text,
        n.who,
        n.whom
      ],
      for (var st in c.steps) ...[st.name, st.title, st.at],
    ];
    expect(words, contains(long.substring(0, maxLabelLength)));
    expect([for (var w in words) w.length],
        everyElement(lessThanOrEqualTo(maxLabelLength)));
  });

  // Read within what the panels offer once, so neither the painter nor the
  // writing of a number has to hold them again.
  test(
      "a pictogram's count and a number's places from a file are within "
      "what the panels offer", () {
    for (var (sent, count, places) in [(-5, 1, 0), (5000, 200, 6)]) {
      var c = _read({
        ..._saved(full),
        "pictoN": sent,
        "numbers": {"style": "plain", "decimals": sent},
      });
      expect(c.pictoCount, count);
      expect(c.numbers.decimals, places);
    }
  });

  test(
      "what joins a key's name and number from a file is one of those "
      "offered", () {
    var join = ChartLegend.fromJson({"sep": "x" * 5000}).entryJoin;
    expect([for (var (s, _) in ChartLegend.entryJoins) s], contains(join));
  });

  // Keys older builds wrote that no saved canvas holds now: a table the
  // numbers were copied from, a fixed arrival length, and a highlight's
  // label that nothing drew. The chart opens as its own and saves without.
  test(
      "an old file's table link, arrival length and named highlight open "
      "and save without them", () {
    var json = _saved(full);
    var c = _read({
      ...json,
      "fromTable": <String, dynamic>{
        "id": "t",
        "cat": 0,
        "vals": [1]
      },
      "anim": <String, dynamic>{...json["anim"], "length": 48},
      "highlights": [
        for (var h in json["highlights"]) <String, dynamic>{...h, "named": true}
      ],
    });
    var saved = jsonEncode(c.toJson());
    expect(saved, jsonEncode(_read(json).toJson()));
    for (var key in ["fromTable", "length", "named"]) {
      expect(saved, isNot(contains('"$key"')), reason: key);
    }
  });

  // A newer build may draw one series as a kind this one has no name for.
  test("a series type this build does not know is drawn as the chart's own",
      () {
    var s = ChartSeries.fromJson(const {
      "name": "Points",
      "values": [1, 2],
      "type": "hologram"
    }, 0);
    expect(s.type, isNull);
    expect(s.typeIn(ChartType.line), ChartType.line);
  });
}
