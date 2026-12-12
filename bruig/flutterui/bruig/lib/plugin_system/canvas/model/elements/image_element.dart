import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_framing.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_outline.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_removal.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_warp.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/model/elements/picture_colours.dart';
import 'package:bruig/plugin_system/canvas/model/elements/picture_look.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

// What a picture is made of, each a file of its own, comes with the element,
// so code that works on a picture imports this one file.
export 'package:bruig/plugin_system/canvas/model/elements/image_framing.dart';
export 'package:bruig/plugin_system/canvas/model/elements/image_outline.dart';
export 'package:bruig/plugin_system/canvas/model/elements/image_removal.dart';
export 'package:bruig/plugin_system/canvas/model/elements/image_warp.dart';
export 'package:bruig/plugin_system/canvas/model/elements/picture_colours.dart';
export 'package:bruig/plugin_system/canvas/model/elements/picture_look.dart';

// image_element.dart is the Image element: a picture on the canvas, its
// layers, and its frame grown or fitted round what they draw.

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
