import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/chart_words.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/label_placer.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';

// chart_round.dart draws every way of the types arranged round a centre:
// pie and doughnut, radial bars (arcs, rings, bars, a rose), the waffle's
// hundred squares (as squares, dots, or rising in columns) and the radar
// (filled, dots, two compared). Slice progress and item colour, which the
// key shares, are in chart_common.dart.

/// _roundBox is where a round chart in [area] is drawn: the largest square
/// that fits, a little inside it.
Rect _roundBox(Rect area) {
  var side = math.min(area.width, area.height);
  return Rect.fromCenter(center: area.center, width: side, height: side)
      .deflate(side * 0.06);
}

// ----------------------------------------------------------------- pie

/// paintPie is a pie, or a doughnut with its hole: each value a slice of
/// the turn (half a turn for an arch), named round it where the key is off.
void paintPie(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var box = _roundBox(area);
  var centre = box.center, radius = box.width / 2;
  var data = e.data;
  var values = chartSizes(e);
  var total = values.fold<double>(0, (t, v) => t + v);
  if (total <= 0) return;
  // An arch (ChartDesign.half): half a turn from nine o'clock, standing
  // on the bottom of the box, for shares of seats.
  var half = e.design.half;
  var turn = half ? math.pi : math.pi * 2;
  if (half) {
    radius = math.min(area.width / 2, area.height * 0.92) * 0.92;
    centre = Offset(area.center.dx, area.center.dy + radius / 2);
  }
  var start = half ? -math.pi : -math.pi / 2;
  var gap = e.design.gaps ? 0.045 : 0.0;
  // Names round the outside, with room made, where the legend lacks them.
  var named = e.showXLabels && !e.showLegend;
  if (named) radius *= 0.72;
  var inner = e.type == ChartType.donut ? radius * e.innerRadius : 0.0;
  var names = <(double, String)>[];

  for (var i = 0; i < values.length; i++) {
    var sweep = values[i] / total * turn;
    var color = itemColour(e, i);

    // Each slice opens out of the middle in turn; a sweep clips instead.
    var slice = sliceProgress(e, reveal, i, values.length);
    if (slice.gone) {
      start += sweep;
      continue;
    }
    var sliceRadius = radius * slice.size;
    var sliceInner = inner * slice.size;
    color = slice.tint(color);

    var from = start + (sweep > gap * 2 ? gap / 2 : 0);
    var span = sweep > gap * 2 ? sweep - gap : sweep;
    var path = Path()
      ..moveTo(centre.dx + math.cos(from) * sliceInner,
          centre.dy + math.sin(from) * sliceInner)
      ..lineTo(centre.dx + math.cos(from) * sliceRadius,
          centre.dy + math.sin(from) * sliceRadius)
      ..arcTo(Rect.fromCircle(center: centre, radius: sliceRadius), from, span,
          false);
    if (sliceInner > 0) {
      path.arcTo(Rect.fromCircle(center: centre, radius: sliceInner),
          from + span, -span, false);
    } else {
      path.lineTo(centre.dx, centre.dy);
    }
    path.close();
    notePart(ChartPartKind.mark, path.getBounds(),
        series: 0, index: i, path: path);
    canvas.drawPath(path, Paint()..color = color);

    if (e.showValues) {
      var mid = start + sweep / 2;
      var at =
          centre + Offset(math.cos(mid), math.sin(mid)) * (radius + inner) / 2;
      paintTextInBox(
          canvas,
          "${(values[i] / total * 100 * slice.size.clamp(0.0, 1.0)).round()}%",
          e.valueSpec.copyWith(
              align: TextAlignSpec.center,
              verticalAlign: VerticalAlignSpec.middle),
          Rect.fromCenter(
              center: at, width: radius, height: e.valueSpec.fontSize * 2));
    }
    // A slice narrower at the edge than a tenth of a letter holds no name
    // anyone could read beside it: a pie of a hundred thousand would write
    // them all over each other, a second and more a frame.
    if (named &&
        i < data.categories.length &&
        slice.size > 0.5 &&
        sweep * radius >= e.labelSpec.fontSize * 0.1) {
      var mid = start + sweep / 2;
      names.add((mid, data.categories[i]));
    }
    start += sweep;
  }
  if (inner > 0 && e.centreLabel.trim().isNotEmpty) {
    // An arch's words sit in its opening, above the floor.
    _paintCentreLabel(canvas, half ? centre - Offset(0, inner * 0.38) : centre,
        inner, e, values, total, reveal);
  }
  if (named) _sliceNames(canvas, centre, radius, e, names);
}

