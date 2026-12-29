import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/decimal_dates.dart';
import 'package:bruig/plugin_system/canvas/model/chart_words.dart';
import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/outline_points.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_variants.dart';
import 'package:flutter/painting.dart';

// chart_infographic.dart draws the first ways of the infographic types
// (gauge, pictogram, sankey, treemap, timeline, funnel, bubbles, bullet,
// slope, share bar and lollipop), and every pictogram way. None has axes. Each reads the chart's categories and series and
// arrives an item at a time (sliceProgress), as a pie's slices do. Labels
// show with the x-axis labels' switch, values with Values.

// ------------------------------------------------------------ shared bits

/// _callout writes [words] at [at] on a short line from [from], aligned
/// away from it: for an item too small to hold its own name.
void _callout(ui.Canvas canvas, ChartElement e, Offset from, Offset at,
    String words, TextSpec spec,
    {bool right = true}) {
  canvas.drawLine(
      from,
      at,
      Paint()
        ..strokeWidth = 1
        ..color = e.axisColor.withValues(alpha: 0.8));
  var w = ChartWords.width(words, spec) + 4;
  var h = spec.fontSize * 1.6;
  ChartWords.write(
      canvas,
      words,
      spec.copyWith(
          align: right ? TextAlignSpec.left : TextAlignSpec.right,
          verticalAlign: VerticalAlignSpec.middle),
      right
          ? Rect.fromLTWH(at.dx + 3, at.dy - h / 2, w, h)
          : Rect.fromLTWH(at.dx - 3 - w, at.dy - h / 2, w, h));
}

/// _plate is a backing behind words laid over a picture, so they read: dark
/// under light letters, light under dark.
void _plate(ui.Canvas canvas, Rect r, Color ink) {
  var dark = ink.computeLuminance() > 0.5;
  canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(r.height * 0.25)),
      Paint()
        ..color = dark ? const Color(0xB0101318) : const Color(0xC0FFFFFF));
}

/// _grown is [r] grown from its centre to [size] of itself.
Rect _grown(Rect r, double size) => size >= 1
    ? r
    : Rect.fromCenter(
        center: r.center, width: r.width * size, height: r.height * size);

// ------------------------------------------------------------------ gauge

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

// -------------------------------------------------------------- pictogram

/// paintPictogram is a row, or rows of ten, of drawn icons, shared out among
/// the values as a waffle's squares are.
void paintPictogram(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var n = e.pictoCount;
  var values = chartSizes(e);
  var shares = waffleCells(values, cells: n);
  // With Values on, each share's name and value along the foot.
  var key = e.showValues ? e.labelSpec.fontSize * 1.9 : 0.0;
  var icons = Rect.fromLTRB(area.left, area.top, area.right,
      math.max(area.top + 1, area.bottom - key));
  // As many to a row as makes the icons biggest: a tall box gets more rows.
  var cols = n, rows = 1;
  var cell = 0.0;
  for (var c = 1; c <= n; c++) {
    var r = (n / c).ceil();
    var size = math.min(icons.width / c, icons.height / r);
    if (size > cell + 1e-9) {
      cell = size;
      cols = c;
      rows = r;
    }
  }
  var left = icons.left + (icons.width - cell * cols) / 2;
  var top = icons.top + (icons.height - cell * rows) / 2;
  if (key > 0) {
    var total = values.fold<double>(0, (t, v) => t + v);
    var spec = e.words.label(TextAlignSpec.left);
    var parts = [
      for (var (i, v) in values.indexed)
        (
          i,
          [
            if (e.showXLabels && i < e.data.categories.length)
              e.data.categories[i],
            total > 0 ? "${(v / total * 100).round()}%" : e.words.format(v),
          ].join(" ")
        ),
    ];
    var swatch = spec.fontSize * 0.8;
    var widths = [
      for (var (_, t) in parts) swatch + 6 + ChartWords.width(t, spec)
    ];
    var gapW = spec.fontSize * 1.2;
    var all = widths.fold<double>(0, (a, b) => a + b) +
        gapW * math.max(0, parts.length - 1);
    var x = area.left + math.max(0, (area.width - all) / 2);
    var y = area.bottom - key / 2;
    for (var (k, (i, t)) in parts.indexed) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y - swatch / 2, swatch, swatch),
              Radius.circular(swatch * 0.2)),
          Paint()..color = itemColour(e, i));
      ChartWords.write(canvas, t, spec,
          Rect.fromLTWH(x + swatch + 6, y - key / 2, widths[k], key));
      x += widths[k] + gapW;
    }
  }
  var k = 0;
  for (var (i, count) in shares.indexed) {
    var colour = itemColour(e, i);
    for (var j = 0; j < count && k < n; j++, k++) {
      var slice = sliceProgress(e, reveal, k, n);
      if (slice.gone) continue;
      var box = Rect.fromLTWH(
              left + (k % cols) * cell, top + (k ~/ cols) * cell, cell, cell)
          .deflate(cell * 0.08);
      canvas.drawPath(pictoPath(e.pictoShape, _grown(box, slice.size)),
          Paint()..color = slice.tint(colour));
    }
  }
}

