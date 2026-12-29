import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/chart_presets.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/colour_panel.dart';

import 'canvas_chart_infographic_test.dart' show samples, chart;
import 'canvas_chart_presets_test.dart' show weeks;

// canvas_chart_type_test.dart is what a chart type says of itself
// (chart_type.dart) held to what its painters do: its family, its ways,
// each drawn its own way, and the colours each way draws, which are the
// ones the colour panel offers and a colour count sees.

const _rise = Color(0xFF10A010), _fall = Color(0xFFA01010);

/// _charts is every kind's charts to try a way on: each gallery design
/// that builds from the weeks sheet, the kind's sample, and each of those
/// with four series of their own values, for ways that read a second.
List<ChartElement> _charts(ChartKind k) {
  var sheet = const DataSheet(id: "s", cells: weeks);
  var all = picksOf(sheet, const CellRange(0, 0, 6, 6), [0, 1, 2, 3, 4, 5, 6],
      const [2, 3, 4, 5, 6], const [0], const [1]);
  const like = ChartElement(ElementBase(id: "c", width: 480, height: 300));
  var charts = [
    for (var p in k.presets)
      if (presetChart(k, p, all, like) case var c?) c,
    if (samples[k.type] case var tsv?) chart(k.type, tsv),
  ];
  return [
    for (var c in charts) ...[
      c,
      if (c.data.series.isNotEmpty)
        c.copyWith(
            data: c.data.copyWith(series: [
          for (var j = 0; j < 4; j++)
            c.data.series.first.copyWith(name: "s$j", values: [
              for (var (i, v) in c.data.series.first.values.indexed)
                v.isNaN ? v : v + ((i * 7 + j * 3) % 5) - 2
            ])
        ]))
    ]
  ];
}

/// _dressed is [c] drawn [way], without its key, in colours of its own:
/// each series and each category its own, up and down apart.
ChartElement _dressed(ChartElement c, ChartWay? way) => c.copyWith(
    design: c.design.copyWith(mode: way?.saved ?? ""),
    showLegend: false,
    riseColor: _rise,
    fallColor: _fall,
    sliceColors: [
      for (var i = 0; i < c.data.categories.length; i++)
        Color(0xFF000000 | (0x203040 + i * 0x101807))
    ],
    data: c.data.copyWith(series: [
      for (var (i, s) in c.data.series.indexed)
        s.copyWith(color: Color(0xFF000000 | (0x405060 + i * 0x0F1A2B)))
    ]));

/// _repainted is [c] with every colour of kind [kind] another one.
ChartElement _repainted(ChartElement c, ChartColourKind kind) => switch (kind) {
      ChartColourKind.riseFall => c.copyWith(
          riseColor: const Color(0xFF00FFFF),
          fallColor: const Color(0xFFFF00FF)),
      ChartColourKind.slices => c.copyWith(sliceColors: [
          for (var _ in c.data.categories) const Color(0xFFFFFF00)
        ]),
      ChartColourKind.series => c.copyWith(
            data: c.data.copyWith(series: [
          for (var s in c.data.series)
            s.copyWith(color: const Color(0xFF0000FF))
        ])),
    };

Future<Uint8List> _shot(ChartElement e) async {
  var r = ui.PictureRecorder();
  paintChart(ui.Canvas(r), const Rect.fromLTWH(0, 0, 240, 150), e);
  var image = await r.endRecording().toImage(240, 150);
  var bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  // Eight bytes at a time: the pictures are a whole number of pixel pairs.
  var x = a.buffer.asUint64List(a.offsetInBytes, a.length ~/ 8),
      y = b.buffer.asUint64List(b.offsetInBytes, b.length ~/ 8);
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}

/// _chartsOf is [_charts] of each kind, built once for every test here.
final _chartsOf = <ChartType, List<ChartElement>>{};
List<ChartElement> _chartsFor(ChartKind k) => _chartsOf[k.type] ??= _charts(k);

