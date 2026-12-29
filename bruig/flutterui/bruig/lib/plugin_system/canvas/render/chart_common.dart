import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

// chart_common.dart is what chart_cartesian, chart_circular and the legend
// must agree on: item progress, colours and number formats.

/// SliceProgress is one circular-chart item's progress: its size and solidity.
class SliceProgress {
  final double size;
  final double alpha;
  const SliceProgress(this.size, this.alpha);

  bool get gone => size <= 0 || alpha <= 0;

  Color tint(Color colour) =>
      alpha >= 1 ? colour : colour.withValues(alpha: colour.a * alpha);
}

/// sliceProgress works out a slice's progress from the chart's animation.
SliceProgress sliceProgress(
    ChartElement e, double reveal, int index, int count) {
  if (!e.animation.on || reveal >= 1) return const SliceProgress(1, 1);
  var p = e.animation.progressAt(reveal, index, count);
  switch (e.animation.preset) {
    case ChartAnimationPreset.fadeIn || ChartAnimationPreset.morph:
      return SliceProgress(1, p.clamp(0.0, 1.0));
    case ChartAnimationPreset.grow:
    case ChartAnimationPreset.popIn:
    case ChartAnimationPreset.random:
    case ChartAnimationPreset.drawOn:
      return SliceProgress(p, 1);
    case ChartAnimationPreset.none:
    case ChartAnimationPreset.wipe:
    case ChartAnimationPreset.sweep:
      return const SliceProgress(1, 1);
  }
}

/// sliceColour is a circular chart's i-th value colour, painter and legend.
Color sliceColour(ChartElement e, int i) {
  // A highlight's or a colour-by's colour first (the reading's own colours).
  if (e.reading.colourAt(i) case var mark?) return mark;
  if (i >= 0 && i < e.sliceColors.length) return e.sliceColors[i];
  var series = e.data.series;
  if (e.type != ChartType.radialBar && series.length > 1 && i < series.length) {
    return series[i].color;
  }
  return chartPalette[i % chartPalette.length];
}

/// barsTakeColours is whether [e] is bars of one series, which can take a
/// colour per bar from the slice colours.
bool barsTakeColours(ChartElement e) =>
    (e.type == ChartType.bar || e.type == ChartType.horizontalBar) &&
    e.data.series.length == 1;

/// barColour is what the bar for category [i] is drawn in, on a chart whose
/// bars take colours: its own where it has one, and the series' otherwise.
Color barColour(ChartElement e, int i) =>
    i >= 0 && i < e.sliceColors.length && barsTakeColours(e)
        ? e.sliceColors[i]
        : e.data.series.first.color;

/// seriesShader is the gradient a series is drawn with across [area], or
/// null where it is one colour; shared by bars, areas and lines so they
/// agree. [alpha] is the arrival's fade, applied to both ends.
ui.Shader? seriesShader(ChartSeries series, Rect area, {double alpha = 1}) =>
    series.paint.shaderFor(area, alpha: alpha);

/// underShader is the colour for a paint with [shader]: opaque, since alpha
/// multiplies the shader and would fade twice. Otherwise [flat].
ui.Color underShader(ui.Color flat, ui.Shader? shader) =>
    shader == null ? flat : const ui.Color(0xFF000000);

String formatTick(ChartElement e, double v) => e.numbers.format(v);

/// formatSeries prints a value of series [s], which may write its numbers
/// differently from the chart (ChartSeries.numbers).
String formatSeries(ChartElement e, int s, double v) {
  var series = s >= 0 && s < e.data.series.length ? e.data.series[s] : null;
  // Whole numbers stay whole part-way between two dates (ChartReading.whole),
  // and while counting up as it arrives, for a series of whole numbers.
  var whole = s >= 0 && s < e.reading.whole.length
      ? e.reading.whole[s]
      : series != null && _wholeNumbers(series);
  return (series?.numbers ?? e.numbers).format(whole ? v.roundToDouble() : v);
}