Path pictoPath(PictoShape shape, Rect b) {
  var w = b.width, h = b.height;
  Offset at(double x, double y) => Offset(b.left + x * w, b.top + y * h);
  switch (shape) {
    case PictoShape.dot:
      return Path()..addOval(b.deflate(w * 0.05));
    case PictoShape.square:
      return Path()
        ..addRRect(RRect.fromRectAndRadius(
            b.deflate(w * 0.06), Radius.circular(w * 0.12)));
    case PictoShape.coin:
      return Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(b.deflate(w * 0.04))
        ..addOval(b.deflate(w * 0.2))
        ..addOval(b.deflate(w * 0.27));
    case PictoShape.person:
      return Path()
        ..addOval(Rect.fromCircle(center: at(0.5, 0.2), radius: w * 0.17))
        ..addRRect(RRect.fromRectAndCorners(
            Rect.fromLTRB(
                b.left + w * 0.2, b.top + h * 0.42, b.left + w * 0.8, b.bottom),
            topLeft: Radius.circular(w * 0.28),
            topRight: Radius.circular(w * 0.28),
            bottomLeft: Radius.circular(w * 0.06),
            bottomRight: Radius.circular(w * 0.06)));
    case PictoShape.star:
      return Path()
        ..addPolygon(
            regularPoints(at(0.5, 0.53), w * 0.5, h * 0.5, 10, inner: 0.42),
            true);
    case PictoShape.heart:
      return Path()
        ..moveTo(at(0.5, 0.92).dx, at(0.5, 0.92).dy)
        ..cubicTo(at(0.05, 0.62).dx, at(0.05, 0.62).dy, at(-0.02, 0.18).dx,
            at(-0.02, 0.18).dy, at(0.27, 0.12).dx, at(0.27, 0.12).dy)
        ..cubicTo(at(0.4, 0.1).dx, at(0.4, 0.1).dy, at(0.47, 0.18).dx,
            at(0.47, 0.18).dy, at(0.5, 0.26).dx, at(0.5, 0.26).dy)
        ..cubicTo(at(0.53, 0.18).dx, at(0.53, 0.18).dy, at(0.6, 0.1).dx,
            at(0.6, 0.1).dy, at(0.73, 0.12).dx, at(0.73, 0.12).dy)
        ..cubicTo(at(1.02, 0.18).dx, at(1.02, 0.18).dy, at(0.95, 0.62).dx,
            at(0.95, 0.62).dy, at(0.5, 0.92).dx, at(0.5, 0.92).dy)
        ..close();
    case PictoShape.ticket:
      var body = Path()
        ..addRRect(RRect.fromRectAndRadius(
            Rect.fromLTRB(
                b.left, b.top + h * 0.22, b.right, b.bottom - h * 0.22),
            Radius.circular(w * 0.08)));
      var notches = Path()
        ..addOval(Rect.fromCircle(center: at(0, 0.5), radius: w * 0.12))
        ..addOval(Rect.fromCircle(center: at(1, 0.5), radius: w * 0.12));
      return Path.combine(PathOperation.difference, body, notches);
    case PictoShape.house:
      return Path()
        ..moveTo(at(0.5, 0.06).dx, at(0.5, 0.06).dy)
        ..lineTo(at(0.96, 0.46).dx, at(0.96, 0.46).dy)
        ..lineTo(at(0.84, 0.46).dx, at(0.84, 0.46).dy)
        ..lineTo(at(0.84, 0.94).dx, at(0.84, 0.94).dy)
        ..lineTo(at(0.16, 0.94).dx, at(0.16, 0.94).dy)
        ..lineTo(at(0.16, 0.46).dx, at(0.16, 0.46).dy)
        ..lineTo(at(0.04, 0.46).dx, at(0.04, 0.46).dy)
        ..close();
  }
}

