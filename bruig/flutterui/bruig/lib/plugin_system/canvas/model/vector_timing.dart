import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart' show MotionKind;
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';
import 'package:bruig/plugin_system/canvas/model/vector_drawn.dart';
import 'package:bruig/plugin_system/canvas/model/vector_groups.dart';

// vector_timing.dart is when a drawing's shapes come in as it arrives: each
// group's start and length from its cue (VectorCue), fitted into the
// arrival, and the edits that set them. The painter, the timeline's lanes
// and the Parts card all go by it.

/// naturalTimes is when each of [shapes]' groups comes in, in its own frames,
/// before the arrival is fitted round them all: its start, counted from the
/// first, and its length (its own, or the drawing's [span]). With the one
/// before, it starts as that one starts; after it, as that one finishes;
/// after a gap, that many frames later (earlier if negative). See VectorCue.
List<(double, double)> naturalTimes(List<VectorShape> shapes, int span) {
  var out = <(double, double)>[];
  for (var (i, d) in vectorDrawn(shapes).indexed) {
    var s = d.style;
    var length = math.max(1, s.cueLength ?? span).toDouble();
    var start = 0.0;
    if (i > 0) {
      var (before, took) = out[i - 1];
      start = switch (s.cue) {
        VectorCue.together => before,
        VectorCue.after => before + took,
        VectorCue.gap => math.max(before, before + took + s.cueGap),
        VectorCue.at => s.cueAt.toDouble(),
      };
    }
    out.add((start, length));
  }
  return out;
}

/// naturalLength is how many of their own frames [shapes] take to come in,
/// first start to last finish.
double naturalLength(List<VectorShape> shapes, int span) {
  var times = naturalTimes(shapes, span);
  if (times.isEmpty) return span.toDouble();
  return times.map((t) => t.$1 + t.$2).reduce(math.max);
}

/// cueTimes is when each of [shapes]' groups comes in, in frames from the
/// start of the drawing's arrival, all fitted into its [span]: stretching
/// the arrival stretches them alike. See naturalTimes.
List<(double, double)> cueTimes(List<VectorShape> shapes, int span) {
  var times = naturalTimes(shapes, span);
  // Set in time, they are real frames: not fitted to the arrival.
  if (vectorTimed(shapes)) return times;
  var whole = naturalLength(shapes, span);
  var k = whole <= 0 ? 1.0 : span / whole;
  return [for (var (start, length) in times) (start * k, length * k)];
}

/// cueStarts is the frame each group starts on -- see cueTimes.
List<double> cueStarts(List<VectorShape> shapes, int span) =>
    [for (var (start, _) in cueTimes(shapes, span)) start];

/// vectorTimed is whether any of [shapes] is set to a time of its own
/// (VectorCue.at): then every shape's times are real frames.
bool vectorTimed(List<VectorShape> shapes) =>
    shapes.any((s) => s.cue == VectorCue.at && s.combine == null);

/// sequenced is whether any of [shapes] comes in other than with the one
/// before -- whether the drawing comes in shape by shape rather than as one.
bool sequenced(List<VectorShape> shapes) {
  var groups = vectorDrawn(shapes);
  return vectorTimed(shapes) ||
      groups.skip(1).any((d) => d.style.cue != VectorCue.together) ||
      groups.any((d) => d.style.cueLength != null);
}

/// vectorArrivalSpan is where [e]'s arrival starts on the timeline and how
/// many frames it takes at [rate], or null where it has none. See
/// own_motion.dart.
(int, int)? vectorArrivalSpan(VectorElement e, int rate) =>
    ownSpan(e, MotionKind.arrive, rate);

/// withCue is [e] with group [group]'s cue and gap set.
VectorElement withCue(VectorElement e, int group,
    {VectorCue? cue, int? gap, int? at}) {
  var starts = groupStarts(e);
  if (group < 0 || group >= starts.length) return e;
  var i = starts[group];
  var s = e.shapes![i];
  return e.withShape(i, s.copyWith(cue: cue, cueGap: gap, cueAt: at));
}

/// withStagger brings [e]'s shapes in one after another, each starting a third
/// of the way before the one ahead ends and taking [span] of its own frames,
/// the whole fitted into the arrival (see cueTimes).
VectorElement withStagger(VectorElement e, int span) {
  var overlap = -(span / 3).round();
  var next = e;
  for (var (g, i) in groupStarts(e).indexed) {
    var s = next.shapes![i];
    next = next.withShape(
        i,
        g == 0
            ? s.copyWith(clearCueLength: true)
            : s.copyWith(
                cue: VectorCue.gap, cueGap: overlap, clearCueLength: true));
  }
  return next;
}

/// withCueLength is [e] with group [group] taking [length] frames to come in,
/// or, null, as long as the drawing's arrival.
VectorElement withCueLength(VectorElement e, int group, int? length) {
  var starts = groupStarts(e);
  if (group < 0 || group >= starts.length) return e;
  var i = starts[group];
  var s = e.shapes![i];
  return e.withShape(
      i,
      length == null
          ? s.copyWith(clearCueLength: true)
          : s.copyWith(cueLength: math.max(1, length)));
}

/// withStartAt starts group [group] (not the first) [start] frames into the
/// arrival, in the shapes' own frames, as the cue that puts it there: with the
/// one before, after it, or after a gap (negative to overlap), never before the
/// one before starts. [span] is the arrival. See withTimingBaked.
VectorElement withStartAt(VectorElement e, int group, int start, int span) {
  if (group <= 0) return e;
  var times = naturalTimes(e.shapes ?? const <VectorShape>[], span);
  if (group >= times.length) return e;
  var (before, took) = times[group - 1];
  var end = (before + took).round();
  if (start <= before.round()) {
    return withCue(e, group, cue: VectorCue.together);
  }
  if (start == end) return withCue(e, group, cue: VectorCue.after);
  return withCue(e, group, cue: VectorCue.gap, gap: start - end);
}

/// withTimingBaked writes [e]'s shape timing out in timeline frames as it
/// plays: each shape's length set and every gap scaled by how far the arrival
/// is stretched round them. Done before a shape's own timing changes, so the
/// change is in timeline frames.
VectorElement withTimingBaked(VectorElement e, int rate) {
  var shapes = e.shapes;
  var span = vectorArrivalSpan(e, rate)?.$2;
  if (shapes == null || shapes.isEmpty || span == null) return e;
  var whole = naturalLength(shapes, span);
  var k = whole <= 0 ? 1.0 : span / whole;
  var next = [...shapes];
  for (var start in groupStarts(e)) {
    var s = next[start];
    var length = (s.cueLength ?? span) * k;
    next[start] = s.copyWith(
        cueLength: math.max(1, length.round()), cueGap: (s.cueGap * k).round());
  }
  return e.copyWith(shapes: next);
}

/// withSpanFitted fits [e]'s arrival exactly to its shapes' coming in, so
/// their own frames are the timeline's. See withTimingBaked.
VectorElement withSpanFitted(VectorElement e, int rate) {
  var shapes = e.shapes;
  var arrival = vectorArrivalSpan(e, rate);
  if (shapes == null || arrival == null) return e;
  var (at, span) = arrival;
  var whole = naturalLength(shapes, span).round();
  if (whole == span || whole < 1) return e;
  return withOwnSpan(e, MotionKind.arrive, at, at + whole, rate)
      as VectorElement;
}
