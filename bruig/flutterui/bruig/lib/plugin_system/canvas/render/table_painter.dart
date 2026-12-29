import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_highlight.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart'
    show keptBy;
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';

// table_painter.dart draws a TableElement. Columns are sized by contents,
// capped so one long cell cannot squeeze the others to nothing, or by the
// table's own shares. What depends only on the table and its size (its
// layout, which rules reach which cells, merged runs, heat ranges) is kept
// with the element by keptBy, so a frame after the first only draws.

/// maxDrawnCells is the most cells a table draws: more than a page shows
/// legibly, and few enough to draw within a frame. Rows past it keep their
/// room but are left undrawn, and the table's panel says so.
const maxDrawnCells = 5000;

/// _minWrittenRow is the least height a row's cells are written in: below
/// it no letter or mark can be made out, so only its colours are drawn.
const _minWrittenRow = 2.0;

/// tableRowsDrawn is how many of [e]'s rows are drawn: all of them, or the
/// whole rows [maxDrawnCells] holds, the header among them.
int tableRowsDrawn(TableElement e) => _cellsOf(e).shown;

/// paintTable draws [e] filling [rect]. [images] supplies cell pictures;
/// without it (or while loading) such cells get the missing-picture mark,
/// never their asset id as text. [band] is a stretch of rows or columns
/// to draw alone (a row arriving, a card): only the cells it crosses are
/// drawn, and the caller clips to it.
void paintTable(ui.Canvas canvas, Rect rect, TableElement e,
    {CanvasImageSource? images, Rect? band}) {
  if (rect.width <= 4 || rect.height <= 4 || e.rows.isEmpty) {
    if (e.rows.isEmpty) _placeholder(canvas, rect, e);
    return;
  }
  var cols = _cellsOf(e).cols;
  if (cols == 0) return;
  if (e.cards && cols > 1) {
    _paintCards(canvas, rect, e, cols, images, band);
    return;
  }

  var t = _Frame(canvas, rect, e, images, band);
  canvas.save();
  canvas.clipRRect(RRect.fromRectAndRadius(rect, t.radius));
  _paintFills(t);
  _paintBands(t);
  _paintCells(t);
  _paintGrid(t);
  canvas.restore();
  _paintOutline(t);
}

/// _Frame is one plain table drawn once: what the parts of [paintTable]
/// share. [e] is the table as given, for its fills, bands and outline;
/// [drawn] is it at the size its words fit (see _textFit), for its cells
/// and grid. [r0] to [r1] and [c0] to [c1] are the rows and columns drawn:
/// all of them, or those a band crosses.
class _Frame {
  final ui.Canvas canvas;
  final Rect rect;
  final TableElement e;
  final CanvasImageSource? images;
  final Rect? band;

  /// near is [band] and its neighbours: a clip's edge on a part of a pixel
  /// lets a part of what lies just past it show.
  final Rect? near;
  final _TableCells cells;
  final _Laid laid;
  final _Edges at;
  final int r0, r1, c0, c1;

  factory _Frame(ui.Canvas canvas, Rect rect, TableElement e,
      CanvasImageSource? images, Rect? band) {
    var cells = _cellsOf(e);
    var at = _edgesOf(e, rect);
    var near = band?.inflate(1);
    var (r0, r1) = near == null
        ? (0, cells.shown)
        : _crossed(at.tops, near.top, near.bottom);
    var (c0, c1) = near == null
        ? (0, cells.cols)
        : _crossed(at.lefts, near.left, near.right);
    return _Frame._(canvas, rect, e, images, band, near, cells,
        _laidOut(e, rect.size), at, r0, r1, c0, c1);
  }

  _Frame._(this.canvas, this.rect, this.e, this.images, this.band, this.near,
      this.cells, this.laid, this.at, this.r0, this.r1, this.c0, this.c1);

  TableElement get drawn => laid.drawn;
  Radius get radius => Radius.circular(e.cornerRadius);

  /// cell is where cell [r], [c] is drawn.
  Rect cell(int r, int c) =>
      Rect.fromLTWH(at.lefts[c], at.tops[r], laid.widths[c], laid.heights[r]);
}

/// _paintFills draws the cells' fill, each drawn row's (the header's, or
/// a stripe) and the header column's, before the grid and words land on
/// them. A fill is shaded across the whole table, so a fade runs once, not
/// per row; it counts as a fill and leaves the paint opaque, as a paint's
/// alpha multiplies its shader (PaintSpec.into).
void _paintFills(_Frame t) {
  var (canvas, rect, e) = (t.canvas, t.rect, t.e);
  var cellPaint = PaintSpec(e.cellFill, gradient: e.cellFade);
  var headerPaint = PaintSpec(e.headerFill, gradient: e.headerFade);
  var header = headerPaint.shaderFor(rect);
  if (cellPaint.shows) {
    canvas.drawRect(rect, cellPaint.into(Paint(), rect));
  }
  for (var r = t.r0; r < t.r1; r++) {
    var across =
        Rect.fromLTWH(rect.left, t.at.tops[r], rect.width, t.laid.heights[r]);
    if (e.isHeaderRow(r)) {
      if (e.headerFill.a > 0 || header != null) {
        canvas.drawRect(across, headerPaint.into(Paint(), rect));
      }
    } else if (e.zebra &&
        e.zebraFill.a > 0 &&
        (e.headerRow ? r - 1 : r).isOdd) {
      _paintStripe(canvas, t.cells, r, across, t.at.lefts, e.zebraFill);
    }
  }
  var widths = t.laid.widths;
  if (e.headerColumn && headerPaint.shows && widths.isNotEmpty) {
    var top = rect.top + (e.headerRow ? t.laid.heights.first : 0);
    canvas.drawRect(
        Rect.fromLTRB(rect.left, top, rect.left + widths.first, rect.bottom),
        headerPaint.into(Paint(), rect));
  }
}

/// _paintBands draws each rule with no word to look for as one box round
/// all it picks out: a row is a band across, a column a band down, both
/// the crossing cell. A band's box reaches past its cells by its inset and
/// border, so one drawn alone draws those it comes near.
void _paintBands(_Frame t) {
  var band = t.band;
  for (var (rule, box) in t.at.bands) {
    if (band != null &&
        !band.overlaps(box.inflate(200 + rule.look.borderWidth))) {
      continue;
    }
    _paintStyleBox(t.canvas, box, rule.look);
  }
}

/// _paintCells draws each drawn cell, a heading across the table
/// (TableElement.groupRows) as one.
void _paintCells(_Frame t) {
  for (var r = t.r0; r < t.r1; r++) {
    if (t.cells.groupRow(r)) {
      _paintGroupRow(t, r);
      continue;
    }
    for (var c = t.c0; c < t.c1; c++) {
      _paintCell(t, r, c);
    }
  }
}

/// _paintGroupRow draws row [r], a heading across the table: a fainter
/// header fill, its first cell's words in bold.
void _paintGroupRow(_Frame t, int r) {
  var e = t.drawn;
  var across =
      Rect.fromLTWH(t.rect.left, t.at.tops[r], t.rect.width, t.laid.heights[r]);
  t.canvas.drawRect(across,
      Paint()..color = e.headerFill.withValues(alpha: e.headerFill.a * 0.55));
  if (t.laid.heights[r] < _minWrittenRow) return;
  var spec = e.headerSpec.copyWith(align: TextAlignSpec.left, weight: 700);
  var box = _padded(across, e);
  paintTextInBox(t.canvas, _seen(e.cell(r, 0), spec, box.size), spec, box,
      clip: true);
}

