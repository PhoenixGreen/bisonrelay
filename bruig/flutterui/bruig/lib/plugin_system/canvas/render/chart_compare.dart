import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';

// chart_compare.dart draws values set against something: a bullet's bar
// against its target, a slope's two columns (by value or by rank) and a
// lollipop's stems (ranked, about the average, or the largest picked out).

// -------------------------------------------------------------- bullet

/// paintBullet is a row a category: its value as a bar over three bands (top,
/// three quarters, half of the scale), the second series as its target.
void paintBullet(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = chartSizes(e);
  var targets = e.data.series.length > 1 ? chartSizes(e, 1) : null;
  // A tenth past the largest, so the largest does not look cut off at the
  // end of its band, unless the top of the scale is set.
  var most = [...values, ...?targets].fold<double>(0, math.max) * 1.1;
  if (e.yMax.isFinite && e.yMax > 0) most = e.yMax;
  if (most <= 0) return;
  var n = values.length;
  // Each row on its own scale where they are of different sizes (season
  // tickets in thousands, debuts in ones), as a bullet graph's measures
  // are; on one where they are alike, so they compare.
  double rowMost(int i) => math.max(values[i], targets?[i] ?? 0) * 1.1;
  var rows = [for (var i = 0; i < n; i++) rowMost(i)].where((m) => m > 0);
  var own = !(e.yMax.isFinite && e.yMax > 0) &&
      rows.isNotEmpty &&
      rows.reduce(math.max) > rows.reduce(math.min) * 3;
  double scaleOf(int i) => own && rowMost(i) > 0 ? rowMost(i) : most;
  var rowH = area.height / n;
  var labelW = e.showXLabels ? area.width * 0.26 : 0.0;
  var figureW = e.showValues ? area.width * 0.12 : 0.0;
  var left = area.left + labelW, width = area.width - labelW - figureW;
  for (var i = 0; i < n; i++) {
    var slice = sliceProgress(e, reveal, i, n);
    var top = area.top + i * rowH;
    var band = rowH * 0.62;
    var by = top + (rowH - band) / 2;
    for (var (k, share) in const [1.0, 0.75, 0.5].indexed) {
      canvas.drawRect(
          Rect.fromLTWH(left, by, width * share, band),
          Paint()
            // Each band a little stronger than the one it lies on: quiet
            // enough for the bar to read over them.
            ..color = e.gridColor.withValues(
                alpha: (e.gridColor.a * (0.5 + k * 0.35)).clamp(0.0, 1.0)));
    }
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          e.data.categories[i],
          e.words.label(TextAlignSpec.right),
          Rect.fromLTWH(area.left, top, labelW - 10, rowH));
    }
    if (slice.gone) continue;
    var bar = band * 0.42;
    var w = width * (values[i] / scaleOf(i)).clamp(0.0, 1.0) * slice.size;
    canvas.drawRect(Rect.fromLTWH(left, top + (rowH - bar) / 2, w, bar),
        Paint()..color = slice.tint(itemColour(e, i)));
    notePart(ChartPartKind.mark,
        Rect.fromLTWH(left, top + (rowH - bar) / 2, math.max(w, 2), bar),
        series: 0, index: i);
    if (targets != null && targets[i] > 0) {
      var x = left + width * (targets[i] / scaleOf(i)).clamp(0.0, 1.0);
      canvas.drawLine(
          Offset(x, by + band * 0.12),
          Offset(x, by + band * 0.88),
          Paint()
            ..color = e.axisColor
            ..strokeWidth = math.max(2, band * 0.08));
    }
    if (e.showValues && slice.size >= 1) {
      ChartWords.write(
          canvas,
          e.words.format(values[i]),
          e.words.figure(TextAlignSpec.left),
          Rect.fromLTWH(left + width + 8, top, figureW - 8, rowH));
    }
  }
}

// --------------------------------------------------------------- slope

