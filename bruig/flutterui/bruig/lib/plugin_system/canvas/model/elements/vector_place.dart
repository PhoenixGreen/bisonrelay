import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/sprite_frames.dart'
    show shapesBounds;

// vector_place.dart puts one drawing inside another: an icon from the
// library laid among a diagram's own shapes, so the diagram is one element.
// Its shapes are sized and centred where asked and joined into one Layers
// row (VectorShape.layer), so they pick, move and size as one, each keeping
// its own colours.

/// freshLayer is a layer name none of [shapes] uses.
String freshLayer(List<VectorShape> shapes) {
  var used = {for (var s in shapes) s.layer};
  var n = 1;
  while (used.contains("m$n")) {
    n++;
  }
  return "m$n";
}

/// placedShapes are [icon]'s shapes laid in [viewBox]: [share] of its
/// shorter side across their longer one, centred on [at] (its middle by
/// default), joined into layer [layer], the first named [name]. Empty
/// where the icon has nothing to show.
List<VectorShape> placedShapes(List<VectorShape> icon, Rect viewBox,
    {Offset? at,
    double share = 0.25,
    required String layer,
    String name = ""}) {
  var box = shapesBounds(icon);
  if (box == null || (box.width <= 0 && box.height <= 0)) return const [];
  var k = math.min(viewBox.width, viewBox.height) *
      share /
      math.max(box.width, box.height);
  var centre = at ?? viewBox.center;
  Offset move(Offset p) => centre + (p - box.center) * k;
  var out = [
    for (var s in icon)
      shapeMovedBy(s, move).copyWith(
        strokeWidth: s.strokeWidth * k,
        dash: s.dash == null ? null : [for (var d in s.dash!) d * k],
        label: s.label?.copyWith(
            at: move(s.label!.at),
            size: s.label!.size * k,
            width: s.label!.width * k),
        layer: layer,
        // A layer of its own: what it was combined with in its file stays
        // combined, but no tie to a skeleton it does not bring.
        bone: "",
      ),
  ];
  if (name.isNotEmpty) out[0] = out[0].copyWith(name: name);
  return out;
}