/// _paintCell draws cell [r], [c] by the first of its ways that draws it:
/// merged with the rows below, then (after a heat column's shade) only its
/// colours in a row too thin to write in, drawn as its column's kind, as a
/// picture, and last as words.
void _paintCell(_Frame t, int r, int c) {
  var e = t.drawn;
  var cell = t.cell(r, c);
  var isHeader = e.isHeaderCell(r, c);
  var spec = isHeader ? e.headerSpec : e.cellSpec;
  var kind =
      isHeader ? TableCellKind.words : e.columnKinds[c] ?? TableCellKind.words;
  if (kind == TableCellKind.merge) {
    _paintMerged(t, r, c, spec);
    return;
  }
  if (kind == TableCellKind.heat) {
    spec = _paintHeat(t.canvas, e, t.cells, r, c, cell, spec);
  }
  if (t.laid.heights[r] < _minWrittenRow) {
    _paintSheetLook(t.canvas, e, r, c, cell, spec);
    return;
  }
  if (paintCellKind(t.canvas, kind, e.cell(r, c), spec, _padded(cell, e), e)) {
    return;
  }
  if (_paintPicture(t, r, c, cell)) return;
  _paintWords(t, r, c, cell, spec);
}

/// _paintMerged draws the run of one value cell [r], [c] is in as one tall
/// cell, middled, over the rows it spans and hiding what was drawn across
/// them. A run is drawn with its first row, or with the band's first where
/// it began above the band.
void _paintMerged(_Frame t, int r, int c, TextSpec spec) {
  var e = t.drawn;
  var start = t.cells.runStart(r, c);
  if (start != r && r != t.r0) return;
  var run = t.cells.runLength(start, c);
  var x = t.at.lefts[c], w = t.laid.widths[c], top = t.at.tops[start];
  var tall = t.laid.heights.skip(start).take(run).fold(0.0, (a, b) => a + b);
  if (run > 1 && e.cellFill.a > 0) {
    t.canvas
        .drawRect(Rect.fromLTWH(x, top, w, tall), Paint()..color = e.cellFill);
  }
  if (tall < _minWrittenRow) return;
  var merged = spec.copyWith(verticalAlign: VerticalAlignSpec.middle);
  var box = _padded(Rect.fromLTWH(x, top, w, tall), e);
  paintTextInBox(
      t.canvas, _seen(e.cell(start, c), merged, box.size), merged, box,
      clip: true);
}

/// _paintPicture draws the picture cell [r], [c] names, returning whether
/// it names one: centred inside the padding, so a column of badges lines up
/// whatever their shapes. One not arrived, or never to, is marked, so a
/// missing picture can be told from an empty cell.
bool _paintPicture(_Frame t, int r, int c, Rect cell) {
  var e = t.drawn;
  var asset = TableElement.pictureIn(e.cell(r, c));
  if (asset == null) return false;
  var padded = _padded(cell, e);
  var scale = e.pictureScale.clamp(0.05, 1.0);
  var box = Rect.fromCenter(
      center: padded.center,
      width: padded.width * scale,
      height: padded.height * scale);
  var images = t.images;
  if (images == null || !paintCellPicture(t.canvas, images, asset, box)) {
    _paintMissingPicture(t.canvas, box, e);
  }
  return true;
}

/// _paintWords writes cell [r], [c] in [spec] as its rules and its sheet's
/// colour rules make it: inside its padding and a rule's own (without it a
/// side alignment hits the edge); a hidden header (TableElement
/// .hiddenHeaders) keeps its background, rules and width, and only its
/// words are left out. The chips go under the words, each word rule's in
/// its own look, so "D L W" with a rule per letter gets three colours; the
/// words are then a bar a line where kept back, a letter a slot on a fixed
/// pitch, styled runs where rules name words, or plain.
void _paintWords(_Frame t, int r, int c, Rect cell, TextSpec spec) {
  var (canvas, e) = (t.canvas, t.drawn);
  var look = t.cells.lookAt(t.laid, r, c);
  var style = look.style;
  if (style != null) spec = style.on(spec, wholeCell: true);
  spec = _paintSheetLook(canvas, e, r, c, cell, spec);
  var textBox = _padded(cell, e, style?.textPad ?? 0);
  if (!e.shows(r, c)) return;

  var text = _seen(e.cell(r, c), spec, textBox.size);
  var slots = _slotsIn(
      text, spec, textBox, style?.letterWidth ?? 0, style?.letterSpacing ?? 0);
  _paintChips(canvas, look, text, spec, textBox, cell, slots);
  if (style?.redact ?? false) {
    _paintRedacted(canvas, text, spec, textBox);
  } else if (slots != null) {
    _paintSlots(canvas, look, text, spec, slots);
  } else if (!_paintRuns(canvas, look, text, spec, textBox)) {
    // The spec's own vertical alignment (middle is its default, not forced).
    paintTextInBox(canvas, text, spec, textBox, clip: true);
  }
}

/// _paintGrid draws the lines between the drawn cells, each in pieces
/// where a merged cell or a heading across the table crosses it. A line
/// drawn on an edge reaches past it by half its width, so one drawn alone
/// draws those it comes near.
void _paintGrid(_Frame t) {
  var e = t.drawn;
  if (e.grid == TableGrid.none || e.gridWidth <= 0) return;
  var (canvas, cells) = (t.canvas, t.cells);
  var (lefts, tops) = (t.at.lefts, t.at.tops);
  var (widths, heights) = (t.laid.widths, t.laid.heights);
  var paint = Paint()
    ..color = e.gridColor
    ..strokeWidth = e.gridWidth;
  var reach = t.near?.inflate(e.gridWidth);
  if (e.grid.drawsHorizontal) {
    var (g0, g1) = reach == null
        ? (0, cells.shown)
        : _crossed(tops, reach.top, reach.bottom);
    for (var r = math.max(0, g0 - 1); r < math.min(g1, cells.shown - 1); r++) {
      var ry = tops[r + 1];
      for (var c = t.c0; c < t.c1; c++) {
        if (!cells.continues(r + 1, c)) {
          canvas.drawLine(
              Offset(lefts[c], ry), Offset(lefts[c] + widths[c], ry), paint);
        }
      }
    }
  }
  if (e.grid.drawsVertical) {
    var (g0, g1) = reach == null
        ? (0, cells.cols)
        : _crossed(lefts, reach.left, reach.right);
    for (var c = math.max(0, g0 - 1); c < math.min(g1, cells.cols - 1); c++) {
      var rx = lefts[c + 1];
      for (var r = t.r0; r < t.r1; r++) {
        if (!cells.groupRow(r)) {
          canvas.drawLine(
              Offset(rx, tops[r]), Offset(rx, tops[r] + heights[r]), paint);
        }
      }
    }
  }
}