/// _paintCentreLabel writes a donut's centre label in its hole of [radius]:
/// "{total}" sums the slices that have arrived, so it counts up as they
/// open. Sized to the hole, in the values' type.
void _paintCentreLabel(ui.Canvas canvas, Offset centre, double radius,
    ChartElement e, List<double> values, double total, double reveal) {
  var arrived = 0.0;
  for (var i = 0; i < values.length; i++) {
    var slice = sliceProgress(e, reveal, i, values.length);
    if (!slice.gone) arrived += values[i] * slice.size.clamp(0.0, 1.0);
  }
  // {total} counts up as the slices arrive; other words in braces are
  // worked out from the numbers (chart_words.dart), as the title's are.
  var words = liveWords(e.shown,
          e.centreLabel.replaceAll("{total}", e.numbers.format(arrived)))
      .trim();
  var lines = words.split("\n");
  var longest = lines.fold<int>(1, (m, l) => math.max(m, l.length));
  var across = radius * 1.5;
  var size = math.min(radius * 0.7 / lines.length, across / (longest * 0.58));
  paintTextInBox(
      canvas,
      words,
      e.valueSpec.copyWith(
          fontSize: size,
          align: TextAlignSpec.center,
          verticalAlign: VerticalAlignSpec.middle),
      Rect.fromCenter(center: centre, width: across, height: radius * 1.5));
}

/// _sliceNames writes each slice's name outside the pie of [radius], on a
/// short line from its middle, nudged apart where neighbours would overlap.
void _sliceNames(ui.Canvas canvas, Offset centre, double radius, ChartElement e,
    List<(double, String)> names) {
  var spec = e.labelSpec;
  var fs = spec.fontSize;
  var line = Paint()
    ..strokeWidth = 1
    ..color = e.axisColor.withValues(alpha: 0.8);
  for (var right in [true, false]) {
    var side = [
      for (var n in names)
        if ((math.cos(n.$1) >= 0) == right) n,
    ]..sort((a, b) => math.sin(a.$1).compareTo(math.sin(b.$1)));
    // Each below the last; where the last runs past the foot, the side is
    // moved back up (the shared label rule's keep-inside).
    var ys = <double>[];
    for (var (mid, _) in side) {
      var elbow = centre + Offset(math.cos(mid), math.sin(mid)) * radius * 1.12;
      ys.add(math.max(
          elbow.dy, ys.isEmpty ? -double.infinity : ys.last + fs * 1.3));
    }
    var foot = centre.dy + radius * 1.3;
    for (var k = ys.length - 1; k >= 0; k--) {
      var limit = k == ys.length - 1 ? foot : ys[k + 1] - fs * 1.3;
      if (ys[k] > limit) ys[k] = limit;
    }
    for (var (k, (mid, name)) in side.indexed) {
      var edge = centre + Offset(math.cos(mid), math.sin(mid)) * radius;
      var elbow = centre + Offset(math.cos(mid), math.sin(mid)) * radius * 1.12;
      var y = ys[k];
      var x = right ? centre.dx + radius * 1.2 : centre.dx - radius * 1.2;
      canvas.drawLine(edge, Offset(elbow.dx, y), line);
      canvas.drawLine(Offset(elbow.dx, y), Offset(x, y), line);
      paintTextInBox(
          canvas,
          name,
          spec.copyWith(
              align: right ? TextAlignSpec.left : TextAlignSpec.right,
              verticalAlign: VerticalAlignSpec.middle),
          right
              ? Rect.fromLTWH(x + fs * 0.3, y - fs, radius * 1.4, fs * 2)
              : Rect.fromLTWH(
                  x - fs * 0.3 - radius * 1.4, y - fs, radius * 1.4, fs * 2));
    }
  }
}

// ---------------------------------------------------------- radial bar

