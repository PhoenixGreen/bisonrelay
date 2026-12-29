import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:flutter/painting.dart';

// chart_analysis.dart is the analysis kinds: a box plot (or violin) of each
// column's spread, a bump chart of places over many periods, and a
// marimekko of each row's parts sized by its total. Like every type without
// axes, each arrives an item at a time and notes its marks.

/// _scale writes a few values up [plot]'s left, [lo] to [hi], lines across.
void _scale(ui.Canvas canvas, Rect plot, ChartElement e, double lo, double hi,
    double left) {
  var spec = e.words.label(TextAlignSpec.right, e.labelSpec.fontSize * 0.85);
  for (var k = 0; k <= 4; k++) {
    var v = lo + (hi - lo) * k / 4;
    var y = plot.bottom - plot.height * k / 4;
    if (e.showGrid) {
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y),
          Paint()..color = e.gridColor);
    }
    if (e.showYLabels) {
      ChartWords.write(
          canvas,
          formatAxis(e, v),
          spec,
          Rect.fromLTRB(
              left, y - spec.fontSize, plot.left - 6, y + spec.fontSize));
    }
  }
}

// ------------------------------------------------------------ box plot

/// Quartiles of sorted [v] by straight-line interpolation.
double _q(List<double> v, double p) {
  if (v.isEmpty) return double.nan;
  var at = (v.length - 1) * p;
  var lo = at.floor(), hi = at.ceil();
  return v[lo] + (v[hi] - v[lo]) * (at - lo);
}

/// _Spreads is each series' values in order on the scale they share, [lo]
/// to [hi], and for a violin how many lie near each height: worked out once
/// a reading, as putting thousands of values in order is most of a frame.
class _Spreads {
  final List<List<double>> groups;
  final double lo, hi;

  _Spreads(this.groups, this.lo, this.hi);

  late final List<List<double>> density = [
    for (var g in groups) _density(g, lo, hi)
  ];
}

/// _spreadsOf is [d]'s spreads, or null when no series has a value.
_Spreads? _spreadsOf(ChartData d) {
  var groups = [
    for (var s = 0; s < d.series.length; s++)
      [
        for (var i = 0; i < d.categories.length; i++)
          if (!d.valueAt(s, i).isNaN) d.valueAt(s, i)
      ]..sort(),
  ];
  var shown = groups.where((g) => g.isNotEmpty);
  if (shown.isEmpty) return null;
  var (lo, hi) = chartPadded(shown.map((g) => g.first).reduce(math.min),
      shown.map((g) => g.last).reduce(math.max), 0.08,
      plus: 1e-9);
  return _Spreads(groups, lo, hi);
}

/// _violinSteps is how many heights a violin's shape is worked out at.
const _violinSteps = 40;

/// _density is how many of [g] lie near each of a violin's heights, [lo] to
/// [hi]. Worked in halves, as the span may be more than the largest number.
List<double> _density(List<double> g, double lo, double hi) {
  var bw = (hi / 2 - lo / 2) / 6;
  return [
    for (var k = 0; k <= _violinSteps; k++)
      switch (lo + (hi / 2 - lo / 2) * k / _violinSteps * 2) {
        var at => g.fold(
            0.0, (t, v) => t + math.exp(-0.5 * math.pow((v - at) / bw, 2))),
      }
  ];
}

