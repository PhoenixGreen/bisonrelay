import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/label_placer.dart';

// chart_shares.dart draws parts of a whole by area or by length: a treemap's
// tiles (or a market map's, coloured by rise and fall) and a share bar's
// ways (one bar, from the middle, or a majority line).

// ------------------------------------------------------------- treemap

/// _treemapRects lays [values] out in [area] squarified: rows of rectangles
/// as near square as they can be, the largest first. In the values' order.
List<Rect> _treemapRects(List<double> values, Rect area) {
  var out = List<Rect>.filled(values.length, Rect.zero);
  var order = [for (var i = 0; i < values.length; i++) i]
    ..removeWhere((i) => values[i] <= 0)
    ..sort((a, b) => values[b].compareTo(values[a]));
  var total = order.fold<double>(0, (t, i) => t + values[i]);
  if (total <= 0) return out;
  var free = area;
  var scale = area.width * area.height / total;
  var row = <int>[];
  // The row's total, largest and least, kept as it grows: a row is not
  // added up again for each value tried in it.
  var sum = 0.0, most = 0.0, least = double.infinity;
  double worst(double sum, double most, double least, double side) => math.max(
      side * side * most / (sum * sum), sum * sum / (side * side * least));

  void lay(List<int> items) {
    var sum = items.fold<double>(0, (t, i) => t + values[i] * scale);
    var wide = free.width >= free.height;
    var thick = sum / (wide ? free.height : free.width);
    var at = 0.0;
    for (var i in items) {
      var len = values[i] * scale / thick;
      out[i] = wide
          ? Rect.fromLTWH(free.left, free.top + at, thick, len)
          : Rect.fromLTWH(free.left + at, free.top, len, thick);
      at += len;
    }
    free = wide
        ? Rect.fromLTRB(free.left + thick, free.top, free.right, free.bottom)
        : Rect.fromLTRB(free.left, free.top + thick, free.right, free.bottom);
  }

  for (var i in order) {
    var side = math.min(free.width, free.height);
    var v = values[i] * scale;
    if (row.isEmpty ||
        worst(sum + v, math.max(most, v), math.min(least, v), side) <=
            worst(sum, most, least, side)) {
      row.add(i);
      (sum, most, least) = (sum + v, math.max(most, v), math.min(least, v));
    } else {
      lay(row);
      row = [i];
      (sum, most, least) =
          (0.0 + v, math.max(0.0, v), math.min(double.infinity, v));
    }
  }
  if (row.isNotEmpty) lay(row);
  return out;
}

/// paintTreemap is each value a tile, its area its share, laid out in
/// squarified rows; its name and value in it where they fit, else in a
/// note in the largest tile.
void paintTreemap(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = chartSizes(e);
  var rects = _treemapRects(values, area);
  var left = <String>[];
  for (var (i, r) in rects.indexed) {
    if (r.isEmpty) continue;
    var slice = sliceProgress(e, reveal, i, rects.length);
    if (slice.gone) continue;
    var tile = chartGrown(r.deflate(1.5), slice.size);
    var fill = slice.tint(itemColour(e, i));
    canvas.drawRRect(RRect.fromRectAndRadius(tile, const Radius.circular(4)),
        Paint()..color = fill);
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    var lines = [
      if (e.showXLabels) e.data.categories[i],
      if (e.showValues) e.words.format(values[i]),
    ];
    if (lines.isEmpty || slice.size < 1) continue;
    // Its words in it, smaller or turned on end where it is small or thin;
    // where they will not go even so, into the note in the largest tile.
    var room = tile.deflate(math.min(8, tile.shortestSide * 0.12));
    // Its words in an ink that reads on it: a light tile's dark, a dark
    // tile's white. A faded tile's on the ground behind it.
    var spec = e.words
        .label(TextAlignSpec.left)
        .copyWith(verticalAlign: VerticalAlignSpec.top, color: inkOver(fill));
    var wide =
        lines.map((l) => ChartWords.width(l, spec)).fold<double>(0, math.max);
    var tall = spec.fontSize * 1.3 * lines.length;
    var flat = math.min(
        1.0, math.min(room.width / math.max(1, wide), room.height / tall));
    var upright = math.min(
        1.0, math.min(room.height / math.max(1, wide), room.width / tall));
    if (flat >= 0.6 || (flat >= upright && flat >= 0.45)) {
      ChartWords.write(canvas, lines.join("\n"),
          spec.copyWith(fontSize: spec.fontSize * flat), room);
    } else if (upright >= 0.45) {
      canvas.save();
      canvas.translate(room.left, room.bottom);
      canvas.rotate(-math.pi / 2);
      ChartWords.write(
          canvas,
          lines.join("\n"),
          spec.copyWith(fontSize: spec.fontSize * upright),
          Rect.fromLTWH(0, 0, room.height, room.width));
      canvas.restore();
    } else {
      left.add(lines.join(" "));
    }
  }
  if (left.isNotEmpty && rects.isNotEmpty) {
    var biggest = rects
        .reduce((a, b) => a.width * a.height >= b.width * b.height ? a : b)
        .deflate(8);
    var spec = e.words
        .label(TextAlignSpec.left, e.labelSpec.fontSize * 0.8)
        .copyWith(verticalAlign: VerticalAlignSpec.bottom);
    ChartWords.write(canvas, "Also: ${left.join(" · ")}", spec, biggest);
  }
}

