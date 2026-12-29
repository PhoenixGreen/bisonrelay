import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_analysis.dart';
import 'package:bruig/plugin_system/canvas/render/chart_big_number.dart';
import 'package:bruig/plugin_system/canvas/render/chart_bubbles.dart';
import 'package:bruig/plugin_system/canvas/render/chart_cartesian.dart';
import 'package:bruig/plugin_system/canvas/render/chart_cells.dart';
import 'package:bruig/plugin_system/canvas/render/chart_compare.dart';
import 'package:bruig/plugin_system/canvas/render/chart_differences.dart';
import 'package:bruig/plugin_system/canvas/render/chart_dots.dart';
import 'package:bruig/plugin_system/canvas/render/chart_flows.dart';
import 'package:bruig/plugin_system/canvas/render/chart_gauge.dart';
import 'package:bruig/plugin_system/canvas/render/chart_pictogram.dart';
import 'package:bruig/plugin_system/canvas/render/chart_round.dart';
import 'package:bruig/plugin_system/canvas/render/chart_shares.dart';
import 'package:bruig/plugin_system/canvas/render/chart_timeline.dart';

// chart_ways.dart is the one table from a chart's type and way to what
// draws it, by family, then way. Both switches name every value with no
// default, so a type or a way added does not compile until it is given
// its painter here.

/// paintChartPicture draws [e]'s marks in [area], [reveal] arrived; on axes
/// [seriesReveal] is each series' own arrival (chartSeriesReveal). A chart
/// with no axes and no rows draws nothing; one with axes draws them empty.
void paintChartPicture(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    [List<double>? seriesReveal]) {
  if (e.data.series.isEmpty) return;
  // Every axes type and way: paintCartesian reads the way where it differs
  // (a candle's look, an area's solid shares). paintChart has already
  // reshaped the data for shares of the whole and points sized by a third
  // number, so the key lists what is drawn.
  if (e.type.hasAxes) {
    paintCartesian(canvas, area, e, reveal, seriesReveal);
    return;
  }
  if (e.data.categories.isEmpty) return;
  var way = e.way;
  var paint = way == null ? _byType(e.type) : _byWay(way);
  paint?.call(canvas, area, e, reveal);
}

typedef _Painter = void Function(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal);

/// _byType is what draws a type drawn one way; null for those on axes
/// (above) and for those drawn by their ways (_byWay).
_Painter? _byType(ChartType type) => switch (type) {
      ChartType.pie || ChartType.donut => paintPie,
      ChartType.bullet => paintBullet,
      ChartType.marimekko => paintMarimekko,
      ChartType.bar ||
      ChartType.groupedBar ||
      ChartType.stackedBar ||
      ChartType.horizontalBar ||
      ChartType.line =>
        null,
      ChartType.area ||
      ChartType.scatter ||
      ChartType.candlestick ||
      ChartType.waffle ||
      ChartType.radialBar ||
      ChartType.radar ||
      ChartType.gauge ||
      ChartType.pictogram ||
      ChartType.sankey ||
      ChartType.treemap ||
      ChartType.timeline ||
      ChartType.funnel ||
      ChartType.bubbles ||
      ChartType.slope ||
      ChartType.shareBar ||
      ChartType.lollipop ||
      ChartType.diverging ||
      ChartType.dumbbell ||
      ChartType.waterfall ||
      ChartType.heatmap ||
      ChartType.bigNumber ||
      ChartType.beeswarm ||
      ChartType.parliament ||
      ChartType.tileMap ||
      ChartType.pyramid ||
      ChartType.boxPlot ||
      ChartType.bump =>
        null,
    };