/// paintPictoRows is a row of icons per category, an icon a unit, so the
/// rows' lengths compare like bars (Isotype).
void paintPictoRows(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var v = chartSizes(e), n = v.length;
  var most = v.fold(0.0, math.max);
  if (most <= 0) return;
  var nameW = e.words.nameRoom(e.data.categories, area.width * 0.3);
  var rowH = area.height / n;
  // At most twenty to a row, and as many in all as a parliament's seats:
  // worked in doubles, as an int past the largest there is stops short and
  // the rows run on without end.
  var per = math.max(1.0, (most / 20).ceilToDouble());
  var all = v.fold(0.0, (a, b) => a + b);
  if (all / per > mostSeats) per = (all / mostSeats).ceilToDouble();
  var size = math.min(rowH * 0.78,
      (area.width - nameW - e.valueSpec.fontSize * 4) / (most / per + 1));
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var y = area.top + rowH * i + (rowH - size) / 2;
    var count = (v[i] / per * p.size).round();
    for (var k = 0; k < count; k++) {
      canvas.drawPath(
          pictoPath(
              e.pictoShape,
              Rect.fromLTWH(
                  area.left + nameW + k * size * 1.05, y, size, size)),
          Paint()..color = itemColour(e, i));
    }
    notePart(ChartPartKind.mark,
        Rect.fromLTWH(area.left + nameW, y, count * size * 1.05, size),
        series: 0, index: i);
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          e.data.categories[i],
          e.words.label(TextAlignSpec.right),
          Rect.fromLTRB(area.left, y, area.left + nameW - 6, y + size));
    }
    if (e.showValues) {
      ChartWords.write(
          canvas,
          e.words.format(v[i]),
          e.words.figure(TextAlignSpec.left),
          Rect.fromLTWH(area.left + nameW + count * size * 1.05 + 4, y,
              e.valueSpec.fontSize * 4, size));
    }
  }
}

/// paintPictoBig is one large icon filled to the first share, as a glass
/// fills.
void paintPictoBig(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var v = chartSizes(e);
  var total = v.fold(0.0, (a, b) => a + b);
  if (total <= 0) return;
  var share = (v.first / total) * (chartShowing(e, reveal));
  // A figure stands in a tall box; every other shape in a square one.
  var h = area.height * 0.96;
  var w = e.pictoShape == PictoShape.person ? h * 0.62 : h;
  var box = Rect.fromLTWH(
      area.left + area.width * 0.12, area.top + (area.height - h) / 2, w, h);
  var shape = pictoPath(e.pictoShape, box);
  canvas.drawPath(shape, Paint()..color = e.words.quiet(0.16));
  canvas.save();
  canvas.clipRect(
      Rect.fromLTRB(box.left, box.bottom - h * share, box.right, box.bottom));
  canvas.drawPath(shape, Paint()..color = itemColour(e, 0));
  canvas.restore();
  notePart(ChartPartKind.mark, box, series: 0, index: 0);
  var text = Rect.fromLTRB(
      box.right + area.width * 0.06, area.top, area.right, area.bottom);
  ChartWords.write(
      canvas,
      "${(share * 100).round()}%",
      e.titleSpec.copyWith(
          align: TextAlignSpec.left,
          verticalAlign: VerticalAlignSpec.bottom,
          fontSize: math.min(text.width / 3, area.height * 0.3),
          weight: 800,
          color: itemColour(e, 0)),
      Rect.fromLTWH(text.left, text.top, text.width, text.height * 0.55));
  if (e.showXLabels) {
    ChartWords.write(
        canvas,
        e.data.categories.first,
        e.words.label(TextAlignSpec.left, e.labelSpec.fontSize * 1.2),
        Rect.fromLTWH(text.left, text.top + text.height * 0.56, text.width,
            text.height * 0.2));
  }
}

