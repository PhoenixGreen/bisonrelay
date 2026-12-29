import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/model/tile_maps.dart';
import 'package:bruig/plugin_system/canvas/model/world_map.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';

// chart_cells.dart draws a value a cell, shaded by it: a heatmap (a grid, a
// calendar or stripes) and a tile map (squares, hexagons, circles or the
// drawn map).

Color _shade(Color lo, Color hi, double f) =>
    Color.lerp(lo, hi, f.clamp(0.0, 1.0)) ?? hi;

// ------------------------------------------------------------- heatmap

/// paintHeatmap is a value a cell, shaded from pale to the first series'
/// colour: a grid (a row a category, a column a series), a calendar (a
/// column a week), or stripes about the average.
void paintHeatmap(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  if (way == ChartWay.heatmapStripes) {
    _heatStripes(canvas, area, e, reveal);
    return;
  }
  var shade = _HeatShade.from(e);
  if (shade == null) return;
  if (way == ChartWay.heatmapCalendar) {
    _heatCalendar(canvas, area, e, reveal, shade);
  } else {
    _heatGrid(canvas, area, e, reveal, shade);
  }
}

/// _HeatShade is a heatmap's shading: its values' span, from a pale tint of
/// its ground (or near white) to the first series' colour.
class _HeatShade {
  final Color loC, hiC;
  final double lo, hi;
  _HeatShade(this.loC, this.hiC, this.lo, this.hi);

  static _HeatShade? from(ChartElement e) {
    var d = e.data, n = d.categories.length, k = d.series.length;
    var all = [
      for (var s = 0; s < k; s++)
        for (var i = 0; i < n; i++) chartValue(e, s, i)
    ].where((v) => !v.isNaN).toList();
    if (all.isEmpty) return null;
    var hiC = d.series.first.color;
    var loC = Color.lerp(
        e.ground.a > 0 ? e.ground : const Color(0xFFF4F4F4), hiC, 0.08)!;
    return _HeatShade(loC, hiC, all.reduce(math.min), all.reduce(math.max));
  }

  Color of(double v) =>
      _shade(loC, hiC, hi - lo <= 0 ? 1 : (v - lo) / (hi - lo));
}

/// _heatStripes is a stripe a value, cool below the average and warm above
/// (the warming stripes), the first and last names under them.
void _heatStripes(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var d = e.data, n = d.categories.length;
  var vals = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
  var ok = vals.where((v) => !v.isNaN).toList();
  if (ok.isEmpty) return;
  var mean = ok.reduce((a, b) => a + b) / ok.length;
  var spread = ok.fold(0.0, (m, v) => math.max(m, (v - mean).abs()));
  var labelH = e.showXLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
  var w = area.width / n;
  for (var i = 0; i < n; i++) {
    var v = vals[i];
    if (v.isNaN) continue;
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var f = spread <= 0 ? 0.0 : (v - mean) / spread;
    var c = f >= 0
        ? _shade(const Color(0xFFFBE7DE), const Color(0xFFB2182B), f)
        : _shade(const Color(0xFFDDEBF6), const Color(0xFF2166AC), -f);
    var r = Rect.fromLTWH(
        area.left + w * i, area.top, w + 0.6, (area.height - labelH) * p.size);
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    canvas.drawRect(r, Paint()..color = itemColour(e, i, c));
  }
  if (e.showXLabels) {
    ChartWords.write(
        canvas,
        d.categories.first,
        e.words.label(TextAlignSpec.left),
        Rect.fromLTWH(area.left, area.bottom - labelH, area.width / 2, labelH));
    ChartWords.write(
        canvas,
        d.categories.last,
        e.words.label(TextAlignSpec.right),
        Rect.fromLTWH(
            area.center.dx, area.bottom - labelH, area.width / 2, labelH));
  }
}