/// _paintOutline draws the rule round the table (TableElement.showOutline)
/// in the grid's colour and width, outside the clip.
void _paintOutline(_Frame t) {
  var e = t.e;
  if (!e.grid.drawsOuter || !e.showOutline || e.gridWidth <= 0) return;
  t.canvas.drawRRect(
      RRect.fromRectAndRadius(t.rect.deflate(e.gridWidth / 2), t.radius),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = e.gridWidth
        ..color = e.gridColor);
}

/// _paintStripe draws drawn row [r]'s stripe across [across], all but its
/// merged cells: a merged cell is one cell, its rows' stripes not drawn
/// through it, as the grid is not.
void _paintStripe(ui.Canvas canvas, _TableCells cells, int r, Rect across,
    List<double> lefts, Color fill) {
  var paint = Paint()..color = fill;
  if (!cells.merges) {
    canvas.drawRect(across, paint);
    return;
  }
  // Each run of unmerged columns as one piece, from the table's edge.
  double? from = across.left;
  for (var c = 0; c <= cells.cols; c++) {
    var merged = c < cells.cols && cells.merged(r, c);
    var end = c == cells.cols ? across.right : lefts[c];
    if ((merged || c == cells.cols) && from != null && end > from) {
      canvas.drawRect(
          Rect.fromLTRB(from, across.top, end, across.bottom), paint);
    }
    if (merged) {
      from = null;
    } else if (from == null && c < cells.cols) {
      from = lefts[c];
    }
  }
}

/// _paintHeat shades cell [r], [c] of a heat column by its number's place
/// among the column's, returning [spec] in an ink that reads on the shade;
/// a cell with no number is left alone.
TextSpec _paintHeat(ui.Canvas canvas, TableElement e, _TableCells cells, int r,
    int c, Rect cell, TextSpec spec) {
  var v = tableNumber(e.cell(r, c));
  var (lo, hi) = cells.ranges[c]!;
  if (v == null || hi < lo) return spec;
  var f = hi - lo <= 0 ? 0.5 : (v - lo) / (hi - lo);
  var high = cells.style?.palette.first ?? tableHeat;
  var low = Color.lerp(
      e.cellFill.a > 0 ? e.cellFill : const Color(0xFFFFFFFF), high, 0.07)!;
  var fill = Color.lerp(low, high, f.clamp(0.0, 1.0))!;
  canvas.drawRect(cell, Paint()..color = fill);
  return spec.copyWith(color: inkOn(fill));
}

/// _paintSheetLook draws what cell [r], [c]'s sheet colour rules make of it
/// (Data element) in [cell]: a colour behind, a bar under the words. It is
/// [spec] made dark where light words would not read on the colour.
TextSpec _paintSheetLook(
    ui.Canvas canvas, TableElement e, int r, int c, Rect cell, TextSpec spec) {
  var sl = e.sheetLookAt(r, c);
  if (sl == null) return spec;
  if (sl.fill case var fill?) {
    canvas.drawRect(cell, Paint()..color = fill.withValues(alpha: 0.85));
    // Light words on a light colour can't be read: dark ones there.
    if (inkOn(fill) == darkInk && inkOn(spec.color) == darkInk) {
      spec = spec.copyWith(color: darkInk);
    }
  }
  if (sl.bar case var bar? when bar > 0) {
    var inner = cell.deflate(math.min(cell.width, cell.height) * 0.14);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(
                inner.left, inner.top, inner.width * bar, inner.height),
            Radius.circular(inner.height * 0.2)),
        Paint()..color = sl.barColour.withValues(alpha: 0.55));
  }
  return spec;
}

