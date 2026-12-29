// chart_design.dart is how a chart's marks are drawn beyond its type: the
// gallery designs' choices, kept apart so the chart's list stays readable.
// Each is off unless a design or the Charts tab turns it on.

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';

class ChartDesign {
  /// track draws a pale full-length bar behind each bar, so a bar reads as
  /// so much of the whole filled (a poster's "track bars").
  final bool track;

  /// valuesInside writes each bar's value inside its end, in an ink that
  /// reads on it, rather than past it.
  final bool valuesInside;

  /// labelsAbove puts a sideways bar's name on its own line above it, so a
  /// long name gets the whole width.
  final bool labelsAbove;

  /// step draws a line flat then straight up: for values that jump.
  final bool step;

  /// quadrants splits a scatter in four at its averages, with dashed lines.
  final bool quadrants;

  /// trend draws a scatter's straight trend line through its points.
  final bool trend;

  /// connect joins a scatter's points in the order of the rows.
  final bool connect;

  /// half draws a pie or doughnut as an arch, for shares of seats.
  final bool half;

  /// gaps leaves a gap between a pie's or doughnut's slices.
  final bool gaps;

  /// mode is which of its type's ways a chart is drawn, saved as the way's
  /// name (ChartWay.saved: a dumbbell's "gap" or "range"). Empty, or a name
  /// the type does not know, is its first; see ChartElement.way.
  final String mode;

  /// even spaces a timeline's events evenly in order, the time between them
  /// in the gaps ("12 yrs"), for dates bunched in one stretch.
  final bool even;

  const ChartDesign({
    this.track = false,
    this.valuesInside = false,
    this.labelsAbove = false,
    this.step = false,
    this.quadrants = false,
    this.trend = false,
    this.connect = false,
    this.half = false,
    this.gaps = false,
    this.mode = "",
    this.even = false,
  });

  bool get any =>
      track ||
      valuesInside ||
      labelsAbove ||
      step ||
      quadrants ||
      trend ||
      connect ||
      half ||
      gaps ||
      even ||
      mode.isNotEmpty;

  ChartDesign copyWith({
    bool? track,
    bool? valuesInside,
    bool? labelsAbove,
    bool? step,
    bool? quadrants,
    bool? trend,
    bool? connect,
    bool? half,
    bool? gaps,
    String? mode,
    bool? even,
  }) =>
      ChartDesign(
        track: track ?? this.track,
        valuesInside: valuesInside ?? this.valuesInside,
        labelsAbove: labelsAbove ?? this.labelsAbove,
        step: step ?? this.step,
        quadrants: quadrants ?? this.quadrants,
        trend: trend ?? this.trend,
        connect: connect ?? this.connect,
        half: half ?? this.half,
        gaps: gaps ?? this.gaps,
        mode: mode ?? this.mode,
        even: even ?? this.even,
      );

  Map<String, dynamic> toJson() => {
        if (track) "track": true,
        if (valuesInside) "valuesInside": true,
        if (labelsAbove) "labelsAbove": true,
        if (step) "step": true,
        if (quadrants) "quadrants": true,
        if (trend) "trend": true,
        if (connect) "connect": true,
        if (half) "half": true,
        if (gaps) "gaps": true,
        if (mode.isNotEmpty) "mode": mode,
        if (even) "even": true,
      };

  static ChartDesign fromJson(Object? j) {
    if (j is! Map) return const ChartDesign();
    bool b(String k) => j[k] == true;
    return ChartDesign(
      track: b("track"),
      valuesInside: b("valuesInside"),
      labelsAbove: b("labelsAbove"),
      step: b("step"),
      quadrants: b("quadrants"),
      trend: b("trend"),
      connect: b("connect"),
      half: b("half"),
      gaps: b("gaps"),
      mode: jsonString(j["mode"], ""),
      even: b("even"),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChartDesign &&
      other.track == track &&
      other.valuesInside == valuesInside &&
      other.labelsAbove == labelsAbove &&
      other.step == step &&
      other.quadrants == quadrants &&
      other.trend == trend &&
      other.connect == connect &&
      other.half == half &&
      other.gaps == gaps &&
      other.mode == mode &&
      other.even == even;

  @override
  int get hashCode => Object.hash(track, valuesInside, labelsAbove, step,
      quadrants, trend, connect, half, gaps, mode, even);
}