/// _wholeNumbers is whether [series] holds only whole numbers, kept by
/// the series: every value written asks.
bool _wholeNumbers(ChartSeries series) => keptBy(
    series,
    "whole",
    null,
    () =>
        series.values.isNotEmpty &&
        series.values.every((x) => x.isNaN || x == x.roundToDouble()));

/// formatAxis prints a value-axis figure, in ChartElement.axisFigures (the
/// chart's number style unless the axis has its own).
String formatAxis(ChartElement e, double v) => e.axisFigures.format(v);

/// chartValue is series [s]'s number at category [i]: NaN (an empty cell,
/// see missingValue) where there is none or no such series. The ways that
/// draw positions read it and leave a gap at NaN.
double chartValue(ChartElement e, int s, int i) =>
    s < e.data.series.length ? e.data.valueAt(s, i) : double.nan;

/// chartSizes is series [s]'s values as sizes, what shares, slices, tiles
/// and icons are drawn from: each value's magnitude, an empty cell 0 (a
/// share of nothing, drawn as nothing there). Numbers so large that a
/// total of them, or one times a page's width, would overflow are scaled
/// down alike by a power of two, so each keeps its share exactly.
List<double> chartSizes(ChartElement e, [int s = 0]) {
  var out = [
    for (var i = 0; i < e.data.categories.length; i++)
      switch (chartValue(e, s, i).abs()) {
        var v when v.isFinite => v,
        _ => 0.0,
      },
  ];
  var down = chartDown(out.fold<double>(0, math.max), out.length);
  return down == 1 ? out : [for (var v in out) v * down];
}

/// chartDown is what sizes up to [most], [count] of them, are multiplied
/// by so their total holds: 1 for any numbers a sheet holds, else a power
/// of two, which keeps every share to the bit.
double chartDown(double most, int count) {
  if (most * count <= _largestSize) return 1;
  return math
      .pow(
          2.0,
          -((math.log(most) + math.log(count) - math.log(_largestSize)) /
                  math.ln2)
              .ceil())
      .toDouble();
}

/// _largestSize is the most a total of sizes may come to: room left for
/// a page's width times it.
const _largestSize = 1e300;

/// chartSpan is [lo]..[hi] made a span a scale can divide by: where the
/// ends meet, [hi] one past [lo], or as little past as still moves a
/// number beyond where a double counts in ones.
(double, double) chartSpan(double lo, double hi) {
  if (hi > lo) return (lo, hi);
  var d = math.max(1.0, lo.abs() * 1e-15);
  var past = math.min(double.maxFinite, lo + d);
  return past > lo ? (lo, past) : (lo - d, lo);
}

/// chartPadded is [lo]..[hi] with [share] of its span, and [plus], added
/// either end, the ends kept to the largest numbers there are.
(double, double) chartPadded(double lo, double hi, double share,
    {double plus = 0}) {
  var pad = (hi / 2 - lo / 2) * (share * 2) + plus;
  return (
    math.max(-double.maxFinite, lo - pad),
    math.min(double.maxFinite, hi + pad)
  );
}

/// chartAlong is where [v] lies from [lo] (0) to [hi] (1). Worked in
/// halves, the same to the bit as (v - lo) / (hi - lo) but for ends either
/// side of the largest numbers, whose difference overflows.
double chartAlong(double v, double lo, double hi) =>
    (v / 2 - lo / 2) / (hi / 2 - lo / 2);

/// chartSteps is [first], then a [step] on, and so on to at most [last]:
/// the ticks of an axis. Counted, not stepped forever: empty where that is
/// more than two hundred, or the step is too small to move a number that
/// large, for the caller to fall back on its ends.
List<double> chartSteps(double first, double last, double step) {
  if (!first.isFinite || !(step > 0) || !step.isFinite) return const [];
  var out = <double>[];
  for (var v = first; v <= last; v += step) {
    if (out.length >= 200) return const [];
    out.add(v);
  }
  return out;
}