/// _crossed is the pieces (rows or columns) a stretch from [from] to [to]
/// crosses, as first and one past the last, of those whose edges are
/// [edges] (each piece's start, then the last one's end).
(int, int) _crossed(List<double> edges, double from, double to) {
  var n = edges.length - 1;
  // The first piece ending past [from], and the first starting at [to] or on.
  int firstWhere(bool Function(int i) past) {
    var lo = 0, hi = n;
    while (lo < hi) {
      var mid = (lo + hi) ~/ 2;
      if (past(mid)) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  var first = firstWhere((i) => edges[i + 1] > from);
  var end = firstWhere((i) => edges[i] >= to);
  return (first, math.max(first, end));
}

/// _seen is [text] cut to what a box of [room] could ever show in [spec],
/// with four boxes' worth to spare, so words that overflow their cell are
/// drawn as they would be whole: no letter is narrower than a fifth of the
/// type's size, nor a line shorter than half of it. A cell of millions of
/// letters takes minutes to lay out whole.
String _seen(String text, TextSpec spec, Size room) {
  var size = math.max(spec.fontSize, 1.0);
  var most =
      4 * (room.width / (size * 0.2) + 1) * (room.height / (size * 0.5) + 1);
  if (text.length <= most) return text;
  var end = most.ceil();
  // Not between the halves of a letter outside the basic plane.
  if (end > 0 && (text.codeUnitAt(end - 1) & 0xFC00) == 0xD800) end--;
  return text.substring(0, end);
}

/// _tableCardLayout is where a table drawn as cards (TableElement.cards) puts
/// its columns: [inner] is the table lowered to leave room for the raised
/// card and its ribbon, [from] each column's place in it and [to] its
/// card's. Gaps come out of the cards' widths, so a click finds the same
/// cell as in the plain table. The first column (row names) has no card.
({Rect inner, List<Rect> from, List<Rect> to}) _tableCardLayout(
    TableElement e, Rect rect, int cols, TableElement inner) {
  var gap = math.max(4.0, rect.width * 0.025);
  var top = _tableCardRoom(e, rect, cols);
  var lift = top.lift;
  var innerRect =
      Rect.fromLTRB(rect.left, rect.top + top.room, rect.right, rect.bottom);
  var widths = _columnWidths(inner, innerRect);
  var from = <Rect>[], to = <Rect>[];
  var x = innerRect.left;
  for (var c = 0; c < cols; c++) {
    var r = Rect.fromLTWH(x, innerRect.top, widths[c], innerRect.height);
    from.add(r);
    to.add(c == 0
        ? r
        : Rect.fromLTRB(r.left + gap / 2, r.top - (c == e.picked ? lift : 0),
            r.right - (c < cols - 1 ? gap / 2 : 0), r.bottom));
    x += widths[c];
  }
  return (inner: innerRect, from: from, to: to);
}

/// _tableCardRoom is the room a card table leaves over itself: the picked
/// card's [lift] and half its ribbon. Nothing when drawn plain.
({double room, double lift}) _tableCardRoom(
    TableElement e, Rect rect, int cols) {
  var picked = e.picked;
  if (!e.cards || cols < 2 || picked == null || picked >= cols) {
    return (room: 0, lift: 0);
  }
  var lift = math.min(rect.height * 0.04, 10.0);
  var ribbonH = e.ribbon.trim().isNotEmpty ? e.headerSpec.fontSize * 1.5 : 0.0;
  return (room: lift + ribbonH / 2, lift: lift);
}

/// _paintCards draws [e] as cards: each column's own cells, cut to its card
/// and moved to it; then each card's edge, the picked one raised in the
/// accent under its ribbon. With a [band], only the cards it crosses, and
/// of each only the rows it crosses.
void _paintCards(ui.Canvas canvas, Rect rect, TableElement e, int cols,
    CanvasImageSource? images, Rect? band) {
  // Kept with the table, so what is kept with the plain table it is drawn
  // as is kept too.
  var inner = keptBy(
      e,
      "tableCardInner",
      null,
      () => e.copyWith(
          cards: false,
          cornerRadius: 0,
          showOutline: false,
          grid:
              e.grid.drawsHorizontal ? TableGrid.horizontal : TableGrid.none));
  var at = keptBy(
      e, "tableCards", rect, () => _tableCardLayout(e, rect, cols, inner));
  var round = Radius.circular(math.max(e.cornerRadius, 6));
  var accent = _cellsOf(e).style?.accent ?? highlightColour;
  var edge = e.edgeColour;
  var ribbonH = e.headerSpec.fontSize * 1.5;
  for (var c = 0; c < cols; c++) {
    var card = at.to[c];
    // The ribbon sits across the card's top edge, half above it.
    if (band != null && !band.overlaps(card.inflate(ribbonH))) continue;
    var raised = card.top < at.from[c].top;
    var shift = card.top - at.from[c].top;
    canvas.save();
    if (c == 0) {
      canvas.clipRect(card);
    } else {
      canvas.clipRRect(RRect.fromRectAndRadius(card, round));
    }
    // Raised, its rows move up; the cells' fill covers the gap at its foot.
    if (c > 0 && e.cellFill.a > 0) {
      canvas.drawRect(card, Paint()..color = e.cellFill);
    }
    canvas.translate(0, shift);
    paintTable(canvas, at.inner, inner,
        images: images,
        band: (band == null ? card : card.intersect(band))
            .shift(Offset(0, -shift)));
    canvas.restore();
    if (c == 0) continue;
    canvas.drawRRect(
        RRect.fromRectAndRadius(card.deflate(raised ? 1 : 0.5), round),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = raised ? 2 : 1
          ..color = raised ? accent : edge);
    if (raised) _paintRibbon(canvas, card, e, accent);
  }
}

/// _paintRibbon draws [e]'s ribbon, if it has words, across the top edge
/// of the raised [card], half above it, in [accent]: on one line, the band
/// as wide as its words up to the card's width, the words smaller where
/// even that is too narrow.
void _paintRibbon(ui.Canvas canvas, Rect card, TableElement e, Color accent) {
  if (e.ribbon.trim().isEmpty) return;
  var h = e.headerSpec.fontSize * 1.5;
  var words = e.ribbon.trim().toUpperCase();
  var size = e.headerSpec.fontSize * 0.7;
  var spec = e.headerSpec.copyWith(
      fontSize: size,
      weight: 800,
      letterSpacing: 0.8,
      align: TextAlignSpec.center,
      verticalAlign: VerticalAlignSpec.middle,
      color: inkOn(accent));
  var w = layoutText(words, spec, maxWidth: double.infinity).width;
  var room = card.width - 4;
  if (w + h > room) {
    // Too narrow for any words (a gallery's thumbnail): the band alone.
    var fit = w <= 0 ? 0.0 : (room - h) / w;
    spec = spec.copyWith(fontSize: math.max(0.0, size * fit));
    w = math.max(0.0, room - h);
  }
  var strip = Rect.fromCenter(
      center: Offset(card.center.dx, card.top), width: w + h, height: h);
  canvas.drawRRect(RRect.fromRectAndRadius(strip, Radius.circular(h / 2)),
      Paint()..color = accent);
  if (spec.fontSize >= 4) {
    paintTextInBox(canvas, words, spec, strip.inflate(2), clip: true);
  }
}

/// paintCellPicture draws the picture [asset] fitted in [box], a vector
/// first (sharp at any export scale, and no bitmap to hold), and returns
/// whether it had one. The table's cells and the Data Studio's sheet both
/// show a picture cell's badge so, rather than its name.
bool paintCellPicture(
    ui.Canvas canvas, CanvasImageSource images, String asset, Rect box) {
  var vector = images.resolveVector(asset);
  if (vector != null) {
    _paintCellVector(canvas, vector, box);
    return true;
  }
  var image = images.resolve(asset, const BackgroundRemoval());
  if (image == null) return false;
  _paintCellImage(canvas, image, box);
  return true;
}

/// _paintRedacted draws [text] as [spec] would lay it out in [box], but as a
/// solid bar over each line in the text's colour, so a short answer gets a
/// short bar and the alignment still shows.
void _paintRedacted(ui.Canvas canvas, String text, TextSpec spec, Rect box) {
  if (text.trim().isEmpty || box.width <= 0) return;
  // Shared with the paragraph cache: not this function's to dispose.
  var painter = layoutText(text, spec, maxWidth: box.width, fillWidth: true);
  var offset = textOffsetIn(box, painter, spec);
  var paint = Paint()..color = spec.color;
  canvas.save();
  canvas.clipRect(box);
  for (var line in painter.computeLineMetrics()) {
    if (line.width <= 0) continue;
    var height = line.ascent + line.descent;
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(offset.dx + line.left,
                offset.dy + line.baseline - line.ascent, line.width, height),
            Radius.circular(height * 0.12)),
        paint);
  }
  canvas.restore();
}

/// _paintCellImage draws a picture contained in a cell, not cropped: a badge
/// with its sides cut off is not a badge.
void _paintCellImage(ui.Canvas canvas, ui.Image image, Rect box) {
  if (box.width <= 0 || box.height <= 0) return;
  var size = Size(image.width.toDouble(), image.height.toDouble());
  if (size.isEmpty) return;

  var scale = math.min(box.width / size.width, box.height / size.height);
  var drawn = Rect.fromCenter(
      center: box.center,
      width: size.width * scale,
      height: size.height * scale);
  canvas.drawImageRect(image, Offset.zero & size, drawn,
      Paint()..filterQuality = FilterQuality.high);
}

/// _paintMissingPicture is the mark left where a picture has not arrived: a
/// rounded frame crossed corner to corner, in the grid colour.
void _paintMissingPicture(ui.Canvas canvas, Rect box, TableElement e) {
  var side = math.min(box.width, box.height) * 0.7;
  if (side < 6) return;
  var frame = Rect.fromCenter(center: box.center, width: side, height: side);
  var paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1, side * 0.06)
    ..color = e.gridColor;

  canvas.drawRRect(
      RRect.fromRectAndRadius(frame, Radius.circular(side * 0.12)), paint);
  canvas.drawLine(frame.topLeft, frame.bottomRight, paint);
}

/// _paintCellVector draws a vector inside a cell, contained, not cropped.
void _paintCellVector(ui.Canvas canvas, CanvasVector vector, Rect box) {
  if (box.width <= 0 || box.height <= 0 || vector.size.isEmpty) return;
  var scale =
      math.min(box.width / vector.size.width, box.height / vector.size.height);
  var drawn = Size(vector.size.width * scale, vector.size.height * scale);

  canvas.save();
  canvas.translate(
      box.center.dx - drawn.width / 2, box.center.dy - drawn.height / 2);
  canvas.scale(scale);
  canvas.drawPicture(vector.picture);
  canvas.restore();
}

