import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_flows.dart';
import 'package:bruig/plugin_system/canvas/render/chart_pictogram.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/render/chart_ways.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_chart_infographic_test.dart is the infographic chart types:
// gauge, pictogram, sankey, treemap, timeline, funnel, bubbles, bullet,
// slope, share bar and lollipop -- each drawn, arriving an item at a time,
// and their layouts sound.

const samples = {
  ChartType.gauge: "Cat\tShare\nMined\t84\nTo come\t16",
  ChartType.pictogram: "Cat\tShare\nStaked\t62\nNot\t38",
  ChartType.sankey:
      "Cat\tReward\nStakeholders\t89\nTreasury\t10\nMiners\t1\nTreasury > Development\t6",
  ChartType.treemap: "Cat\tDCR\nA\t420\nB\t160\nC\t110\nD\t60\nE\t40",
  ChartType.timeline: "Cat\tYear\nLaunch\t2016\nDCRDEX\t2020\nv2.1.7\t2026",
  ChartType.funnel: "Cat\tN\nBought\t1000\nLive\t820\nVoted\t600",
  ChartType.bubbles: "Cat\tDCR\nStaked\t62\nMixed\t67\nTreasury\t4",
  ChartType.bullet: "Cat\tNow\tTarget\nStaked\t62\t50\nMixed\t67\t60",
  ChartType.slope: "Cat\t2020\t2026\nStaked\t50\t62\nMixed\t20\t67",
  ChartType.shareBar: "Cat\tShare\nPoS\t89\nTreasury\t10\nPoW\t1",
  ChartType.lollipop: "Cat\tYes\nDCP-0012\t99.9\nDCP-0013\t99.98",
  ChartType.diverging: "Cat\tChange\nA\t8\nB\t-3\nC\t11\nD\t-7",
  ChartType.dumbbell: "Cat\tThen\tNow\nA\t38\t46\nB\t47\t44\nC\t29\t40",
  ChartType.waterfall:
      "Cat\tGBP\nStart\t120\nTickets\t45\nWages\t-95\nPrize\t25",
  ChartType.heatmap:
      "Cat\tAug\tSep\tOct\n0-15\t3\t4\t2\n16-30\t4\t6\t5\n31-45\t6\t5\t8",
  ChartType.bigNumber: "Cat\tCrowd\n2023\t58.4\n2024\t59.6",
  ChartType.beeswarm: "Cat\tGoals\nA\t1\nB\t3\nC\t2\nD\t0\nE\t4\nF\t2",
  ChartType.parliament: "Cat\tSeats\nLeft\t202\nCentre\t72\nRight\t121",
  ChartType.tileMap: "Cat\tFans\nCA\t41\nTX\t58\nNY\t64\nFL\t30",
  ChartType.pyramid: "Cat\tHome\tAway\n65+\t6\t4\n45-64\t12\t10\n18-44\t16\t15",
  // The analysis kinds, drawn in chart_analysis.dart.
  ChartType.boxPlot:
      "Cat\tHome\tAway\nA\t1\t3\nB\t2\t1\nC\t4\t2\nD\t3\t5\nE\t9\t2",
  ChartType.bump:
      "Cat\tArsenal\tSpurs\tChelsea\n2023\t89\t66\t63\n2024\t74\t38\t69\n2025\t79\t52\t66",
  ChartType.marimekko: "Cat\tA\tB\nNorth\t10\t5\nSouth\t4\t8\nWest\t6\t6",
};

const _box = ui.Rect.fromLTWH(0, 0, 400, 260);

ChartElement chart(ChartType type, String tsv,
        {ChartAnimation animation = const ChartAnimation()}) =>
    ChartElement(const ElementBase(id: "c", width: 400, height: 260),
        type: type,
        data: ChartData.parse(tsv),
        title: "",
        showValues: true,
        animation: animation);

Future<ByteData> drawn(ChartElement e, {double reveal = 1}) async {
  var rec = ui.PictureRecorder();
  paintChart(ui.Canvas(rec), const ui.Rect.fromLTWH(0, 0, 400, 260), e,
      reveal: reveal);
  var image = await rec.endRecording().toImage(400, 260);
  return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
}

int inked(ByteData b) {
  var n = 0;
  for (var i = 3; i < b.lengthInBytes; i += 4) {
    if (b.getUint8(i) > 0) n++;
  }
  return n;
}

