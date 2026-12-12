import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart'
    show VectorCue;
import 'package:bruig/plugin_system/canvas/model/motion.dart' show MotionKind;
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';

// layer_timing.dart is a picture arriving a layer at a time: each layer
// cued after, with or a gap from the one under it, and the whole fitted to
// the picture's arrival.

/// layerNaturalTimes is each layer's (start, length) in its own frames
/// before fitting: starts by cue from the bottom's, lengths or [span].
List<(double, double)> layerNaturalTimes(List<ImageLayer> stack, int span) {
  var natural = <(double, double)>[];
  for (var (i, l) in stack.indexed) {
    var length = math.max(1, l.cueLength ?? span).toDouble();
    var start = 0.0;
    if (i > 0) {
      var (before, took) = natural[i - 1];
      start = switch (l.cue) {
        VectorCue.together => before,
        // A layer is never set to a time (see PartsCard): as after.
        VectorCue.after || VectorCue.at => before + took,
        VectorCue.gap => math.max(before, before + took + l.cueGap),
      };
    }
    natural.add((start, length));
  }
  return natural;
}

/// _layerNaturalLength is how many of their own frames [stack]'s layers
/// take, first start to last finish.
double _layerNaturalLength(List<ImageLayer> stack, int span) {
  var times = layerNaturalTimes(stack, span);
  if (times.isEmpty) return span.toDouble();
  return times.map((t) => t.$1 + t.$2).reduce(math.max);
}

/// layerTimes is each layer's (start, length) in frames from the arrival's
/// start, the whole scaled to fit the arrival's [span].
List<(double, double)> layerTimes(List<ImageLayer> stack, int span) {
  var natural = layerNaturalTimes(stack, span);
  if (natural.isEmpty) return natural;
  var whole = _layerNaturalLength(stack, span);
  var k = whole <= 0 ? 1.0 : span / whole;
  return [for (var (s, l) in natural) (s * k, l * k)];
}

/// imageArrivalSpan is where [e]'s arrival starts on the timeline and how
/// many frames it takes at [rate], or null with none. See own_motion.dart.
(int, int)? imageArrivalSpan(ImageElement e, int rate) =>
    ownSpan(e, MotionKind.arrive, rate);

/// withLayerTimingBaked is [e] with its layers' timing written out in
/// timeline frames as it plays (lengths set, gaps scaled by the arrival's
/// stretch), so an edit to one layer is in frames that can be seen.
ImageElement withLayerTimingBaked(ImageElement e, int rate) {
  var span = imageArrivalSpan(e, rate)?.$2;
  if (span == null) return e;
  var stack = e.stack;
  var whole = _layerNaturalLength(stack, span);
  var k = whole <= 0 ? 1.0 : span / whole;
  return e.withLayers([
    for (var l in stack)
      l.copyWith(
          cueLength: math.max(1, ((l.cueLength ?? span) * k).round()),
          cueGap: (l.cueGap * k).round())
  ]);
}

/// withLayerSpanFitted is [e] with its arrival covering every layer's.
ImageElement withLayerSpanFitted(ImageElement e, int rate) {
  var arrival = imageArrivalSpan(e, rate);
  if (arrival == null) return e;
  var (at, span) = arrival;
  var whole = _layerNaturalLength(e.stack, span).round();
  if (whole == span || whole < 1) return e;
  return withOwnSpan(e, MotionKind.arrive, at, at + whole, rate)
      as ImageElement;
}

/// withLayerStartAt is [e] with layer [index] (not the first) cued to start
/// [start] layer frames into the arrival, never before the layer under it.
ImageElement withLayerStartAt(ImageElement e, int index, int start, int span) {
  var stack = e.stack;
  if (index <= 0 || index >= stack.length) return e;
  var (before, took) = layerNaturalTimes(stack, span)[index - 1];
  var end = (before + took).round();
  var id = stack[index].id;
  if (start <= before.round()) {
    return e.withLayer(
        id, (l) => l.copyWith(cue: VectorCue.together, cueGap: 0));
  }
  if (start == end) {
    return e.withLayer(id, (l) => l.copyWith(cue: VectorCue.after, cueGap: 0));
  }
  return e.withLayer(
      id, (l) => l.copyWith(cue: VectorCue.gap, cueGap: start - end));
}

ImageElement withLayerLength(ImageElement e, int index, int length) {
  var stack = e.stack;
  if (index < 0 || index >= stack.length) return e;
  return e.withLayer(
      stack[index].id, (l) => l.copyWith(cueLength: math.max(1, length)));
}

/// layersSequenced is whether [stack] comes in a layer at a time.
bool layersSequenced(List<ImageLayer> stack) =>
    stack.skip(1).any((l) => l.cue != VectorCue.together) ||
    stack.any((l) => l.cueLength != null);

/// withLayersStaggered is [e] with its layers coming in bottom first, each
/// starting a third of [span] before the one under it finishes.
ImageElement withLayersStaggered(ImageElement e, int span) {
  var overlap = -(span / 3).round();
  return e.withLayers([
    for (var (i, l) in e.stack.indexed)
      i == 0
          ? l.copyWith(cue: VectorCue.together, cueGap: 0, clearCueLength: true)
          : l.copyWith(
              cue: VectorCue.gap, cueGap: overlap, clearCueLength: true)
  ]);
}

ImageElement withLayersTogether(ImageElement e) => e.withLayers([
      for (var l in e.stack)
        l.copyWith(cue: VectorCue.together, cueGap: 0, clearCueLength: true)
    ]);
