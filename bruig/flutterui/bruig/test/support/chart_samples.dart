import 'package:flutter/painting.dart';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/chart_play.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_numbers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';

// chart_samples.dart is a chart as it is after use: every setting a chart
// saves away from what a new one has, every list filled, so a sweep over
// the samples, a panel and a round trip meet all of it.

/// _highlights are one of every reach, and a rule by each comparison: lit
/// in colours of their own, fading, named and switched off between them.
const _highlights = [
  ChartHighlight(
      name: "The leader",
      who: "Arsenal",
      colour: Color(0xFF7A3CFF),
      fade: true,
      named: true),
  ChartHighlight(reach: ChartReach.top, n: 4, by: 1),
  ChartHighlight(
      reach: ChartReach.bottom, n: 2, colour: Color(0xFF1E88E5), off: true),
  ChartHighlight(reach: ChartReach.when, op: CompareOp.atLeast, value: 40),
  ChartHighlight(reach: ChartReach.when, op: CompareOp.atMost, value: 12.5),
  ChartHighlight(reach: ChartReach.when, op: CompareOp.over, value: -3),
  ChartHighlight(reach: ChartReach.when, op: CompareOp.under, value: 7),
  ChartHighlight(reach: ChartReach.when, op: CompareOp.exactly, value: 29),
];

/// _notes are one of every kind, each with what that kind saves.
const _notes = [
  ChartNote(text: "Target", value: 42, colour: Color(0xFFE53935)),
  ChartNote(kind: ChartNoteKind.band, text: "Europe", from: 2, to: 4),
  ChartNote(kind: ChartNoteKind.label, text: "Champions", who: "Arsenal"),
  ChartNote(
      kind: ChartNoteKind.callout, text: "A record", who: "Chelsea", off: true),
  ChartNote(kind: ChartNoteKind.arrow, text: "Rising", who: "Spurs"),
  ChartNote(
      kind: ChartNoteKind.bracket,
      text: "Six points",
      who: "Arsenal",
      whom: "Chelsea"),
];

/// _series are three lines, the first with every drawing override of its
/// own (a bar among lines, its width, corners, points, numbers, fade,
/// band, dashes, delay and panel), the second hidden and dotted, and a gap
/// in each.
const _series = [
  ChartSeries(
      name: "Points",
      color: Color(0xFF3D7EFF),
      values: [46, 40, missingValue, 44, 31],
      type: ChartType.bar,
      numbers: ChartNumbers(style: NumberStyle.plain, decimals: 0),
      gradient: GradientSpec(to: Color(0xFF102040), angle: 90, radial: true),
      band: true,
      lineStyle: ChartLineStyle.dashed,
      width: 4,
      delay: 0.5,
      corner: 6,
      smooth: true,
      points: false,
      pointSize: 5,
      pointColor: Color(0xFFFFEB3B),
      backdrop: ChartBackdrop(
          on: true,
          height: 1.5,
          width: 0.8,
          fill: Color(0x44FFFFFF),
          border: Color(0xFF808080),
          radius: 3,
          borderWidth: 1,
          grow: ChartBackdropGrow.bottom)),
  ChartSeries(
      name: "Won",
      color: Color(0xFFFFB020),
      values: [14, 12, 8, missingValue, 9],
      hidden: true,
      lineStyle: ChartLineStyle.dotted),
  ChartSeries(
      name: "Drawn",
      color: Color(0xFF2FD3A0),
      values: [4, 4, 5, 5, missingValue]),
];