// ----------------------------------------------------------------- sankey

/// SankeyFlow is one flow: a category "From > To" (or "From → To"); a
/// category with neither flows out of the series' name.
typedef SankeyFlow = ({String from, String to, double value});

List<SankeyFlow> sankeyFlows(ChartElement e) {
  var source = e.data.series.first.name.trim().isEmpty
      ? "Total"
      : e.data.series.first.name.trim();
  var values = chartSizes(e);
  return [
    for (var (i, c) in e.data.categories.indexed)
      if (values[i] > 0)
        switch (_flowArrow.firstMatch(c)) {
          var m? => (
              from: c.substring(0, m.start).trim(),
              to: c.substring(m.end).trim(),
              value: values[i]
            ),
          null => (from: source, to: c.trim(), value: values[i]),
        },
  ];
}

final _flowArrow = RegExp(r"\s*(?:->|→|>)\s*");

/// _kept is whether a node's name says it is what is left over: a profit,
/// a surplus, savings (a sankey drawn as where the money goes).
final _kept = RegExp(r"profit|surplus|sav(ed|ings?)|left|net\b|kept|reserve",
    caseSensitive: false);

/// _SankeyNodes is a sankey's flows and its nodes worked out from them:
/// each node's name in order of first mention, its column, its size (the
/// more of what flows in and out), and whether nothing flows out of it.
/// Kept by the data, as it is sized by the flows.
class _SankeyNodes {
  final List<SankeyFlow> flows;
  final List<String> names = [];
  final Map<String, int> index = {};
  late final List<int> column;
  late final List<double> size;
  late final List<bool> sink;
  late final int columns;

  _SankeyNodes(this.flows) {
    for (var f in flows) {
      for (var n in [f.from, f.to]) {
        index.putIfAbsent(n, () {
          names.add(n);
          return names.length - 1;
        });
      }
    }
    // Each node's column: one after the furthest that flows into it, a
    // pass at a time until none moves (at most a pass a node, round loops).
    column = List.filled(names.length, 0);
    for (var pass = 0, moved = true; moved && pass < names.length; pass++) {
      moved = false;
      for (var f in flows) {
        var a = index[f.from]!, b = index[f.to]!;
        if (column[b] <= column[a]) {
          column[b] = column[a] + 1;
          moved = true;
        }
      }
    }
    columns = column.fold<int>(0, math.max) + 1;
    var into = List.filled(names.length, 0.0);
    var out = List.filled(names.length, 0.0);
    for (var f in flows) {
      into[index[f.to]!] += f.value;
      out[index[f.from]!] += f.value;
    }
    size = [for (var k = 0; k < names.length; k++) math.max(into[k], out[k])];
    sink = List.filled(names.length, true);
    for (var f in flows) {
      sink[index[f.from]!] = false;
    }
  }

  /// inColumn is the nodes in column [col], in order.
  late final List<List<int>> inColumn = [
    for (var col = 0; col < columns; col++)
      [
        for (var k = 0; k < names.length; k++)
          if (column[k] == col) k
      ]
  ];
}

