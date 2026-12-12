import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_warp.dart';

export 'package:bruig/plugin_system/canvas/model/elements/image_warp.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/picture_look.dart';

export 'package:bruig/plugin_system/canvas/model/elements/picture_look.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

/// RemovalMode is how an image's background is taken out: [chromaKey] and
/// [cornerFlood] for a flat colour behind a logo or screenshot, [luminance]
/// for dark on light (a chart, a scan), [learn] for a photograph. All run on
/// the raw pixels in Dart, offline, with no model.
enum RemovalMode {
  none("None", "Leave the image as it is"),
  chromaKey("Colour key", "Remove everything close to one chosen colour"),
  cornerFlood("Flood from edges",
      "Remove the connected region touching the picture's edges"),
  luminance("By brightness", "Remove everything above or below a brightness"),

  /// learn works from marked examples. See BackgroundRemoval.hints.
  learn("Show it what to remove",
      "Mark some background and some subject, and it works out the rest");

  final String label;
  final String description;
  const RemovalMode(this.label, this.description);

  static RemovalMode fromName(String? name) => values.firstWhere(
        (m) => m.name == name,
        orElse: () => RemovalMode.none,
      );
}

/// ImageFit is how the picture sits in its box: our own, not BoxFit, so
/// saved documents need no other library's names; render/ maps them.
enum ImageFit {
  cover("Cover"),
  contain("Show whole"),
  stretch("Stretch");

  final String label;
  const ImageFit(this.label);

  static ImageFit fromName(String? name) =>
      values.firstWhere((f) => f.name == name, orElse: () => ImageFit.cover);
}

/// RemovalStroke is one sweep of the background-removal brush. Points are
/// fractions of the picture's width and height, the radius of its shorter
/// side, so a stroke stays put when the element is resized or recropped.
class RemovalStroke {
  final List<Offset> points;
  final double radius;

  /// hardness is how abruptly the stroke stops at its edge: 1 a cut disc,
  /// lower fading towards the rim.
  final double hardness;

  /// fill makes the stroke a boundary: all the picture's edge reaches
  /// without crossing it goes, whatever its colour.
  final bool fill;

  /// fillInside takes what the boundary encloses rather than what surrounds
  /// it, to cut a hole out of something rather than cut it free.
  final bool fillInside;

  /// snap makes the stroke cling: zero paints the whole disc; above it, a
  /// dab spreads only through pixels close in colour to the pointer's.
  final double snap;

  /// keep is true for a stroke that puts the picture back.
  final bool keep;

  const RemovalStroke({
    required this.points,
    required this.radius,
    required this.keep,
    this.hardness = 0.35,
    this.snap = 0,
    this.fill = false,
    this.fillInside = false,
  });

  RemovalStroke copyWith({List<Offset>? points}) => RemovalStroke(
        points: points ?? this.points,
        radius: radius,
        keep: keep,
        hardness: hardness,
        snap: snap,
        fill: fill,
        fillInside: fillInside,
      );

  Map<String, dynamic> toJson() => {
        // Flat pairs: a stroke is hundreds of points.
        "p": [
          for (var p in points) ...[p.dx, p.dy]
        ],
        "r": radius,
        if (keep) "keep": true,
        if (hardness != 0.35) "hard": hardness,
        if (snap > 0) "snap": snap,
        if (fill) "fill": true,
        if (fillInside) "inside": true,
      };

  // Its brush within what the panel sets (a radius of 0.005 to 0.6, cling
  // to 0.6), with room either side for what older builds set.
  factory RemovalStroke.fromJson(Map<String, dynamic> json) {
    var points = markPointsFromJson(json["p"]);
    return RemovalStroke(
      points: points,
      radius: jsonDouble(json["r"], 0.05).clamp(0.0005, 1.0),
      keep: jsonBool(json["keep"], false),
      hardness: jsonDouble(json["hard"], 0.35).clamp(0.0, 1.0),
      snap: jsonDouble(json["snap"], 0).clamp(0.0, 1.0),
      fill: jsonBool(json["fill"], false),
      fillInside: jsonBool(json["inside"], false),
    );
  }
}

/// BackgroundRemoval is the recipe, never the result: settings rather than
/// a cut-out bitmap, so the original stays whole, the settings can change,
/// and the document holds no second copy. The cut-out is recomputed when
/// the settings change and cached in memory (see [cacheKey]).
class BackgroundRemoval {
  final RemovalMode mode;

