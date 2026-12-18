import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';

// layer_stack.dart is a picture's stack of layers changed as a whole: a
// layer added, taken out, copied or moved up and down, and picture layers
// moved, lined up and spread inside the frame. The layers themselves are in
// image_layers.dart.

/// withLayerAdded is [e] with [layer] put in just above the layer [above],
/// or at the top where there is no such layer.
ImageElement withLayerAdded(ImageElement e, ImageLayer layer, {String? above}) {
  var stack = [...e.stack];
  var at = above == null ? -1 : stack.indexWhere((l) => l.id == above);
  stack.insert(at < 0 ? stack.length : at + 1, layer);
  return e.withLayers(_clipFixed(stack));
}

/// withoutLayer is [e] without the layer [id]. The base layer stays: it is
/// the element's picture, emptied by "Take the picture out" instead.
ImageElement withoutLayer(ImageElement e, String id) {
  if (id == baseLayerId) return e;
  return e.withLayers(_clipFixed([
    for (var l in e.stack)
      if (l.id != id) l
  ]));
}

/// withLayerCopied is [e] with a copy of the layer [id] just above it, and
/// the copy's id, which is fresh as every new layer's is. A picture layer's
/// copy is nudged so it is seen to be two.
({ImageElement element, String id})? withLayerCopied(
    ImageElement e, String id) {
  var layer = e.layerById(id);
  if (layer == null || layer.isBase) return null;
  var copy = ImageLayer.fromJson(layer.toJson())!;
  copy = copy.copyWith(id: newElementId());
  if (copy.kind == LayerKind.picture) {
    copy = copy.placed(copy.place.translate(20, 20), turn: copy.turn);
  }
  return (element: withLayerAdded(e, copy, above: id), id: copy.id);
}

/// withLayerMoved is [e] with the layer at [from] moved to [to], both
/// counted back to front.
ImageElement withLayerMoved(ImageElement e, int from, int to) {
  var stack = [...e.stack];
  if (from < 0 || from >= stack.length) return e;
  to = to.clamp(0, stack.length - 1);
  if (from == to) return e;
  var layer = stack.removeAt(from);
  stack.insert(to, layer);
  return e.withLayers(_clipFixed(stack));
}

/// _clipFixed takes the clip off the bottom layer: with nothing under it,
/// it would show a clip it does not have.
List<ImageLayer> _clipFixed(List<ImageLayer> stack) {
  if (stack.isEmpty || !stack.first.clip) return stack;
  return [stack.first.copyWith(clip: false), ...stack.skip(1)];
}

/// _seen is where [layer] shows in a frame [inner]: its rectangle, or the
/// box round it once it is turned, which is what an eye lines up.
Rect _seen(ImageLayer layer, Rect inner) {
  var r = layerRect(inner, layer.place);
  if (layer.turn == 0) return r;
  var a = layer.turn * math.pi / 180;
  var c = math.cos(a).abs(), s = math.sin(a).abs();
  return Rect.fromCenter(
      center: r.center,
      width: r.width * c + r.height * s,
      height: r.width * s + r.height * c);
}

/// _shifted is [e] with the layer [id] moved by [by], in the frame's units.
ImageElement _shifted(ImageElement e, Rect inner, String id, Offset by) =>
    e.withLayer(
        id,
        (l) => l.placed(layerPlace(inner, layerRect(inner, l.place).shift(by)),
            turn: l.turn));

/// withLayersMoved is [e] with the layers [ids] moved by [by], in the
/// canvas's units -- what the arrow keys do to the layers picked.
ImageElement withLayersMoved(ImageElement e, List<String> ids, Offset by) {
  var inner = e.box.inner(e.bounds);
  if (inner.isEmpty) return e;
  var next = e;
  for (var id in ids) {
    if (next.layerById(id)?.kind == LayerKind.picture) {
      next = _shifted(next, inner, id, by);
    }
  }
  return next;
}

/// withLayersAligned lines the layers [ids] of [e] up on an edge or middle
/// of the box round them all, so the outermost stay put, as for elements.
/// [lineUp] is how far a layer seen at [at] moves to line up with [box]:
/// which way of lining up is the editor's choice, not the picture's.
ImageElement withLayersAligned(ImageElement e, List<String> ids,
    Offset Function(Rect box, Rect at) lineUp) {
  var inner = e.box.inner(e.bounds);
  var layers = [
    for (var id in ids)
      if (e.layerById(id) case var l?) l
  ];
  if (layers.length < 2 || inner.isEmpty) return e;
  var box =
      layers.map((l) => _seen(l, inner)).reduce((a, b) => a.expandToInclude(b));
  var next = e;
  for (var l in layers) {
    var by = lineUp(box, _seen(l, inner));
    if (by != Offset.zero) next = _shifted(next, inner, l.id, by);
  }
  return next;
}

/// withLayersSpread puts even gaps (not even middles) between the layers
/// [ids] of [e], the two on the ends staying put, as for elements.
ImageElement withLayersSpread(ImageElement e, List<String> ids, bool across) {
  var inner = e.box.inner(e.bounds);
  var layers = [
    for (var id in ids)
      if (e.layerById(id) case var l?) l
  ];
  if (layers.length < 3 || inner.isEmpty) return e;
  double start(Rect r) => across ? r.left : r.top;
  double size(Rect r) => across ? r.width : r.height;
  layers
      .sort((a, b) => start(_seen(a, inner)).compareTo(start(_seen(b, inner))));
  var first = _seen(layers.first, inner), last = _seen(layers.last, inner);
  var span = (across ? last.right : last.bottom) - start(first);
  var filled = layers.fold<double>(0, (sum, l) => sum + size(_seen(l, inner)));
  var gap = (span - filled) / (layers.length - 1);
  var next = e;
  var at = start(first);
  for (var l in layers) {
    var r = _seen(l, inner);
    var shift = at - start(r);
    if (shift != 0) {
      next = _shifted(
          next, inner, l.id, across ? Offset(shift, 0) : Offset(0, shift));
    }
    at += size(r) + gap;
  }
  return next;
}