/// paintRadialArcs is radial bars drawn as arcs.
void paintRadialArcs(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var box = _roundBox(area);
  var centre = box.center, radius = box.width / 2;
  var data = e.data;
  // Bars bent round three quarters of a turn, to the chart's top value
  // or the largest; the quarter left over holds each bar's name at its
  // start, and its value follows its end.
  var values = chartSizes(e);
  var maxV = values.fold<double>(0, math.max);
  if (e.yMax.isFinite && e.yMax > 0) maxV = e.yMax;
  if (maxV <= 0) return;
  const most = math.pi * 1.5;
  var ring = radius * (1 - e.innerRadius) / math.max(1, values.length);
  var fs = e.valueSpec.fontSize;
  for (var i = 0; i < values.length; i++) {
    var r = radius - ring * i - ring / 2;
    var color = itemColour(e, i);
    var slice = sliceProgress(e, reveal, i, values.length);
    if (slice.gone) continue;
    color = slice.tint(color);
    var track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ring * 0.7
      ..color = e.gridColor;
    var bounds = Rect.fromCircle(center: centre, radius: r);
    canvas.drawArc(bounds, -math.pi / 2, most, false, track);
    var share = (values[i] / maxV).clamp(0.0, 1.0);
    var sweep = most * share * slice.size;
    canvas.drawArc(
        bounds,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = ring * 0.7
          ..strokeCap = StrokeCap.round
          ..color = color);
    // The bar as drawn, so a morph carries its own length.
    if (sweep > 0) {
      var band = arcBand(centre, r, ring * 0.7, -math.pi / 2, sweep);
      notePart(ChartPartKind.mark, band.getBounds(),
          series: 0, index: i, path: band);
    }
    // Its name, left of where it starts, where the legend lacks it.
    if (e.showXLabels && !e.showLegend && i < data.categories.length) {
      var size = math.min(e.labelSpec.fontSize, ring * 0.75);
      paintTextInBox(
          canvas,
          data.categories[i],
          e.labelSpec.copyWith(
              fontSize: size,
              align: TextAlignSpec.right,
              verticalAlign: VerticalAlignSpec.middle),
          Rect.fromLTRB(centre.dx - radius * 1.1, centre.dy - r - ring / 2,
              centre.dx - ring * 0.5, centre.dy - r + ring / 2),
          clip: true);
    }
    // Its value, just past where it ends, counting up as it grows.
    // An empty cell has no value to write.
    var value = chartValue(e, 0, i);
    if (e.showValues && !value.isNaN) {
      var size = math.min(fs, ring * 0.75);
      var past = sweep + (ring * 0.35 + size * 1.4) / r;
      var at = centre +
          Offset(math.cos(-math.pi / 2 + past), math.sin(-math.pi / 2 + past)) *
              r;
      paintTextInBox(
          canvas,
          formatSeries(e, 0, value * slice.size.clamp(0.0, 1.0)),
          e.valueSpec.copyWith(
              fontSize: size,
              align: TextAlignSpec.center,
              verticalAlign: VerticalAlignSpec.middle),
          Rect.fromCenter(center: at, width: size * 5, height: size * 1.6));
    }
  }
}

/// paintRadialWays is radial bars as full rings on pale tracks (activity
/// rings); bars standing out from a centre circle; or a rose, a wedge per
/// category with its area matching its value.
void paintRadialWays(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var v = chartSizes(e);
  var most = v.fold(0.0, math.max);
  if (most <= 0) return;
  if (e.yMax.isFinite && e.yMax > 0) most = e.yMax;
  if (way == ChartWay.radialBarRings) {
    _radialRings(canvas, area, e, reveal, v, most);
  } else {
    _radialWedges(canvas, area, e, reveal, v, most,
        rose: way == ChartWay.radialBarRose);
  }
}

