import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';

// chart_big_number.dart draws a big number's ways: the figure alone, with
// its change, over a small line of its history, or a tile a series.

/// paintBigNumber is the latest figure, large, counting up as it arrives,
/// with what it is under it; with its change on the period before, or over
/// a small line of its history; or (tiles) up to four figures, a tile each.
void paintBigNumber(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length;
  var head = e.titleSpec;
  var arrived = chartShowing(e, reveal);
  if (way == ChartWay.bigNumberTiles) {
    _bigNumberTiles(canvas, area, e, reveal);
    return;
  }
  // The latest figure, large; what it is under it.
  var last = n - 1;
  while (last > 0 && chartValue(e, 0, last).isNaN) {
    last--;
  }
  var v = chartValue(e, 0, last);
  if (v.isNaN) return;
  var spark = way == ChartWay.bigNumberSpark && n > 1;
  var delta = way == ChartWay.bigNumberDelta && n > 1;
  var numberH = area.height *
      (spark
          ? 0.42
          : delta
              ? 0.5
              : 0.62);
  var numberBox = Rect.fromLTWH(area.left, area.top, area.width, numberH);
  // It grows as it counts up, arriving.
  var size = math.min(numberH * 0.9,
          area.width / math.max(3, e.words.format(v).length * 0.62)) *
      (0.5 + 0.5 * arrived);
  notePart(ChartPartKind.mark, numberBox, series: 0, index: last);
  ChartWords.write(
      canvas,
      e.words.format(v * arrived),
      head.copyWith(
          align: TextAlignSpec.center,
          verticalAlign: VerticalAlignSpec.middle,
          fontSize: size,
          weight: 800,
          color: itemColour(e, last, head.color)),
      numberBox);
  var caption =
      d.series.first.name.isNotEmpty ? d.series.first.name : d.categories[last];
  var capH = e.labelSpec.fontSize * 2;
  var y = numberBox.bottom;
  if (e.showXLabels) {
    ChartWords.write(
        canvas,
        caption,
        e.words.label(TextAlignSpec.center, e.labelSpec.fontSize * 1.15),
        Rect.fromLTWH(area.left, y, area.width, capH));
    y += capH;
  }
  if (delta) _bigNumberChange(canvas, area, e, last, v, y, capH);
  if (spark) _bigNumberSpark(canvas, area, e, y, arrived);
}

/// _bigNumberTiles is up to four figures in a grid, each its name, its
/// value and (with a second series) its change.
void _bigNumberTiles(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var d = e.data, n = d.categories.length;
  var head = e.titleSpec;
  var tiles = math.min(4, n);
  var cols = tiles <= 2 ? tiles : 2, rows = (tiles / cols).ceil();
  var tw = area.width / cols, th = area.height / rows;
  for (var i = 0; i < tiles; i++) {
    var p = sliceProgress(e, reveal, i, tiles);
    if (p.gone) continue;
    var r = Rect.fromLTWH(
            area.left + tw * (i % cols), area.top + th * (i ~/ cols), tw, th)
        .deflate(4);
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            r, Radius.circular(math.min(12, e.barRadius + 4))),
        Paint()..color = p.tint(e.words.quiet(0.08)));
    var v = chartValue(e, 0, i);
    ChartWords.write(canvas, d.categories[i], e.words.label(TextAlignSpec.left),
        Rect.fromLTWH(r.left + 10, r.top + 6, r.width - 20, r.height * 0.3));
    ChartWords.write(
        canvas,
        v.isNaN ? "–" : e.words.format(v * p.size.clamp(0.0, 1.0)),
        head.copyWith(
            align: TextAlignSpec.left,
            verticalAlign: VerticalAlignSpec.middle,
            fontSize: math.min(r.height * 0.38, r.width / 4),
            color: itemColour(e, i, head.color)),
        Rect.fromLTWH(r.left + 10, r.top + r.height * 0.32, r.width - 20,
            r.height * 0.5));
    if (d.series.length > 1 && !chartValue(e, 1, i).isNaN) {
      var ch = chartValue(e, 1, i);
      ChartWords.write(
          canvas,
          "${ch >= 0 ? "▲" : "▼"} ${e.words.format(ch.abs(), 1)}",
          e.words
              .figure(TextAlignSpec.right)
              .copyWith(color: ch >= 0 ? e.riseColor : e.fallColor),
          Rect.fromLTWH(r.left + 10, r.bottom - r.height * 0.28, r.width - 20,
              r.height * 0.24));
    }
  }
}

/// _bigNumberChange writes how much [v], the figure at [last], changed on
/// the period before, at [y] under it.
void _bigNumberChange(ui.Canvas canvas, Rect area, ChartElement e, int last,
    double v, double y, double capH) {
  var d = e.data;
  var prev = chartValue(e, 0, last - 1);
  if (!prev.isNaN && prev != 0) {
    var ch = v - prev, pct = ch / prev.abs() * 100;
    ChartWords.write(
        canvas,
        "${ch >= 0 ? "▲" : "▼"} ${pct.abs().toStringAsFixed(1)}% on ${d.categories[last - 1]}",
        e.words
            .figure(TextAlignSpec.center, e.valueSpec.fontSize * 1.2)
            .copyWith(color: ch >= 0 ? e.riseColor : e.fallColor, weight: 700),
        Rect.fromLTWH(area.left, y, area.width, capH * 1.1));
  }
}

/// _bigNumberSpark is the figure's history as a small line from [y] down,
/// drawing on as it arrives.
void _bigNumberSpark(
    ui.Canvas canvas, Rect area, ChartElement e, double y, double arrived) {
  var d = e.data, n = d.categories.length;
  var vals = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
  var ok = vals.where((x) => !x.isNaN).toList();
  var lo = ok.reduce(math.min), hi = ok.reduce(math.max);
  var box = Rect.fromLTRB(area.left + area.width * 0.18, y + 4,
      area.right - area.width * 0.18, area.bottom - 4);
  if (box.height < 8) return;
  var pts = <Offset>[
    for (var i = 0; i < n; i++)
      if (!vals[i].isNaN)
        Offset(
            box.left + box.width * i / (n - 1),
            box.bottom -
                (hi - lo <= 0 ? 0.5 : (vals[i] - lo) / (hi - lo)) * box.height)
  ];
  // At least a line's two ends, of as many points as there are.
  var shown = math.min(pts.length, math.max(2, (pts.length * arrived).ceil()));
  var path = Path()..moveTo(pts.first.dx, pts.first.dy);
  for (var p in pts.take(shown).skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.6, e.strokeWidth * 0.8)
        ..color = d.series.first.color);
  canvas.drawCircle(pts[shown - 1], math.max(3, e.strokeWidth * 1.2),
      Paint()..color = d.series.first.color);
}