/// paintMarket is a market map: tiles sized by the first series, coloured by
/// the second's sign (rise or fall), stronger the bigger the change.
void paintMarket(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var v = chartSizes(e), n = v.length;
  var change = [
    for (var i = 0; i < n; i++)
      chartValue(e, e.data.series.length > 1 ? 1 : 0, i)
  ];
  var spread = change.fold(0.0, (m, c) => c.isNaN ? m : math.max(m, c.abs()));
  var order = [for (var i = 0; i < n; i++) i]
    ..sort((a, b) => v[b].compareTo(v[a]));
  var total = v.fold(0.0, (a, b) => a + b);
  if (total <= 0) return;
  // Slice and dice, alternating, largest first.
  var r = area;
  var left = total;
  for (var (k, i) in order.indexed) {
    var f = left <= 0 ? 1.0 : v[i] / left;
    var across = k.isEven;
    var tile = across
        ? Rect.fromLTWH(r.left, r.top, r.width * f, r.height)
        : Rect.fromLTWH(r.left, r.top, r.width, r.height * f);
    r = across
        ? Rect.fromLTRB(tile.right, r.top, r.right, r.bottom)
        : Rect.fromLTRB(r.left, tile.bottom, r.right, r.bottom);
    left -= v[i];
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var c = change[i];
    var strength =
        spread <= 0 || c.isNaN ? 0.3 : 0.35 + 0.65 * c.abs() / spread;
    var base = c.isNaN || c == 0
        ? e.words.quiet(0.4)
        : (c > 0 ? e.riseColor : e.fallColor);
    var fill = e.reading.colourAt(i) ?? base.withValues(alpha: strength);
    var shown = Rect.fromCenter(
        center: tile.center,
        width: (tile.width - 2) * p.size,
        height: (tile.height - 2) * p.size);
    notePart(ChartPartKind.mark, tile, series: 0, index: i);
    canvas.drawRect(shown, Paint()..color = fill);
    if (tile.width > 40 && tile.height > 22 && p.size > 0.9) {
      var ink = inkOn(Color.alphaBlend(
          fill, e.ground.a > 0 ? e.ground : const Color(0xFFFFFFFF)));
      // Its name smaller where it won't go across the tile, and left out
      // where even that won't do: never broken mid-word.
      var spec =
          e.words.label(TextAlignSpec.left).copyWith(color: ink, weight: 700);
      // On one line, over the change written under it.
      var wide = labelSize(e.data.categories[i], spec).width;
      var room = tile.width - 12;
      var k = wide <= room ? 1.0 : room / wide;
      if (k >= 0.55) {
        ChartWords.write(
            canvas,
            e.data.categories[i],
            spec.copyWith(fontSize: spec.fontSize * k),
            Rect.fromLTWH(tile.left + 6, tile.top + 4, room + 2,
                e.labelSpec.fontSize * 1.6));
      }
      if (!c.isNaN) {
        ChartWords.write(
            canvas,
            "${c > 0 ? "+" : ""}${e.words.format(c, 1)}",
            e.words.figure(TextAlignSpec.left).copyWith(color: ink),
            Rect.fromLTWH(
                tile.left + 6,
                tile.top + 4 + e.labelSpec.fontSize * 1.5,
                tile.width - 12,
                e.valueSpec.fontSize * 1.6));
      }
    }
  }
}