/// _paintChips draws the boxes for every rule naming a word in this cell,
/// each in its own style, at every occurrence: from the glyph boxes
/// (textRunBox), or the slots on a fixed pitch.
void _paintChips(ui.Canvas canvas, TableCellLook look, String text,
    TextSpec spec, Rect textBox, Rect cell, List<Rect>? slots) {
  for (var (rule, runs) in look.words) {
    if (!rule.look.paintsBox) continue;

    for (var (from, to) in runs) {
      var box = !rule.look.hug
          ? cell
          // On a fixed pitch the box is the slots themselves.
          : (slots != null
              ? _slotSpan(slots, from, to)
              : (textRunBox(text, spec, textBox, from, to) ??
                  _wordsIn(text, spec, textBox)));
      if (box == null) continue;
      _paintStyleBox(canvas, box, rule.look, hug: rule.look.hug);
    }
  }
}

/// _slotsIn is one rectangle per character when a rule asked for a fixed
/// pitch ([width] > 0), else null. Slots line up the boxes round letters of
/// different widths.
List<Rect>? _slotsIn(
    String text, TextSpec spec, Rect box, double width, double gap) {
  if (width <= 0 || text.isEmpty) return null;

  var pitch = width + gap;
  var total = text.length * width + (text.length - 1) * gap;
  // As tall as the letters, not the row; min height makes a chip taller.
  var height = math.min(
      box.height, layoutText(text, spec, maxWidth: double.infinity).height);
  var at = _alignedIn(box, total, height, spec);
  return [
    for (var i = 0; i < text.length; i++)
      Rect.fromLTWH(at.left + pitch * i, at.top, width, height),
  ];
}

/// _slotSpan is the slots a run covers, taken together.
Rect? _slotSpan(List<Rect> slots, int from, int to) {
  if (from < 0 || to > slots.length || to <= from) return null;
  var out = slots[from];
  for (var i = from + 1; i < to; i++) {
    out = out.expandToInclude(slots[i]);
  }
  return out;
}

/// _paintSlots draws each character centred in its slot, moved by its
/// rule's nudge. The nudge moves the letter, not the box, so slots stay in
/// line.
void _paintSlots(ui.Canvas canvas, TableCellLook look, String text,
    TextSpec spec, List<Rect> slots) {
  var centred = spec.copyWith(
      align: TextAlignSpec.center,
      verticalAlign: VerticalAlignSpec.middle,
      letterSpacing: 0);

  for (var i = 0; i < text.length && i < slots.length; i++) {
    if (text[i].trim().isEmpty) continue;
    var rule = look.ruleAt(i);
    var nudge =
        rule == null ? Offset.zero : Offset(rule.look.nudgeX, rule.look.nudgeY);
    paintTextInBox(
        canvas,
        text[i],
        look.typeAt(i)?.on(centred, wholeCell: false) ?? centred,
        nudge == Offset.zero ? slots[i] : slots[i].shift(nudge));
  }
}

/// _paintRuns writes a cell whose rules name some of its words as one
/// paragraph of styled runs, so the line still aligns as a whole,
/// returning whether any word is styled apart from the rest.
bool _paintRuns(ui.Canvas canvas, TableCellLook look, String text,
    TextSpec spec, Rect box) {
  if (text.isEmpty || look.words.isEmpty) return false;
  var styles = [
    for (var i = 0; i < text.length; i++) look.typeAt(i),
  ];
  if (styles.every((s) => s == null)) return false;

  var runs = <(String, TextSpec)>[];
  var from = 0;
  for (var i = 1; i <= text.length; i++) {
    if (i < text.length && identical(styles[i], styles[from])) continue;
    runs.add((
      text.substring(from, i),
      styles[from]?.on(spec, wholeCell: false) ?? spec
    ));
    from = i;
  }
  paintRunsInBox(canvas, runs, spec, box, clip: true);
  return true;
}

/// _wordsIn is the box the words occupy in their cell, which a chip hugs.
Rect _wordsIn(String text, TextSpec spec, Rect box) {
  if (text.trim().isEmpty) return box;
  var painter = layoutText(text, spec, maxWidth: box.width);
  return _alignedIn(box, math.min(box.width, painter.width),
      math.min(box.height, painter.height), spec);
}

/// _alignedIn is a box [width] by [height] placed in [box] as [spec] places
/// its words.
Rect _alignedIn(Rect box, double width, double height, TextSpec spec) {
  var left = switch (spec.align) {
    TextAlignSpec.center => box.center.dx - width / 2,
    TextAlignSpec.right => box.right - width,
    _ => box.left,
  };
  var top = switch (spec.verticalAlign) {
    VerticalAlignSpec.top => box.top,
    VerticalAlignSpec.bottom => box.bottom - height,
    VerticalAlignSpec.middle => box.center.dy - height / 2,
  };
  return Rect.fromLTWH(left, top, width, height);
}

/// _paintStyleBox draws [style]'s fill and border round [cell]: a chip
/// hugging words where [hug], else a band inside the cells it covers.
void _paintStyleBox(ui.Canvas canvas, Rect cell, TableCellStyle style,
    {bool hug = false}) {
  // The one inset is padding outward round a chip, inward inside a band.
  var box = hug
      ? cell.inflate(style.inset.clamp(0.0, 200.0))
      : cell.inflate(-style.inset.clamp(-200.0, cell.shortestSide / 2));

  // A minimum size, so chips round letters of different widths match.
  if (hug && (style.minWidth > 0 || style.minHeight > 0)) {
    box = Rect.fromCenter(
      center: box.center,
      width: math.max(box.width, style.minWidth),
      height: math.max(box.height, style.minHeight),
    );
  }
  if (box.width <= 0 || box.height <= 0) return;

  if (style.background.a > 0) {
    canvas.drawRRect(
        RRect.fromRectAndRadius(box, Radius.circular(style.radius)),
        Paint()..color = style.background);
  }
  if (style.borderColor.a <= 0 || style.borderWidth <= 0) return;

  var paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = style.borderWidth
    ..color = style.borderColor;

  // All four sides is a rounded rectangle; anything else straight lines, as
  // a rounded corner belongs to two sides.
  if (style.allSides) {
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            box.deflate(style.borderWidth / 2), Radius.circular(style.radius)),
        paint);
    return;
  }

  var inner = box.deflate(style.borderWidth / 2);
  if (style.sides[0]) {
    canvas.drawLine(inner.topLeft, inner.topRight, paint);
  }
  if (style.sides[1]) {
    canvas.drawLine(inner.topRight, inner.bottomRight, paint);
  }
  if (style.sides[2]) {
    canvas.drawLine(inner.bottomLeft, inner.bottomRight, paint);
  }
  if (style.sides[3]) {
    canvas.drawLine(inner.topLeft, inner.bottomLeft, paint);
  }
}

/// _placeholder is what a table with no rows draws: its outline and a
/// line saying so.
void _placeholder(ui.Canvas canvas, Rect rect, TableElement e) {
  canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(e.cornerRadius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = e.gridColor);
  paintTextInBox(
      canvas,
      "No table data yet",
      e.cellSpec.copyWith(
          align: TextAlignSpec.center, verticalAlign: VerticalAlignSpec.middle),
      rect,
      clip: true);
}

/// tableTextFit is how much smaller [e]'s words are drawn in [rect] so
/// each fits its cell (see _textFit): 1 where they fit as they are.
@visibleForTesting
double tableTextFit(TableElement e, Rect rect) =>
    e.rows.isEmpty ? 1 : _laidOut(e, rect.size).fit;

