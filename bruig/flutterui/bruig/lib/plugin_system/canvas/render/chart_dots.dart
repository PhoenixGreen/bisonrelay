import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';

// chart_dots.dart draws a dot a thing: a beeswarm's dot a value (swarmed, on
// a strip, or as a barcode) and a parliament's dot a seat (in rows or
// wedges).

// ------------------------------------------------------------ beeswarm

/// paintBeeswarm is a dot a value along one scale, a row a series: piled
/// up and down so none overlaps (a swarm), scattered thinly (a strip), or
/// as a thin tick each (a barcode).
void paintBeeswarm(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length, k = d.series.length;
  var all = [
    for (var s = 0; s < k; s++)
      for (var i = 0; i < n; i++) chartValue(e, s, i)
  ].where((v) => !v.isNaN).toList();
  if (all.isEmpty) return;
  var lo = all.reduce(math.min), hi = all.reduce(math.max);
  if (hi - lo <= 0) {
    lo -= 1;
    hi += 1;
  }
  var nameW = k > 1
      ? e.words.nameRoom(d.series.map((s) => s.name), area.width * 0.25)
      : 0.0;
  var axisH = e.showYLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
  // In from both edges by about a dot, so the end ones aren't cut.
  var plot = Rect.fromLTRB(
      area.left + nameW + 7, area.top, area.right - 7, area.bottom - axisH);
  double x(double v) => plot.left + chartAlong(v, lo, hi) * plot.width;
  var rowH = plot.height / k;
  var r = _swarmDot(e, plot, rowH, x);
  for (var s = 0; s < k; s++) {
    var cy = plot.top + rowH * (s + 0.5);
    if (k > 1 && e.showXLabels) {
      ChartWords.write(
          canvas,
          d.series[s].name,
          e.words.label(TextAlignSpec.right),
          Rect.fromLTRB(
              area.left, cy - rowH / 2, plot.left - 6, cy + rowH / 2));
    }
    // Where each dot of a swarm sits up or down: kept by the data while
    // the row is the same, not worked out every frame.
    var swarm = way == ChartWay.beeswarmSwarm
        ? keptBy(
            d,
            "beeswarm $s",
            (plot, r, cy, n),
            () => _swarm(
                [for (var i = 0; i < n; i++) chartValue(e, s, i)], x, cy, r))
        : const <double>[];
    for (var i = 0; i < n; i++) {
      var v = chartValue(e, s, i);
      if (v.isNaN) continue;
      var p = sliceProgress(e, reveal, i, n);
      if (p.gone) continue;
      var c = p.tint(itemColour(
          e,
          i,
          d.series[s].color
              .withValues(alpha: way == ChartWay.beeswarmStrip ? 0.6 : 0.9)));
      var px = x(v);
      if (way == ChartWay.beeswarmBarcode) {
        var tick = Rect.fromLTWH(px - 1, cy - rowH * 0.32, 2, rowH * 0.64);
        notePart(ChartPartKind.mark, tick, series: s, index: i);
        canvas.drawRect(tick, Paint()..color = c);
        continue;
      }
      var py = way != ChartWay.beeswarmStrip
          ? swarm[i]
          : cy + math.sin(i * 7.31) * rowH * 0.18;
      var at = Offset(px, py - (1 - p.size.clamp(0.0, 1.0)) * rowH * 0.5);
      notePart(ChartPartKind.mark, Rect.fromCircle(center: at, radius: r),
          series: s, index: i);
      canvas.drawCircle(at, r, Paint()..color = c);
    }
  }
  if (e.showYLabels) _swarmAxis(canvas, area, plot, e, lo, hi, axisH, x);
}

/// _swarmDot is the dots' radius: by the room a dot has across, small
/// enough that the tallest pile of dots fits its row.
double _swarmDot(
    ChartElement e, Rect plot, double rowH, double Function(double) x) {
  var d = e.data, n = d.categories.length, k = d.series.length;
  var r = math.max(2.0, math.min(rowH / 9, plot.width / (n * 1.4 + 4)));
  // Small enough that the tallest pile of dots fits its row.
  for (var pass = 0; pass < 3; pass++) {
    var tallest = 1;
    for (var s = 0; s < k; s++) {
      var piles = <int, int>{};
      for (var i = 0; i < n; i++) {
        var v = chartValue(e, s, i);
        if (v.isNaN) continue;
        var b = (x(v) / (r * 2)).round();
        piles[b] = (piles[b] ?? 0) + 1;
      }
      for (var c in piles.values) {
        tallest = math.max(tallest, c);
      }
    }
    var fits = rowH / (tallest * 1.95 + 1);
    if (fits >= r) break;
    r = math.max(1.5, fits);
  }
  return r;
}