/// _heatCalendar is a square a value, a column a week of seven.
void _heatCalendar(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    _HeatShade shade) {
  var n = e.data.categories.length;
  var rows = 7, cols = (n / rows).ceil();
  var cell = math.min(area.width / cols, area.height / rows);
  var gap = math.max(1.0, cell * 0.12);
  var left = area.left + (area.width - cell * cols) / 2;
  for (var i = 0; i < n; i++) {
    var v = chartValue(e, 0, i);
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var r = Rect.fromLTWH(left + (i ~/ rows) * cell,
        area.top + (i % rows) * cell, cell - gap, cell - gap);
    r = Rect.fromCenter(
        center: r.center,
        width: r.width * p.size.clamp(0.0, 1.0),
        height: r.height * p.size.clamp(0.0, 1.0));
    var c = v.isNaN ? e.words.quiet(0.08) : shade.of(v);
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(cell * 0.18)),
        Paint()..color = p.tint(itemColour(e, i, c)));
  }
}

/// _heatGrid is a row a category and a column a series, names and values
/// written where they fit.
void _heatGrid(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    _HeatShade shade) {
  var d = e.data, n = d.categories.length, k = d.series.length;
  var headH = e.showXLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
  var nameW = e.words.nameRoom(d.categories, area.width * 0.3);
  var grid = Rect.fromLTRB(
      area.left + nameW, area.top + headH, area.right, area.bottom);
  var cw = grid.width / k, ch = grid.height / n;
  var gap = math.max(1.0, math.min(cw, ch) * 0.06);
  for (var s = 0; s < k; s++) {
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.series[s].name,
          e.words.label(TextAlignSpec.center),
          Rect.fromLTWH(grid.left + cw * s, area.top, cw, headH));
    }
  }
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.categories[i],
          e.words.label(TextAlignSpec.right),
          Rect.fromLTRB(area.left, grid.top + ch * i, grid.left - 6,
              grid.top + ch * (i + 1)));
    }
    for (var s = 0; s < k; s++) {
      var v = chartValue(e, s, i);
      var r = Rect.fromLTWH(grid.left + cw * s + gap / 2,
          grid.top + ch * i + gap / 2, cw - gap, ch - gap);
      // Each cell grows in from its middle as its row arrives.
      var grown = p.size.clamp(0.0, 1.0);
      r = Rect.fromCenter(
          center: r.center, width: r.width * grown, height: r.height * grown);
      var c = v.isNaN ? e.words.quiet(0.06) : shade.of(v);
      c = p.tint(i < d.categories.length && e.reading.colourAt(i) != null
          ? e.reading.colourAt(i)!
          : c);
      notePart(ChartPartKind.mark, r, series: s, index: i);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              r, Radius.circular(math.min(e.barRadius, ch / 3))),
          Paint()..color = c);
      if (e.showValues &&
          !v.isNaN &&
          p.size > 0.9 &&
          ch > e.valueSpec.fontSize * 1.2) {
        ChartWords.write(canvas, e.words.format(v, s),
            e.words.figure(TextAlignSpec.center).copyWith(color: inkOn(c)), r);
      }
    }
  }
}

// ------------------------------------------------------------ tile map