/// _byWay is what draws [way]; null for the ways on axes (above). Where one
/// painter draws several ways it is told which.
_Painter? _byWay(ChartWay way) {
  _Painter told(
          void Function(ui.Canvas, Rect, ChartElement, double, ChartWay)
              paint) =>
      (c, a, e, r) => paint(c, a, e, r, way);
  return switch (way) {
    ChartWay.areaFilled ||
    ChartWay.areaShare ||
    ChartWay.scatterDots ||
    ChartWay.scatterSized ||
    ChartWay.candlestickCandles ||
    ChartWay.candlestickMono ||
    ChartWay.candlestickBars ||
    ChartWay.candlestickRange =>
      null,
    // Round.
    ChartWay.waffleSquares => paintWaffle,
    ChartWay.waffleDots || ChartWay.waffleRising => told(paintWaffleWays),
    ChartWay.radialBarArcs => paintRadialArcs,
    ChartWay.radialBarRings ||
    ChartWay.radialBarBars ||
    ChartWay.radialBarRose =>
      told(paintRadialWays),
    ChartWay.radarFilled => paintRadar,
    ChartWay.radarDots || ChartWay.radarCompare => (c, a, e, r) =>
        paintRadarDots(c, a, e, r, compare: way == ChartWay.radarCompare),
    // Infographic.
    ChartWay.gaugeArc => paintGauge,
    ChartWay.gaugeBands || ChartWay.gaugeDial => (c, a, e, r) =>
        paintGaugeNeedle(c, a, e, r, dial: way == ChartWay.gaugeDial),
    ChartWay.pictogramIcons => paintPictogram,
    ChartWay.pictogramRows => paintPictoRows,
    ChartWay.pictogramBig => paintPictoBig,
    ChartWay.sankeyFlows || ChartWay.sankeyMoney => (c, a, e, r) =>
        paintSankey(c, a, e, r, money: way == ChartWay.sankeyMoney),
    ChartWay.treemapTiles => paintTreemap,
    ChartWay.treemapMarket => paintMarket,
    ChartWay.timelineLine => paintTimelineLine,
    ChartWay.timelineDown => paintTimelineDown,
    ChartWay.timelineSpans => paintTimelineSpans,
    ChartWay.timelineLanes => paintTimelineLanes,
    ChartWay.timelineEras => paintTimelineEras,
    ChartWay.timelineValue => paintTimelineValueLine,
    ChartWay.timelineCards => paintTimelineCards,
    ChartWay.timelineBubbles => paintTimelineBubbles,
    ChartWay.timelineSerpentine => paintTimelineSerpentine,
    ChartWay.timelineProgress => paintTimelineProgress,
    ChartWay.timelineZoom => paintTimelineZoom,
    ChartWay.timelineSpiral => paintTimelineSpiral,
    ChartWay.timelineThenNow => paintTimelineThenNow,
    ChartWay.timelineStrip => paintTimelineStrip,
    ChartWay.timelineAligned => paintTimelineAligned,
    ChartWay.funnelTapered => paintFunnel,
    ChartWay.funnelBars || ChartWay.funnelGhost => (c, a, e, r) =>
        paintFunnelBars(c, a, e, r, ghost: way == ChartWay.funnelGhost),
    ChartWay.bubblesPacked => paintBubbles,
    ChartWay.bubblesRow => paintBubbleRow,
    ChartWay.bubblesClusters => paintBubbleClusters,
    ChartWay.slopeValues => paintSlope,
    ChartWay.slopeRank => paintSlopeRank,
    ChartWay.shareBarBar => paintShareBar,
    ChartWay.shareBarMiddle => paintFromMiddle,
    ChartWay.shareBarMajority => paintShareMajority,
    ChartWay.lollipopRanked => paintLollipop,
    ChartWay.lollipopAverage || ChartWay.lollipopBig => (c, a, e, r) =>
        paintLollies(c, a, e, r, big: way == ChartWay.lollipopBig),
    ChartWay.divergingBars ||
    ChartWay.divergingLikert ||
    ChartWay.divergingColumns =>
      told(paintDiverging),
    ChartWay.dumbbellGap ||
    ChartWay.dumbbellArrows ||
    ChartWay.dumbbellRange =>
      told(paintDumbbell),
    ChartWay.waterfallBridge || ChartWay.waterfallDown => told(paintWaterfall),
    ChartWay.heatmapGrid ||
    ChartWay.heatmapCalendar ||
    ChartWay.heatmapStripes =>
      told(paintHeatmap),
    ChartWay.bigNumberHero ||
    ChartWay.bigNumberDelta ||
    ChartWay.bigNumberSpark ||
    ChartWay.bigNumberTiles =>
      told(paintBigNumber),
    ChartWay.beeswarmSwarm ||
    ChartWay.beeswarmStrip ||
    ChartWay.beeswarmBarcode =>
      told(paintBeeswarm),
    ChartWay.parliamentRows ||
    ChartWay.parliamentWedges =>
      told(paintParliament),
    ChartWay.tileMapSquares ||
    ChartWay.tileMapHex ||
    ChartWay.tileMapCircles ||
    ChartWay.tileMapDrawn =>
      told(paintTileMap),
    ChartWay.pyramidPyramid || ChartWay.pyramidButterfly => told(paintPyramid),
    ChartWay.boxPlotBox ||
    ChartWay.boxPlotViolin ||
    ChartWay.boxPlotDots =>
      told(paintBoxPlot),
    ChartWay.bumpValues || ChartWay.bumpPlaces => told(paintBump),
  };
}
