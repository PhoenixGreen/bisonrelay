import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_data.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_chart_bounds_test.dart is how much of its own box a chart fills.
//
// Reported while lining elements up: a chart's box sat well away from the
// chart in it, so aligning a chart with anything else looked wrong. The room
// was being kept for labels and axis titles that were switched off -- a
// margin around nothing, and the element's box is what snapping and the
// alignment tools work on.
//
// A chart may also be drawn on a card of its own (ChartElement.box), its
// title and key inside the card's padding: one element where a panel, a
// caption and a chart were three. And a radar's grid, axes and labels
// switched off leave only its shapes, for radars laid over one another.

const _size = 200;

ChartElement _chart({
  bool labels = false,
  bool titles = false,
  String xLabel = "",
  String yLabel = "",
}) =>
    ChartElement(
      const ElementBase(id: "c", width: 200, height: 200),
      type: ChartType.line,
      showLegend: false,
      showGrid: false,
      showXLabels: labels,
      showYLabels: labels,
      showXTitle: titles,
      showYTitle: titles,
      xAxisLabel: xLabel,
      yAxisLabel: yLabel,
      data: const ChartData(categories: [
        "a",
        "b"
      ], series: [
        // Corner to corner, so the drawn line touches all four sides of the
        // plot and the ink is the plot.
        ChartSeries(name: "s", color: Color(0xFF3D7EFF), values: [0, 100]),
      ]),
    );

