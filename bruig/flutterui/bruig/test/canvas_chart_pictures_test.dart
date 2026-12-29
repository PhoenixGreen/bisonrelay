import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/render/chart_timelines.dart';

import 'canvas_chart_infographic_test.dart' show samples;
import 'support/chart_samples.dart';
import 'support/kept_pictures.dart';

// canvas_chart_pictures_test.dart keeps what every way of every chart type
// draws, to the byte: each way on a plain sample of its type, on the full
// chart (support/chart_samples.dart: title, key, notes, highlights, gaps)
// made that type, and on the plain sample half arrived. It is the proof
// that a change meant only to move or tidy the chart painters draws
// exactly what it did before.
//
// To use it, set CHART_PICTURES to a folder and run this file on the code
// as it is: each picture (<way>-<sample>.rgba and .png) is written there.
// Run it again to see that every one is stable from run to run. Then make
// the change and run it after each step: a picture that differs fails,
// saying how many pixels changed and where, and leaves the new one beside
// the kept one as <way>-<sample>.new.png. Without CHART_PICTURES nothing
// is drawn: that each way draws its own picture is canvas_chart_type_test's.

/// _plain is a plain sample of each type the infographic test has none for:
/// two series where a way reads a second, four for candles.
const _plain = {
  ChartType.bar: _twoSeries,
  ChartType.groupedBar: _twoSeries,
  ChartType.stackedBar: _twoSeries,
  ChartType.horizontalBar: _twoSeries,
  ChartType.line: _twoSeries,
  ChartType.area: _twoSeries,
  ChartType.scatter: _twoSeries,
  ChartType.candlestick: "Cat\tOpen\tHigh\tLow\tClose\n"
      "Mon\t10\t14\t8\t12\nTue\t12\t13\t9\t10\nWed\t10\t15\t10\t14\n"
      "Thu\t14\t16\t11\t11",
  ChartType.pie: _shares,
  ChartType.donut: _shares,
  ChartType.waffle: _shares,
  ChartType.radialBar: _shares,
  ChartType.radar: "Cat\tHome\tAway\nPace\t7\t5\nShot\t6\t8\nPass\t8\t6\n"
      "Defend\t4\t7\nStrength\t5\t6",
};
const _twoSeries = "Cat\tHome\tAway\nNorth\t4\t2\nEast\t7\t5\nSouth\t3\t6\n"
    "West\t5\t1";
const _shares = "Cat\tShare\nStaked\t45\nMixed\t30\nHeld\t25";

/// _chartTsv is a plain sample of [t] as a sheet would give it.
String _chartTsv(ChartType t) => _plain[t] ?? samples[t]!;

/// everyWay is each type with each of its ways, or null for a type drawn
/// one way: ChartWay.values walked through the types that own them.
List<(ChartType, ChartWay?)> everyWay() => [
      for (var t in ChartType.values)
        for (var w in t.ways.isEmpty ? <ChartWay?>[null] : t.ways) (t, w)
    ];

/// wayName is what a way's pictures are named by.
String wayName(ChartType t, ChartWay? w) => w?.name ?? t.name;

/// _drawnAs is [c] made type [t] drawn [w].
ChartElement _drawnAs(ChartElement c, ChartType t, ChartWay? w) =>
    c.copyWith(type: t, design: c.design.copyWith(mode: w?.saved ?? ""));

/// plainChart is [t]'s plain sample drawn [w], with its values written.
ChartElement plainChart(ChartType t, ChartWay? w,
        {ChartAnimation animation = const ChartAnimation()}) =>
    _drawnAs(
        ChartElement(const ElementBase(id: "c", width: 400, height: 260),
            data: ChartData.parse(_chartTsv(t)),
            title: "",
            showValues: true,
            animation: animation),
        t,
        w);

/// _fullAs is the full chart made [t] drawn [w]; candles are given the
/// fourth series they read.
ChartElement _fullAs(ChartType t, ChartWay? w) {
  var c = fullChart(
      const ChartElement(ElementBase(id: "c", width: 400, height: 260)));
  if (t.needsFourSeries) {
    var s = c.data.series;
    c = c.copyWith(
        data: c.data.copyWith(series: [
      ...s,
      s.last.copyWith(name: "Lost", values: [3, 2, 6, 1, 4])
    ]));
  }
  return _drawnAs(c, t, w);
}

const _size = Size(320, 200);

/// _failingYet is the full pictures that cannot be drawn yet, by way, with
/// the stage that fixes them: the full chart has an empty cell in each
/// series, and these ways throw on one.
const _failingYet = {
  "candlestickCandles": _gap,
  "candlestickMono": _gap,
  "candlestickBars": _gap,
  "candlestickRange": _gap,
  "pie": _gap,
  "donut": _gap,
  "waffleSquares": _gap,
  "pictogramIcons": _gap,
  "treemapTiles": _gap,
  "funnelTapered": _gap,
  "bubblesPacked": _gap,
  "slopeValues": _gap,
};
const _gap = "stage 1: throws on an empty cell";

Future<void> _keep(String name, ChartElement e, {double reveal = 1}) async {
  var rec = ui.PictureRecorder();
  paintChart(ui.Canvas(rec), Offset.zero & _size, e, reveal: reveal);
  var picture = rec.endRecording();
  var image = await picture.toImage(_size.width.round(), _size.height.round());
  picture.dispose();
  var (raw, png) = await imageBytes(image);
  keepOrCompare("CHART_PICTURES", name,
      raw: raw, png: png, width: _size.width.round());
}

void main() {
  test("every way is drawn, each under a name of its own", () {
    var ways = everyWay();
    expect({
      for (var (_, w) in ways)
        if (w != null) w
    }, ChartWay.values.toSet());
    var names = [for (var (t, w) in ways) wayName(t, w)];
    expect(names.toSet(), hasLength(names.length));
    for (var t in ChartType.values) {
      expect(_chartTsv(t), isNotEmpty, reason: t.name);
    }
  });
  // Only registered when keeping, so an ordinary run does not list hundreds
  // of skipped tests beside the few skipped for a reason.
  if ((Platform.environment["CHART_PICTURES"] ?? "").isEmpty) return;
  // The way that marks today draws where today is, so it is held still.
  var now = timelineNow;
  setUp(() => timelineNow = () => 2022.5);
  tearDownAll(() => timelineNow = now);
  for (var (t, w) in everyWay()) {
    var name = wayName(t, w);
    test("$name plain", () => _keep("$name-plain", plainChart(t, w)));
    test("$name full", () => _keep("$name-full", _fullAs(t, w)),
        skip: _failingYet[name]);
    test(
        "$name half arrived",
        () => _keep(
            "$name-half",
            plainChart(t, w,
                animation:
                    const ChartAnimation(preset: ChartAnimationPreset.grow)),
            reveal: 0.5));
  }
}