/// _radialRings is a ring a value, outside in, round a pale track.
void _radialRings(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    List<double> v, double most) {
  var n = v.length, c = area.center;
  var R = math.min(area.width, area.height) * 0.46;
  var ring = R * 0.62 / n;
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    var r = R - ring * i - ring / 2;
    var track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ring * 0.72
      ..color = e.words.quiet(0.14);
    canvas.drawCircle(c, r, track);
    if (p.gone) continue;
    var sweep = math.pi * 2 * (v[i] / most).clamp(0.0, 1.0) * p.size;
    canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = ring * 0.72
          ..strokeCap = StrokeCap.round
          ..color = p.tint(itemColour(e, i)));
    notePart(
        ChartPartKind.mark, Rect.fromCircle(center: c, radius: r + ring / 2),
        series: 0, index: i);
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          e.data.categories[i],
          e.words.label(
              TextAlignSpec.right, math.min(e.labelSpec.fontSize, ring * 0.6)),
          Rect.fromLTRB(
              area.left, c.dy - r - ring / 2, c.dx - 6, c.dy - r + ring / 2));
    }
  }
}

/// _radialWedges is a wedge a value standing out from a centre circle; as a
/// rose, from near the middle with its area (not its length) the value's.
void _radialWedges(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    List<double> v, double most,
    {required bool rose}) {
  var n = v.length, c = area.center;
  var R = math.min(area.width, area.height) * 0.46;
  var inner = rose ? R * 0.08 : R * 0.32;
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var share = rose ? math.sqrt(v[i] / most) : v[i] / most;
    var r = inner + (R * 0.86 - inner) * share * p.size;
    var gap = rose ? 0.02 : 0.08;
    var a0 = -math.pi / 2 + math.pi * 2 * i / n + gap,
        a1 = -math.pi / 2 + math.pi * 2 * (i + 1) / n - gap;
    var path = Path()
      ..arcTo(Rect.fromCircle(center: c, radius: r), a0, a1 - a0, true)
      ..arcTo(Rect.fromCircle(center: c, radius: inner), a1, a0 - a1, false)
      ..close();
    notePart(ChartPartKind.mark, path.getBounds(),
        series: 0, index: i, path: path);
    canvas.drawPath(
        path,
        Paint()
          ..color = p.tint(rose
              ? (e.reading.colourAt(i) ??
                  e.data.series.first.color
                      .withValues(alpha: 0.5 + 0.5 * share))
              : itemColour(e, i)));
    if (e.showXLabels && p.size > 0.9) {
      var mid = (a0 + a1) / 2;
      ChartWords.write(
          canvas,
          e.data.categories[i],
          e.words.label(TextAlignSpec.center, e.labelSpec.fontSize * 0.85),
          Rect.fromCenter(
              center: c +
                  Offset(math.cos(mid), math.sin(mid)) *
                      (r + e.labelSpec.fontSize * 1.2),
              width: 80,
              height: e.labelSpec.fontSize * 1.6));
    }
  }
}

// -------------------------------------------------------------- waffle

/// paintWaffle is a waffle drawn as squares.
void paintWaffle(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var box = _roundBox(area);
  // Ten rows of ten, filled a category at a time from the top left,
  // each square its category's colour; each square arriving in turn.
  var shares = waffleCells(chartSizes(e));
  var cell = box.width / 10;
  var gap = cell * 0.12;
  var k = 0;
  for (var (i, n) in shares.indexed) {
    var colour = itemColour(e, i);
    // Each category's part is its own squares, as the other ways note.
    var own = Path();
    for (var j = 0; j < n && k < 100; j++, k++) {
      var at = Offset(box.left + (k % 10) * cell, box.top + (k ~/ 10) * cell);
      own.addRect(Rect.fromLTWH(at.dx, at.dy, cell, cell));
      var slice = sliceProgress(e, reveal, k, 100);
      if (slice.gone) continue;
      var square = Rect.fromLTWH(at.dx, at.dy, cell, cell).deflate(gap / 2);
      square = Rect.fromCenter(
          center: square.center,
          width: square.width * slice.size,
          height: square.height * slice.size);
      canvas.drawRRect(
          RRect.fromRectAndRadius(square, Radius.circular(cell * 0.12)),
          Paint()..color = slice.tint(colour));
    }
    if (n > 0) {
      notePart(ChartPartKind.mark, own.getBounds(),
          series: 0, index: i, path: own);
    }
  }
}

