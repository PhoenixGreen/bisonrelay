import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/ui/canvas_align.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:flutter/material.dart' show Icons, IconData;

// image_editing.dart is the tools for a picture made of layers, and the
// changes they make to its stack. The stack's model is in
// model/elements/image_layers.dart.

/// PositionTool is a tile on the Position section's shelf, opening its own
/// settings: place and size, mirror, fit, cut shape, warp.
enum PositionTool {
  place("Place", Icons.open_with),
  flip("Flip", Icons.flip),
  fit("Fit", Icons.fit_screen_outlined),
  shape("Shape", Icons.category_outlined),
  warp("Warp", Icons.grid_4x4);

  final String label;
  final IconData icon;
  const PositionTool(this.label, this.icon);
}

/// FrameTool is one of the Frame section's tools: the whole image's place
/// and size, its content's behaviour, its cut shape, background and border.
enum FrameTool {
  image("Image", "Where the whole image is, and how big", Icons.open_with),
  content(
      "Content",
      "Content: when the frame is resized, and what runs past it",
      Icons.fit_screen_outlined),
  shape("Shape", "Frame shape", Icons.category_outlined),
  box("Background", "Background and border", Icons.format_color_fill);

  final String label;

  /// about is its name in full, for its tooltip and over its settings.
  final String about;
  final IconData icon;
  const FrameTool(this.label, this.about, this.icon);
}

/// ToolSection is the section of a picture's panel whose shelf holds a
/// tool.
enum ToolSection {
  /// none is on no shelf: Move is what is in hand when nothing else is.
  none,

  /// mask is the Mask section's: what of a layer shows.
  mask,

  /// retouch is the Retouch section's, and a paint layer's second shelf.
  retouch,

  /// paint is a paint layer's.
  paint,
}

/// ImageTool is what a press on a picture being edited does. What a tool
/// is, here, is all the panel and the stage ask of it: a new tool is one
/// entry, on its section's shelf in the order listed.
enum ImageTool {
  /// move picks the layer under the press and moves, resizes or turns it --
  /// or, on the base picture, moves it about inside its frame.
  move("Move", "V", "Move", Icons.open_with, ToolSection.none),

  /// crop trims the picked picture's edges by the amounts in its settings.
  crop("Crop", "C", "Crop", Icons.crop, ToolSection.mask, settingsOnly: true),

  /// edge shapes the mask's edge -- softened, moved out or in, smoothed,
  /// hardened, its old background's tint taken out. Its settings are the
  /// whole of it: a press on the picture moves it, as Crop's does.
  edge("Edge", "K", "Edge", Icons.deblur, ToolSection.mask,
      settingsOnly: true, framedToo: true),

  /// subject finds the subject of the picked layer's picture: a click picks
  /// the one there, Shift adds it, Option takes it away.
  subject("Select subject", "W", "Subject", Icons.person_search_outlined,
      ToolSection.mask,
      readsPixels: true),

  /// quick grows what is brushed over out to the edges near it: a stroke
  /// over a shirt takes in the shirt.
  quick("Quick select", "Q", "Quick", Icons.auto_fix_normal_outlined,
      ToolSection.mask,
      readsPixels: true, ringed: true),

  /// refine is brushed along a soft edge -- hair, fur -- and works out how
  /// much of each pixel there is the subject from its colours.
  refine("Refine edge", "R", "Refine", Icons.blur_on, ToolSection.mask,
      readsPixels: true, ringed: true),

  /// brush paints the mask: away, or back.
  brush("Mask brush", "B", "Brush", Icons.brush_outlined, ToolSection.mask,
      ringed: true, framedToo: true),

  /// lasso takes away, or puts back, whatever a line drawn round it holds.
  lasso("Lasso", "L", "Lasso", Icons.gesture, ToolSection.mask,
      framedToo: true),

  /// fade fades the picture out across a dragged line, or out from a middle.
  fade("Gradient", "G", "Fade", Icons.gradient, ToolSection.mask,
      framedToo: true),

  /// paint lays colour on a paint layer -- making one, where the layer
  /// picked is not one -- and erase takes it off.
  paint("Paint brush", "P", "Paint", Icons.brush, ToolSection.paint,
      ringed: true),
  erase("Eraser", "E", "Erase", Icons.auto_fix_off_outlined, ToolSection.paint,
      ringed: true),

