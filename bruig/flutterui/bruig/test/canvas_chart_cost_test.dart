import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';

import 'canvas_chart_pictures_test.dart' show everyWay, plainChart, wayName;

// canvas_chart_cost_test.dart holds the ways whose work grows with the data
// to what a frame can afford: each drawn from ten thousand categories (two
// thousand bubbles), its data new each try so nothing kept is drawn on,
// inside a budget well below what it took when its layout was worked out
// every frame; and every way drawn a second time works nothing out again.

const _rect = Rect.fromLTWH(0, 0, 400, 260);

/// _budgets is each heavy way's budget for one draw, in milliseconds: the
/// fastest of three on a loaded machine, at least three times what it takes
/// now and below what it took before.
const _budgets = {
  "sankeyFlows": 250,
  "sankeyMoney": 250,
  "beeswarmSwarm": 600,
  "timelineSpiral": 1000,
  "timelineZoom": 250,
  "timelineValue": 900,
  "timelineCards": 700,
  "timelineSerpentine": 600,
  "timelineProgress": 250,
  "timelineEras": 250,
  "timelineLine": 250,
  "timelineDown": 250,
  "parliamentRows": 150,
  "bubblesPacked": 2500,
  "bubblesClusters": 2500,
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
    var budget = _budgets[name];
    if (budget == null) continue;
    test("$name draws ten thousand categories in ${budget}ms", () {
      var e =
          _many(plainChart(t, w), name.startsWith("bubbles") ? 2000 : 10000);
      var fastest = _drawTime(e);
      for (var i = 1; i < 3; i++) {
        var again = _drawTime(e);
        if (again < fastest) fastest = again;
      }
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