/// paintWaffleWays is the hundred as dots rather than squares, or squares
/// filling from the bottom up in columns, so the share rises like a bar.
void paintWaffleWays(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var cells = waffleCells(chartSizes(e));
  if (cells.every((c) => c == 0)) return;
  var side = math.min(area.width, area.height);
  var cell = side / 10;
  var left = area.left + (area.width - side) / 2,
      top = area.top + (area.height - side) / 2;
  // Which category each of the hundred belongs to, in order: the same
  // squares as the Squares way lights.
  var owner = [
    for (var (i, c) in cells.indexed) ...List.filled(c, i),
  ];
  var own = [for (var _ in cells) Path()];
  var p0 = chartShowing(e, reveal);
  for (var k = 0; k < 100; k++) {
    var col = way == ChartWay.waffleRising ? k ~/ 10 : k % 10;
    var row = way == ChartWay.waffleRising ? 9 - k % 10 : k ~/ 10;
    var o = k < owner.length ? owner[k] : -1;
    var lit = o >= 0 && k < 100 * p0;
    var colour = lit ? itemColour(e, o) : e.words.quiet(0.12);
    var square = Rect.fromLTWH(left + col * cell, top + row * cell, cell, cell);
    if (o >= 0) own[o].addRect(square);
    var r = square.deflate(cell * 0.08);
    if (way == ChartWay.waffleDots) {
      canvas.drawCircle(r.center, r.width / 2, Paint()..color = colour);
    } else {
      canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(cell * 0.12)),
          Paint()..color = colour);
    }
  }
  // Each category's part is its own squares.
  for (var (i, path) in own.indexed) {
    if (cells[i] == 0) continue;
    notePart(ChartPartKind.mark, path.getBounds(),
        series: 0, index: i, path: path);
  }
}

// --------------------------------------------------------------- radar

/// paintRadar is a radar filled: a shape per series over its spokes.
void paintRadar(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var box = _roundBox(area);
  var centre = box.center, radius = box.width / 2;
  var data = e.data;
  var axes = data.categories.length;
  if (axes < 3) return;
  var sizes = [for (var s = 0; s < data.series.length; s++) chartSizes(e, s)];
  var maxV = 0.0;
  for (var s in sizes) {
    maxV = s.fold(maxV, math.max);
  }
  if (maxV <= 0) return;

  Offset spoke(int i, double frac) {
    var a = -math.pi / 2 + i * 2 * math.pi / axes;
    return centre + Offset(math.cos(a), math.sin(a)) * radius * frac;
  }

  var web = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = e.gridColor;
  // The rings are its grid, the spokes its axes and their names its
  // labels, each behind the chart's own switch, so radars laid over one
  // another can leave all that to the first instead of drawing it twice.
  for (var ringIndex = 1; e.showGrid && ringIndex <= 4; ringIndex++) {
    var path = Path();
    for (var i = 0; i <= axes; i++) {
      var p = spoke(i % axes, ringIndex / 4);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, web);
  }
  // One scale up the twelve o'clock spoke: a number at each would clash.
  if (e.showValues) {
    for (var ringIndex = 1; ringIndex <= 4; ringIndex++) {
      var at = spoke(0, ringIndex / 4);
      paintTextInBox(
          canvas,
          formatAxis(e, maxV * ringIndex / 4),
          e.valueSpec.copyWith(
              align: TextAlignSpec.left,
              verticalAlign: VerticalAlignSpec.middle),
          Rect.fromLTWH(
              at.dx + e.valueSpec.fontSize * 0.35,
              at.dy - e.valueSpec.fontSize,
              e.valueSpec.fontSize * 5,
              e.valueSpec.fontSize * 2));
    }
  }

  // Each spoke's name past its end, further out to clear another's.
  var placer = LabelPlacer(box.inflate(e.labelSpec.fontSize * 3));
  var nameSpec = e.labelSpec.copyWith(
      align: TextAlignSpec.center, verticalAlign: VerticalAlignSpec.middle);
  for (var i = 0; i < axes; i++) {
    if (e.showAxes) canvas.drawLine(centre, spoke(i, 1), web);
    if (!e.showXLabels) continue;
    var size = labelSize(data.categories[i], nameSpec);
    var w = math.min(size.width, radius * 0.9), h = size.height;
    var at = placer.place([
          for (var f in [1.14, 1.24, 1.36])
            Rect.fromCenter(center: spoke(i, f), width: w, height: h),
        ]) ??
        Rect.fromCenter(center: spoke(i, 1.14), width: w, height: h);
    paintTextInBox(canvas, data.categories[i], nameSpec, at.inflate(2));
  }

  for (var s = 0; s < data.series.length; s++) {
    // One shape per series, grown from the centre: staggered by series,
    // or in turn, each in its own share of the arrival.
    var slice = e.animation.seriesInTurn
        ? sliceProgress(
            e, seriesInTurnReveal(reveal, s, data.series.length), 0, 1)
        : sliceProgress(e, reveal, s, data.series.length);
    if (slice.gone) continue;

    var path = Path();
    for (var i = 0; i <= axes; i++) {
      var p = spoke(i % axes, sizes[s][i % axes] / maxV * slice.size);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    var colour = slice.tint(data.series[s].color);
    canvas.drawPath(
        path, Paint()..color = colour.withValues(alpha: colour.a * 0.28));
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = data.series[s].widthOn(e.strokeWidth)
          ..color = colour);
    // Each value where its spoke meets the shape, as the dotted radar's.
    for (var i = 0; i < axes; i++) {
      var q = spoke(i, sizes[s][i] / maxV * slice.size);
      notePart(ChartPartKind.mark, Rect.fromCircle(center: q, radius: 6),
          series: s, index: i);
    }
  }
}

