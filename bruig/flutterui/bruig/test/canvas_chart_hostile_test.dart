import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';

import 'canvas_chart_cost_test.dart' show heavyWays;
import 'canvas_chart_pictures_test.dart' show everyWay, plainChart, wayName;

// canvas_chart_hostile_test.dart draws every way of every chart type from
// numbers a sheet or a received chart may hold but no one designs for: an
// empty cell, the largest numbers there are, ten thousand categories, a
// count in the millions, a line a millionth wide and dotted, dates past
// where a double counts in ones. Each must draw without throwing, inside a
// budget: a chart is painted every frame, so a slow one stalls the app.

/// _HostileCase is one kind of hostile numbers: how a plain sample is made
/// hostile, which types it means anything to (all where null), the ways
/// left to another test ([leaves]), and how long one draw of it may take:
/// the fastest of three, the second and third tried only when the first is
/// over, as the suite runs on a loaded machine.
class _HostileCase {
  final String name;
  final Set<ChartType>? types;
  final Set<String> leaves;
  final ChartElement Function(ChartElement plain) make;
  final Duration budget;
  const _HostileCase(this.name, this.make,
      {this.types,
      this.leaves = const {},
      this.budget = const Duration(milliseconds: 250)});
}

/// _reseries is [c] with each series' values from [values] and its
/// categories [categories] (its own where null).
ChartElement _reseries(ChartElement c, List<double> Function(int s) values,
        {List<String>? categories}) =>
    c.copyWith(
        data: c.data
            .copyWith(categories: categories ?? c.data.categories, series: [
      for (var (s, series) in c.data.series.indexed)
        series.copyWith(values: values(s))
    ]));

final _hostileCases = [
  // An empty cell in the middle of each series, as a sheet's blank gives.
  _HostileCase(
      "gap",
      (c) => _reseries(c, (s) {
            var v = [...c.data.series[s].values];
            v[v.length ~/ 2] = missingValue;
            return v;
          })),
  // The largest values there are, either side of zero.
  _HostileCase(
      "huge",
      (c) => _reseries(
          c,
          (s) => [
                for (var i = 0; i < c.data.categories.length; i++)
                  (i + s).isEven ? 1.7e308 : -1.7e308
              ])),
  // Ten thousand categories, unwritten: what is timed is the layout, not
  // ten thousand names. The heavy ways are timed on many categories, data
  // new each time, by canvas_chart_cost_test.dart.
  _HostileCase(
      "many",
      (c) => _reseries(
          c.copyWith(
              showValues: false,
              showXLabels: false,
              showYLabels: false,
              showLegend: false),
          (s) =>
              [for (var i = 0; i < 10000; i++) ((i * 37 + s * 11) % 101) + 1.0],
          categories: [for (var i = 0; i < 10000; i++) "c$i"]),
      leaves: heavyWays.keys.toSet(),
      budget: const Duration(milliseconds: 750)),
  // A single value in the millions: a sheet of votes for seats, people
  // for icons.
  _HostileCase(
    "count",
    (c) => _reseries(c, (s) => const [5000000], categories: const ["All"]),
  ),
  // A line a millionth wide, dotted.
  _HostileCase(
      "thin",
      (c) => c.copyWith(
              data: c.data.copyWith(series: [
            for (var s in c.data.series)
              s.copyWith(width: 1e-6, lineStyle: ChartLineStyle.dotted)
          ]))),
  // Every event on one date past 2^53, where a double no longer counts
  // in ones.
  _HostileCase("one late date",
      (c) => _reseries(c, (s) => [for (var _ in c.data.categories) 1e16]),
      types: const {ChartType.timeline}),
  // Two numbers as categories, a step apart smaller than a double holds
  // near them.
  _HostileCase(
      "close large categories",
      (c) => _reseries(c, (s) => const [3, 5],
          categories: const ["100000000000000000", "100000000000000016"]),
      types: const {ChartType.scatter}),
];

/// _drawTime is how long [e] takes to draw once.
Duration _drawTime(ChartElement e) {
  var clock = Stopwatch()..start();
  var rec = ui.PictureRecorder();
  paintChart(ui.Canvas(rec), const Rect.fromLTWH(0, 0, 400, 260), e);
  rec.endRecording().dispose();
  return clock.elapsed;
}

/// _Words counts the words drawn on it, and draws nothing.
class _Words implements ui.Canvas {
  int drawn = 0;
  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) => drawn++;
  @override
  int getSaveCount() => 1;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test("a pie names only the slices wide enough to hold a name", () {
    ChartElement pie(List<double> values) => ChartElement(
        const ElementBase(id: "p", width: 400, height: 260),
        type: ChartType.pie,
        showLegend: false,
        showValues: false,
        title: "",
        data: ChartData(categories: [
          for (var i = 0; i < values.length; i++) "N$i"
        ], series: [
          ChartSeries(name: "V", color: const Color(0xFF3D7EFF), values: values)
        ]));
    int named(ChartElement e) {
      var words = _Words();
      paintChart(words, const Rect.fromLTWH(0, 0, 400, 260), e);
      return words.drawn;
    }

    expect(named(pie(const [5, 3, 2])), 3);
    // A slice a hundred-thousandth of the turn is a hair's width at the
    // edge: no name could be read beside it.
    expect(named(pie(const [50000, 30000, 20000, 1])), 3);
    var many = pie([for (var i = 0; i < 100000; i++) 1.0 + i % 97]);
    expect(named(many), 0);
  });

  for (var h in _hostileCases) {
    group(h.name, () {
      for (var (t, w) in everyWay()) {
        if (h.types != null && !h.types!.contains(t)) continue;
        var name = wayName(t, w);
        if (h.leaves.contains(name)) continue;
        test(name, () {
          var e = h.make(plainChart(t, w));
          var fastest = _drawTime(e);
          for (var i = 1; i < 3 && fastest >= h.budget; i++) {
            var again = _drawTime(e);
            if (again < fastest) fastest = again;
          }
          expect(fastest, lessThan(h.budget));
        });
      }
    });
  }
}