/// paintBoxPlot is a box for each series (each column of numbers, its rows the
/// samples): the middle half, the median, whiskers to the furthest within
/// one and a half box heights, dots beyond. As a violin, the spread's shape
/// mirrored; with "dots", every value over a faint box.
void paintBoxPlot(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data;
  var spreads = keptBy(d, "box plot", null, () => _spreadsOf(d));
  if (spreads == null) return;
  var (lo, hi) = (spreads.lo, spreads.hi);
  var fs = e.labelSpec.fontSize;
  var left = area.left;
  var plot = Rect.fromLTRB(
      area.left + (e.showYLabels ? fs * 3.2 : 4),
      area.top + fs * 0.6,
      area.right - 4,
      area.bottom - (e.showXLabels ? fs * 2 : 4));
  _scale(canvas, plot, e, lo, hi, left);
  double y(double v) => plot.bottom - chartAlong(v, lo, hi) * plot.height;
  var n = spreads.groups.length;
  var slot = plot.width / n;
  var w = math.min(slot * 0.5, fs * 6);
  for (var (s, g) in spreads.groups.indexed) {
    if (g.isEmpty) continue;
    var p = sliceProgress(e, reveal, s, n);
    if (p.gone) continue;
    var cx = plot.left + slot * (s + 0.5);
    var colour = d.series[s].color;
    var med = _q(g, 0.5);
    var line = Paint()
      ..color = p.tint(colour)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    if (way == ChartWay.boxPlotViolin) {
      _violin(
          canvas, spreads.density[s], cx, w, lo, hi, y, med, p, colour, line);
    } else {
      _box(canvas, e, g, cx, w, y, p, colour, line,
          dots: way == ChartWay.boxPlotDots);
    }
    notePart(ChartPartKind.mark,
        Rect.fromLTRB(cx - w / 2, y(g.last), cx + w / 2, y(g.first)),
        series: s, index: s);
    if (e.showValues && p.size >= 1) {
      ChartWords.write(
          canvas,
          e.words.format(med, s),
          e.valueSpec.copyWith(
              align: TextAlignSpec.left,
              verticalAlign: VerticalAlignSpec.middle),
          Rect.fromLTWH(cx + w / 2 + 4, y(med) - fs, slot / 2 - w / 2, fs * 2));
    }
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.series[s].name,
          e.words.label(TextAlignSpec.center),
          Rect.fromLTWH(cx - slot / 2, plot.bottom + 4, slot, fs * 1.8));
    }
  }
}

/// _violin is a spread as a gentle shape, its [dens] at each height mirrored
/// about [cx], its median across it.
void _violin(
    ui.Canvas canvas,
    List<double> dens,
    double cx,
    double w,
    double lo,
    double hi,
    double Function(double) y,
    double med,
    SliceProgress p,
    Color colour,
    Paint line) {
  var most = dens.reduce(math.max);
  var path = Path();
  for (var k = 0; k <= _violinSteps; k++) {
    var at = lo + (hi / 2 - lo / 2) * k / _violinSteps * 2;
    var half = w / 2 * dens[k] / most * p.size.clamp(0.0, 1.0);
    k == 0 ? path.moveTo(cx + half, y(at)) : path.lineTo(cx + half, y(at));
  }
  for (var k = _violinSteps; k >= 0; k--) {
    var at = lo + (hi / 2 - lo / 2) * k / _violinSteps * 2;
    var half = w / 2 * dens[k] / most * p.size.clamp(0.0, 1.0);
    path.lineTo(cx - half, y(at));
  }
  path.close();
  canvas.drawPath(
      path, Paint()..color = p.tint(colour.withValues(alpha: 0.35)));
  canvas.drawPath(path, line);
  canvas.drawLine(Offset(cx - w * 0.18, y(med)), Offset(cx + w * 0.18, y(med)),
      line..strokeWidth = 2.4);
}