/// _inked is the box the bars are drawn in.
///
/// The bars rather than every drawn pixel: the labels are ink too, and they
/// sit in the gutters -- so a chart whose plot has moved inwards still has ink
/// out at the edges, and measuring all of it would say nothing had changed.
Future<Rect> _inked(ChartElement e) async {
  var recorder = ui.PictureRecorder();
  var canvas = ui.Canvas(recorder);
  paintChart(canvas, const Rect.fromLTWH(0, 0, 200, 200), e);
  var image = await recorder.endRecording().toImage(_size, _size);
  var bytes = (await image.toByteData())!;
  var left = _size, top = _size, right = -1, bottom = -1;
  for (var y = 0; y < _size; y++) {
    for (var x = 0; x < _size; x++) {
      var pixel = bytes.getUint32((y * _size + x) * 4);
      var r = (pixel >> 24) & 0xFF;
      var g = (pixel >> 16) & 0xFF;
      var b = (pixel >> 8) & 0xFF;
      // The series' own blue, and nothing else on the canvas is it.
      if (!(b > 0x90 && b > r + 0x40 && b > g + 0x20)) continue;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
  }
  image.dispose();
  return Rect.fromLTRB(
      left.toDouble(), top.toDouble(), right.toDouble(), bottom.toDouble());
}

const _card = Color(0xFF0E2160);

/// _onCard is a bar chart on a card of [box].
ChartElement _onCard({BoxSpec box = const BoxSpec(padding: 0)}) => ChartElement(
      const ElementBase(id: "c", x: 100, y: 100, width: 600, height: 400),
      type: ChartType.bar,
      title: "Spent (DCR)",
      data: ChartData.parse("Year\tSpent\n2021\t1\n2022\t5\n2023\t9"),
      box: box,
    );

/// _pixel is the colour of [doc]'s page at [at].
Future<Color> _pixel(WidgetTester tester, CanvasDocument doc, Offset at) async {
  var rec = ui.PictureRecorder();
  paintCanvasDocument(ui.Canvas(rec), doc, frame: 0);
  var picture = rec.endRecording();
  var image = await tester.runAsync(
      () => picture.toImage(doc.size.width.round(), doc.size.height.round()));
  var bytes = await tester
      .runAsync(() => image!.toByteData(format: ui.ImageByteFormat.rawRgba));
  var i = (at.dy.round() * image!.width + at.dx.round()) * 4;
  var c = Color.fromARGB(bytes!.getUint8(i + 3), bytes.getUint8(i),
      bytes.getUint8(i + 1), bytes.getUint8(i + 2));
  image.dispose();
  picture.dispose();
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets("with the labels and titles off it fills its box",
      semanticsEnabled: false, (tester) async {
    // A line from the bottom left to the top right, so what is drawn is the
    // plot: with nothing else on the chart it should reach all four edges but
    // for half the line's own width.
    late Rect ink;
    await tester.runAsync(() async => ink = await _inked(_chart()));

    // Top and bottom exactly: the first value is the range's floor and the
    // last is its ceiling, so the line starts on the plot's bottom edge and
    // ends on its top one. Left and right are not the plot's edges even in
    // principle -- a categorical x puts its points at the middle of each
    // category -- so those are compared against a labelled chart below rather
    // than asserted outright.
    expect(ink.top, lessThan(6), reason: "nothing kept over the top");
    expect(ink.bottom, greaterThan(_size - 6),
        reason: "nor under the bottom, which is where the strip of nothing "
            "an axis title would have taken used to be");
  });

  testWidgets("a name typed for an axis costs nothing while it is hidden",
      semanticsEnabled: false, (tester) async {
    // The room was kept for whether a title had been *typed* rather than for
    // whether it is shown, so naming an axis and turning titles off left a
    // strip of nothing along the bottom.
    late Rect bare;
    late Rect named;
    await tester.runAsync(() async {
      bare = await _inked(_chart());
      named = await _inked(_chart(xLabel: "Coin", yLabel: "Price"));
    });
    expect(named, bare);
  });

  testWidgets("and turning them on does take room", semanticsEnabled: false,
      (tester) async {
    // The other half: the gutters are not gone, they are conditional.
    late Rect bare;
    late Rect shown;
    await tester.runAsync(() async {
      bare = await _inked(_chart());
      shown = await _inked(
          _chart(labels: true, titles: true, xLabel: "Coin", yLabel: "Price"));
    });
    // Measured on the left rather than the bottom: the labels are ink too,
    // so the drawn box still reaches the bottom edge -- it is the plot inside
    // it that has moved, and the value gutter is what shows that.
    expect(shown.left, greaterThan(bare.left + 10),
        reason: "the value labels take a gutter down the left");
  });

  testWidgets("labels off leaves no air over the top tick",
      semanticsEnabled: false, (tester) async {
    // The air exists so the topmost label is not cut in half by the edge.
    // With no labels there is nothing to cut.
    late Rect bare;
    late Rect labelled;
    await tester.runAsync(() async {
      bare = await _inked(_chart());
      labelled = await _inked(_chart(labels: true));
    });
    expect(bare.top, lessThanOrEqualTo(labelled.top));
    expect(bare.top, lessThan(6), reason: "the line reaches the top edge");
  });

  test("a chart as made has no card, and writes none down", () {
    var e = _onCard();
    expect(chartBoxIsPlain(e.box), isTrue);
    expect(e.toJson().containsKey("box"), isFalse);
  });

  test("its title and key are placed inside the padding", () {
    var plain = _onCard().copyWith(floatingLabels: true);
    var carded = plain.copyWith(box: const BoxSpec(padding: 30));
    var a = chartLabelPlaces(plain, plain.bounds)[ChartLabelPart.title]!;
    var b = chartLabelPlaces(carded, carded.bounds)[ChartLabelPart.title]!;
    expect(b.left, greaterThan(a.left), reason: "moved in by the padding");
    expect(b.top, greaterThan(a.top));
    expect(carded.bounds.deflate(30).contains(b.topLeft), isTrue);
  });

  testWidgets("the card is drawn to the element's edges",
      semanticsEnabled: false, (tester) async {
    var e =
        _onCard(box: const BoxSpec(fill: _card, borderRadius: 0, padding: 24));
    var doc = const CanvasDocument().addElement(e);
    // Just inside the corner: the card, not the page.
    expect(await _pixel(tester, doc, const Offset(102, 102)), _card);
    var bare = const CanvasDocument().addElement(_onCard());
    expect(await _pixel(tester, bare, const Offset(102, 102)), isNot(_card));
  });

  test("a box's border can sit inside its edge, and is kept and scaled", () {
    // The History's quote plaques: a frame with a rule ten in from it.
    const box =
        BoxSpec(fill: _card, borderWidth: 2, borderRadius: 10, borderInset: 10);
    var back = BoxSpec.fromJson(box.toJson());
    expect(back.borderInset, 10);
    expect(back, box);
    expect(box.scaledBy(2).borderInset, 20);
    expect(box.withRoom(box.pad.withEven(4)).borderInset, 10,
        reason: "replacing the padding keeps it");
    expect(const BoxSpec().toJson().containsKey("bi"), isFalse);
  });

  group("a radar's own switches", () {
    test("grid, axes and labels off: only its shapes are drawn", () async {
      // Radars laid over one another leave the web and the names to the
      // first; the rest drew them again regardless.
      Future<ByteData> drawn(ChartElement e) async {
        var recorder = ui.PictureRecorder();
        paintChart(Canvas(recorder), const Rect.fromLTWH(0, 0, 200, 200), e);
        var image = await recorder.endRecording().toImage(200, 200);
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      }

      int inked(ByteData b) {
        var n = 0;
        for (var i = 3; i < b.lengthInBytes; i += 4) {
          if (b.getUint8(i) > 0) n++;
        }
        return n;
      }

      // One small shape in the middle: everything far out is the web,
      // the spokes or the names.
      var e = ChartElement(
        const ElementBase(id: "r", width: 200, height: 200),
        type: ChartType.radar,
        data: ChartData.parse("Cat\tA\nP\t1\nQ\t1\nR\t1\nS\t1\nT\t5"),
        title: "",
      );
      var all = await drawn(e);
      var bare = await drawn(
          e.copyWith(showGrid: false, showAxes: false, showXLabels: false));
      expect(inked(bare), lessThan(inked(all) * 0.8),
          reason: "the web, spokes and names left out");
      // The twelve o'clock spoke's tip, away from the shape: drawn only
      // with the axes on.
      var area = e.body.rectIn(const Rect.fromLTWH(0, 0, 200, 200));
      var top = Offset(area.center.dx, area.top + 4);
      int at(ByteData b, Offset p) =>
          b.getUint8((p.dy.round() * 200 + p.dx.round()) * 4 + 3);
      expect(at(bare, top), 0);
    });
  });
}
