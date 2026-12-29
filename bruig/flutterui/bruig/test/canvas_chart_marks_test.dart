import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/animation.dart' show Curves;
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/camera_aim.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_morph.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';

import 'canvas_chart_pictures_test.dart' show everyWay, plainChart, wayName;

// canvas_chart_marks_test.dart is what a chart's marks say held to what its
// data, key and notes say: an empty cell leaves the other values drawn,
// the key's colours and press targets are the marks', a note stays on its
// mark, and a way draws what its panel offers. A waffle's hundred squares
// are shared out by the largest remainders.

const _rect = Rect.fromLTWH(0, 0, 400, 260);

/// _noMarksYet is the ways that note no marks on their plain sample.
const _noMarksYet = {
  "radialBarArcs",
  "radarFilled",
  "gaugeArc",
  "pictogramIcons",
  "sankeyFlows",
  "sankeyMoney"
};

Future<ByteData> _shot(ChartElement e, {double reveal = 1}) async {
  var rec = ui.PictureRecorder();
  paintChart(ui.Canvas(rec), _rect, e, reveal: reveal);
  var picture = rec.endRecording();
  var image = await picture.toImage(_rect.width.round(), _rect.height.round());
  picture.dispose();
  var b = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  image.dispose();
  return b;
}

int _inked(ByteData b) {
  var n = 0;
  for (var i = 3; i < b.lengthInBytes; i += 4) {
    if (b.getUint8(i) > 0) n++;
  }
  return n;
}

/// _rgb is the colour at [p], without its alpha.
int _rgb(ByteData b, Offset p) {
  var i = (p.dy.floor() * _rect.width.round() + p.dx.floor()) * 4;
  return b.getUint8(i) << 16 | b.getUint8(i + 1) << 8 | b.getUint8(i + 2);
}

int _rgbOf(Color c) => c.toARGB32() & 0xFFFFFF;

/// _parts is where [e] draws its parts, as the Charts tab finds them.
List<ChartPart> _parts(ChartElement e) => chartPartsOf(e, _rect);

/// _Unreadable is values that throw when read: a paint that fails part way.
class _Unreadable extends ListBase<double> {
  @override
  final int length;
  _Unreadable(this.length);
  @override
  set length(int _) => throw UnsupportedError("fixed");
  @override
  double operator [](int i) => throw const _Unread();
  @override
  void operator []=(int i, double v) => throw UnsupportedError("fixed");
}

class _Unread implements Exception {
  const _Unread();
}

List<ChartPart> _marks(ChartElement e) => [
      for (var p in _parts(e))
        if (p.kind == ChartPartKind.mark) p
    ];

/// _marksOnly is [e] with nothing written: only its marks ink.
ChartElement _marksOnly(ChartElement e) => e.copyWith(
    title: "",
    showValues: false,
    showXLabels: false,
    showYLabels: false,
    showLegend: false);

/// _gapped is [e] with the middle cell of each series empty, or [missing].
ChartElement _gapped(ChartElement e, {double missing = missingValue}) =>
    e.copyWith(
        data: e.data.copyWith(series: [
      for (var s in e.data.series)
        s.copyWith(values: [
          for (var (i, v) in s.values.indexed)
            i == s.values.length ~/ 2 ? missing : v
        ])
    ]));

/// _differing is how many pixels [a] and [b] differ in.
int _differing(ByteData a, ByteData b) {
  var n = 0;
  for (var i = 0; i < a.lengthInBytes; i += 4) {
    if (a.getUint32(i) != b.getUint32(i)) n++;
  }
  return n;
}

ChartElement _parse(ChartType t, String tsv, {ChartWay? way}) =>
    plainChart(t, way).copyWith(data: ChartData.parse(tsv));

const _a = Color(0xFFD03030), _b = Color(0xFF30A040), _c = Color(0xFF3050D0);