/// paintRadarDots is each series' values as dots on the spokes, joined by thin
/// lines, with no filled area to exaggerate the differences; or, with
/// [compare], the first series filled and the others grey outlines behind.
void paintRadarDots(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    {required bool compare}) {
  var d = e.data, n = d.categories.length;
  if (n < 3) return;
  var c = area.center;
  var R = math.min(area.width, area.height) * 0.38;
  var most = 0.0;
  for (var s = 0; s < d.series.length; s++) {
    for (var v in chartSizes(e, s)) {
      most = math.max(most, v);
    }
  }
  if (most <= 0) return;
  Offset at(int i, double f) {
    var a = -math.pi / 2 + math.pi * 2 * i / n;
    return c + Offset(math.cos(a), math.sin(a)) * R * f;
  }

  var grid = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = e.gridColor;
  for (var lv = 1; lv <= 4; lv++) {
    var path = Path()..moveTo(at(0, lv / 4).dx, at(0, lv / 4).dy);
    for (var i = 1; i <= n; i++) {
      path.lineTo(at(i % n, lv / 4).dx, at(i % n, lv / 4).dy);
    }
    canvas.drawPath(path, grid);
  }
  for (var i = 0; i < n; i++) {
    canvas.drawLine(c, at(i, 1), grid);
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.categories[i],
          e.words.label(TextAlignSpec.center, e.labelSpec.fontSize * 0.9),
          Rect.fromCenter(
              center: at(i, 1.18),
              width: 90,
              height: e.labelSpec.fontSize * 1.8));
    }
  }
  var p0 = chartShowing(e, reveal);
  // Compared, the others first so the subject lies over them.
  var order = [
    for (var s = d.series.length - 1; s >= 0; s--)
      if (compare) s,
    for (var s = 0; s < d.series.length; s++)
      if (!compare) s,
  ];
  for (var s in order) {
    var col = d.series[s].color;
    var vs = chartSizes(e, s);
    var pts = [for (var i = 0; i < n; i++) at(i, vs[i] / most * p0)];
    var path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var q in pts.skip(1)) {
      path.lineTo(q.dx, q.dy);
    }
    path.close();
    if (compare) {
      var subject = s == 0;
      var line = subject ? col : e.words.quiet(0.6);
      if (subject) {
        canvas.drawPath(path, Paint()..color = col.withValues(alpha: 0.25));
      }
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = subject ? 2.5 : 1.5
            ..color = line);
      for (var (i, q) in pts.indexed) {
        notePart(ChartPartKind.mark, Rect.fromCircle(center: q, radius: 6),
            series: s, index: i);
      }
      continue;
    }
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = col.withValues(alpha: 0.45));
    for (var (i, q) in pts.indexed) {
      canvas.drawCircle(q, math.max(3, R * 0.03),
          Paint()..color = e.reading.colourAt(i) ?? col);
      notePart(ChartPartKind.mark, Rect.fromCircle(center: q, radius: 6),
          series: s, index: i);
    }
  }
}