void main() {
  test("every infographic type has a sample here, and none has axes", () {
    expect(
        samples.keys.toSet(),
        ChartType.values
            .where((t) => t.family == ChartFamily.infographic)
            .toSet());
    for (var t in samples.keys) {
      expect(t.hasAxes, isFalse, reason: "${t.name}: no axes");
    }
  });

  group("each draws", () {
    for (var MapEntry(key: type, value: tsv) in samples.entries) {
      test(type.name, () async {
        var full = inked(await drawn(chart(type, tsv)));
        expect(full, greaterThan(400), reason: "something drawn");
        // Arriving an item at a time: part way, less is drawn.
        var e = chart(type, tsv,
            animation:
                const ChartAnimation(preset: ChartAnimationPreset.popIn));
        var half = inked(await drawn(e, reveal: 0.3));
        expect(half, lessThan(full), reason: "part way in");
        // With nothing to draw, nothing breaks.
        await drawn(chart(type, "Cat\tA"));
      });
    }
  });

  // A timeline in a short box keeps all of its words: none past its edges,
  // cut.
  test("a short timeline keeps its words inside its box", () async {
    var e = ChartElement(const ElementBase(id: "t", width: 400, height: 90),
        type: ChartType.timeline,
        data: ChartData.parse(samples[ChartType.timeline]!),
        title: "",
        showValues: true);
    var rec = ui.PictureRecorder();
    var canvas = ui.Canvas(rec);
    // Not clipped to its box, so what goes past it shows.
    paintChartPicture(canvas, const ui.Rect.fromLTWH(0, 100, 400, 90), e, 1);
    var image = await rec.endRecording().toImage(400, 300);
    var b = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    var outside = 0;
    for (var y = 0; y < 300; y++) {
      if (y >= 100 && y < 190) continue;
      for (var x = 0; x < 400; x++) {
        if (b.getUint8((y * 400 + x) * 4 + 3) > 0) outside++;
      }
    }
    expect(outside, 0);
  });

  test("a treemap's tiles fill its box without overlapping", () {
    var values = <double>[420, 160, 110, 60, 40];
    var e = chart(
        ChartType.treemap,
        "Cat\tDCR\n${[
          for (var (i, v) in values.indexed)
            "${String.fromCharCode(65 + i)}\t$v"
        ].join("\n")}");
    var rects = [
      for (var p in chartPartsOf(e, _box))
        if (p.kind == ChartPartKind.mark) p.rect
    ];
    expect(rects, hasLength(values.length));
    var area = rects.reduce((a, b) => a.expandToInclude(b));
    expect(_box.inflate(0.01).contains(area.topLeft), isTrue);
    expect(_box.inflate(0.01).contains(area.bottomRight), isTrue);
    var total = values.fold<double>(0, (t, v) => t + v);
    for (var (i, r) in rects.indexed) {
      expect(r.width * r.height,
          closeTo(area.width * area.height * values[i] / total, 1),
          reason: "tile $i as big as its share");
      for (var j = i + 1; j < rects.length; j++) {
        var o = r.intersect(rects[j]);
        expect(o.width <= 0.01 || o.height <= 0.01, isTrue,
            reason: "$i and $j apart");
      }
    }
  });

  test("bubbles: areas by value, none overlapping, all in the box", () {
    var values = <double>[62, 67, 4, 20];
    var e = chart(
        ChartType.bubbles,
        "Cat\tDCR\n${[
          for (var (i, v) in values.indexed)
            "${String.fromCharCode(65 + i)}\t$v"
        ].join("\n")}");
    var circles = [
      for (var p in chartPartsOf(e, _box))
        if (p.kind == ChartPartKind.mark) (p.rect.center, p.rect.width / 2)
    ];
    expect(circles, hasLength(values.length));
    for (var (i, (c, r)) in circles.indexed) {
      expect(r * r / (circles[0].$2 * circles[0].$2),
          closeTo(values[i] / values[0], 1e-6));
      expect(
          _box.inflate(0.5).contains(c - ui.Offset(r, r)) &&
              _box.inflate(0.5).contains(c + ui.Offset(r, r)),
          isTrue,
          reason: "bubble $i inside");
      for (var j = i + 1; j < circles.length; j++) {
        expect((circles[j].$1 - c).distance,
            greaterThanOrEqualTo(r + circles[j].$2 - 0.01));
      }
    }
  });

  test("a sankey reads 'From > To', and a lone name from the series", () {
    var flows =
        sankeyFlowsForTest(chart(ChartType.sankey, samples[ChartType.sankey]!));
    expect(flows.map((f) => "${f.from}>${f.to}=${f.value}"), [
      "Reward>Stakeholders=89.0",
      "Reward>Treasury=10.0",
      "Reward>Miners=1.0",
      "Treasury>Development=6.0",
    ]);
  });

  test("a pictogram shares its icons out as a waffle does", () {
    expect(waffleCells([62, 38], cells: 10), [6, 4]);
    for (var s in PictoShape.values) {
      expect(
          pictoPathForTest(s, const ui.Rect.fromLTWH(0, 0, 40, 40)).getBounds(),
          isNot(ui.Rect.zero),
          reason: s.name);
    }
  });

  group("a header of years", () {
    // A slope's two ends by year were read as a row of data.
    test("names the series", () {
      var d = ChartData.parse("Cat\t2020\t2026\nStaked\t50\t62");
      expect(d.series.map((s) => s.name), ["2020", "2026"]);
      expect(d.categories, ["Staked"]);
    });
    test("as does an empty corner", () {
      var d = ChartData.parse("\t5\t9\nStaked\t50\t62");
      expect(d.series.map((s) => s.name), ["5", "9"]);
    });
    test("but a row of one year is data, as a timeline pastes", () {
      var d = ChartData.parse("Launch\t2016\nDCRDEX\t2020");
      expect(d.categories, ["Launch", "DCRDEX"]);
    });
    test("and years not going up are data", () {
      var d = ChartData.parse("Then\t2026\t2020\nNow\t1\t2");
      expect(d.categories, ["Then", "Now"]);
    });
  });
}