/// _box is [g]'s middle half as a box with its median, whiskers to the
/// furthest values within one and a half box heights and dots beyond,
/// grown from the median as it arrives; with [dots], every value a little
/// apart over a fainter box.
void _box(ui.Canvas canvas, ChartElement e, List<double> g, double cx, double w,
    double Function(double) y, SliceProgress p, Color colour, Paint line,
    {required bool dots}) {
  var q1 = _q(g, 0.25), med = _q(g, 0.5), q3 = _q(g, 0.75);
  var iqr = q3 - q1;
  // In order, so each search stops a few values in.
  var low = g.firstWhere((v) => v >= q1 - 1.5 * iqr, orElse: () => g.first);
  var high = g.lastWhere((v) => v <= q3 + 1.5 * iqr, orElse: () => g.last);
  double grow(double v) => med + (v - med) * p.size.clamp(0.0, 1.0);
  var box = Rect.fromLTRB(cx - w / 2, y(grow(q3)), cx + w / 2, y(grow(q1)));
  canvas.drawRect(box,
      Paint()..color = p.tint(colour.withValues(alpha: dots ? 0.12 : 0.3)));
  canvas.drawRect(box, line);
  canvas.drawLine(Offset(cx, y(grow(q3))), Offset(cx, y(grow(high))), line);
  canvas.drawLine(Offset(cx, y(grow(q1))), Offset(cx, y(grow(low))), line);
  for (var v in [high, low]) {
    canvas.drawLine(Offset(cx - w * 0.2, y(grow(v))),
        Offset(cx + w * 0.2, y(grow(v))), line);
  }
  canvas.drawLine(
      Offset(box.left, y(med)),
      Offset(box.right, y(med)),
      Paint()
        ..color = p.tint(colour)
        ..strokeWidth = 3);
  var r = math.max(2.5, e.labelSpec.fontSize * 0.2);
  for (var (k, v) in g.indexed) {
    var out = v < low || v > high;
    if (!out && !dots) continue;
    var jitter = dots ? ((k * 37 % 11) / 10 - 0.5) * w * 0.7 : 0.0;
    canvas.drawCircle(Offset(cx + jitter, y(v)), r,
        Paint()..color = p.tint(colour.withValues(alpha: out ? 1 : 0.7)));
  }
}

// ------------------------------------------------------------ bump chart

/// paintBump is each series' place over the periods (the categories), ranked by
/// value in each, largest first; in its places way the values are already
/// places, 1 the top. A line each through its places, named at both ends.
void paintBump(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, periods = d.categories.length, n = d.series.length;
  if (periods < 1 || n < 2) return;
  // places[s][t]: the place of series s in period t, 1 the top.
  var places = List.generate(n, (_) => List<int?>.filled(periods, null));
  for (var t = 0; t < periods; t++) {
    var order = [
      for (var s = 0; s < n; s++)
        if (!d.valueAt(s, t).isNaN) s
    ];
    if (way == ChartWay.bumpPlaces) {
      for (var s in order) {
        places[s][t] = d.valueAt(s, t).round();
      }
    } else {
      order.sort((a, b) => d.valueAt(b, t).compareTo(d.valueAt(a, t)));
      for (var (k, s) in order.indexed) {
        places[s][t] = k + 1;
      }
    }
  }
  var most = places
      .expand((p) => p)
      .whereType<int>()
      .fold(n, (a, b) => math.max(a, b));
  var fs = e.labelSpec.fontSize;
  var spec = e.words.label(TextAlignSpec.left);
  var nameW = e.showXLabels
      ? math.min(
          area.width * 0.22,
          d.series
                  .map((s) =>
                      layoutText(s.name, spec, maxWidth: double.infinity).width)
                  .fold(0.0, math.max) +
              fs)
      : 0.0;
  var plot = Rect.fromLTRB(area.left + nameW, area.top + fs * 1.8,
      area.right - nameW, area.bottom - fs * 0.6);
  double x(int t) =>
      plot.left +
      (periods == 1 ? plot.width / 2 : plot.width * t / (periods - 1));
  double y(int place) =>
      plot.top + (most == 1 ? 0 : plot.height * (place - 1) / (most - 1));
  for (var t = 0; t < periods; t++) {
    ChartWords.write(
        canvas,
        d.categories[t],
        e.words.label(TextAlignSpec.center, fs * 0.85),
        Rect.fromCenter(
            center: Offset(x(t), area.top + fs * 0.7),
            width: fs * 6,
            height: fs * 1.6));
  }
  var p0 = chartShowing(e, reveal);
  for (var s = 0; s < n; s++) {
    var colour = d.series[s].color;
    var pts = [
      for (var t = 0; t < periods; t++)
        if (places[s][t] case var pl?) Offset(x(t), y(pl))
    ];
    if (pts.isEmpty) continue;
    // Drawn on along the periods as it arrives.
    var path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var k = 1; k < pts.length; k++) {
      var a = pts[k - 1], b = pts[k];
      var mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    var stroke = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.5, fs * 0.3)
      ..strokeCap = StrokeCap.round;
    for (var m in path.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * p0), stroke);
    }
    for (var (k, pt) in pts.indexed) {
      if (k / math.max(1, pts.length - 1) > p0 + 1e-6) break;
      canvas.drawCircle(pt, math.max(4, fs * 0.35), Paint()..color = colour);
    }
    notePart(ChartPartKind.mark,
        Rect.fromPoints(pts.first, pts.last).inflate(fs * 0.5),
        series: s, index: s);
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.series[s].name,
          spec.copyWith(align: TextAlignSpec.right, color: colour),
          Rect.fromLTRB(area.left, pts.first.dy - fs, plot.left - fs * 0.5,
              pts.first.dy + fs));
      if (p0 >= 1) {
        ChartWords.write(
            canvas,
            d.series[s].name,
            spec.copyWith(color: colour),
            Rect.fromLTRB(plot.right + fs * 0.5, pts.last.dy - fs, area.right,
                pts.last.dy + fs));
      }
    }
  }
}