  /// clone copies from where Option-click chose, heal fills a spot from what
  /// is round it, dodge lightens (Option burns): all on the picture picked.
  clone("Clone", "S", "Clone", Icons.copy_all, ToolSection.retouch,
      ringed: true),
  heal("Spot heal", "J", "Heal", Icons.healing, ToolSection.retouch,
      ringed: true),
  dodge("Dodge and burn", "O", "Light", Icons.exposure, ToolSection.retouch,
      ringed: true),
  soften("Blur brush", "U", "Blur", Icons.blur_circular, ToolSection.retouch,
      ringed: true),
  sharpen("Sharpen", "Y", "Sharpen", Icons.details, ToolSection.retouch,
      ringed: true),
  smudge("Smudge", "M", "Smudge", Icons.touch_app_outlined, ToolSection.retouch,
      ringed: true);

  final String label;

  /// key is the letter that takes it up.
  final String key;

  /// short is its name on its tile, where there is room for a word.
  final String short;

  /// icon is on its tile and the canvas's hint.
  final IconData icon;

  /// section is the panel section whose shelf holds it.
  final ToolSection section;

  /// settingsOnly is whether the tool is all in its settings: a press on
  /// the picture moves it, as Move's does, rather than marking it.
  final bool settingsOnly;

  /// readsPixels is whether it looks at a picture's pixels, so has nothing
  /// to work on in a layer over the frame (an adjustment, a texture, a
  /// colour or paint).
  final bool readsPixels;

  /// ringed is whether it is a round brush, shown by a ring round the
  /// pointer as large as it paints.
  final bool ringed;

  /// framedToo is whether a layer over the frame offers it as well as a
  /// picture.
  final bool framedToo;

  const ImageTool(this.label, this.key, this.short, this.icon, this.section,
      {this.settingsOnly = false,
      this.readsPixels = false,
      this.ringed = false,
      this.framedToo = false});

  /// masks is whether a press with the tool marks the picked layer's mask.
  bool get masks => section == ToolSection.mask && !settingsOnly;

  /// paints is whether the tool lays strokes, of paint or of retouching.
  bool get paints =>
      section == ToolSection.paint || section == ToolSection.retouch;

  /// retouches is whether the tool works on a picture, not a paint layer.
  bool get retouches => section == ToolSection.retouch;
}

/// maskTools, framedMaskTools, retouchTools and paintTools are the tools
/// on each section's shelf, in the order listed: a picture's mask, a layer
/// over the frame's mask, retouching and paint.
final List<ImageTool> maskTools = _shelf((t) => t.section == ToolSection.mask);
final List<ImageTool> framedMaskTools =
    _shelf((t) => t.section == ToolSection.mask && t.framedToo);
final List<ImageTool> retouchTools =
    _shelf((t) => t.section == ToolSection.retouch);
final List<ImageTool> paintTools =
    _shelf((t) => t.section == ToolSection.paint);

List<ImageTool> _shelf(bool Function(ImageTool) on) =>
    List.unmodifiable(ImageTool.values.where(on));

/// MaskView is how a mask being worked on is shown on the canvas.
enum MaskView {
  result("As it will look", "Picture"),

  /// overlay shows what is hidden in red, against what it is cut from.
  overlay("Red over hidden", "Red overlay"),

  /// grey is the mask alone: white kept, black hidden.
  grey("Black and white", "Black and white");

  final String label;

  /// short is its name side by side with the others.
  final String short;
  const MaskView(this.label, this.short);
}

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
/// the copy's id. A picture layer's copy is nudged so it is seen to be two.
(ImageElement, String)? withLayerCopied(ImageElement e, String id) {
  var layer = e.layerById(id);
  if (layer == null || layer.isBase) return null;
  var copy = ImageLayer.fromJson(layer.toJson())!;
  copy = copy.copyWith(id: _freshId(e));
  if (copy.kind == LayerKind.picture) {
    copy = copy.placed(copy.place.translate(20, 20), turn: copy.turn);
  }
  return (withLayerAdded(e, copy, above: id), copy.id);
}

String _freshId(ImageElement e) {
  var n = e.stack.length;
  while (e.layerById("l$n") != null) {
    n++;
  }
  return "l$n";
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
ImageElement withLayersAligned(
    ImageElement e, List<String> ids, CanvasAlign align) {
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
    var by = align.offset(box, _seen(l, inner));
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