/// _textFit is how much smaller [e]'s words must be for each cell's lines to
/// fit its row and its longest word its column: 1 where they do, never below
/// a quarter. Drawn cells and pictures are left out; a heading across the
/// table has the whole width. Only the rows drawn are asked.
double _textFit(TableElement e, _TableCells cells, List<double> widths,
    List<double> heights) {
  const least = 0.25;
  var k = 1.0;
  for (var r = 0; r < cells.shown && r < heights.length && k > least; r++) {
    var group = cells.groupRow(r);
    for (var c = 0; c < widths.length; c++) {
      var text = e.cell(r, c).trim();
      if (text.isEmpty || TableElement.pictureIn(text) != null) continue;
      var isHeader = e.isHeaderCell(r, c);
      var kind = isHeader ? null : e.columnKinds[c];
      if (kind != null && kind != TableCellKind.heat) continue;
      var spec = isHeader || group ? e.headerSpec : e.cellSpec;
      // The room round the words shrinks with them, so it counts with them:
      // a 33-wide column with 31 of padding leaves nothing for a "4".
      var lines = "\n".allMatches(text).length + 1;
      var tall = heights[r];
      // A line's letters, not its leading: one line needs about its size.
      var needH = spec.fontSize * (1 + (lines - 1) * spec.lineHeight) +
          e.topPad +
          e.bottomPad;
      if (tall > 0 && needH > tall) k = math.min(k, tall / needH);
      var wide = group ? widths.fold(0.0, (a, b) => a + b) : widths[c];
      // A word is laid out only as far as can ever be seen: beyond four
      // times its room, it shrinks the table no further (see [least]).
      var room = Size(wide, 0);
      var word = 0.0;
      for (var w in text.split(_space)) {
        if (w.isEmpty) continue;
        word = math.max(
            word,
            layoutText(_seen(w, spec, room), spec, maxWidth: double.infinity)
                .width);
      }
      word += e.leftPad + e.rightPad;
      if (wide > 0 && word > wide) k = math.min(k, wide / word);
      if (group) break;
    }
  }
  return k.clamp(least, 1.0);
}

final _space = RegExp(r"\s+");

/// _Laid is a table laid out at one size: where its columns and rows fall,
/// how much smaller its words are drawn to fit (see _textFit), the table as
/// it is drawn at that, and what the rules make of each drawn cell, row by
/// row, worked out the first time the cell is drawn.
typedef _Laid = ({
  List<double> widths,
  List<double> heights,
  double fit,
  TableElement drawn,
  List<TableCellLook?> looks,
});

/// _laidOut is [e] laid out at [size], kept with it until either changes.
_Laid _laidOut(TableElement e, Size size) => keptBy(e, "tableLaid", size, () {
      var cells = _cellsOf(e);
      var rect = Offset.zero & size;
      var widths = _columnWidths(e, rect);
      var heights = _rowHeights(e, rect);
      var fit = _textFit(e, cells, widths, heights);
      var drawn = fit < 1
          ? (e.scaledBy(fit) as TableElement)
              .copyWith(gridWidth: e.gridWidth, cornerRadius: e.cornerRadius)
          : e;
      return (
        widths: widths,
        heights: heights,
        fit: fit,
        drawn: drawn,
        looks: List<TableCellLook?>.filled(cells.shown * cells.cols, null),
      );
    });

/// _Edges are where a table's columns and drawn rows start, and its last
/// one ends, drawn in a box at one place, and its rules' bands there: kept
/// with the table, as the bands walk every drawn cell.
typedef _Edges = ({
  List<double> lefts,
  List<double> tops,
  List<(TableRule, Rect)> bands,
});

/// _edgesOf is [e]'s edges drawn in [rect].
_Edges _edgesOf(TableElement e, Rect rect) => keptBy(e, "tableEdges", rect, () {
      var laid = _laidOut(e, rect.size);
      var cells = _cellsOf(e);
      // Added up from the box's corner, one piece at a time, as each
      // piece's edge has always been found, so it falls on the same pixel.
      List<double> edges(double from, List<double> sizes, int n) {
        var out = [from];
        for (var i = 0; i < n; i++) {
          out.add(out.last + sizes[i]);
        }
        return out;
      }

      var lefts = edges(rect.left, laid.widths, cells.cols);
      var tops = edges(rect.top, laid.heights, cells.shown);
      return (
        lefts: lefts,
        tops: tops,
        bands: [
          for (var (i, rule) in e.rules.indexed)
            if (!rule.off && rule.banded && rule.look.paintsBox)
              for (var box in _bandsFor(cells, i, lefts, tops)) (rule, box),
        ],
      );
    });

/// tableColumnWidths is where a table's columns fall. Public so the stage's
/// parts, the Table tab's design view and an arrival a column at a time
/// share this calculation rather than drift from it.
List<double> tableColumnWidths(TableElement e, Rect rect) =>
    _columnWidths(e, rect);

/// _columnWidths sizes the columns to their contents, or to the element's
/// fractions when it has any. Measured, it is kept with the table at that
/// width: measuring lays out every drawn cell.
List<double> _columnWidths(TableElement e, Rect rect) {
  var cells = _cellsOf(e);
  var cols = cells.cols;
  if (e.columnWidths.length == cols) {
    var total = e.columnWidths.fold<double>(0, (t, v) => t + v);
    if (total > 0) {
      return [for (var w in e.columnWidths) rect.width * w / total];
    }
  }

  return keptBy(e, "tableColumns", rect.width, () {
    // Measured against a third of the table, so one long cell wraps.
    var cap = rect.width / 3;
    var natural = List.filled(cols, 0.0);
    for (var r = 0; r < cells.shown; r++) {
      for (var c = 0; c < cols; c++) {
        // A hidden header is not measured, or a badge column is as wide as
        // the unseen word.
        if (!e.shows(r, c)) continue;
        var text = e.cell(r, c);
        if (text.isEmpty) continue;
        // In the type it is drawn in: a bold names column is wider.
        var spec = e.isHeaderCell(r, c) ? e.headerSpec : e.cellSpec;
        var w = layoutText(_seen(text, spec, Size(cap, rect.height)), spec,
                maxWidth: cap)
            .width;
        natural[c] = math.max(natural[c], w + e.leftPad + e.rightPad);
      }
    }

    var sum = natural.fold<double>(0, (t, v) => t + v);
    return sum <= 0
        ? List.filled(cols, rect.width / cols)
        : [for (var w in natural) rect.width * w / sum];
  });
}

/// _padded is [cell] less [e]'s padding on each side and [extra] more,
/// never thinner than a pixel.
Rect _padded(Rect cell, TableElement e, [double extra = 0]) {
  var left = e.leftPad + extra, right = e.rightPad + extra;
  var top = e.topPad + extra, bottom = e.bottomPad + extra;
  return Rect.fromLTWH(
      cell.left + left,
      cell.top + top,
      math.max(1, cell.width - left - right),
      math.max(1, cell.height - top - bottom));
}