/// _swarmAxis writes the scale's ends and middle under the rows, the ends
/// kept inside the box: the first written rightward, the last left.
void _swarmAxis(ui.Canvas canvas, Rect area, Rect plot, ChartElement e,
    double lo, double hi, double axisH, double Function(double) x) {
  var spec = e.words.label(TextAlignSpec.center);
  var y0 = area.bottom - axisH;
  ChartWords.write(
      canvas,
      e.words.format(lo),
      spec.copyWith(align: TextAlignSpec.left),
      Rect.fromLTWH(plot.left, y0, 80, axisH));
  ChartWords.write(
      canvas,
      e.words.format((lo + hi) / 2),
      spec,
      Rect.fromCenter(
          center: Offset(x((lo + hi) / 2), y0 + axisH / 2),
          width: 80,
          height: axisH));
  ChartWords.write(
      canvas,
      e.words.format(hi),
      spec.copyWith(align: TextAlignSpec.right),
      Rect.fromLTWH(plot.right - 80, y0, 80, axisH));
  canvas.drawLine(
      Offset(plot.left, plot.bottom),
      Offset(plot.right, plot.bottom),
      Paint()
        ..color = e.axisColor
        ..strokeWidth = 1);
}

/// _swarm is how far up or down each of [values] sits, across at [x] of
/// it, on a row through [cy]: pushed up and down from the middle until it
/// overlaps no dot of radius [r] before it. A dot need only look at those
/// in the squares about it, of a grid as wide as a dot.
List<double> _swarm(
    List<double> values, double Function(double) x, double cy, double r) {
  var out = List.filled(values.length, cy);
  var cell = r * 2;
  var grid = <(int, int), List<Offset>>{};
  (int, int) square(Offset p) => ((p.dx / cell).floor(), (p.dy / cell).floor());
  bool clear(Offset at) {
    var (gx, gy) = square(at);
    for (var sx = gx - 1; sx <= gx + 1; sx++) {
      for (var sy = gy - 1; sy <= gy + 1; sy++) {
        for (var q in grid[(sx, sy)] ?? const <Offset>[]) {
          if (!((q - at).distance >= r * 2)) return false;
        }
      }
    }
    return true;
  }

  for (var (i, v) in values.indexed) {
    if (v.isNaN) continue;
    var px = x(v);
    for (var step = 0; step < 60; step++) {
      var off = (step.isOdd ? 1 : -1) * ((step + 1) ~/ 2) * r * 1.9;
      if (clear(Offset(px, cy + off))) {
        out[i] = cy + off;
        break;
      }
    }
    var at = Offset(px, out[i]);
    (grid[square(at)] ??= []).add(at);
  }
  return out;
}

// ---------------------------------------------------------- parliament

/// _parliamentSeats is each party's seats: its value rounded, an empty cell
/// none, and the shares scaled to [mostSeats] where they come to more.
List<int> _parliamentSeats(ChartElement e) {
  var asked = [
    for (var i = 0; i < e.data.categories.length; i++)
      switch (chartValue(e, 0, i)) {
        var v when v > 0 && v.isFinite => v.roundToDouble(),
        _ => 0.0,
      }
  ];
  if (asked.fold(0.0, (a, b) => a + b) <= mostSeats) {
    return [for (var v in asked) v.toInt()];
  }
  return waffleCells(asked, cells: mostSeats);
}

/// paintParliament is each party's seats in a half circle: a dot a seat in
/// rows round the arch, or a wedge a party; the total and the majority in
/// the middle, and (with no key) each party's seats underneath.
void paintParliament(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var seats = _parliamentSeats(e);
  var total = seats.fold(0, (a, b) => a + b);
  if (total <= 0) return;
  var keyH = e.showLegend ? 0.0 : e.labelSpec.fontSize * 2.2;
  var outer = math.min(area.width / 2, (area.height - keyH) * 0.92);
  var centre =
      Offset(area.center.dx, area.top + (area.height - keyH + outer) / 2);
  var inner = outer * 0.38;
  if (way == ChartWay.parliamentWedges) {
    _parliamentWedges(canvas, e, reveal, seats, total, centre, inner, outer);
  } else {
    _parliamentRows(canvas, e, reveal, seats, total, centre, inner, outer);
  }
  _parliamentTotal(canvas, e, total, centre, inner, outer);
  if (!e.showLegend && e.showXLabels) {
    _parliamentKey(canvas, area, e, seats, keyH);
  }
}

/// _parliamentWedges is a wedge a party round the arch, as wide as its
/// share of the seats.
void _parliamentWedges(ui.Canvas canvas, ChartElement e, double reveal,
    List<int> seats, int total, Offset centre, double inner, double outer) {
  var n = e.data.categories.length;
  var a = math.pi;
  for (var i = 0; i < n; i++) {
    var sweep = math.pi * seats[i] / total;
    var p = sliceProgress(e, reveal, i, n);
    if (!p.gone && sweep > 0) {
      var path = Path()
        ..arcTo(Rect.fromCircle(center: centre, radius: outer), a,
            sweep * p.size, true)
        ..arcTo(Rect.fromCircle(center: centre, radius: inner),
            a + sweep * p.size, -sweep * p.size, false)
        ..close();
      notePart(ChartPartKind.mark, path.getBounds(),
          series: 0, index: i, path: path);
      canvas.drawPath(path, Paint()..color = p.tint(itemColour(e, i)));
    }
    a += sweep;
  }
}

