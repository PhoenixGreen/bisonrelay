import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/chart_words.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';

// chart_gauge.dart draws a gauge's ways: the share round a dial as an arc,
// or as a needle over bands or a dial's ticks.

/// paintGauge is the first value as a share (of the total where there are
/// several, else of yMax or 100) round a 240-degree dial, number central.
void paintGauge(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = chartSizes(e);
  var several = values.length > 1;
  var total = several
      ? values.fold<double>(0, (t, v) => t + v)
      : (e.yMax.isFinite && e.yMax > 0 ? e.yMax : 100.0);
  if (total <= 0) return;
  // The dial's box: as wide as it is, its open bottom a third of its height.
  var r = math.min(area.width / 2, area.height / 1.5) * 0.94;
  var centre =
      Offset(area.center.dx, area.top + (area.height - r * 1.5) / 2 + r);
  var thick = r * (1 - e.innerRadius).clamp(0.08, 0.9) * 0.5;
  var ring = Rect.fromCircle(center: centre, radius: r - thick / 2);
  const start = math.pi * 5 / 6, sweep = math.pi * 4 / 3;
  canvas.drawArc(
      ring,
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thick
        ..strokeCap = StrokeCap.round
        ..color = e.gridColor);
  var from = start;
  var shown = several ? values.length : 1;
  for (var i = 0; i < shown; i++) {
    var share = (values[i] / total).clamp(0.0, 1.0);
    var slice = sliceProgress(e, reveal, i, shown);
    var arc = sweep * share;
    if (!slice.gone && arc > 0) {
      canvas.drawArc(
          ring,
          from,
          arc * slice.size,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = thick
            ..strokeCap = i == 0 ? StrokeCap.round : StrokeCap.butt
            ..color = slice.tint(itemColour(e, i)));
      var band = arcBand(centre, r - thick / 2, thick, from, arc);
      notePart(ChartPartKind.mark, band.getBounds(),
          series: 0, index: i, path: band);
    }
    from += arc;
  }
  var first = sliceProgress(e, reveal, 0, shown).size.clamp(0.0, 1.0);
  var middle = e.centreLabel.trim().isNotEmpty
      ? liveWords(e.shown, e.centreLabel)
      : several || !(e.yMax.isFinite && e.yMax > 0)
          ? "${(values.first / total * 100 * first).round()}%"
          : e.words.format(values.first * first);
  ChartWords.write(
      canvas,
      middle,
      e.words.figure(TextAlignSpec.center, r * 0.42),
      Rect.fromCenter(center: centre, width: r * 1.5, height: r * 0.6));
  if (e.showXLabels) {
    ChartWords.write(
        canvas,
        e.data.categories.first,
        e.words.label(),
        Rect.fromCenter(
            center: centre + Offset(0, r * 0.42),
            width: r * 1.4,
            height: e.labelSpec.fontSize * 2.2));
  }
}

/// paintGaugeNeedle is a needle over graduated bands (darker is worse), or a
/// ticked dial open at the bottom: the first value as a share, as paintGauge.
void paintGaugeNeedle(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    {required bool dial}) {
  var v = chartSizes(e);
  // Its top as the dial's: the axis's top where set, else the values'
  // total where there are several, else a hundred.
  var total = e.yMax.isFinite && e.yMax > 0
      ? e.yMax
      : v.length > 1
          ? v.fold(0.0, (a, b) => a + b)
          : 100.0;
  if (total <= 0) return;
  var share = (v.first / total).clamp(0.0, 1.0) * (chartShowing(e, reveal));
  var sweep = dial ? math.pi * 1.5 : math.pi;
  var start = dial ? math.pi * 0.75 : math.pi;
  // Bands: the arch standing on room below its hub for the figure.
  var r = dial
      ? math.min(area.width, area.height) * 0.44
      : math.min(area.width / 2, area.height * 0.72) * 0.92;
  var c = dial
      ? area.center
      : Offset(area.center.dx, area.top + (area.height - r * 0.36 + r) / 2);
  var thick = r * 0.2;
  var arc = Rect.fromCircle(center: c, radius: r - thick / 2);
  if (dial) {
    canvas.drawArc(
        arc,
        start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = thick * 0.35
          ..color = e.words.quiet(0.2));
    for (var t = 0; t <= 10; t++) {
      var a = start + sweep * t / 10;
      var dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
          c + dir * (r * (t % 5 == 0 ? 0.78 : 0.84)),
          c + dir * r * 0.9,
          Paint()
            ..color = e.words.quiet(0.7)
            ..strokeWidth = t % 5 == 0 ? 2 : 1);
    }
  } else {
    var shades = [0.18, 0.32, 0.5];
    for (var b = 0; b < 3; b++) {
      canvas.drawArc(
          arc,
          start + sweep * b / 3,
          sweep / 3,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = thick
            ..color = e.words.quiet(shades[b]));
    }
  }
  var a = start + sweep * share;
  var tip = c + Offset(math.cos(a), math.sin(a)) * r * 0.86;
  var colour = itemColour(e, 0);
  canvas.drawLine(
      c,
      tip,
      Paint()
        ..color = colour
        ..strokeWidth = math.max(2.5, r * 0.035)
        ..strokeCap = StrokeCap.round);
  canvas.drawCircle(c, r * 0.06, Paint()..color = colour);
  notePart(ChartPartKind.mark, Rect.fromCircle(center: c, radius: r),
      series: 0, index: 0);
  if (e.showValues) {
    ChartWords.write(
        canvas,
        "${(share * 100).round()}%",
        e.titleSpec.copyWith(
            align: TextAlignSpec.center,
            verticalAlign: VerticalAlignSpec.middle,
            fontSize: r * 0.28,
            weight: 800),
        Rect.fromCenter(
            center: c + Offset(0, dial ? r * 0.42 : r * 0.24),
            width: r * 1.2,
            height: r * 0.36));
  }
}