/// paintSlope is each category a line from its first series' value on the left
/// to its second's on the right: what rose, what fell, and by how much.
void paintSlope(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  if (e.data.series.length < 2) return;
  var a = chartSizes(e, 0), b = chartSizes(e, 1);
  var all = [...a, ...b];
  var (lo, hi) = chartSpan(all.reduce(math.min), all.reduce(math.max));
  var headH = e.labelSpec.fontSize * 2;
  // Room above the top dot and below the bottom, clear of the years.
  var room = math.max(4.0, (area.height - headH) * 0.02) + 4;
  var plot = Rect.fromLTRB(area.left, area.top + headH + room, area.right,
      area.bottom - math.max(e.labelSpec.fontSize, room));
  var side = plot.width * 0.3;
  var x0 = plot.left + side, x1 = plot.right - side;
  double yOf(double v) => plot.bottom - chartAlong(v, lo, hi) * plot.height;
  var rule = Paint()
    ..color = e.gridColor
    ..strokeWidth = 1.5;
  canvas.drawLine(Offset(x0, plot.top), Offset(x0, plot.bottom), rule);
  canvas.drawLine(Offset(x1, plot.top), Offset(x1, plot.bottom), rule);
  for (var (s, x) in [(0, x0), (1, x1)]) {
    ChartWords.write(
        canvas,
        e.data.series[s].name,
        e.words.label(),
        Rect.fromCenter(
            center: Offset(x, area.top + headH / 2),
            width: side * 1.4,
            height: headH));
  }
  var dot = math.max(4.0, plot.height * 0.02);
  for (var i = 0; i < a.length; i++) {
    var slice = sliceProgress(e, reveal, i, a.length);
    if (slice.gone) continue;
    var colour = slice.tint(itemColour(e, i));
    var p0 = Offset(x0, yOf(a[i])), p1 = Offset(x1, yOf(b[i]));
    var to = Offset.lerp(p0, p1, slice.size.clamp(0.0, 1.0))!;
    canvas.drawLine(
        p0,
        to,
        Paint()
          ..color = colour
          ..strokeWidth = math.max(2, dot * 0.6)
          ..strokeCap = StrokeCap.round);
    canvas.drawCircle(p0, dot, Paint()..color = colour);
    if (slice.size >= 1) canvas.drawCircle(p1, dot, Paint()..color = colour);
    notePart(ChartPartKind.mark, Rect.fromCircle(center: p1, radius: dot * 1.5),
        series: 0, index: i);
    var h = e.labelSpec.fontSize * 1.6;
    var left = [
      if (e.showXLabels) e.data.categories[i],
      if (e.showValues) e.words.format(a[i]),
    ].join("  ");
    ChartWords.write(canvas, left, e.words.label(TextAlignSpec.right),
        Rect.fromLTWH(plot.left, p0.dy - h / 2, side - dot * 2, h));
    if (slice.size >= 1) {
      var right = [
        if (e.showValues) e.words.format(b[i], 1),
        if (e.showXLabels) e.data.categories[i],
      ].join("  ");
      ChartWords.write(canvas, right, e.words.label(TextAlignSpec.left),
          Rect.fromLTWH(x1 + dot * 2, p1.dy - h / 2, side - dot * 2, h));
    }
  }
}

/// paintSlopeRank is each one from its start place to its end place, named.
void paintSlopeRank(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var d = e.data, n = d.categories.length;
  if (d.series.length < 2) return;
  List<int> places(int s) {
    var order = [for (var i = 0; i < n; i++) i]
      ..sort((a, b) => chartValue(e, s, b).compareTo(chartValue(e, s, a)));
    var at = List.filled(n, 0);
    for (var (k, i) in order.indexed) {
      at[i] = k;
    }
    return at;
  }

  var a = places(0), b = places(1);
  var nameW = math.min(
      area.width * 0.32,
      e.words.nameRoom(e.data.categories, area.width * 0.32) +
          e.labelSpec.fontSize * 2);
  var x0 = area.left + nameW, x1 = area.right - nameW;
  var head = e.labelSpec.fontSize * 1.8;
  var rowH = (area.height - head) / n;
  double y(int place) => area.top + head + rowH * (place + 0.5);
  ChartWords.write(
      canvas,
      d.series[0].name,
      e.words.label(TextAlignSpec.center).copyWith(weight: 700),
      Rect.fromCenter(
          center: Offset(x0, area.top + head / 2),
          width: nameW * 1.6,
          height: head));
  ChartWords.write(
      canvas,
      d.series[1].name,
      e.words.label(TextAlignSpec.center).copyWith(weight: 700),
      Rect.fromCenter(
          center: Offset(x1, area.top + head / 2),
          width: nameW * 1.6,
          height: head));
  var p0 = chartShowing(e, reveal);
  for (var i = 0; i < n; i++) {
    var c = e.reading.colourAt(i) ??
        (b[i] < a[i]
            ? e.riseColor
            : b[i] > a[i]
                ? e.fallColor
                : e.words.quiet(0.6));
    var from = Offset(x0, y(a[i])), to = Offset(x1, y(b[i]));
    var tip = Offset.lerp(from, to, p0)!;
    canvas.drawLine(
        from,
        tip,
        Paint()
          ..color = c
          ..strokeWidth = 2.2);
    canvas.drawCircle(from, 4, Paint()..color = c);
    if (p0 >= 1) canvas.drawCircle(to, 4, Paint()..color = c);
    notePart(ChartPartKind.mark, Rect.fromPoints(from, to).inflate(4),
        series: 1, index: i);
    ChartWords.write(
        canvas,
        "${d.categories[i]}  ${a[i] + 1}",
        e.words.label(TextAlignSpec.right),
        Rect.fromLTRB(
            area.left, from.dy - rowH / 2, x0 - 8, from.dy + rowH / 2));
    if (p0 >= 1) {
      ChartWords.write(
          canvas,
          "${b[i] + 1}  ${d.categories[i]}",
          e.words.label(TextAlignSpec.left).copyWith(color: c),
          Rect.fromLTRB(
              x1 + 8, to.dy - rowH / 2, area.right, to.dy + rowH / 2));
    }
  }
}

// ------------------------------------------------------------ lollipop