/// tableRowHeights is where a table's rows fall, for the stage's parts, the
/// Table tab's design view and an arrival a row at a time.
List<double> tableRowHeights(TableElement e, Rect rect) {
  // As cards, the rows lie lower by the room over them, given to the first
  // row so a click on it still finds it.
  var room = _tableCardRoom(e, rect, _cellsOf(e).cols).room;
  if (room <= 0) return _rowHeights(e, rect);
  var inner =
      Rect.fromLTRB(rect.left, rect.top + room, rect.right, rect.bottom);
  var h = _rowHeights(e, inner);
  return h.isEmpty ? h : [h.first + room, ...h.skip(1)];
}

/// _rowHeights splits the height evenly, giving the header its extra share.
List<double> _rowHeights(TableElement e, Rect rect) {
  var n = e.rows.length;
  var headerShare = e.headerRow ? e.headerHeightRatio : 1.0;
  var units = (n - (e.headerRow ? 1 : 0)) + headerShare;
  var unit = rect.height / (units <= 0 ? 1 : units);
  return [
    for (var r = 0; r < n; r++) e.isHeaderRow(r) ? unit * headerShare : unit,
  ];
}

/// _bandsFor is the rectangles rule [i] covers drawn as a band: from the
/// first column it reaches to the last, down each run of drawn rows it
/// reaches, the columns' edges [lefts] and the rows' [tops].
List<Rect> _bandsFor(
    _TableCells cells, int i, List<double> lefts, List<double> tops) {
  var columns = cells.ruleColumns[i];
  if (columns == null || columns.isEmpty) return const [];
  var fromX = lefts[columns.first], toX = lefts[columns.last + 1];

  var out = <Rect>[];
  double? fromY;
  for (var r = 0; r <= cells.shown; r++) {
    if (r < cells.shown && cells.reachesRow(i, r)) {
      fromY ??= tops[r];
    } else if (fromY != null) {
      out.add(Rect.fromLTRB(fromX, fromY, toX, tops[r]));
      fromY = null;
    }
  }
  return out;
}

/// _cellsOf is what [e] draws where, worked out once and kept with it.
_TableCells _cellsOf(TableElement e) =>
    keptBy(e, "tableCells", null, () => _TableCells(e));

/// _TableCells is which cells a table draws and how, whatever its size:
/// its columns, the rows drawn, its group rows and merged runs, its heat
/// columns' ranges, and which cells each rule reaches.
class _TableCells {
  final int cols;

  /// shown is how many rows are drawn (see [maxDrawnCells]).
  final int shown;

  /// _group is, row by row, whether a drawn row is a heading across the
  /// table: only its first cell filled. Empty without group rows.
  final List<bool> _group;

  /// _starts are, for each column drawn as "merge", the row where each
  /// drawn row's run of one value begins: the row itself where it begins
  /// one.
  final Map<int, List<int>> _starts;

  /// ranges are, for each column drawn as "heat", the least and most of its
  /// numbers below the header.
  final Map<int, (double, double)> ranges;

  /// ruleColumns are, rule by rule, the columns it reaches, in order; null
  /// for a rule switched off.
  final List<List<int>?> ruleColumns;

  /// _columnRules are, column by column, the rules reaching it in written
  /// order, so a later one draws over an earlier.
  final List<List<int>> _columnRules;

  /// _ruleRows are, rule by rule, the drawn rows it reaches (1) or not (0),
  /// or null where it reaches every row.
  final List<Uint8List?> _ruleRows;

  /// style is the data style the table was last given
  /// (TableElement.dataStyle), or null for none.
  final DataStyle? style;

  factory _TableCells(TableElement e) {
    var cols = e.columnCount;
    var shown = cols == 0
        ? e.rows.length
        : math.min(e.rows.length, math.max(1, maxDrawnCells ~/ cols));
    var group = !e.groupRows ? const <bool>[] : _groupRowsOf(e, cols, shown);
    bool groupRow(int r) => group.isNotEmpty && group[r];

    var starts = <int, List<int>>{};
    var ranges = <int, (double, double)>{};
    for (var MapEntry(key: c, value: kind) in e.columnKinds.entries) {
      if (c < 0 || c >= cols) continue;
      if (kind == TableCellKind.merge) {
        starts[c] = _runStarts(e, c, shown, groupRow);
      } else if (kind == TableCellKind.heat) {
        ranges[c] = _heatRange(e, c, shown, groupRow);
      }
    }

    var ruleColumns = [
      for (var rule in e.rules) rule.off ? null : rule.columnsOf(e, cols)
    ];
    var columnRules = List.generate(cols, (_) => <int>[]);
    for (var (i, columns) in ruleColumns.indexed) {
      for (var c in columns ?? const <int>[]) {
        columnRules[c].add(i);
      }
    }
    var ruleRows = [
      for (var (i, rule) in e.rules.indexed)
        ruleColumns[i]?.isEmpty ?? true ? null : _rowsReached(e, rule, shown),
    ];
    return _TableCells._(cols, shown, group, starts, ranges, ruleColumns,
        columnRules, ruleRows, dataStyleNamed(e.dataStyle));
  }

  /// _groupRowsOf is, for each of [e]'s first [shown] rows, whether it is a
  /// heading across the table: not the header, its first cell alone filled.
  static List<bool> _groupRowsOf(TableElement e, int cols, int shown) => [
        for (var r = 0; r < shown; r++)
          !e.isHeaderRow(r) &&
              e.cell(r, 0).trim().isNotEmpty &&
              !Iterable.generate(cols - 1, (c) => c + 1)
                  .any((c) => e.cell(r, c).trim().isNotEmpty),
      ];

  /// _runStarts is, for each of [e]'s first [shown] rows, where the run of
  /// one value in column [c] it is in begins: a run continues while a row
  /// says what the one above it does, never from the header or across a
  /// heading.
  static List<int> _runStarts(
      TableElement e, int c, int shown, bool Function(int r) groupRow) {
    var at = List.filled(shown, 0);
    for (var r = 0; r < shown; r++) {
      var v = e.cell(r, c).trim();
      var continues = r > 0 &&
          !e.isHeaderRow(r - 1) &&
          !groupRow(r) &&
          !groupRow(r - 1) &&
          v.isNotEmpty &&
          v == e.cell(r - 1, c).trim();
      at[r] = continues ? at[r - 1] : r;
    }
    return at;
  }

  /// _heatRange is the least and most of column [c]'s numbers in [e]'s
  /// first [shown] rows, the header and headings left out.
  static (double, double) _heatRange(
      TableElement e, int c, int shown, bool Function(int r) groupRow) {
    var lo = double.infinity, hi = double.negativeInfinity;
    for (var r = e.headerRow ? 1 : 0; r < shown; r++) {
      if (groupRow(r)) continue;
      var v = tableNumber(e.cell(r, c));
      if (v == null) continue;
      lo = math.min(lo, v);
      hi = math.max(hi, v);
    }
    return (lo, hi);
  }

  /// _rowsReached is, for each of [e]'s first [shown] rows, whether [rule]
  /// reaches it (1) or not (0); null where it reaches every row.
  static Uint8List? _rowsReached(TableElement e, TableRule rule, int shown) =>
      rule.rows.trim().isEmpty && !rule.readsRows
          ? null
          : Uint8List.fromList(
              [for (var r = 0; r < shown; r++) rule.reachesRow(e, r) ? 1 : 0]);

  _TableCells._(this.cols, this.shown, this._group, this._starts, this.ranges,
      this.ruleColumns, this._columnRules, this._ruleRows, this.style);