/// _keyed is chart [i] of [k] drawn [way] in its own colours, its key on.
ChartElement _keyed(ChartKind k, ChartWay? way, int i) =>
    _dressed(_chartsFor(k)[i], way).copyWith(showLegend: true);

/// _keyedShots are [_keyed] pictures the first test to draw one keeps for
/// the other, which takes it.
final _keyedShots = <(ChartType, ChartWay?, int), Uint8List>{};

Future<Uint8List> _keyedShot(ChartKind k, ChartWay? way, int i,
    {bool keep = false}) async {
  var at = (k.type, way, i);
  var kept = keep ? _keyedShots[at] : _keyedShots.remove(at);
  if (kept != null) return kept;
  var shot = await _shot(_keyed(k, way, i));
  if (keep) _keyedShots[at] = shot;
  return shot;
}

/// _apart is whether chart [i] of [k] is drawn differently [a] and [b]: with
/// the key on where both keys list the same, so only the marks can differ;
/// without it where they do not.
Future<bool> _apart(ChartKind k, ChartWay a, ChartWay b, int i) async {
  if (listEquals(legendEntriesForTest(_keyed(k, a, i), 1),
      legendEntriesForTest(_keyed(k, b, i), 1))) {
    return !_same(await _keyedShot(k, a, i, keep: true),
        await _keyedShot(k, b, i, keep: true));
  }
  return !_same(await _bareShot(k, a, i), await _bareShot(k, b, i));
}

/// _bareShots are pictures of chart [i] of [k] drawn [way] without its key,
/// kept by whichever test draws one first for the other.
final _bareShots = <(ChartType, ChartWay?, int), Uint8List>{};

Future<Uint8List> _bareShot(ChartKind k, ChartWay? way, int i) async =>
    _bareShots[(k.type, way, i)] ??=
        await _shot(_dressed(_chartsFor(k)[i], way));

/// _ways is each way of [t], or null for a type drawn one way.
List<ChartWay?> _ways(ChartType t) => t.ways.isEmpty ? [null] : t.ways;

/// _offered is the colour kinds the colour panel offers for [e].
Set<ChartColourKind> _offered(ChartElement e) {
  var c = CanvasController(const CanvasDocument().addElement(e));
  try {
    c.selectOnly(e.id);
    return {
      for (var s in colourSlotsFor(c))
        if (s.id.startsWith("series"))
          ChartColourKind.series
        else if (s.id.startsWith("slice"))
          ChartColourKind.slices
        else if (s.id == "rise" || s.id == "fall")
          ChartColourKind.riseFall
    };
  } finally {
    c.dispose();
  }
}