// ------------------------------------------------------------ marimekko

/// paintMarimekko is each row a column as wide as its total, split by its
/// parts' shares (the series): market share by region, size and split.
void paintMarimekko(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var d = e.data, n = d.categories.length, parts = d.series.length;
  // Numbers so large their total overflows are scaled alike (chartDown).
  var most = 0.0;
  for (var s = 0; s < parts; s++) {
    for (var i = 0; i < n; i++) {
      if (d.valueAt(s, i) > most) most = d.valueAt(s, i);
    }
  }
  var down = chartDown(most, n * parts);
  double value(int s, int i) => d.valueAt(s, i) * down;
  var totals = [
    for (var i = 0; i < n; i++)
      [for (var s = 0; s < parts; s++) value(s, i)]
          .where((v) => !v.isNaN && v > 0)
          .fold(0.0, (a, b) => a + b)
  ];
  var whole = totals.fold(0.0, (a, b) => a + b);
  if (whole <= 0) return;
  var fs = e.labelSpec.fontSize;
  var plot = Rect.fromLTRB(area.left, area.top, area.right,
      area.bottom - (e.showXLabels ? fs * 2.2 : 0));
  var gap = math.max(1.5, plot.width * 0.004);
  var x = plot.left;
  for (var i = 0; i < n; i++) {
    var w = plot.width * totals[i] / whole;
    var p = sliceProgress(e, reveal, i, n);
    if (!p.gone && totals[i] > 0) {
      var y = plot.bottom;
      for (var s = 0; s < parts; s++) {
        var v = value(s, i);
        if (v.isNaN || v <= 0) continue;
        var h = plot.height * v / totals[i] * p.size.clamp(0.0, 1.0);
        var r = Rect.fromLTWH(x + gap / 2, y - h, math.max(0, w - gap), h);
        var fill = p.tint(d.series[s].color);
        canvas.drawRect(r, Paint()..color = fill);
        notePart(ChartPartKind.mark, r, series: s, index: i);
        if (e.showValues &&
            p.size >= 1 &&
            r.width > fs * 2.4 &&
            r.height > fs * 1.4) {
          ChartWords.write(
              canvas,
              "${(v / totals[i] * 100).round()}%",
              e.valueSpec.copyWith(
                  color: inkOn(fill),
                  align: TextAlignSpec.center,
                  verticalAlign: VerticalAlignSpec.middle),
              r);
        }
        y -= h;
      }
    }
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.categories[i],
          e.words.label(TextAlignSpec.center, fs * 0.85),
          Rect.fromLTWH(x, plot.bottom + 4, w, fs * 1.8));
    }
    x += w;
  }
  canvas.drawLine(
      plot.bottomLeft, plot.bottomRight, Paint()..color = e.words.quiet());
}