  /// keyColor is what [RemovalMode.chromaKey] matches against. Not put
  /// through mapColours: it must match the picture's own pixels, whatever
  /// the design's colours become.
  final Color keyColor;

  /// tolerance is how far from the key a pixel may be and still be removed,
  /// 0..1 across the RGB cube's diagonal.
  final double tolerance;

  /// softness feathers the cut-out's edge, in the tolerance's 0..1 units.
  final double softness;

  /// threshold is the brightness [RemovalMode.luminance] cuts at.
  final double threshold;

  /// invert swaps what is kept and what is removed.
  final bool invert;

  /// hints teach [RemovalMode.learn] (keep false background, keep true
  /// subject); unlike [strokes] they remove nothing themselves.
  final List<RemovalStroke> hints;

  /// strokes are the brush's marks, applied last so they have final say.
  final List<RemovalStroke> strokes;

  /// edge is how sharp a change has to be to stop [RemovalMode.cornerFlood]'s
  /// flood; [tolerance] stops it running away. Backgrounds are usually smooth
  /// and subjects have crisp outlines. Low values stop at the faintest change.
  final double edge;

  const BackgroundRemoval({
    this.mode = RemovalMode.none,
    this.keyColor = const Color(0xFFFFFFFF),
    this.tolerance = 0.45,
    this.softness = 0.04,
    this.edge = 0.09,
    this.strokes = const [],
    this.hints = const [],
    this.threshold = 0.85,
    this.invert = false,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = BackgroundRemoval();

  /// active is whether anything is taken out, by a method or the brush.
  bool get active => mode != RemovalMode.none || strokes.isNotEmpty;

  /// backgroundHints and subjectHints split [hints] by side.
  Iterable<RemovalStroke> get backgroundHints => hints.where((h) => !h.keep);
  Iterable<RemovalStroke> get subjectHints => hints.where((h) => h.keep);

  BackgroundRemoval copyWith({
    RemovalMode? mode,
    Color? keyColor,
    double? tolerance,
    double? softness,
    double? threshold,
    bool? invert,
    double? edge,
    List<RemovalStroke>? strokes,
    List<RemovalStroke>? hints,
  }) =>
      BackgroundRemoval(
        mode: mode ?? this.mode,
        keyColor: keyColor ?? this.keyColor,
        tolerance: tolerance ?? this.tolerance,
        softness: softness ?? this.softness,
        threshold: threshold ?? this.threshold,
        invert: invert ?? this.invert,
        edge: edge ?? this.edge,
        strokes: strokes ?? this.strokes,
        hints: hints ?? this.hints,
      );

  /// cacheKey identifies the cut-out, so the same treatment is shared; it
  /// holds the brush marks so a new stroke shows. See [_marksKey].
  String cacheKey(String assetId) => "$assetId|${mode.name}|"
      "${colorToJson(keyColor)}|$tolerance|$softness|$threshold|$invert|$edge|"
      "${_marksKey(strokes)}|${_marksKey(hints)}";

  /// _marksKey summarises brush marks by count and how far the last one has
  /// got: a key holding every point would be longer than the document.
  static String _marksKey(List<RemovalStroke> marks) => marks.isEmpty
      ? "0"
      : "${marks.length}:${marks.last.points.length}:"
          "${marks.last.points.isEmpty ? "" : marks.last.points.last}:"
          "${marks.last.keep}";

  Map<String, dynamic> toJson() => {
        "mode": mode.name,
        "key": colorToJson(keyColor),
        "tol": tolerance,
        "soft": softness,
        "thr": threshold,
        if (invert) "invert": true,
        "edge": edge,
        if (strokes.isNotEmpty)
          "strokes": [for (var stroke in strokes) stroke.toJson()],
        if (hints.isNotEmpty) "hints": [for (var hint in hints) hint.toJson()],
      };

  factory BackgroundRemoval.fromJson(Map<String, dynamic> json) =>
      BackgroundRemoval(
        mode: RemovalMode.fromName(jsonStr(json["mode"])),
        keyColor: colorFromJson(json["key"]),
        tolerance: jsonDouble(json["tol"], _defaults.tolerance).clamp(0.0, 1.0),
        softness: jsonDouble(json["soft"], _defaults.softness).clamp(0.0, 1.0),
        threshold: jsonDouble(json["thr"], _defaults.threshold).clamp(0.0, 1.0),
        invert: jsonBool(json["invert"], false),
        // The panel sets 0.005 to 0.5.
        edge: jsonDouble(json["edge"], _defaults.edge).clamp(0.0, 1.0),
        strokes: jsonObjects(json["strokes"], RemovalStroke.fromJson,
            most: maxRemovalStrokes),
        hints: jsonObjects(json["hints"], RemovalStroke.fromJson,
            most: maxRemovalStrokes),
      );
}

/// ImageFilterPreset is a look applied to the whole picture, each one
/// colour matrix; finer control is in tint, saturation and brightness.
enum ImageFilterPreset {
  none("None"),
  greyscale("Greyscale"),
  sepia("Sepia"),
  noir("Noir"),
  invert("Invert"),
  cool("Cool"),
  warm("Warm"),
  faded("Faded");

  final String label;
  const ImageFilterPreset(this.label);

  static ImageFilterPreset fromName(String? name) => values.firstWhere(
        (f) => f.name == name,
        orElse: () => ImageFilterPreset.none,
      );
}

/// OverlayBlend is how an overlay colour is laid over the picture: our own
/// names, so a saved document does not depend on BlendMode's.
enum OverlayBlend {
  none("None", BlendMode.dstIn),
  wash("Wash", BlendMode.srcOver),
  multiply("Multiply", BlendMode.multiply),
  screen("Screen", BlendMode.screen),
  overlay("Overlay", BlendMode.overlay),
  softLight("Soft light", BlendMode.softLight),
  hardLight("Hard light", BlendMode.hardLight),
  colour("Colour", BlendMode.color),
  luminosity("Luminosity", BlendMode.luminosity);

  final String label;
  final BlendMode flutter;
  const OverlayBlend(this.label, this.flutter);

  static OverlayBlend fromName(String? name) => values.firstWhere(
        (b) => b.name == name,
        orElse: () => OverlayBlend.none,
      );
}

/// OutlineStyle is where an outline sits relative to the edge it traces.
/// Not dashes: the edge is an alpha channel's, with no path to dash along.
enum OutlineStyle {
  outside("Outside", "The band sits outside the subject"),
  centred("Centred", "Half outside the edge and half in"),
  inside("Inside", "The band eats into the subject's own edge"),
  glow("Glow", "A soft halo rather than a line");

  final String label;
  final String description;
  const OutlineStyle(this.label, this.description);

  static OutlineStyle fromName(String? name) => values.firstWhere(
        (s) => s.name == name,
        orElse: () => OutlineStyle.outside,
      );
}

/// ImageOutline is a line traced round what is left of a picture (the
/// sticker look), along its alpha: a whole picture gets a border.
class ImageOutline {
  final Color color;

  /// width is in canvas units, so it keeps its weight on resize.
  final double width;

  final OutlineStyle style;

  /// feather fades the band out: 0 a hard line, 1 clear at its edge.
  final double feather;

  const ImageOutline({
    this.color = const Color(0xFFFFFFFF),
    this.width = 0,
    this.style = OutlineStyle.outside,
    this.feather = 0,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ImageOutline();

  /// on is whether it draws anything; a width of zero is the off switch.
  bool get on => width > 0 && color.a > 0;

  ImageOutline copyWith({
    Color? color,
    double? width,
    OutlineStyle? style,
    double? feather,
  }) =>
      ImageOutline(
        color: color ?? this.color,
        width: width ?? this.width,
        style: style ?? this.style,
        feather: feather ?? this.feather,
      );

  /// mapColours maps the outline's colour, shown only while it draws (as it
  /// is saved).
  ImageOutline mapColours(ColourMap f) {
    var next = f(color, shown: width > 0 && color.a > 0);
    return next == color ? this : copyWith(color: next);
  }

  Map<String, dynamic> toJson() => {
        "c": colorToJson(color),
        "w": width,
        "s": style.name,
        if (feather > 0) "f": feather,
      };

  factory ImageOutline.fromJson(Map<String, dynamic> json) => ImageOutline(
        color: colorFromJson(json["c"]),
        width: jsonDouble(json["w"], _defaults.width).clamp(0.0, 400.0),
        style: OutlineStyle.fromName(jsonStr(json["s"])),
        feather: jsonDouble(json["f"], _defaults.feather).clamp(0.0, 1.0),
      );
}

/// ImageCrop is which part of the picture is shown, in fractions of it so a
/// crop survives the picture being swapped for a larger copy.
class ImageCrop {
  final double left;
  final double top;
  final double right;
  final double bottom;

  const ImageCrop({
    this.left = 0,
    this.top = 0,
    this.right = 1,
    this.bottom = 1,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ImageCrop();

  bool get isWhole => left == 0 && top == 0 && right == 1 && bottom == 1;

  double get width => (right - left).clamp(0.01, 1);
  double get height => (bottom - top).clamp(0.01, 1);

  ImageCrop copyWith({
    double? left,
    double? top,
    double? right,
    double? bottom,
  }) =>
      ImageCrop(
        left: left ?? this.left,
        top: top ?? this.top,
        right: right ?? this.right,
        bottom: bottom ?? this.bottom,
      );

  Map<String, dynamic> toJson() =>
      {"l": left, "t": top, "r": right, "b": bottom};

  factory ImageCrop.fromJson(Map<String, dynamic> json) => ImageCrop(
        left: jsonDouble(json["l"], _defaults.left).clamp(0.0, 0.99),
        top: jsonDouble(json["t"], _defaults.top).clamp(0.0, 0.99),
        right: jsonDouble(json["r"], _defaults.right).clamp(0.01, 1.0),
        bottom: jsonDouble(json["b"], _defaults.bottom).clamp(0.01, 1.0),
      );
}

/// ImageFraming is where the picture sits in its frame and how much of it
/// shows, for [ImageFit.cover] only: [x] and [y] spend a covering picture's
/// slack (0 left or top, 1 right or bottom), and [zoom] above 1 makes slack
/// where there was none. Not [ImageCrop], which is about pixels: as
/// fractions of the slack, a reframed subject stays in shot when the
/// element changes shape.
class ImageFraming {
  /// x and y are how the slack is spent, 0.5 being the middle.
  final double x;
  final double y;

  /// zoom is 1 for just filling the frame, capped at 8.
  final double zoom;

  const ImageFraming({this.x = 0.5, this.y = 0.5, this.zoom = 1});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ImageFraming();

  bool get isDefault => x == 0.5 && y == 0.5 && zoom == 1;

  ImageFraming copyWith({double? x, double? y, double? zoom}) => ImageFraming(
        x: (x ?? this.x).clamp(0.0, 1.0),
        y: (y ?? this.y).clamp(0.0, 1.0),
        zoom: (zoom ?? this.zoom).clamp(1.0, 8.0),
      );

  Map<String, dynamic> toJson() => {"x": x, "y": y, "zoom": zoom};

  factory ImageFraming.fromJson(Map<String, dynamic> json) => ImageFraming(
        x: jsonDouble(json["x"], _defaults.x).clamp(0.0, 1.0),
        y: jsonDouble(json["y"], _defaults.y).clamp(0.0, 1.0),
        zoom: jsonDouble(json["zoom"], _defaults.zoom).clamp(1.0, 8.0),
      );
}

/// driftedFraming is [framing] [t] of the way through the Drift loop
/// [preset], which moves [amount] of the picture: how much closer a zoom
/// ends, or how much a pan is zoomed to have room to cross. The frame stays
/// put; the picture moves inside it.
ImageFraming driftedFraming(
    ImageFraming framing, LoopPreset preset, double amount, double t) {
  t = t.clamp(0.0, 1.0);
  var a = amount.clamp(0.0, 1.0);
  double across(double from, double to) => from + (to - from) * t;
  return switch (preset) {
    LoopPreset.driftIn => framing.copyWith(zoom: framing.zoom * (1 + a * t)),
    LoopPreset.driftOut =>
      framing.copyWith(zoom: framing.zoom * (1 + a * (1 - t))),
    // The camera moves left: the picture slides right under it, so the
    // part of it shown runs from its right towards its left.
    LoopPreset.driftLeft =>
      framing.copyWith(zoom: framing.zoom * (1 + a), x: across(1, 0)),
    LoopPreset.driftRight =>
      framing.copyWith(zoom: framing.zoom * (1 + a), x: across(0, 1)),
    LoopPreset.driftUp =>
      framing.copyWith(zoom: framing.zoom * (1 + a), y: across(1, 0)),
    LoopPreset.driftDown =>
      framing.copyWith(zoom: framing.zoom * (1 + a), y: across(0, 1)),
    _ => framing,
  };
}

/// driftPerStrength is how much of the picture a drift moves at 1.
const double driftPerStrength = 0.15;

/// ImageElement is a picture on the canvas, by [assetId]: the bytes live
/// once in the canvas asset store (storage/canvas_assets.dart).
class ImageElement extends CanvasElement {
  final String assetId;
  final ImageFit fit;
  final BoxSpec box;
  final BackgroundRemoval removal;

  /// tint, saturation, brightness, [filter], [overlay] and [blend] are its
  /// colours: see PictureColours, and [colours] for them as one.
  final Color tint;
  final double saturation;
  final double brightness;

  final ImageCrop crop;
  final ImageFraming framing;
  final ImageWarp warp;

  /// frame is the shape the picture is cut to (any a shape element can
  /// draw), or null for a rectangle.
  final ShapeKind? frame;

  final ImageFilterPreset filter;

  final ImageOutline outline;

  final Color overlay;

  final OverlayBlend blend;

  final ElementAnimation animation;

  /// layers are what the picture is composited from, back to front
  /// (image_layers.dart); the fields above are the base layer.
  final List<ImageLayer> layers;

  /// mask is what of the picture shows, after [removal] (image_mask.dart).
  final ImageMask mask;

  /// retouch is the retouching strokes done to the picture, in order, under
  /// its mask. See image_strokes.dart.
  final List<StrokeMark> retouch;

  /// scaleContent scales its layers with the frame; off, the frame resizes
  /// round them, each staying put on the page (see keptInPlace).
  final bool scaleContent;

  /// clip cuts everything in the picture to its frame. Off, nothing is cut
  /// and the frame grows to take in what is drawn past it (see grownToFit).
  final bool clip;

  const ImageElement(
    super.base, {
    this.assetId = "",
    this.fit = ImageFit.cover,
    this.box = const BoxSpec(padding: 0),
    this.removal = const BackgroundRemoval(),
    this.tint = const Color(0x00000000),
    this.saturation = 1,
    this.brightness = 1,
    this.crop = const ImageCrop(),
    this.framing = const ImageFraming(),
    this.warp = const ImageWarp(),
    this.frame,
    this.filter = ImageFilterPreset.none,
    this.outline = const ImageOutline(),
    this.overlay = const Color(0x00000000),
    this.blend = OverlayBlend.none,
    this.animation = const ElementAnimation(),
    this.layers = const [],
    this.mask = const ImageMask(),
    this.retouch = const [],
    this.scaleContent = false,
    this.clip = false,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ImageElement(ElementBase(id: ""));

  @override
  ElementKind get kind => ElementKind.image;

  @override
  Set<String> get assetIds => {
        if (assetId.isNotEmpty) assetId,
        ...box.assetIds,
        for (var layer in layers) ...?layer.look?.assetIds,
        // The mask's subject is a stored picture too.
        if (mask.subject.isNotEmpty) mask.subject,
      };

  /// stack is every layer, back to front, with exactly one base layer: if
  /// [layers] has none or several, one is put at the bottom.
  List<ImageLayer> get stack {
    if (layers.isEmpty) return const [ImageLayer.base];
    var bases = layers.where((l) => l.isBase).length;
    if (bases == 1) return layers;
    var others = [
      for (var l in layers)
        if (!l.isBase) l
    ];
    var base =
        layers.firstWhere((l) => l.isBase, orElse: () => ImageLayer.base);
    return [base, ...others];
  }

  bool get layered => layers.any((l) => !l.plain);

  /// cutsToFrame is whether what the picture draws is cut to its frame (its
  /// shape, its rounded corners, its box): a plain picture always is, one
  /// of layers as [clip] says.
  bool get cutsToFrame => !layered || clip;

  /// colours are what is done to the picture's colours, as one.
  PictureColours get colours => PictureColours(
      filter: filter,
      saturation: saturation,
      brightness: brightness,
      tint: tint,
      overlay: overlay,
      blend: blend);

  /// baseLook is the picture the base layer draws: the element's own, in
  /// the base layer's place. Its turn is the element's to give, so none.
  PictureLook get baseLook => PictureLook(
        assetId: assetId,
        fit: fit,
        removal: removal,
        colours: colours,
        crop: crop,
        framing: framing,
        warp: warp,
        frame: frame,
        outline: outline,
        mask: mask,
        retouch: retouch,
        place: stack.firstWhere((l) => l.isBase).place,
        keepsProportions: base.lockAspect,
      );

  /// withBaseLook is this element drawing [look] as its own picture. Its
  /// place and proportions are the base layer's and the box's, so the
  /// look's are not taken.
  ImageElement withBaseLook(PictureLook look) => copyWith(
        assetId: look.assetId,
        fit: look.fit,
        removal: look.removal,
        colours: look.colours,
        crop: look.crop,
        framing: look.framing,
        warp: look.warp,
        frame: look.frame,
        clearFrame: look.frame == null,
        outline: look.outline,
        mask: look.mask,
        retouch: look.retouch,
      );

  ImageLayer? layerById(String id) {
    for (var l in stack) {
      if (l.id == id) return l;
    }
    return null;
  }

  ImageElement withLayers(List<ImageLayer> next) => copyWith(layers: next);

  ImageElement withLayer(String id, ImageLayer Function(ImageLayer) edit) =>
      withLayers([for (var l in stack) l.id == id ? edit(l) : l]);

  /// croppedTo is this element with [next] as its crop and its box trimmed to
  /// match, so what is left of the picture stays put on the canvas (a crop
  /// alone would refit the rest to the same box: a zoom). With layers, the
  /// base layer's place is trimmed, not the frame. [flipX] and [flipY] say a
  /// mirrored layer's left is on its right; the base uses its own layer's.
  ImageElement croppedTo(ImageCrop next,
      {bool flipX = false, bool flipY = false}) {
    var was = crop;
    if (was.width <= 0 || was.height <= 0) {
      return copyWith(crop: next);
    }
    var base = layered ? stack.firstWhere((l) => l.isBase) : null;
    if (base != null) {
      flipX = base.flipX;
      flipY = base.flipY;
    }
    var box = base?.place ?? Rect.fromLTWH(x, y, width, height);
    var perX = box.width / was.width;
    var perY = box.height / was.height;

    // How far each side comes in, and on which side of the box.
    var inL = (next.left - was.left) * perX;
    var inR = (was.right - next.right) * perX;
    var inT = (next.top - was.top) * perY;
    var inB = (was.bottom - next.bottom) * perY;
    if (flipX) (inL, inR) = (inR, inL);
    if (flipY) (inT, inB) = (inB, inT);
    var trimmed = Rect.fromLTRB(
        box.left + inL, box.top + inT, box.right - inR, box.bottom - inB);

    // Never inside out or too small to grab: 8 units, canvas or layer.
    var least = base == null
        ? 8.0
        : 8.0 * layerUnits / math.max(1e-9, math.min(width, height));
    if (trimmed.width < least || trimmed.height < least) {
      return copyWith(crop: next);
    }
    if (base != null) {
      return copyWith(crop: next)
          .withLayer(base.id, (l) => l.copyWith(basePlace: trimmed));
    }
    return copyWith(crop: next).withBase(
      x: trimmed.left,
      y: trimmed.top,
      width: trimmed.width,
      height: trimmed.height,
    ) as ImageElement;
  }

  /// withProportionsKept is this picture with its proportions held as it is
  /// resized, or let go: let go, a covering picture becomes stretched, so
  /// pulling a side squashes rather than trims it. Held again, the fit is
  /// left alone.
  @override
  ImageElement withProportionsKept(bool keep) {
    var next = withBase(lockAspect: keep) as ImageElement;
    if (!keep && fit == ImageFit.cover) {
      return next.copyWith(fit: ImageFit.stretch);
    }
    return next;
  }

  /// hasImage is whether there is a picture; without one a placeholder is
  /// drawn so it can still be selected.
  bool get hasImage => assetId.isNotEmpty;

  @override
  CanvasElement rebase(ElementBase base) {
    var next = _rebased(base);
    return scaleContent ? next : keptInPlace(this, next);
  }

  ImageElement _rebased(ElementBase base) => ImageElement(base,
      assetId: assetId,
      fit: fit,
      box: box,
      removal: removal,
      tint: tint,
      saturation: saturation,
      brightness: brightness,
      crop: crop,
      framing: framing,
      warp: warp,
      frame: frame,
      filter: filter,
      outline: outline,
      overlay: overlay,
      blend: blend,
      animation: animation,
      layers: layers,
      mask: mask,
      retouch: retouch,
      scaleContent: scaleContent,
      clip: clip);

  ImageElement copyWith({
    String? assetId,
    ImageFit? fit,
    BoxSpec? box,
    BackgroundRemoval? removal,
    Color? tint,
    double? saturation,
    double? brightness,
    ImageCrop? crop,
    ImageFraming? framing,
    ImageWarp? warp,
    ShapeKind? frame,
    bool clearFrame = false,
    ImageFilterPreset? filter,
    ImageOutline? outline,
    Color? overlay,
    OverlayBlend? blend,
    PictureColours? colours,
    ElementAnimation? animation,
    List<ImageLayer>? layers,
    ImageMask? mask,
    List<StrokeMark>? retouch,
    bool? scaleContent,
    bool? clip,
  }) =>
      ImageElement(base,
          assetId: assetId ?? this.assetId,
          fit: fit ?? this.fit,
          box: box ?? this.box,
          removal: removal ?? this.removal,
          tint: tint ?? colours?.tint ?? this.tint,
          saturation: saturation ?? colours?.saturation ?? this.saturation,
          brightness: brightness ?? colours?.brightness ?? this.brightness,
          crop: crop ?? this.crop,
          framing: framing ?? this.framing,
          warp: warp ?? this.warp,
          frame: clearFrame ? null : (frame ?? this.frame),
          filter: filter ?? colours?.filter ?? this.filter,
          outline: outline ?? this.outline,
          overlay: overlay ?? colours?.overlay ?? this.overlay,
          blend: blend ?? colours?.blend ?? this.blend,
          animation: animation ?? this.animation,
          layers: layers ?? this.layers,
          mask: mask ?? this.mask,
          retouch: retouch ?? this.retouch,
          scaleContent: scaleContent ?? this.scaleContent,
          clip: clip ?? this.clip);

  /// mapOwnColours maps the picture's box, colours, outline, arrival,
  /// layers and retouching, as each is saved. The background removal's key
  /// colour is left alone.
  @override
  ImageElement mapOwnColours(ColourMap f) {
    var p = ColourPass(f);
    var box = p.part(this.box, (b) => b.mapColours(f));
    var colours = p.part(this.colours, (c) => c.mapColours(f));
    var outline = p.part(this.outline, (o) => o.mapColours(f));
    var animation = p.part(this.animation, (a) => a.mapColours(f));
    var layers = p.list(this.layers, (l) => l.mapColours(f));
    var retouch = p.list(this.retouch, (s) => s.mapColours(f));
    if (!p.changed) return this;
    return copyWith(
      box: box,
      colours: colours,
      outline: outline,
      animation: animation,
      layers: layers,
      retouch: retouch,
    );
  }

  @override
  Map<String, dynamic> props() =>
      pictureJson(baseLook, box: box.toJson(), beforeMask: {
        if (animation.any) "anim": animation.toJson(),
        // Only when layered, so a plain picture saves without layers.
        if (layered) "layers": [for (var l in stack) l.toJson()],
      }, after: {
        if (scaleContent) "scaleContent": true,
        "clip": clip,
      });

  factory ImageElement.fromJson(Map<String, dynamic> json, ElementBase b) {
    // A save whose overlay's blend went over the element's own lost that
    // one: its picture is laid on the page in Normal.
    if (PictureColours.olderOverlay(json)) {
      b = b.copyWith(blend: LayerBlend.normal);
    }
    var look = PictureLook.fromJson(json);
    var box = jsonSpec(json["box"], BoxSpec.fromJson, _defaults.box);
    return ImageElement(b,
        assetId: look.assetId,
        fit: look.fit,
        box: box,
        removal: look.removal,
        tint: look.colours.tint,
        saturation: look.colours.saturation,
        brightness: look.colours.brightness,
        crop: look.crop,
        framing: look.framing,
        warp: look.warp,
        frame: look.frame,
        filter: look.colours.filter,
        outline: look.outline,
        overlay: look.colours.overlay,
        blend: look.colours.blend,
        animation: jsonSpec(
            json["anim"], ElementAnimation.fromJson, _defaults.animation),
        layers: jsonList(json["layers"],
            (l) => l is Map<String, dynamic> ? ImageLayer.fromJson(l) : null,
            most: maxPictureLayers),
        mask: look.mask,
        retouch: look.retouch,
        scaleContent: jsonBool(json["scaleContent"], false),
        clip: json.containsKey("clip")
            ? jsonBool(json["clip"], false)
            : _clippedBefore(look.frame, box));
  }

  /// grownToFit is this picture with its frame grown to take in everything
  /// drawn in it, each layer kept in place on the page. Never smaller (a
  /// shrinking frame would move under the pointer); unchanged when it clips.
  ImageElement grownToFit() {
    if (clip || !layered) return this;
    var inner = box.inner(bounds);
    var content = contentRectOf(this, inner);
    if (content == null) return this;
    var need = inner.expandToInclude(content);
    // A hair over is a rounding error, not a stroke past the edge.
    if (need.left >= inner.left - 0.01 &&
        need.top >= inner.top - 0.01 &&
        need.right <= inner.right + 0.01 &&
        need.bottom <= inner.bottom + 0.01) {
      return this;
    }
    return _framedTo(need, inner);
  }

  /// fittedToContent is this picture with its frame exactly round what is
  /// drawn in it, smaller or larger, everything kept where it is.
  ImageElement fittedToContent() {
    if (!layered) return this;
    var inner = box.inner(bounds);
    var content = contentRectOf(this, inner);
    if (content == null || content.isEmpty) return this;
    return _framedTo(content, inner);
  }

  /// _framedTo is this picture with its inner frame, now [inner], made [to],
  /// padding kept and every layer where it was on the page.
  ImageElement _framedTo(Rect to, Rect inner) {
    var b = bounds;
    var next = Rect.fromLTRB(
        b.left - (inner.left - to.left),
        b.top - (inner.top - to.top),
        b.right + (to.right - inner.right),
        b.bottom + (to.bottom - inner.bottom));
    var resized = keptInPlace(
        this,
        _rebased(base.copyWith(
            x: next.left,
            y: next.top,
            width: next.width,
            height: next.height)));
    var frame = BoxFrame(rotation, base.skewX, base.skewY);
    if (frame.upright) return resized;
    // A turned or slanted picture is laid out about its middle, which has
    // moved: shift it back by the difference that turn and slant make of
    // the move, so the layers stay where they were seen.
    var moved = next.center - b.center;
    var d = frame.apply(moved) - moved;
    return resized._rebased(resized.base
        .copyWith(x: resized.base.x + d.dx, y: resized.base.y + d.dy));
  }
}

/// _clippedBefore is what a save with no "clip" key meant, from a build
/// that left it out where it matched this: on for a picture cut to a shape
/// or with rounded corners. Every picture writes it now.
bool _clippedBefore(ShapeKind? frame, BoxSpec box) =>
    frame != null || box.isRounded;

/// BoxHolds is what a box keeps of itself as it takes a picture's
/// proportions (fittedToPicture).
enum BoxHolds {
  /// inside: it stays inside the box, as large as fits, so it never grows:
  /// a picture chosen for an element already placed, which a tall
  /// photograph could otherwise push off the canvas.
  inside,

  /// width: as wide as it was, as tall as the picture makes it: a picture
  /// layer given its picture's proportions.
  width,

  /// longest: its longer side as long as the box's, along the picture's
  /// longer side: a new element made from a picture or a video.
  longest,
}

/// fittedToPicture is [box] given [picture]'s proportions about its middle,
/// keeping what [holds] says; [box] itself for a picture or a box of no
/// size. Every way a box takes a file's shape is one of these.
Rect fittedToPicture(Rect box, Size picture, BoxHolds holds) {
  if (picture.width <= 0 || picture.height <= 0) return box;
  if (box.width <= 0 || box.height <= 0) return box;
  var aspect = picture.width / picture.height;
  var (width, height) = switch (holds) {
    BoxHolds.inside => box.width / aspect > box.height
        ? (box.height * aspect, box.height)
        : (box.width, box.width / aspect),
    BoxHolds.width => (box.width, box.width / aspect),
    BoxHolds.longest => aspect >= 1
        ? (box.longestSide, box.longestSide / aspect)
        : (box.longestSide * aspect, box.longestSide),
  };
  return Rect.fromLTWH(box.left + (box.width - width) / 2,
      box.top + (box.height - height) / 2, width, height);
}

/// fitToPicture gives an element the proportions of its picture inside its
/// box, keeping its centre (BoxHolds.inside).
ImageElement fitToPicture(ImageElement e, Size picture) {
  if (picture.isEmpty || e.width <= 0 || e.height <= 0) return e;
  var to = fittedToPicture(e.bounds, picture, BoxHolds.inside);
  var fitted = e.rebase(e.base.copyWith(
    x: to.left,
    y: to.top,
    width: to.width,
    height: to.height,
  )) as ImageElement;
  // The frame took the picture's shape, so the base layer fills it.
  return fitted.layered
      ? fitted.withLayer(baseLayerId, (l) => l.copyWith(clearBasePlace: true))
      : fitted;
}
