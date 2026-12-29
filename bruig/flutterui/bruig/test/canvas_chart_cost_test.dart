import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';

import 'canvas_chart_pictures_test.dart' show everyWay, plainChart, wayName;

// canvas_chart_cost_test.dart holds the ways whose work grows with the data
// to what a frame can afford: each drawn from thousands of categories (a few
// hundred bubbles), its data new each try so nothing kept is drawn on,
// inside a budget well below what it took when its layout was worked out
// every frame; a box plot and a violin drawn again from ten thousand
// values, as each frame after the first is; and every way drawn a second
// time works nothing out again.
// The hostile sweep leaves its many categories for these ways to this.

const _rect = Rect.fromLTWH(0, 0, 400, 260);

/// heavyWays is each heavy way's size and budget for one draw, in
/// milliseconds: the fastest of three on a loaded machine, at least three
/// times what it takes now and below what it took before, at the fewest
/// categories where the two lie that far apart.
const heavyWays = {
  "sankeyFlows": (3000, 100),
  "sankeyMoney": (3000, 100),
  "beeswarmSwarm": (3000, 150),
  "timelineSpiral": (3000, 100),
  "timelineZoom": (3000, 40),
  "timelineDown": (3000, 30),
  "parliamentRows": (3000, 40),
  "timelineLine": (6000, 60),
  "timelineProgress": (6000, 100),
  "timelineEras": (6000, 120),
  "timelineValue": (10000, 900),
  "timelineCards": (10000, 700),
  "timelineSerpentine": (10000, 600),
  "bubblesPacked": (600, 900),
  "bubblesClusters": (600, 900),
};

/// _many is [c] with [n] unwritten categories in each series.
ChartElement _many(ChartElement c, int n) => c.copyWith(
    showValues: false,
    showXLabels: false,
    showYLabels: false,
    showLegend: false,
    data: c.data.copyWith(categories: [
      for (var i = 0; i < n; i++) "c$i"
    ], series: [
      for (var (s, series) in c.data.series.indexed)
        series.copyWith(values: [
          for (var i = 0; i < n; i++) ((i * 37 + s * 11) % 101) + 1.0
        ])
    ]));

void _draw(ChartElement e) {
  var rec = ui.PictureRecorder();
  paintChart(ui.Canvas(rec), _rect, e);
  rec.endRecording().dispose();
}

/// _drawTime is how long [e] takes to draw from data of its own.
Duration _drawTime(ChartElement e) {
  var fresh =
      e.copyWith(data: e.data.copyWith(categories: [...e.data.categories]));
  var clock = Stopwatch()..start();
  _draw(fresh);
  return clock.elapsed;
}

void main() {
  for (var (t, w) in everyWay()) {
    var name = wayName(t, w);
    var (size, budget) = heavyWays[name] ?? (0, 0);
    if (size == 0) continue;
    test("$name draws $size categories in ${budget}ms", () {
      var e = _many(plainChart(t, w), size);
      // The second and third tried only when the first is over.
      var fastest = _drawTime(e);
      var limit = Duration(milliseconds: budget);
      for (var i = 1; i < 3 && fastest >= limit; i++) {
        var again = _drawTime(e);
        if (again < fastest) fastest = again;
      }
      expect(fastest, lessThan(limit));
    });
  }

  // A box plot puts each series' values in order and a violin weighs every
  // value at each of its heights: once a reading, so a frame after the
  // first only draws.
  for (var (w, budget) in const [
    (ChartWay.boxPlotBox, 3),
    (ChartWay.boxPlotViolin, 4),
  ]) {
    test("${w.name} drawn again from 10000 values in ${budget}ms", () {
      var e = _many(plainChart(ChartType.boxPlot, w), 10000);
      _draw(e);
      Duration again() {
        var clock = Stopwatch()..start();
        _draw(e);
        return clock.elapsed;
      }

      var fastest = [again(), again(), again()].reduce((a, b) => a < b ? a : b);
      expect(fastest, lessThan(Duration(milliseconds: budget)));
    });
  }

  test("every way drawn again works nothing out again", () {
    var again = <String>[];
    for (var (t, w) in everyWay()) {
      var e = plainChart(t, w);
      _draw(e);
      var made = keptMadeForTest;
      _draw(e);
      if (keptMadeForTest != made) again.add(wayName(t, w));
    }
    expect(again, isEmpty);
  });
}
