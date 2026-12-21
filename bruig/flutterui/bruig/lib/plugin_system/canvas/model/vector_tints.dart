import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/vector_drawn.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

// vector_tints.dart is the tint brush's and the eraser's strokes laid on a
// drawing's shapes (VectorShape.tints and erasures): which shapes a brush
// lies over, a stroke laid on them, and cel shading's colours.

/// shapesUnder is the shapes of [e] that a brush [radius] wide at [at]
/// (drawing units) lies over, by fill or line, each as the first of its run
/// of combined shapes, which carries the run's tints and rub-outs.
Set<int> shapesUnder(VectorElement e, Offset at, double radius) {
  var shapes = e.shapes ?? const <VectorShape>[];
  var out = <int>{};
  var i = 0;
  for (var d in vectorDrawn(shapes)) {
    var s = d.style;
    if (s.hidden || s.locked) {
      i += d.members.length;
      continue;
    }
    var reach = radius + (s.stroke == null ? 0 : s.strokeWidth / 2);
    var outline = d.outline;
    if (outline.getBounds().inflate(reach).contains(at) &&
        ((s.fill != null && outline.contains(at)) ||
            nearOutline(outline, at, reach))) {
      out.add(i);
    }
    i += d.members.length;
  }
  return out;
}

/// withStrokeOn is [e] with [stroke] laid on each shape in [on], as a rub-out
/// where [rubOut], a tint otherwise. See VectorShape.tints.
VectorElement withStrokeOn(VectorElement e, Set<int> on, VectorTint stroke,
    {bool rubOut = false, int shade = 0}) {
  if (on.isEmpty) return e;
  var shapes = [...?e.shapes];
  for (var i in on) {
    if (i < 0 || i >= shapes.length) continue;
    var s = shapes[i];
    var mine = shade == 0 ? stroke : _shadedFor(s, stroke, shade);
    shapes[i] = rubOut
        ? s.copyWith(erasures: [...s.erasures, mine])
        : s.copyWith(tints: [...s.tints, mine]);
  }
  return e.copyWith(shapes: shapes);
}

/// shadeOf is [colour] shadowed ([shade] below nought), deeper and cooler, or
/// highlighted, lighter and warmer, as cel shading does. Seen by a test,
/// which checks a stroke takes the colour its shape's shade makes.
@visibleForTesting
Color shadeOf(Color colour, int shade) => shade < 0
    ? Color.lerp(colour, const Color(0xFF2A2140), 0.3)!
    : Color.lerp(colour, const Color(0xFFFFF6E8), 0.38)!;

/// _shadedFor is [stroke] in [s]'s own colour, shaded as [shade] says.
VectorTint _shadedFor(VectorShape s, VectorTint stroke, int shade) {
  var base = s.fill ?? s.stroke ?? const Color(0xFF808080);
  return VectorTint(
      points: stroke.points,
      paint: PaintSpec(shadeOf(base, shade)),
      width: stroke.width,
      soft: stroke.soft,
      line: stroke.line,
      fill: stroke.fill,
      erase: false);
}

/// hasTints and hasErasures are whether any shape of [e] carries a tint, or
/// a rub-out.
bool hasTints(VectorElement e) =>
    (e.shapes ?? const <VectorShape>[]).any((s) => s.tints.isNotEmpty);
bool hasErasures(VectorElement e) =>
    (e.shapes ?? const <VectorShape>[]).any((s) => s.erasures.isNotEmpty);

/// withoutTints and withoutErasures are [e] with every tint, or every
/// rub-out, taken off.
VectorElement withoutTints(VectorElement e) => e.copyWith(shapes: [
      for (var s in e.shapes ?? const <VectorShape>[])
        s.tints.isEmpty ? s : s.copyWith(tints: const []),
    ]);
VectorElement withoutErasures(VectorElement e) => e.copyWith(shapes: [
      for (var s in e.shapes ?? const <VectorShape>[])
        s.erasures.isEmpty ? s : s.copyWith(erasures: const []),
    ]);