/// fullChart is [chart] with every field a chart saves away from what a
/// new one has: an area chart drawn as shares, overlaid by a bar series,
/// with its design, key, numbers, labels, highlights, notes, steps,
/// arrival and colours all set.
///
/// Its sheet is left unset: the chart in data_samples.dart views one with
/// every link field. Its animation's flipOrder is not saved (it is how
/// [ChartAnimation.leaving] runs), so it stays as made.
ChartElement fullChart(ChartElement chart) => chart.copyWith(
      type: ChartType.area,
      data: const ChartData(
          categories: ["Arsenal", "Chelsea", "Spurs", "Liverpool", "Villa"],
          series: _series,
          estimated: [true, false, true, true, false]),
      fromTable: const TableLink(
          tableId: "old-table", categoryColumn: 1, valueColumns: [2, 3]),
      title: "Points by club",
      description: "After eighteen games",
      titleBox: const ChartLabel(x: 0.05, y: 0.03, width: 0.9, height: 0.12),
      descriptionBox: const ChartLabel(
          show: false, x: 0.05, y: 0.16, width: 0.6, height: 0.08),
      body: const ChartBody(x: 0.04, y: 0.2, width: 0.92, height: 0.75),
      animation: const ChartAnimation(
          preset: ChartAnimationPreset.grow,
          exit: ChartAnimationPreset.fadeIn,
          exitInOrder: true,
          gap: 0.8,
          ease: ChartEase.bounce,
          length: 48,
          seriesInTurn: true,
          loop: ElementLoop(
              preset: LoopPreset.shimmer,
              cycle: 36,
              gap: 6,
              repeats: 3,
              strength: 0.7,
              ease: ChartEase.easeInOut,
              colour: PaintSpec(Color(0xFFFFD54F)),
              band: 0.4,
              angle: 35,
              from: 12,
              to: 90)),
      legend: const ChartLegend(
          placement: LegendPlacement.right,
          vertical: true,
          scale: 1.4,
          spacing: 2,
          values: true,
          separator: " = ",
          x: 0.72,
          y: 0.18),
      floatingLabels: true,
      descriptionSpec: const TextSpec(fontSize: 15, italic: true),
      xAxisLabel: "Club",
      yAxisLabel: "Points",
      showGrid: false,
      showAxes: false,
      showXLabels: false,
      showYLabels: false,
      xLabelSize: 18,
      xLabelColor: const Color(0xFFB0BEC5),
      yLabelSize: 12,
      yLabelColor: const Color(0xFF90A4AE),
      xLabelGap: 6,
      yLabelGap: -4,
      showXTitle: false,
      showYTitle: false,
      showLegend: true,
      showValues: true,
      gridColor: const Color(0x55102030),
      axisColor: const Color(0xCC203040),
      riseColor: const Color(0xFF00C853),
      sliceColors: const [Color(0xFF8E24AA), Color(0xFF43A047)],
      fallColor: const Color(0xFFD50000),
      axisSteps: 6,
      logScale: true,
      numbers: const ChartNumbers(
          style: NumberStyle.compact,
          decimals: 2,
          separators: false,
          before: "£",
          after: "pts"),
      axisNumbers:
          const ChartNumbers(style: NumberStyle.thousands, decimals: 0),
      axisSpec: const TextSpec(fontSize: 13, weight: 500),
      axisGap: 10,
      box: const BoxSpec(
          fill: Color(0xFF14161A),
          borderWidth: 2,
          borderRadius: 12,
          padding: 20,
          padT: 14),
      titleSpec:
          const TextSpec(fontSize: 32, weight: 800, fontFamily: "Oswald"),
      labelSpec: const TextSpec(fontSize: 14, weight: 300),
      valueSpec: const TextSpec(fontSize: 12, weight: 700, italic: true),
      yMin: 0,
      yMax: 60,
      barGap: 0.2,
      barRadius: 8,
      barFloor: 2,
      innerRadius: 0.4,
      centreLabel: "{total}",
      pictoShape: PictoShape.coin,
      pictoCount: 20,
      showPoints: true,
      pointSize: 6,
      pointColor: const Color(0xFFFF7043),
      strokeWidth: 5,
      smooth: true,
      highlights: _highlights,
      notes: _notes,
      play: 2.5,
      steps: const [
        ChartStep(name: "Start", title: "Where it began", at: "16 Aug"),
        ChartStep(
            name: "Turn",
            title: "The turn",
            highlights: [
              ChartHighlight(who: "Chelsea", colour: Color(0xFF00ACC1)),
              ChartHighlight(reach: ChartReach.top, n: 2, fade: true),
            ],
            notes: [
              ChartNote(text: "Halfway", value: 30),
              // A line at no value is at the average.
              ChartNote(text: "Average"),
              ChartNote(kind: ChartNoteKind.arrow, who: "Spurs"),
            ],
            at: "1 Jan"),
        ChartStep(name: "End", title: "The finish"),
      ],
      stepAt: 1,
      follow: ChartStepsFollow.marks.name,
      panel: const Color(0xFF0B0D10),
      style: "Broadcast",
      design: const ChartDesign(
          track: true,
          valuesInside: true,
          labelsAbove: true,
          step: true,
          quadrants: true,
          trend: true,
          connect: true,
          half: true,
          gaps: true,
          mode: "share",
          even: true),
    );