/// paintSankey is each flow a band from its source to its end, sized by its
/// value; with [money], where the money goes: what comes in one colour,
/// what goes out another, and what is left in the style's accent, rather
/// than a colour each node.
void paintSankey(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    {required bool money}) {
  var nodes =
      keptBy(e.data, "sankey", null, () => _SankeyNodes(sankeyFlows(e)));
  var flows = nodes.flows, names = nodes.names;
  if (flows.isEmpty) return;
  Color pal(int k) =>
      k < e.sliceColors.length ? e.sliceColors[k] : chartPalette[k];
  var accent = dataStyleNamed(e.style)?.accent ?? const Color(0xFFF2B33D);
  bool sink(String n) => nodes.sink[nodes.index[n]!];
  bool kept(String n) => sink(n) && _kept.hasMatch(n);
  // What goes out: the first of the palette after the first that is not
  // near the accent (Editorial's second is its red).
  var out = pal(1);
  for (var k = 1; k < chartPalette.length; k++) {
    var c = pal(k);
    var far = (c.r - accent.r).abs() +
        (c.g - accent.g).abs() +
        (c.b - accent.b).abs();
    if (far > 0.45) {
      out = c;
      break;
    }
  }
  Color moneyOf(String to) => kept(to)
      ? accent
      : sink(to)
          ? out
          : pal(0);
  var columns = nodes.columns;
  var column = {for (var (k, n) in names.indexed) n: nodes.column[k]};
  var size = {for (var (k, n) in names.indexed) n: nodes.size[k]};
  // Labels need room right of every column but the last, and left of that.
  var labelW = e.showXLabels ? area.width * 0.22 : 0.0;
  var nodeW = math.max(6.0, area.width * (money ? 0.04 : 0.025));
  var span = area.width - labelW - nodeW;
  double xOf(int col) =>
      area.left + (columns == 1 ? 0 : span * col / (columns - 1));
  var gap = area.height * 0.04;
  var scale = double.infinity;
  for (var col = 0; col < columns; col++) {
    var inCol = [for (var k in nodes.inColumn[col]) names[k]];
    var total = inCol.fold<double>(0, (t, n) => t + size[n]!);
    if (total > 0) {
      scale = math.min(
          scale, (area.height - gap * math.max(0, inCol.length - 1)) / total);
    }
  }
  if (!scale.isFinite) return;
  var box = <String, Rect>{};
  for (var col = 0; col < columns; col++) {
    var inCol = [for (var k in nodes.inColumn[col]) names[k]];
    var height = inCol.fold<double>(0, (t, n) => t + size[n]! * scale) +
        gap * math.max(0, inCol.length - 1);
    var y = area.top + (area.height - height) / 2;
    for (var n in inCol) {
      box[n] = Rect.fromLTWH(xOf(col), y, nodeW, size[n]! * scale);
      y += size[n]! * scale + gap;
    }
  }
  // The ribbons, each from where the last left its node to where the last
  // arrived at the other, in their order.
  var outAt = {for (var n in names) n: box[n]!.top};
  var inAt = {for (var n in names) n: box[n]!.top};
  for (var (i, f) in flows.indexed) {
    var slice = sliceProgress(e, reveal, i, flows.length);
    var t = f.value * scale;
    var a = box[f.from]!, b = box[f.to]!;
    var y0 = outAt[f.from]!, y1 = inAt[f.to]!;
    outAt[f.from] = y0 + t;
    inAt[f.to] = y1 + t;
    if (slice.gone) continue;
    var x0 = a.right, x1 = x0 + (b.left - x0) * slice.size.clamp(0.0, 1.0);
    var mid = (x0 + b.left) / 2;
    var path = Path()
      ..moveTo(x0, y0)
      ..cubicTo(mid, y0, mid, y1, x1, y1)
      ..lineTo(x1, y1 + t)
      ..cubicTo(mid, y1 + t, mid, y0 + t, x0, y0 + t)
      ..close();
    var colour = money
        ? moneyOf(f.to)
        : itemColour(e, math.max(0, nodes.index[f.to]! - 1));
    canvas.drawPath(path,
        Paint()..color = slice.tint(colour.withValues(alpha: colour.a * 0.55)));
  }
  for (var (i, n) in names.indexed) {
    var colour = money
        ? (column[n] == 0
            ? pal(0)
            : sink(n)
                ? moneyOf(n)
                : e.axisColor)
        : i == 0
            ? e.axisColor
            : itemColour(e, i - 1);
    canvas.drawRect(box[n]!, Paint()..color = colour);
  }
  if (!e.showXLabels) return;
  // Each node's name beside it, a column's names spaced so close nodes do
  // not write over one another, kept inside the chart.
  var lineH = e.labelSpec.fontSize * 2.4;
  for (var col = 0; col < columns; col++) {
    var inCol = [for (var k in nodes.inColumn[col]) names[k]]
      ..sort((a, b) => box[a]!.center.dy.compareTo(box[b]!.center.dy));
    var tops = [for (var n in inCol) box[n]!.center.dy - lineH / 2];
    for (var k = 1; k < tops.length; k++) {
      tops[k] = math.max(tops[k], tops[k - 1] + lineH * 0.8);
    }
    // Pushed past the bottom: back up, each above the next.
    var overflow = tops.isEmpty ? 0.0 : tops.last + lineH - area.bottom;
    if (overflow > 0) {
      for (var k = 0; k < tops.length; k++) {
        tops[k] -= overflow;
      }
    }
    for (var (k, n) in inCol.indexed) {
      var r = box[n]!;
      var words = e.showValues ? "$n  ${e.words.format(size[n]!)}" : n;
      var spec = e.words.label(TextAlignSpec.left);
      if (money && kept(n)) spec = spec.copyWith(color: accent, weight: 800);
      var at = Rect.fromLTWH(
          r.right + 6, math.max(area.top, tops[k]), labelW - 8, lineH);
      // A middle column's names lie over its ribbons: on a plate, to read.
      if (col > 0 && col < columns - 1) {
        var w = math.min(at.width, ChartWords.width(words, spec) + 10);
        var h = spec.fontSize * 1.5;
        _plate(canvas, Rect.fromLTWH(at.left - 4, at.center.dy - h / 2, w, h),
            spec.color);
      }
      ChartWords.write(canvas, words, spec, at);
    }
  }
}