/// paintTileMap is a tile a place, shaded by its value: squares, hexagons
/// or circles sized by it, laid out as the map they are of (the rest of it
/// faint) or in a grid; or the drawn map of the world's countries.
void paintTileMap(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  if (way == ChartWay.tileMapDrawn) {
    _drawnMap(canvas, area, e, reveal);
    return;
  }
  var d = e.data, n = d.categories.length;
  var (places, map) = _tilePlaces(e, area);
  // On a map, the whole of it; else the places.
  var spread = [...places, ...?map?.$1.values];
  var cols = spread.fold(0, (m, p) => math.max(m, p.$1)) + 1;
  var rows = spread.fold(0, (m, p) => math.max(m, p.$2)) + 1;
  var cell = math.min(
      area.width / (cols + (way == ChartWay.tileMapHex ? 0.5 : 0)),
      area.height / rows);
  var left = area.left + (area.width - cell * cols) / 2,
      top = area.top + (area.height - cell * rows) / 2;
  var vals = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
  var ok = vals.where((v) => !v.isNaN).toList();
  if (ok.isEmpty) return;
  var lo = ok.reduce(math.min), hi = ok.reduce(math.max);
  var hiC = d.series.first.color;
  var loC = Color.lerp(
      e.ground.a > 0 ? e.ground : const Color(0xFFF4F4F4), hiC, 0.1)!;
  // The rest of the map, faint, so its shape reads.
  if (map case (var tiles, _)) {
    var taken = places.toSet();
    for (var t in tiles.values.toSet()) {
      if (taken.contains(t)) continue;
      var x = left +
          t.$1 * cell +
          (way == ChartWay.tileMapHex && t.$2.isOdd ? cell / 2 : 0);
      var r =
          Rect.fromLTWH(x, top + t.$2 * cell, cell, cell).deflate(cell * 0.05);
      canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(cell * 0.12)),
          Paint()..color = Color.lerp(loC, hiC, 0.04)!.withValues(alpha: 0.7));
    }
  }
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var v = vals[i];
    var f = v.isNaN || hi - lo <= 0 ? 0.5 : (v - lo) / (hi - lo);
    var (cx, cy) = places[i];
    var x = left +
        cx * cell +
        (way == ChartWay.tileMapHex && cy.isOdd ? cell / 2 : 0);
    var r = Rect.fromLTWH(x, top + cy * cell, cell, cell).deflate(cell * 0.05);
    var c = p.tint(
        itemColour(e, i, v.isNaN ? e.words.quiet(0.1) : _shade(loC, hiC, f)));
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    _tile(canvas, e, way, i, r, c, f, p.size, hiC, cell);
    var ink = way == ChartWay.tileMapCircles ? e.labelSpec.color : inkOn(c);
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.categories[i],
          e.words
              .label(TextAlignSpec.center,
                  math.min(e.labelSpec.fontSize, cell * 0.3))
              .copyWith(color: ink, weight: 700),
          Rect.fromLTWH(r.left, r.top + r.height * (e.showValues ? 0.12 : 0.25),
              r.width, r.height * 0.45));
    }
    if (e.showValues && !v.isNaN && way != ChartWay.tileMapCircles) {
      ChartWords.write(
          canvas,
          e.words.format(v),
          e.words
              .figure(TextAlignSpec.center,
                  math.min(e.valueSpec.fontSize, cell * 0.24))
              .copyWith(color: ink),
          Rect.fromLTWH(
              r.left, r.top + r.height * 0.52, r.width, r.height * 0.36));
    }
  }
}

/// _tilePlaces is each category's place, column and row: on a map (the US,
/// Europe, the UK) when most are its places, a place it lacks set past its
/// right edge; else in a grid as near the box's shape as goes. The map, or
/// null.
(List<(int, int)>, (Map<String, (int, int)>, List<String>)?) _tilePlaces(
    ChartElement e, Rect area) {
  var d = e.data, n = d.categories.length;
  var codes = [for (var c in d.categories) c.trim().toUpperCase()];
  var map = tileMapOf(codes);
  var places = <(int, int)>[];
  if (map case (var tiles, var named)) {
    var spare = tiles.values.fold(0, (m, p) => math.max(m, p.$1)) + 1;
    for (var c in named) {
      places.add(tiles[c] ?? (spare, 0));
    }
  } else {
    var cols = math.max(
        1, math.sqrt(n * area.width / math.max(1, area.height)).ceil());
    for (var i = 0; i < n; i++) {
      places.add((i % cols, i ~/ cols));
    }
  }
  return (places, map);
}

/// _tile draws category [i]'s tile [r] in [c], [size] of the way in: a
/// hexagon, a circle sized by its share [f] of the span on a pale square,
/// or a rounded square, rounded by its [cell].
void _tile(ui.Canvas canvas, ChartElement e, ChartWay way, int i, Rect r,
    Color c, double f, double size, Color hiC, double cell) {
  if (way == ChartWay.tileMapHex) {
    var path = Path();
    for (var k = 0; k < 6; k++) {
      var a = math.pi / 6 + k * math.pi / 3;
      var q =
          r.center + Offset(math.cos(a), math.sin(a)) * r.width * 0.56 * size;
      k == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = c);
    return;
  }
  if (way == ChartWay.tileMapCircles) {
    canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(cell * 0.12)),
        Paint()..color = e.words.quiet(0.08));
    canvas.drawCircle(
        r.center,
        r.width * 0.48 * math.sqrt(f.clamp(0.05, 1)) * size,
        Paint()..color = itemColour(e, i, hiC));
    return;
  }
  canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: r.center, width: r.width * size, height: r.height * size),
          Radius.circular(math.min(e.barRadius + 2, cell * 0.2))),
      Paint()..color = c);
}