void main() {
  // An empty cell is a share of nothing: the others are drawn as they
  // would be without it. Ink is counted; where a broken scale still inks
  // as much (each item drawn its full length), the picture is held to the
  // one with a zero in that cell, but for a cap or two.
  test("an empty cell leaves the other values drawn", () async {
    var wrong = <String>[];
    for (var t in const [
      ChartType.pie,
      ChartType.donut,
      ChartType.radar,
      ChartType.radialBar,
      ChartType.gauge,
      ChartType.funnel,
      ChartType.bullet,
      ChartType.lollipop,
      ChartType.shareBar,
      ChartType.treemap,
      ChartType.bubbles,
      ChartType.slope,
      ChartType.timeline,
    ]) {
      var e = _marksOnly(plainChart(t, null));
      var whole = _inked(await _shot(e));
      try {
        var gapped = _inked(await _shot(_gapped(e)));
        if (gapped < whole * 0.4) wrong.add("${t.name}: $gapped of $whole");
        if (t == ChartType.radialBar ||
            t == ChartType.bullet ||
            t == ChartType.lollipop) {
          var zero = await _shot(_gapped(e, missing: 0));
          var apart = _differing(await _shot(_gapped(e)), zero);
          if (apart > whole * 0.02) {
            wrong.add("${t.name}: $apart pixels from a zero there");
          }
        }
      } catch (err) {
        wrong.add("${t.name}: throws");
      }
    }
    expect(wrong, isEmpty);
  });

  // The Charts tab, a morph and a camera's aim each collect parts round one
  // paint; a paint that throws must not leave every later paint collecting.
  test("a paint that throws leaves no one collecting parts", () {
    var plain = plainChart(ChartType.pie, null);
    var bad = plain.copyWith(
        data: plain.data.copyWith(series: [
      plain.data.series.first.copyWith(values: _Unreadable(3))
    ]));
    ui.Canvas canvas() => ui.Canvas(ui.PictureRecorder());
    expect(() => paintMorph(canvas(), _rect, bad, bad, _rect, 0.5),
        throwsA(isA<_Unread>()));
    expect(gatheringParts, isFalse, reason: "a morph");
    expect(() => chartAimRect(bad, "item:Staked", 0, const CanvasDocument()),
        throwsA(isA<_Unread>()));
    expect(gatheringParts, isFalse, reason: "a camera's aim");
    var noted = bad.copyWith(showLegend: false, notes: const [
      ChartNote(kind: ChartNoteKind.label, who: "Staked", text: "Most")
    ]);
    expect(() => chartPartsOf(noted, _rect), throwsA(isA<_Unread>()));
    expect(gatheringParts, isFalse, reason: "a chart with notes on its marks");
    // And the next paint gathers its own parts alone.
    expect(chartPartsOf(plain, _rect), isNotEmpty);
    expect(gatheringParts, isFalse);
  });

  // A title whose live words wrap differently from its raw text moves the
  // key; where it can be pressed must move with it.
  test("the key's press targets are where it is drawn under live words", () {
    var e = plainChart(ChartType.line, null).copyWith(
        title: List.filled(12, "{count}").join(" "),
        showLegend: true,
        legend: const ChartLegend(placement: LegendPlacement.top));
    // With its live words, and with plain words wrapped as they read.
    for (var title in [e.title, List.filled(12, "3").join(" ")]) {
      var c = e.copyWith(title: title);
      var drawn =
          _parts(c).firstWhere((p) => p.kind == ChartPartKind.legend).rect;
      var targets = chartLegendRects(c, _rect);
      expect(targets, isNotEmpty);
      expect(targets.first.$2.top, closeTo(drawn.top, 0.5), reason: title);
    }
  });

  // Slice colours for fewer categories than it has: the rest fall back,
  // and the key and the marks must fall back alike.
  test("a two-series bullet's key swatches are its marks' colours", () async {
    var e = _parse(ChartType.bullet,
            "Cat\tNow\tTarget\nStaked\t62\t50\nMixed\t67\t60\nHeld\t40\t45")
        .copyWith(sliceColors: const [_a], showLegend: true);
    e = e.copyWith(
        data: e.data.copyWith(series: [
      e.data.series[0].copyWith(color: _b),
      e.data.series[1].copyWith(color: _c),
    ]));
    var key = legendEntriesForTest(e, 1);
    var shot = await _shot(e);
    for (var m in _marks(e)) {
      expect(_rgb(shot, m.rect.center), _rgbOf(key[m.index].colour),
          reason: "item ${m.index}");
    }
  });

  // A design device or a received chart may set the gap past its range:
  // the bars are drawn as at the widest gap, never inside out.
  test("a bar gap past its range draws as the widest gap", () async {
    for (var (t, w) in everyWay()) {
      if (!const {
        ChartType.bar,
        ChartType.horizontalBar,
        ChartType.candlestick,
        ChartType.diverging,
        ChartType.waterfall,
        ChartType.pyramid,
      }.contains(t)) {
        continue;
      }
      var e = plainChart(t, w);
      expect(e.copyWith(barGap: 5).barShare, closeTo(0.1, 1e-9));
      var widest = await _shot(e.copyWith(barGap: 0.9));
      expect(_differing(await _shot(e.copyWith(barGap: 5)), widest), 0,
          reason: wayName(t, w));
    }
  });

  test("with the key on, a way's key lists only colours it draws", () {
    var wrong = <String>[];
    for (var (t, w) in everyWay()) {
      var plain = plainChart(t, w);
      var e = plain.copyWith(
          showLegend: true,
          riseColor: const Color(0xFF10A010),
          fallColor: const Color(0xFFA01010),
          sliceColors: [
            for (var i = 0; i < plain.data.categories.length; i++)
              Color(0xFF000000 | (0x203040 + i * 0x101807))
          ],
          data: plain.data.copyWith(series: [
            for (var (i, s) in plain.data.series.indexed)
              s.copyWith(color: Color(0xFF000000 | (0x405060 + i * 0x0F1A2B)))
          ]));
      var drawn = t.coloursDrawn(w);
      var kinds = {
        for (var c in e.sliceColors) c: ChartColourKind.slices,
        for (var s in e.data.series) s.color: ChartColourKind.series,
        e.riseColor: ChartColourKind.riseFall,
        e.fallColor: ChartColourKind.riseFall,
      };
      for (var entry in legendEntriesForTest(e, 1)) {
        var kind = kinds[entry.colour];
        if (kind == null || !drawn.contains(kind)) {
          wrong.add("${wayName(t, w)}: ${entry.name} in ${kind?.name}");
          break;
        }
      }
    }
    expect(wrong, isEmpty);
  });

  test("pictogram rows and one big icon draw the chosen shape", () async {
    for (var w in const [ChartWay.pictogramRows, ChartWay.pictogramBig]) {
      var e = plainChart(ChartType.pictogram, w);
      var person = await _shot(e.copyWith(pictoShape: PictoShape.person));
      var coin = await _shot(e.copyWith(pictoShape: PictoShape.coin));
      var same = true;
      for (var i = 0; i < person.lengthInBytes && same; i++) {
        same = person.getUint8(i) == coin.getUint8(i);
      }
      expect(same, isFalse, reason: w.name);
    }
  });

  // The panel offers How many where the way reads it (pictoCounted): the
  // icons it shares out, not a row's icon a unit nor the one big icon.
  test("a pictogram's way reads how many icons where its panel offers it",
      () async {
    for (var w in ChartType.pictogram.ways) {
      var e = plainChart(ChartType.pictogram, w);
      var ten = await _shot(e.copyWith(pictoCount: 10));
      var twenty = await _shot(e.copyWith(pictoCount: 20));
      expect(_differing(ten, twenty) > 0, e.pictoCounted, reason: w.name);
    }
  });

  // A split chart's small charts are its marks: they arrive as it does,
  // not all at once.
  test("a split chart's small charts arrive with it", () async {
    var e = _marksOnly(_parse(ChartType.bar, "Cat\tPoints\nA\t40\nB\t30"))
        .copyWith(
            animation: const ChartAnimation(preset: ChartAnimationPreset.grow));
    e = e.copyWith(
        reading: e.reading.copyWith(panels: [
      ChartPanel("One", e.data),
      ChartPanel("Two", e.data),
    ]));
    // Each cell is filled behind its chart: the bars differ, not the ink.
    expect(_differing(await _shot(e, reveal: 0.3), await _shot(e)),
        greaterThan(0));
  });

  // An empty row is skipped, so the steps are fewer than the categories;
  // each step's highlight and part are still its own category's.
  test("a waterfall's marks after an empty row are their own categories'",
      () async {
    var e = _parse(ChartType.waterfall,
        "Cat\tGBP\nStart\t120\nTickets\t\nWages\t-95\nPrize\t25");
    // Prize lit, as a highlight of it reads (marksOf).
    e = e.copyWith(
        reading:
            e.reading.copyWith(categoryColours: const [null, null, null, _a]));
    var marks = _marks(e);
    // Drawn in order: Start, Wages, Prize, then the End it adds.
    expect([for (var m in marks.take(3)) m.index], [0, 2, 3]);
    var shot = await _shot(e);
    expect(_rgb(shot, marks[2].rect.center), _rgbOf(_a), reason: "Prize lit");
    expect(_rgb(shot, marks[3].rect.center), isNot(_rgbOf(_a)),
        reason: "End not lit");
  });

  test("a label note follows its bar while a race re-sorts", () {
    var e = _parse(ChartType.bar, "Cat\tPoints\nA\t40\nB\t30\nC\t20");
    // Part way through a re-sort: A drawn where C was.
    e = e.copyWith(
        showLegend: false,
        reading: e.reading.copyWith(slots: const [2, 1, 0]),
        notes: const [ChartNote(kind: ChartNoteKind.label, who: "A")]);
    var parts = _parts(e);
    var bar = parts.firstWhere(
        (p) => p.kind == ChartPartKind.mark && p.index == 0 && p.series == 0);
    var note = parts.firstWhere((p) => p.kind == ChartPartKind.note);
    expect(note.rect.center.dx, closeTo(bar.rect.center.dx, bar.rect.width));
  });

  test("a hundred squares, shared out by the largest remainders", () {
    var cells = waffleCells([1, 1, 1]);
    expect(cells.fold<int>(0, (t, n) => t + n), 100);
    expect(cells, [34, 33, 33]);
    expect(waffleCells([67, 33]), [67, 33]);
    expect(waffleCells([0, 0]), [0, 0]);
  });

  test("waffle dots and rising light all hundred for three equal shares",
      () async {
    for (var (w, col, row) in const [
      (ChartWay.waffleDots, 9, 9),
      (ChartWay.waffleRising, 9, 0),
    ]) {
      var e = _marksOnly(
              _parse(ChartType.waffle, "Cat\tShare\nA\t1\nB\t1\nC\t1", way: w))
          .copyWith(sliceColors: const [_a, _b, _c]);
      var square = _marks(e).first.rect;
      var cell = square.width / 10;
      // The hundredth square, the last lit.
      var at = square.topLeft + Offset((col + 0.5) * cell, (row + 0.5) * cell);
      expect({
        _rgbOf(_a),
        _rgbOf(_b),
        _rgbOf(_c)
      }, contains(_rgb(await _shot(e), at)), reason: w.name);
    }
  });

  // The Charts tab finds a waffle's categories by the squares each lights.
  test("each waffle way notes a mark per category on its own squares",
      () async {
    for (var w in ChartType.waffle.ways) {
      var e = _marksOnly(_parse(
              ChartType.waffle, "Cat\tShare\nA\t50\nB\t30\nC\t20",
              way: w))
          .copyWith(sliceColors: const [_a, _b, _c]);
      var marks = _marks(e);
      expect([for (var m in marks) m.index], [0, 1, 2], reason: w.name);
      var shot = await _shot(e);
      var colours = [_rgbOf(_a), _rgbOf(_b), _rgbOf(_c)];
      for (var m in marks) {
        var lit = 0;
        for (var y = m.rect.top.ceil(); y < m.rect.bottom; y++) {
          for (var x = m.rect.left.ceil(); x < m.rect.right; x++) {
            var p = Offset(x + 0.5, y + 0.5);
            var ink = _rgb(shot, p);
            if (!m.contains(p) || !colours.contains(ink)) continue;
            expect(ink, colours[m.index], reason: "${w.name} ${m.index}");
            lit++;
          }
        }
        expect(lit, greaterThan(0), reason: "${w.name} ${m.index}");
      }
      if (w == ChartWay.waffleSquares) {
        // Read from the top left: its first square is the first value's.
        var grid =
            marks.map((m) => m.rect).reduce((a, b) => a.expandToInclude(b));
        var first = grid.topLeft + Offset(grid.width / 20, grid.height / 20);
        expect(_rgb(shot, first), colours[0], reason: "the first square");
      }
    }
  });

  // The Charts tab, bound notes, a morph and a camera's aim find a chart's
  // marks by the parts its painter notes. The ways in _noMarksYet note
  // none yet: noting them changes what the Charts tab offers, so it waits
  // for its own step of work, and this fails when one of them starts.
  test("every way notes its marks, but those known to note none", () {
    var none = <String>{};
    for (var (t, w) in everyWay()) {
      var parts = chartPartsOf(plainChart(t, w), _rect);
      if (!parts.any((p) => p.kind == ChartPartKind.mark)) {
        none.add(wayName(t, w));
      }
    }
    expect(none, _noMarksYet);
  });

  // One series of bars in colours of their own: a morph's items travel in
  // the colours the chart then settles in, so nothing jumps at the end.
  test("a morph's items end in the colours the chart settles in", () async {
    var e = _marksOnly(_parse(ChartType.bar, "Cat\tPoints\nA\t40\nB\t30"))
        .copyWith(sliceColors: const [_a, _b]);
    e = e.copyWith(
        data:
            e.data.copyWith(series: [e.data.series.first.copyWith(color: _c)]));
    // Where the items have arrived and the chart has begun to show.
    var reveal = 0.0;
    while (Curves.easeInOut.transform(reveal) < 0.8) {
      reveal += 0.01;
    }
    var rec = ui.PictureRecorder();
    paintMorph(ui.Canvas(rec), _rect, e, e, _rect, reveal);
    var picture = rec.endRecording();
    var image =
        await picture.toImage(_rect.width.round(), _rect.height.round());
    picture.dispose();
    // Unpremultiplied: the chart is only part way in.
    var shot =
        (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
    image.dispose();
    var bar = _marks(e).firstWhere((m) => m.index == 0).rect;
    var b = Color(_rgb(shot, bar.center) | 0xFF000000);
    expect((b.r - _a.r).abs() + (b.g - _a.g).abs() + (b.b - _a.b).abs(),
        lessThan(0.05));
  });
}
