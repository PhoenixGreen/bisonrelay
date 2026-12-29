import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';

import 'canvas_chart_pictures_test.dart' show everyWay, plainChart, wayName;

// canvas_chart_hostile_test.dart draws every way of every chart type from
// numbers a sheet or a received chart may hold but no one designs for: an
// empty cell, the largest numbers there are, ten thousand categories, a
// count in the millions, a line a millionth wide and dotted, dates past
// where a double counts in ones. Each must draw without throwing, inside a
// budget: a chart is painted every frame, so a slow one stalls the app.

/// _HostileCase is one kind of hostile numbers: how a plain sample is made
/// hostile, which types it means anything to (all where null), and how
/// long one draw of it may take: the fastest of three, the second and
/// third tried only when the first is over, as the suite runs on a loaded
/// machine.
class _HostileCase {
  final String name;
  final Set<ChartType>? types;
  final ChartElement Function(ChartElement plain) make;
  final Duration budget;
  const _HostileCase(this.name, this.make,
      {this.types, this.budget = const Duration(milliseconds: 250)});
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
  // ten thousand names.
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

/// _failingYet is the draws that fail today, by case and way, with the
/// stage that fixes them and how they fail: a throw, a hang (still going
/// after half a minute), or the fastest of three over the budget.
const _failingYet = {
  // An empty cell: NaN reaches a share, a scale or a count.
  "gap/candlestickCandles": "stage 1: throws",
  "gap/candlestickMono": "stage 1: throws",
  "gap/candlestickBars": "stage 1: throws",
  "gap/candlestickRange": "stage 1: throws",
  "gap/pie": "stage 1: throws",
  "gap/donut": "stage 1: throws",
  "gap/waffleSquares": "stage 1: throws",
  "gap/gaugeArc": "stage 1: throws",
  "gap/pictogramIcons": "stage 1: throws",
  "gap/treemapTiles": "stage 1: throws",
  "gap/timelineLine": "stage 1: throws",
  "gap/funnelTapered": "stage 1: throws",
  "gap/bubblesPacked": "stage 1: throws",
  "gap/slopeValues": "stage 1: throws",
  "gap/bigNumberSpark": "stage 1: throws",
  // The largest values: their span overflows to infinity.
  "huge/bar": "stage 1: throws",
  "huge/groupedBar": "stage 1: throws",
  "huge/stackedBar": "stage 1: throws",
  "huge/horizontalBar": "stage 1: throws",
  "huge/line": "stage 1: throws",
  "huge/areaFilled": "stage 1: throws",
  "huge/scatterDots": "stage 1: throws",
  "huge/scatterSized": "stage 1: throws",
  "huge/candlestickCandles": "stage 1: throws",
  "huge/candlestickMono": "stage 1: throws",
  "huge/candlestickBars": "stage 1: throws",
  "huge/candlestickRange": "stage 1: throws",
  "huge/sankeyFlows": "stage 1: throws",
  "huge/sankeyMoney": "stage 1: throws",
  "huge/timelineLine": "stage 1: throws",
  "huge/timelineSpans": "stage 1: throws",
  "huge/timelineLanes": "stage 1: throws",
  "huge/timelineEras": "stage 1: throws",
  "huge/timelineValue": "stage 1: throws",
  "huge/timelineBubbles": "stage 1: throws",
  "huge/timelineProgress": "stage 1: throws",
  "huge/timelineZoom": "stage 1: throws",
  "huge/timelineThenNow": "stage 1: throws",
  "huge/timelineStrip": "stage 1: throws",
  "huge/timelineAligned": "stage 1: throws",
  "huge/funnelTapered": "stage 1: throws",
  "huge/funnelBars": "stage 1: throws",
  "huge/funnelGhost": "stage 1: throws",
  "huge/slopeValues": "stage 1: throws",
  "huge/shareBarMajority": "stage 1: throws",
  "huge/lollipopAverage": "stage 1: throws",
  "huge/dumbbellGap": "stage 1: throws",
  "huge/dumbbellArrows": "stage 1: throws",
  "huge/dumbbellRange": "stage 1: throws",
  "huge/beeswarmSwarm": "stage 1: throws",
  "huge/beeswarmStrip": "stage 1: throws",
  "huge/beeswarmBarcode": "stage 1: throws",
  "huge/boxPlotBox": "stage 1: throws",
  "huge/boxPlotViolin": "stage 1: throws",
  "huge/boxPlotDots": "stage 1: throws",
  "huge/marimekko": "stage 1: throws",
  "huge/pictogramRows": "stage 1: hangs",
  // Ten thousand categories: layouts worked out every frame.
  "many/sankeyFlows": "stage 1: slow, 5.0 s",
  "many/sankeyMoney": "stage 1: slow, 7.6 s",
  "many/timelineLine": "stage 1: slow, 694 ms",
  "many/timelineDown": "stage 1: slow, 688 ms",
  "many/timelineEras": "stage 1: slow, 721 ms",
  "many/timelineValue": "stage 1: slow, 1.0 s",
  "many/timelineCards": "stage 1: slow, 868 ms",
  "many/timelineSerpentine": "stage 1: slow, 843 ms",
  "many/timelineProgress": "stage 1: slow, 720 ms",
  "many/timelineZoom": "stage 1: slow, 1.3 s",
  "many/timelineSpiral": "stage 1: slow, 3.1 s",
  "many/beeswarmSwarm": "stage 1: slow, 4.0 s",
  "many/parliamentRows": "stage 1: slow, 370 ms",
  "many/bubblesPacked": "stage 1: hangs",
  "many/bubblesClusters": "stage 1: hangs",
  // A count in the millions: a seat each; one event has no then.
  "count/timelineThenNow": "stage 1: throws",
  "count/parliamentRows": "stage 1: slow, 3.5 s",
  // A dash a millionth long: a piece of path for each.
  "thin/line": "stage 1: hangs",
  "thin/areaFilled": "stage 1: hangs",
  "thin/areaShare": "stage 1: hangs",
  // One late date: a span of nothing.
  "one late date/timelineLine": "stage 1: throws",
  "one late date/timelineSpans": "stage 1: throws",
  "one late date/timelineLanes": "stage 1: throws",
  "one late date/timelineEras": "stage 1: throws",
  "one late date/timelineValue": "stage 1: throws",
  "one late date/timelineBubbles": "stage 1: throws",
  "one late date/timelineProgress": "stage 1: throws",
  "one late date/timelineZoom": "stage 1: throws",
  "one late date/timelineStrip": "stage 1: throws",
  // A step too small to move a large value, stepped.
  "close large categories/scatterDots": "stage 1: hangs",
  "close large categories/scatterSized": "stage 1: hangs",
};

/// _drawTime is how long [e] takes to draw once.
Duration _drawTime(ChartElement e) {
  var clock = Stopwatch()..start();
  var rec = ui.PictureRecorder();
  paintChart(ui.Canvas(rec), const Rect.fromLTWH(0, 0, 400, 260), e);
  rec.endRecording().dispose();
  return clock.elapsed;
}

void main() {
  for (var h in _hostileCases) {
    group(h.name, () {
      for (var (t, w) in everyWay()) {
        if (h.types != null && !h.types!.contains(t)) continue;
        var name = wayName(t, w);
        test(name, () {
          var e = h.make(plainChart(t, w));
          var fastest = _drawTime(e);
          for (var i = 1; i < 3 && fastest >= h.budget; i++) {
            var again = _drawTime(e);
            if (again < fastest) fastest = again;
          }
          expect(fastest, lessThan(h.budget));
        }, skip: _failingYet["${h.name}/$name"]);
      }
    });
  }
}
