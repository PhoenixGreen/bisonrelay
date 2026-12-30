import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/outline_points.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';

// chart_pictogram.dart draws a pictogram's ways: a grid of icons filled by
// the shares, a row of icons each, or one big icon filled by the first
// share. _pictoPath is each icon's shape.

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
    // Each share's part is its own icons' places, as a waffle's squares.
    var own = Path();
    for (var j = 0; j < count && k < n; j++, k++) {
      var place = Rect.fromLTWH(
          left + (k % cols) * cell, top + (k ~/ cols) * cell, cell, cell);
      own.addRect(place);
      var slice = sliceProgress(e, reveal, k, n);
      if (slice.gone) continue;
      var box = place.deflate(cell * 0.08);
      canvas.drawPath(_pictoPath(e.pictoShape, chartGrown(box, slice.size)),
          Paint()..color = slice.tint(colour));
    }
    if (count > 0) {
      notePart(ChartPartKind.mark, own.getBounds(),
          series: 0, index: i, path: own);
    }
  }
}

Path _pictoPath(PictoShape shape, Rect b) {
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

/// pictoPathForTest is [_pictoPath]: an icon's outline, held exactly
/// where pixels cannot hold it.
@visibleForTesting
Path pictoPathForTest(PictoShape shape, Rect b) => _pictoPath(shape, b);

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
          _pictoPath(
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
  var shape = _pictoPath(e.pictoShape, box);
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