/// keptBy is [make]'s answer for [key], kept on [owner] (a chart's data or
/// reading) while [inputs] stay equal: a layout sized by the data is worked
/// out once a reading, not every frame. A new reading is a new owner.
T keptBy<T>(Object owner, String key, Object? inputs, T Function() make) {
  var kept = _keptBy[owner] ??= {};
  if (kept[key] case (var was, var made) when was == inputs) return made as T;
  var made = make();
  keptMadeForTest++;
  kept[key] = (inputs, made);
  return made;
}

/// keptMadeForTest counts the answers keptBy has worked out rather than
/// kept: a test sees a chart drawn again work nothing out again.
@visibleForTesting
int keptMadeForTest = 0;

final _keptBy = Expando<Map<String, (Object?, Object?)>>("chartKept");

/// mostSeats is the most seats a parliament draws: a sheet of votes rather
/// than seats is shared out among this many, as the chart's panel says.
const mostSeats = 2000;

/// waffleCells shares [cells] squares among [values] by their share of the
/// total, the largest remainders taking what rounding down leaves. An
/// empty cell or a number past counting is a share of nothing.
List<int> waffleCells(List<double> values, {int cells = 100}) {
  var sizes = [for (var v in values) v.isFinite ? v.abs() : 0.0];
  var total = sizes.fold<double>(0, (t, v) => t + v);
  if (!total.isFinite) {
    // Each taken as a share of the largest, so the total holds.
    var most = sizes.fold<double>(0, math.max);
    sizes = [for (var v in sizes) v / most];
    total = sizes.fold<double>(0, (t, v) => t + v);
  }
  if (total <= 0) return [for (var _ in values) 0];
  var exact = [for (var v in sizes) v / total * cells];
  var whole = [for (var x in exact) x.floor()];
  var left = cells - whole.fold<int>(0, (t, n) => t + n);
  var order = [for (var i = 0; i < values.length; i++) i]
    ..sort((a, b) => (exact[b] - whole[b]).compareTo(exact[a] - whole[a]));
  for (var i = 0; i < left && i < order.length; i++) {
    whole[order[i]]++;
  }
  return whole;
}

/// ChartPartKind is a part of a drawn chart, for the Data Studio's Charts
/// tab to point at: the writing over it, its plot, the labels along each
/// side, and each mark (a bar, a point, a slice).
enum ChartPartKind {
  title,
  description,
  legend,
  plot,
  xLabels,
  yLabels,
  mark,
  note
}

/// ChartPart is where one part was drawn, in the painter's own coordinates.
/// A mark has its series and category; a slice its outline.
class ChartPart {
  final ChartPartKind kind;
  final Rect rect;
  final int series, index;
  final Path? path;
  const ChartPart(this.kind, this.rect,
      {this.series = -1, this.index = -1, this.path});

  bool contains(Offset p) => path?.contains(p) ?? rect.contains(p);
}

/// chartParts collects where things are drawn while set: the Charts tab
/// sets it round one paintChart. Null otherwise, so the canvas pays nothing.
List<ChartPart>? chartParts;

void notePart(ChartPartKind kind, Rect rect,
    {int series = -1, int index = -1, Path? path}) {
  chartParts
      ?.add(ChartPart(kind, rect, series: series, index: index, path: path));
}

/// chartNoteWords is a note's [text] on [e], laid out bold at [size] in
/// [colour] and the labels' font: the bound notes and the notes on the
/// axes write alike.
TextPainter chartNoteWords(
        ChartElement e, double size, String text, Color colour) =>
    TextPainter(
        text: TextSpan(
            text: text,
            style: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.w700,
                color: colour,
                fontFamily: e.labelSpec.fontFamily)),
        textDirection: TextDirection.ltr)
      ..layout();