// ----------------------------------------------------------- share bar

/// paintShareBar is one bar the width of the chart, split into the shares, each
/// named under its piece with its percentage.
void paintShareBar(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = chartSizes(e);
  var total = values.fold<double>(0, (t, v) => t + v);
  if (total <= 0) return;
  var fs = e.labelSpec.fontSize;
  var named = e.showXLabels || e.showValues;
  var below = named ? fs * 3.2 : 0.0;
  bool fits(int i) {
    var w = area.width * values[i] / total;
    var longest = e.data.categories[i]
        .split(RegExp(r"\s+"))
        .fold<int>(4, (m, w) => math.max(m, w.length));
    return w >= longest * fs * 0.62 + 6;
  }

  // Slivers too narrow for their words have them on a line below the
  // others', each on a row of its own where it would touch the one before.
  var spec = e.words.label(TextAlignSpec.center, fs * 0.9);
  var callouts = <int, (String, double, bool, int)>{};
  var rows = <List<(double, double)>>[];
  var x0 = area.left;
  for (var i = 0; i < values.length; i++) {
    var w = area.width * values[i] / total;
    if (named && w > 0 && !fits(i)) {
      var words = [
        if (e.showXLabels) e.data.categories[i],
        if (e.showValues) "${(values[i] / total * 100).round()}%",
      ].join(" ");
      var mid = x0 + w / 2;
      var tw = ChartWords.width(words, spec) + 6;
      var right = mid + tw + 8 <= area.right;
      var span = right ? (mid, mid + tw) : (mid - tw, mid);
      var row = 0;
      while (row < rows.length &&
          rows[row].any((o) => span.$1 < o.$2 + 8 && span.$2 > o.$1 - 8)) {
        row++;
      }
      if (row == rows.length) rows.add([]);
      rows[row].add(span);
      callouts[i] = (words, mid, right, row);
    }
    x0 += w;
  }
  var lineH = spec.fontSize * 1.4;
  var under = below + (rows.isEmpty ? 0 : fs * 0.6 + lineH * rows.length);
  var barH = math.min(area.height - under, math.max(18.0, area.height * 0.36));
  var top = area.top + (area.height - barH - under) / 2;
  var x = area.left;
  for (var i = 0; i < values.length; i++) {
    var w = area.width * values[i] / total;
    var slice = sliceProgress(e, reveal, i, values.length);
    if (!slice.gone && w > 0) {
      var piece = Rect.fromLTWH(x, top, w * slice.size, barH);
      canvas.drawRect(
          piece.deflate(0.75), Paint()..color = slice.tint(itemColour(e, i)));
      notePart(ChartPartKind.mark, piece, series: 0, index: i);
      if (slice.size >= 1 && named) {
        if (callouts[i] case (var words, var mid, var right, var row)) {
          var y = top + barH + below + fs * 0.6 + lineH * (row + 0.5);
          chartCallout(
              canvas, e, Offset(mid, top + barH), Offset(mid, y), words, spec,
              right: right);
        } else {
          // Named under its piece, which is wide enough for it.
          var words = [
            if (e.showValues) "${(values[i] / total * 100).round()}%",
            if (e.showXLabels) e.data.categories[i],
          ].join("\n");
          ChartWords.write(canvas, words, e.words.label(TextAlignSpec.left),
              Rect.fromLTWH(x + 2, top + barH + 4, w - 4, below - 4));
        }
      }
    }
    x += w;
  }
}