// ---------------------------------------------------------------- treemap

/// treemapRects lays [values] out in [area] squarified: rows of rectangles
/// as near square as they can be, the largest first. In the values' order.
List<Rect> treemapRects(List<double> values, Rect area) {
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

void paintTreemap(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = chartSizes(e);
  var rects = treemapRects(values, area);
  var left = <String>[];
  for (var (i, r) in rects.indexed) {
    if (r.isEmpty) continue;
    var slice = sliceProgress(e, reveal, i, rects.length);
    if (slice.gone) continue;
    var tile = _grown(r.deflate(1.5), slice.size);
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

// --------------------------------------------------------------- timeline

/// paintTimelineLine is events along a line, each at its value (a year, a
/// date as a number), on a stem, above and below in turn.
void paintTimelineLine(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = [
    for (var i = 0; i < e.data.categories.length; i++) e.data.valueAt(0, i),
  ];
  // An undated row is left off the line, as the other ways leave it.
  var rows = [
    for (var i = 0; i < values.length; i++)
      if (!values[i].isNaN) i
  ];
  if (rows.isEmpty) return;
  var (lo, hi) = chartSpan(rows.map((i) => values[i]).reduce(math.min),
      rows.map((i) => values[i]).reduce(math.max));
  var pad = area.width * 0.08;
  // Evenly spaced (ChartDesign.even): the time between written in the gaps.
  var knots = ({for (var i in rows) values[i]}.toList()..sort());
  var knotAt = {for (var (k, v) in knots.indexed) v: k};
  double xOf(double v) {
    if (!e.design.even || knots.length < 2) {
      return area.left + pad + chartAlong(v, lo, hi) * (area.width - pad * 2);
    }
    var i = knotAt[v]!;
    return area.left + pad + (area.width - pad * 2) * i / (knots.length - 1);
  }

  var y = area.center.dy;
  var axis = Paint()
    ..color = e.axisColor
    ..strokeWidth = math.max(2, area.height * 0.012)
    ..strokeCap = StrokeCap.round;
  canvas.drawLine(Offset(area.left, y), Offset(area.right, y), axis);
  var order = [...rows]..sort((a, b) => values[a].compareTo(values[b]));
  var dot = math.max(5.0, area.height * 0.035);
  // Kept inside its box: the stem shortens first, then the words shrink.
  var labelH = e.labelSpec.fontSize * 2.4;
  var figureH = e.valueSpec.fontSize * 1.4;
  // Its dates are what place it: always written.
  var words = (e.showXLabels ? labelH : 0) + figureH;
  var half = area.height / 2 - dot;
  var fit = words <= 0 ? 1.0 : ((half - 4) / words).clamp(0.3, 1.0);
  labelH *= fit;
  figureH *= fit;
  var stem = (half - words * fit).clamp(4.0, area.height * 0.22);
  if (words * fit + stem > half) stem = math.max(0.0, half - words * fit);
  var labelSpec =
      e.words.label(TextAlignSpec.center, e.labelSpec.fontSize * fit);
  var figureSpec =
      e.words.figure(TextAlignSpec.center, e.valueSpec.fontSize * fit);
  var room = (area.width - pad * 2) / math.max(1, rows.length - 1) * 1.8;
  // Dates through the year (from a sheet's "2026-06-15"; decimal_dates
  // .dart) written as dates, a year alone as the year.
  var dated =
      knots.every(inYears) && !knots.every((v) => v == v.roundToDouble());
  String figure(double v) => dated ? writeDate(v) : e.words.format(v);
  if (e.design.even && knots.length > 1) {
    var years = knots.every(isYear);
    var gapSpec = e.words
        .label(TextAlignSpec.center, e.labelSpec.fontSize * 0.75)
        .copyWith(
            italic: true, color: e.labelSpec.color.withValues(alpha: 0.6));
    for (var i = 0; i < knots.length - 1; i++) {
      var a = xOf(knots[i]), b = xOf(knots[i + 1]);
      var d = knots[i + 1] - knots[i];
      var words = dated
          ? gapWords(d)
          : years
              ? yearsWords(d)
              : "+${e.words.format(d)}";
      ChartWords.write(canvas, words, gapSpec,
          Rect.fromLTWH(a, y + 3, b - a, gapSpec.fontSize * 1.4));
    }
  }
  for (var (k, i) in order.indexed) {
    var slice = sliceProgress(e, reveal, k, order.length);
    if (slice.gone) continue;
    var x = xOf(values[i]);
    var up = k.isEven;
    var end = y + (up ? -stem : stem) * slice.size;
    var colour = slice.tint(itemColour(e, i));
    canvas.drawLine(
        Offset(x, y),
        Offset(x, end),
        Paint()
          ..color = colour
          ..strokeWidth = math.max(1.5, dot * 0.35));
    canvas.drawCircle(Offset(x, y), dot, Paint()..color = colour);
    notePart(ChartPartKind.mark,
        Rect.fromCircle(center: Offset(x, y), radius: dot * 1.5),
        series: 0, index: i);
    if (slice.size < 1) continue;
    var top = up ? end - labelH - figureH : end;
    ChartWords.write(canvas, figure(values[i]), figureSpec,
        Rect.fromLTWH(x - room / 2, up ? top : end, room, figureH));
    top = up ? top + figureH : end + figureH;
    if (e.showXLabels) {
      ChartWords.write(canvas, e.data.categories[i], labelSpec,
          Rect.fromLTWH(x - room / 2, top, room, labelH));
    }
  }
}

// ----------------------------------------------------------------- funnel

/// paintFunnel is stages top to bottom, each as wide as its value, sloped
/// joins.
void paintFunnel(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = chartSizes(e);
  var most = values.fold<double>(0, math.max);
  if (most <= 0) return;
  var n = values.length;
  var gap = area.height * 0.015;
  var h = (area.height - gap * (n - 1)) / n;
  var cx = area.center.dx;
  // Each as wide as its value, in true proportion (a floor would misstate
  // it), its words beside it where it is too narrow to hold them.
  double widthOf(int i) => math.max(2.0, area.width * values[i] / most);
  for (var i = 0; i < n; i++) {
    var slice = sliceProgress(e, reveal, i, n);
    if (slice.gone) continue;
    var top = area.top + i * (h + gap);
    var w0 = widthOf(i) * slice.size,
        w1 = (i + 1 < n ? widthOf(i + 1) : widthOf(i) * 0.8) * slice.size;
    var path = Path()
      ..moveTo(cx - w0 / 2, top)
      ..lineTo(cx + w0 / 2, top)
      ..lineTo(cx + w1 / 2, top + h)
      ..lineTo(cx - w1 / 2, top + h)
      ..close();
    var fill = slice.tint(itemColour(e, i));
    canvas.drawPath(path, Paint()..color = fill);
    notePart(ChartPartKind.mark, path.getBounds(), series: 0, index: i);
    var words = [
      if (e.showXLabels) e.data.categories[i],
      if (e.showValues) e.words.format(values[i]),
    ].join("   ");
    // Inside the stage, in an ink that reads on it.
    var spec = e.words.label().copyWith(color: inkOver(fill));
    if (ChartWords.width(words, spec) + 12 <= math.min(w0, w1)) {
      ChartWords.write(
          canvas, words, spec, Rect.fromLTWH(cx - w0 / 2, top, w0, h));
    } else if (words.isNotEmpty && slice.size >= 1) {
      var side = math.max(w0, w1) / 2;
      ChartWords.write(
          canvas,
          words,
          e.words.label(TextAlignSpec.left),
          Rect.fromLTWH(cx + side + 8, top,
              math.max(0.0, area.right - cx - side - 8), h));
    }
  }
}

// ---------------------------------------------------------------- bubbles

/// bubbleCircles packs one circle a value, its area by the value, the
/// largest in the middle and each next as near it as it goes without
/// overlapping: centres and radii in [area], in the values' order. [pack]
/// is bubblePack's of [values], where it has been kept.
List<(Offset, double)> bubbleCircles(List<double> values, Rect area,
    {(List<Offset?>, List<double>)? pack}) {
  var (placed, r) = pack ?? bubblePack(values);
  if (placed.every((c) => c == null)) {
    return [for (var _ in values) (area.center, 0.0)];
  }
  var bounds = bubbleBounds(placed, r);
  var k = math.min(area.width / bounds.width, area.height / bounds.height);
  return [
    for (var i = 0; i < values.length; i++)
      placed[i] == null
          ? (area.center, 0.0)
          : (
              area.center + (placed[i]! - bounds.center) * k,
              r[i] * k,
            ),
  ];
}

void paintBubbles(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = chartSizes(e);
  // Packed once a reading: a pack is sized by the data.
  var circles = bubbleCircles(values, area,
      pack: keptBy(e.data, "bubble pack", null, () => bubblePack(values)));
  for (var (i, (c, r)) in circles.indexed) {
    if (r <= 0) continue;
    var slice = sliceProgress(e, reveal, i, circles.length);
    if (slice.gone) continue;
    canvas.drawCircle(
        c, r * slice.size, Paint()..color = slice.tint(itemColour(e, i)));
    notePart(ChartPartKind.mark, Rect.fromCircle(center: c, radius: r),
        series: 0, index: i);
    if (slice.size < 1) continue;
    var lines = [
      if (e.showXLabels) e.data.categories[i],
      if (e.showValues) e.words.format(values[i]),
    ].join("\n");
    if (lines.isEmpty) continue;
    // Too small for its words, they go beside it on a line: a name broken
    // mid-word reads worse than none. Smaller first, down to six tenths,
    // while they still go inside (the shared label rule).
    var inside = e.words.label();
    var widest = lines
        .split(RegExp(r"\s+"))
        .map((w) => ChartWords.width(w, inside))
        .fold(0.0, math.max);
    var rows = lines.split("\n").length;
    var k = math.min(
        1.0,
        math.min(r * 1.6 / math.max(1, widest),
            r * 1.2 / (rows * inside.fontSize * 1.25)));
    if (k < 0.6) {
      var away = c - area.center;
      var dir =
          away.distance < 1e-6 ? const Offset(1, 0) : away / away.distance;
      var right = dir.dx >= 0;
      var from = c + dir * r;
      var at = c + dir * (r + e.labelSpec.fontSize * 1.2);
      var spec =
          e.words.label(TextAlignSpec.center, e.labelSpec.fontSize * 0.9);
      var words = lines.replaceAll("\n", " ");
      var w = ChartWords.width(words, spec);
      // Kept inside the chart: turned the other way where it would leave.
      if (right && at.dx + w + 6 > area.right) right = false;
      if (!right && at.dx - w - 6 < area.left) right = true;
      _callout(
          canvas,
          e,
          from,
          Offset(
              at.dx,
              at.dy.clamp(
                  area.top + spec.fontSize, area.bottom - spec.fontSize)),
          words,
          spec,
          right: right);
      continue;
    }
    ChartWords.write(
        canvas,
        lines,
        inside.copyWith(
            fontSize: inside.fontSize * k,
            color: inkOver(slice.tint(itemColour(e, i)))),
        Rect.fromCenter(center: c, width: r * 1.6, height: r * 1.2));
  }
}

// ----------------------------------------------------------------- bullet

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

// ------------------------------------------------------------------ slope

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

// -------------------------------------------------------------- share bar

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
          _callout(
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

// --------------------------------------------------------------- lollipop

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