/// _parliamentRows is a dot a seat in rows round the arch, each row's
/// share of the seats by its length, a party's seats together.
void _parliamentRows(ui.Canvas canvas, ChartElement e, double reveal,
    List<int> seats, int total, Offset centre, double inner, double outer) {
  var d = e.data, n = d.categories.length;
  var rows = math.max(2, math.min(14, (math.sqrt(total / 2.6)).round()));
  var radii = [
    for (var r = 0; r < rows; r++) inner + (outer - inner) * (r + 0.5) / rows
  ];
  var lengths = radii.fold(0.0, (a, b) => a + b);
  var perRow = [for (var r in radii) (total * r / lengths).floor()];
  var short = total - perRow.fold(0, (a, b) => a + b);
  for (var r = rows - 1; short > 0; r = (r - 1 + rows) % rows, short--) {
    perRow[r]++;
  }
  // Where each seat sits, left to right round the arch: kept by the data
  // while the seats and the box are the same, not worked out each frame.
  var spots = keptBy(d, "parliament seats", (total, centre, inner, outer), () {
    var spots = <(double, Offset)>[];
    for (var r = 0; r < rows; r++) {
      var m = perRow[r];
      for (var j = 0; j < m; j++) {
        var a = math.pi + math.pi * (m == 1 ? 0.5 : j / (m - 1));
        spots.add((a, centre + Offset(math.cos(a), math.sin(a)) * radii[r]));
      }
    }
    return spots..sort((a, b) => a.$1.compareTo(b.$1));
  });
  var dot = (outer - inner) / rows * 0.4;
  var at = 0;
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    var c = p.tint(itemColour(e, i));
    var first = at;
    for (var j = 0; j < seats[i] && at < spots.length; j++, at++) {
      if (!p.gone) {
        canvas.drawCircle(
            spots[at].$2, dot * p.size.clamp(0.0, 1.0), Paint()..color = c);
      }
    }
    if (at > first) {
      var pts = spots.sublist(first, at).map((s) => s.$2);
      var box = pts.fold<Rect?>(
          null,
          (b, q) => b == null
              ? Rect.fromCircle(center: q, radius: dot)
              : b.expandToInclude(Rect.fromCircle(center: q, radius: dot)));
      if (box != null) notePart(ChartPartKind.mark, box, series: 0, index: i);
    }
  }
}

/// _parliamentTotal writes the seats in all inside the arch over a line
/// up its middle, and how many make a majority under it.
void _parliamentTotal(ui.Canvas canvas, ChartElement e, int total,
    Offset centre, double inner, double outer) {
  var need = total ~/ 2 + 1;
  canvas.drawLine(
      centre - Offset(0, outer + 4),
      centre - Offset(0, inner - 4),
      Paint()
        ..color = e.axisColor
        ..strokeWidth = 1.4);
  ChartWords.write(
      canvas,
      "$total",
      e.titleSpec.copyWith(
          align: TextAlignSpec.center,
          verticalAlign: VerticalAlignSpec.bottom,
          fontSize: inner * 0.5,
          weight: 800),
      Rect.fromCenter(
          center: centre - Offset(0, inner * 0.52),
          width: inner * 1.8,
          height: inner * 0.56));
  if (e.showValues) {
    // Under the total, inside the arch, clear of a title above.
    ChartWords.write(
        canvas,
        "$need for a majority",
        e.words.label(
            TextAlignSpec.center, math.min(e.labelSpec.fontSize, inner * 0.2)),
        Rect.fromCenter(
            center: centre - Offset(0, inner * 0.06),
            width: inner * 1.9,
            height: e.labelSpec.fontSize * 1.6));
  }
}

/// _parliamentKey is a key underneath: each party and its seats, as many
/// as fit on a line.
void _parliamentKey(
    ui.Canvas canvas, Rect area, ChartElement e, List<int> seats, double keyH) {
  var d = e.data, n = d.categories.length;
  var spec = e.words.label(TextAlignSpec.left);
  var x = area.left, y = area.bottom - keyH * 0.6;
  for (var i = 0; i < n; i++) {
    var text = "${d.categories[i]} ${seats[i]}";
    var w = ChartWords.width(text, spec) + spec.fontSize * 1.8;
    if (x + w > area.right) break;
    canvas.drawCircle(Offset(x + spec.fontSize * 0.45, y), spec.fontSize * 0.4,
        Paint()..color = itemColour(e, i));
    ChartWords.write(
        canvas,
        text,
        spec,
        Rect.fromLTWH(
            x + spec.fontSize * 1.1, y - spec.fontSize, w, spec.fontSize * 2));
    x += w;
  }
}