/// paintFromMiddle is two sides growing out from a centre line (the first half
/// of the shares one way, the rest the other): a tug of war.
void paintFromMiddle(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var v = chartSizes(e), n = v.length;
  var total = v.fold(0.0, (a, b) => a + b);
  if (total <= 0) return;
  var p0 = chartShowing(e, reveal);
  var bh = math.min(area.height * 0.34, 80.0);
  var y = area.center.dy - bh / 2;
  var mid = area.center.dx;
  var half = (n / 2).ceil();
  // Scaled so the longer side fits its half of the box.
  var leftSum = v.take(half).fold(0.0, (a, b) => a + b);
  var rightSum = v.skip(half).fold(0.0, (a, b) => a + b);
  var scale =
      (area.width / 2 - 4) / math.max(1e-9, math.max(leftSum, rightSum));
  var leftX = mid, rightX = mid;
  for (var i = 0; i < n; i++) {
    var w = v[i] * scale * p0;
    var r = i < half
        ? Rect.fromLTWH(leftX - w, y, w, bh)
        : Rect.fromLTWH(rightX, y, w, bh);
    if (i < half) {
      leftX -= w;
    } else {
      rightX += w;
    }
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    canvas.drawRect(r, Paint()..color = itemColour(e, i));
    if (e.showValues && r.width > e.valueSpec.fontSize * 2.6) {
      ChartWords.write(
          canvas,
          "${(v[i] / total * 100).round()}%",
          e.words
              .figure(TextAlignSpec.center)
              .copyWith(color: inkOn(itemColour(e, i))),
          r);
    }
    if (e.showXLabels && r.width > 30) {
      ChartWords.write(
          canvas,
          e.data.categories[i],
          e.words.label(TextAlignSpec.center),
          Rect.fromLTWH(r.left, y - e.labelSpec.fontSize * 1.8, r.width,
              e.labelSpec.fontSize * 1.6));
    }
  }
  canvas.drawLine(
      Offset(mid, y - 8),
      Offset(mid, y + bh + 8),
      Paint()
        ..color = e.axisColor
        ..strokeWidth = 2);
}

/// paintShareMajority is the shares in one bar with a line at the halfway
/// mark, and how many make a majority under it (an election).
void paintShareMajority(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var v = chartSizes(e), n = v.length;
  var total = v.fold(0.0, (a, b) => a + b);
  if (total <= 0) return;
  var bh = math.min(area.height * 0.32, 72.0);
  var y = area.center.dy - bh / 2;
  var x = area.left;
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    var w = area.width * v[i] / total;
    var r = Rect.fromLTWH(x, y, w * (p.gone ? 0 : p.size.clamp(0.0, 1.0)), bh);
    notePart(ChartPartKind.mark, Rect.fromLTWH(x, y, w, bh),
        series: 0, index: i);
    canvas.drawRect(r, Paint()..color = p.tint(itemColour(e, i)));
    if (e.showValues && w > e.valueSpec.fontSize * 2.2) {
      ChartWords.write(
          canvas,
          e.words.format(v[i]),
          e.words
              .figure(TextAlignSpec.center)
              .copyWith(color: inkOn(itemColour(e, i))),
          Rect.fromLTWH(x, y, w, bh));
    }
    if (e.showXLabels && w > 34) {
      ChartWords.write(
          canvas,
          e.data.categories[i],
          e.words.label(TextAlignSpec.center),
          Rect.fromLTWH(x, y - e.labelSpec.fontSize * 1.8, w,
              e.labelSpec.fontSize * 1.6));
    }
    x += w;
  }
  var mid = area.center.dx;
  canvas.drawLine(
      Offset(mid, y - 6),
      Offset(mid, y + bh + 6),
      Paint()
        ..color = e.labelSpec.color
        ..strokeWidth = 2);
  var need = (total / 2).floor() + 1;
  ChartWords.write(
      canvas,
      "$need for a majority",
      e.words.label(TextAlignSpec.center),
      Rect.fromLTWH(
          area.left, y + bh + 8, area.width, e.labelSpec.fontSize * 1.8));
}
