import 'package:flutter/material.dart' show Icons, IconData;

// image_tools.dart is the tools of a picture's panel: what each shelf
// holds, what a press with each tool does, and how a mask being worked on is
// shown. Plain values the panel lays out, the controller holds as the tool in
// hand, and the stage asks of a press.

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