void main() {
  test("every type has one name of its own", () {
    var labels = [for (var t in ChartType.values) t.label];
    expect(labels.toSet(), hasLength(labels.length));
  });

  test("every type has a family, and only the axes family has axes", () {
    for (var t in ChartType.values) {
      expect(t.hasAxes, t.family == ChartFamily.axes, reason: t.name);
    }
    expect(
        {for (var t in ChartType.values) t.family}, ChartFamily.values.toSet());
  });

  test("every way is one type's, saved under a name no other of its type has",
      () {
    for (var t in ChartType.values) {
      var saved = [for (var w in t.ways) w.saved];
      expect(saved.toSet(), hasLength(saved.length), reason: t.name);
    }
    expect(ChartWay.values.length,
        ChartType.values.fold(0, (n, t) => n + t.ways.length));
    expect(ChartWay.of(ChartType.pie, "anything"), isNull,
        reason: "a type drawn one way has no ways");
  });

  // A way its painter does not know is drawn as the type's first, and
  // nothing else would say so.
  test("every way draws its own picture, not its type's first", () async {
    var alike = <String>[];
    for (var k in chartKinds) {
      if (k.type.ways.length < 2) continue;
      var charts = _chartsFor(k);
      for (var w in k.type.ways.skip(1)) {
        var differs = false;
        for (var i = 0; i < charts.length && !differs; i++) {
          differs = await _apart(k, k.type.ways.first, w, i);
        }
        if (!differs) alike.add(w.name);
      }
    }
    expect(alike, isEmpty);
  });

  test("the colours a way says it draws are the ones its painter reads",
      () async {
    var wrong = <String>[];
    for (var k in chartKinds) {
      for (var w in _ways(k.type)) {
        var read = <ChartColourKind>{};
        for (var i = 0; i < _chartsFor(k).length; i++) {
          // With the key on: what it lists is drawn too.
          var c = _keyed(k, w, i);
          var before = await _keyedShot(k, w, i);
          for (var kind in ChartColourKind.values) {
            if (read.contains(kind)) continue;
            if (!_same(before, await _shot(_repainted(c, kind)))) {
              read.add(kind);
            }
          }
        }
        var said = k.type.coloursDrawn(w);
        if (!setEquals(read, said)) {
          wrong.add("${w?.name ?? k.type.name}: draws $read, says $said");
        }
        // Without the key: the marks draw each colour it says, not the key
        // alone. Only what it says is tried; with the key on the rest were
        // already seen not to be read.
        var marks = <ChartColourKind>{};
        for (var i = 0; i < _chartsFor(k).length; i++) {
          if (marks.length == said.length) break;
          var c = _dressed(_chartsFor(k)[i], w);
          var before = await _bareShot(k, w, i);
          for (var kind in said.difference(marks)) {
            if (!_same(before, await _shot(_repainted(c, kind)))) {
              marks.add(kind);
            }
          }
        }
        if (!setEquals(marks, said)) {
          wrong.add("${w?.name ?? k.type.name}: marks draw $marks, says $said");
        }
      }
    }
    expect(wrong, isEmpty);
  });

  test("the colour panel offers the colours a chart's way draws, no others",
      () {
    var wrong = <String>[];
    for (var k in chartKinds) {
      var base = _chartsFor(k).first;
      for (var w in _ways(k.type)) {
        var e = _dressed(base, w);
        var drawn = k.type.coloursDrawn(w);
        // On axes the bars' own colours are set beside each bar, and the
        // panel keeps to the series'.
        var expected = {
          for (var c in drawn)
            if (!k.type.hasAxes || c != ChartColourKind.slices) c
        };
        var offered = _offered(e);
        if (!setEquals(offered, expected)) {
          wrong.add("${w?.name ?? k.type.name}: offers $offered, draws $drawn");
        }
      }
    }
    expect(wrong, isEmpty);
  });

  test("a colour count sees a chart's colours only where they are drawn", () {
    for (var k in chartKinds) {
      var base = _chartsFor(k).first;
      for (var w in _ways(k.type)) {
        var e = _dressed(base, w);
        var seen = <int>{};
        e.mapOwnColours((c, {required shown}) {
          if (shown) seen.add(c.toARGB32());
          return c;
        });
        var drawn = k.type.coloursDrawn(w);
        var name = w?.name ?? k.type.name;
        expect(seen.contains(_rise.toARGB32()),
            drawn.contains(ChartColourKind.riseFall),
            reason: "$name: up and down");
        expect(seen.contains(e.sliceColors.first.toARGB32()),
            drawn.contains(ChartColourKind.slices),
            reason: "$name: slices");
        // A slice without a colour of its own may borrow its series'.
        expect(
            seen.contains(e.data.series.first.color.toARGB32()),
            drawn.contains(ChartColourKind.series) ||
                drawn.contains(ChartColourKind.slices),
            reason: "$name: series");
      }
    }
    // The key lists only what the marks draw: no up and down for candles
    // printed in one ink.
    var mono = _dressed(
        _chartsFor(chartKinds.firstWhere((k) => k.type.isCandles))
            .firstWhere((c) => c.data.series.length >= 4),
        ChartWay.candlestickMono);
    bool seesRise(ChartElement e) {
      var seen = false;
      e.mapOwnColours((c, {required shown}) {
        if (shown && c == _rise) seen = true;
        return c;
      });
      return seen;
    }

    expect(seesRise(mono), isFalse);
    expect(seesRise(mono.copyWith(showLegend: true)), isFalse);
  });
}