/// _drawnMap is a choropleth: the world's countries (world_map.dart), framed
/// on those the sheet names and shaded by their values, the rest faint.
void _drawnMap(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var d = e.data, n = d.categories.length;
  var found = [for (var c in d.categories) countryFor(c)];
  var view = mapView(found.whereType<WorldCountry>());
  // Longitude narrowed by the cosine of the view's middle latitude: shapes
  // near their true proportions at that latitude.
  var k = math.cos(view.center.dy * math.pi / 180).clamp(0.2, 1.0);
  var w = view.width * k, h = view.height;
  var scale = math.min(area.width / w, area.height / h);
  var left = area.left + (area.width - w * scale) / 2;
  var top = area.top + (area.height - h * scale) / 2;
  Offset at(Offset lonLat) => Offset(left + (lonLat.dx - view.left) * k * scale,
      top + (view.bottom - lonLat.dy) * scale);
  Path pathOf(WorldCountry c) {
    var path = Path();
    for (var ring in c.rings) {
      var p0 = at(ring.first);
      path.moveTo(p0.dx, p0.dy);
      for (var (j, q) in ring.indexed) {
        if (j == 0) continue;
        var p = at(q);
        // Across the 180th meridian: broken, not a line across the world.
        if ((q.dx - ring[j - 1].dx).abs() > 180) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
    }
    return path;
  }

  var vals = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
  var ok = vals.where((v) => !v.isNaN).toList();
  var lo = ok.isEmpty ? 0.0 : ok.reduce(math.min);
  var hi = ok.isEmpty ? 1.0 : ok.reduce(math.max);
  var hiC = d.series.first.color;
  var ground = e.ground.a > 0 ? e.ground : const Color(0xFFF4F4F4);
  var loC = Color.lerp(ground, hiC, 0.12)!;
  var edge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(0.5, scale * 0.04)
    ..color = ground.withValues(alpha: 0.9);
  canvas.save();
  canvas.clipRect(area);
  // The rest of the world in view, faint.
  var named = found.whereType<WorldCountry>().toSet();
  for (var c in worldCountries) {
    if (named.contains(c) || !c.bounds.overlaps(view)) continue;
    var path = pathOf(c);
    canvas.drawPath(path,
        Paint()..color = Color.lerp(ground, hiC, 0.05)!.withValues(alpha: 0.8));
    canvas.drawPath(path, edge);
  }
  for (var i = 0; i < n; i++) {
    var c = found[i];
    if (c == null) continue;
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var v = vals[i];
    var f = v.isNaN || hi - lo <= 0 ? 0.5 : (v - lo) / (hi - lo);
    var fill = p.tint(itemColour(e, i, _shade(loC, hiC, f)));
    var path = pathOf(c);
    canvas.drawPath(
        path,
        Paint()
          ..color = fill.withValues(alpha: fill.a * p.size.clamp(0.0, 1.0)));
    canvas.drawPath(path, edge);
    var box = path.getBounds();
    notePart(ChartPartKind.mark, box, series: 0, index: i);
    // Its words over its main land.
    var land = c.main;
    box = Rect.fromPoints(at(land.topLeft), at(land.bottomRight));
    // Its code or value where it is big enough to hold it.
    if (p.size >= 1 && (e.showXLabels || e.showValues)) {
      var words = [
        if (e.showXLabels) c.a2,
        if (e.showValues && !v.isNaN) e.words.format(v),
      ].join(" ");
      var spec = e.words
          .label(TextAlignSpec.center, e.labelSpec.fontSize * 0.75)
          .copyWith(color: inkOn(fill), weight: 700);
      if (ChartWords.width(words, spec) < box.width * 0.9 &&
          box.height > spec.fontSize * 1.4) {
        ChartWords.write(canvas, words, spec, box);
      }
    }
  }
  canvas.restore();
}