  /// groupRow is whether drawn row [r] is a heading across the table.
  bool groupRow(int r) => _group.isNotEmpty && _group[r];

  /// runStart is the row where the merged run row [r] is in begins: [r]
  /// itself where it begins one, or where column [c] merges nothing.
  int runStart(int r, int c) => _starts[c]?[r] ?? r;

  /// continues is whether cell [r], [c] continues a merged run from above.
  bool continues(int r, int c) => runStart(r, c) != r;

  /// merges is whether any column is drawn as "merge".
  bool get merges => _starts.isNotEmpty;

  /// merged is whether cell [r], [c] is in a run of more than one row.
  bool merged(int r, int c) =>
      continues(r, c) || (r + 1 < shown && continues(r + 1, c));

  /// runLength is how many drawn rows the run begun at [r] spans.
  int runLength(int r, int c) {
    var n = 1;
    while (r + n < shown && continues(r + n, c)) {
      n++;
    }
    return n;
  }

  /// reachesRow is whether rule [i] reaches drawn row [r].
  bool reachesRow(int i, int r) {
    var rows = _ruleRows[i];
    return rows == null || rows[r] == 1;
  }

  /// lookAt is what the rules of [laid]'s table make of cell [r], [c]: the
  /// rules reaching it asked once, kept for the frames after.
  TableCellLook lookAt(_Laid laid, int r, int c) =>
      laid.looks[r * cols + c] ??= laid.drawn.lookAmong(r, c, [
        for (var i in _columnRules[c])
          if (reachesRow(i, r)) laid.drawn.rules[i]
      ]);
}

/// paintCellKind draws [text] in [box] as its column's kind says
/// (TableElement.columnKinds), returning whether it did: a cell that can't
/// be read that way, or a kind drawn with its table rather than its cell
/// (words, merge, heat), is written as words instead. Public for the design
/// tests, which draw one kind of cell on its own.
@visibleForTesting
bool paintCellKind(ui.Canvas canvas, TableCellKind kind, String text,
    TextSpec spec, Rect box, TableElement e) {
  var style =
      keptBy(e, "tableStyle", e.dataStyle, () => dataStyleNamed(e.dataStyle));
  var t = text.trim();
  return switch (kind) {
    TableCellKind.words || TableCellKind.merge || TableCellKind.heat => false,
    TableCellKind.spark => _paintSpark(canvas, t, spec, box, style),
    TableCellKind.ticks => _paintTicks(canvas, t, spec, box, style),
    TableCellKind.harvey => _paintHarvey(canvas, t, spec, box),
    TableCellKind.change => _paintChange(canvas, t, spec, box, style),
  };
}

/// _quiet is [ink] faint: a cross, a dash, no change.
Color _quiet(Color ink) => ink.withValues(alpha: ink.a * 0.32);

/// _paintSpark draws a list cell's numbers ("3, 5, 4, 8") as a small line
/// ending on a dot in the accent.
bool _paintSpark(
    ui.Canvas canvas, String t, TextSpec spec, Rect box, DataStyle? style) {
  var ink = spec.color;
  var nums = [
    for (var part in tableListParts(t))
      if (tableNumber(part) case var v?) v
  ];
  if (nums.length < 2) return false;
  var lo = nums.reduce(math.min), hi = nums.reduce(math.max);
  var line = Rect.fromCenter(
      center: box.center,
      width: box.width,
      height: math.min(box.height, spec.fontSize * 1.6));
  var pts = [
    for (var i = 0; i < nums.length; i++)
      Offset(
          line.left + line.width * i / (nums.length - 1),
          line.bottom -
              (hi - lo <= 0 ? 0.5 : (nums[i] - lo) / (hi - lo)) * line.height)
  ];
  var path = Path()..moveTo(pts.first.dx, pts.first.dy);
  for (var q in pts.skip(1)) {
    path.lineTo(q.dx, q.dy);
  }
  canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, spec.fontSize * 0.09)
        ..strokeJoin = StrokeJoin.round
        ..color = ink.withValues(alpha: ink.a * 0.75));
  canvas.drawCircle(pts.last, math.max(2, spec.fontSize * 0.16),
      Paint()..color = style?.accent ?? ink);
  return true;
}

/// _paintTicks draws yes as a tick in the accent and no as a faint cross;
/// an empty cell or a dash, a faint dash.
bool _paintTicks(
    ui.Canvas canvas, String t, TextSpec spec, Rect box, DataStyle? style) {
  var ink = spec.color;
  if (t.isEmpty || t == "-" || t == "—") {
    paintTextInBox(canvas, "—",
        spec.copyWith(align: TextAlignSpec.center, color: _quiet(ink)), box,
        clip: true);
    return true;
  }
  var yes = tableYesNo(t);
  if (yes == null) return false;
  var s = math.min(box.height, spec.fontSize * 1.1) * 0.5;
  var c = box.center;
  var paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1.6, s * 0.28)
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = yes ? style?.accent ?? ink : _quiet(ink);
  canvas.drawPath(
      yes
          ? (Path()
            ..moveTo(c.dx - s * 0.8, c.dy)
            ..lineTo(c.dx - s * 0.2, c.dy + s * 0.6)
            ..lineTo(c.dx + s * 0.9, c.dy - s * 0.7))
          : (Path()
            ..moveTo(c.dx - s * 0.6, c.dy - s * 0.6)
            ..lineTo(c.dx + s * 0.6, c.dy + s * 0.6)
            ..moveTo(c.dx + s * 0.6, c.dy - s * 0.6)
            ..lineTo(c.dx - s * 0.6, c.dy + s * 0.6)),
      paint);
  return true;
}

/// _paintHarvey draws a share as a part-filled circle: whole steps out of
/// 4 (a Harvey ball), a fraction of 1, or a percentage.
bool _paintHarvey(ui.Canvas canvas, String t, TextSpec spec, Rect box) {
  var ink = spec.color;
  var v = tableNumber(t);
  if (v == null) return false;
  var f = t.contains("%") || v > 4
      ? v / 100
      : v == v.roundToDouble()
          ? v / 4
          : v;
  f = f.clamp(0.0, 1.0);
  var r = math.min(box.height, spec.fontSize * 1.2) * 0.5;
  var c = box.center;
  canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, r * 0.14)
        ..color = ink);
  if (f > 0) {
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2,
        math.pi * 2 * f, true, Paint()..color = ink);
  }
  return true;
}

/// _paintChange writes a change as an arrow and its size, a rise and a
/// fall in their colours, no change as a faint dash.
bool _paintChange(
    ui.Canvas canvas, String t, TextSpec spec, Rect box, DataStyle? style) {
  var v = tableNumber(t);
  if (v == null) return false;
  var up = v > 0, down = v < 0;
  var colour = up
      ? (style?.rise ?? tableRise)
      : down
          ? (style?.fall ?? tableFall)
          : _quiet(spec.color);
  var size = v.abs();
  var said =
      size == size.roundToDouble() ? size.toStringAsFixed(0) : size.toString();
  paintTextInBox(
      canvas,
      up
          ? "▲ $said"
          : down
              ? "▼ $said"
              : "–",
      spec.copyWith(color: colour, weight: 700),
      box,
      clip: true);
  return true;
}