/// paintLollipop is a row a category: a thin stick to its value, a dot on its
/// end; lighter to read than bars when there are many.
void paintLollipop(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = chartSizes(e);
  var most = values.fold<double>(0, math.max);
  if (e.yMax.isFinite && e.yMax > 0) most = e.yMax;
  if (most <= 0) return;
  var n = values.length;
  var rowH = area.height / n;
  var labelW = e.showXLabels ? area.width * 0.28 : 0.0;
  var figureW = e.showValues ? area.width * 0.12 : 0.0;
  var left = area.left + labelW, width = area.width - labelW - figureW;
  var dot = math.max(5.0, math.min(rowH * 0.22, 16.0));
  for (var i = 0; i < n; i++) {
    var y = area.top + rowH * (i + 0.5);
    canvas.drawLine(
        Offset(left, y),
        Offset(left + width, y),
        Paint()
          ..color = e.gridColor
          ..strokeWidth = 1);
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          e.data.categories[i],
          e.words.label(TextAlignSpec.right),
          Rect.fromLTWH(area.left, y - rowH / 2, labelW - 12, rowH));
    }
    var slice = sliceProgress(e, reveal, i, n);
    if (slice.gone) continue;
    var colour = slice.tint(itemColour(e, i));
    var end =
        left + (width - dot) * (values[i] / most).clamp(0.0, 1.0) * slice.size;
    canvas.drawLine(
        Offset(left, y),
        Offset(end, y),
        Paint()
          ..color = colour
          ..strokeWidth = math.max(2, dot * 0.4));
    canvas.drawCircle(Offset(end, y), dot, Paint()..color = colour);
    notePart(ChartPartKind.mark,
        Rect.fromCircle(center: Offset(end, y), radius: dot * 1.5),
        series: 0, index: i);
    if (e.showValues && slice.size >= 1) {
      ChartWords.write(
          canvas,
          e.words.format(values[i]),
          e.words.figure(TextAlignSpec.left),
          Rect.fromLTWH(end + dot + 6, y - rowH / 2,
              figureW + width - (end - left), rowH));
    }
  }
}

/// paintLollies is lollipops from the average (out either side, rise and fall
/// colours) or with the value written in a large dot.
void paintLollies(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    {required bool big}) {
  var d = e.data, n = d.categories.length;
  var v = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
  var ok = v.where((x) => !x.isNaN).toList();
  if (ok.isEmpty) return;
  var avg = ok.reduce((a, b) => a + b) / ok.length;
  // Numbers whose total overflows: each taken as its share first.
  if (!avg.isFinite) avg = ok.fold(0.0, (a, b) => a + b / ok.length);
  var nameW = e.words.nameRoom(e.data.categories, area.width * 0.3);
  var plot =
      Rect.fromLTRB(area.left + nameW, area.top, area.right - 8, area.bottom);
  var rowH = plot.height / n;
  var dot = big ? math.min(rowH * 0.42, 22.0) : math.min(rowH * 0.2, 7.0);
  var lo = big ? 0.0 : ok.reduce(math.min), hi = ok.reduce(math.max);
  if (!big) (lo, hi) = chartPadded(lo, hi, 0.1, plus: 1e-9);
  double x(double t) =>
      plot.left + dot + chartAlong(t, lo, hi) * (plot.width - dot * 2);
  var from = big ? x(lo) : x(avg);
  if (!big) {
    canvas.drawLine(
        Offset(from, plot.top),
        Offset(from, plot.bottom),
        Paint()
          ..color = e.words.quiet(0.6)
          ..strokeWidth = 1);
  }
  for (var i = 0; i < n; i++) {
    if (v[i].isNaN) continue;
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var y = plot.top + rowH * (i + 0.5);
    var to = from + (x(v[i]) - from) * p.size;
    var c = p.tint(e.reading.colourAt(i) ??
        (big
            ? d.series.first.color
            : (v[i] >= avg ? e.riseColor : e.fallColor)));
    canvas.drawLine(
        Offset(from, y),
        Offset(to, y),
        Paint()
          ..color = c
          ..strokeWidth = big ? 3 : 2);
    canvas.drawCircle(Offset(to, y), dot, Paint()..color = c);
    notePart(
        ChartPartKind.mark, Rect.fromCircle(center: Offset(to, y), radius: dot),
        series: 0, index: i);
    if (e.showValues && p.size > 0.9) {
      if (big) {
        ChartWords.write(
            canvas,
            e.words.format(v[i]),
            e.words
                .figure(TextAlignSpec.center, dot * 0.7)
                .copyWith(color: inkOn(c), weight: 800),
            Rect.fromCircle(center: Offset(to, y), radius: dot));
      } else {
        var right = v[i] >= avg;
        ChartWords.write(
            canvas,
            e.words.format(v[i]),
            e.words.figure(right ? TextAlignSpec.left : TextAlignSpec.right),
            right
                ? Rect.fromLTWH(to + dot + 3, y - rowH / 2, 60, rowH)
                : Rect.fromLTWH(to - dot - 63, y - rowH / 2, 60, rowH));
      }
    }
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.categories[i],
          e.words.label(TextAlignSpec.right),
          Rect.fromLTRB(area.left, y - rowH / 2, plot.left - 6, y + rowH / 2));
    }
  }
}
