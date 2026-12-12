import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart' show BoxSpec;

// picture_look.dart is what a picture draws, apart from the element it is
// in: the base picture of an Image element and each picture layer over it
// are one of these, drawn by the same painter. A picture's colours are a
// value of their own, which an action's copy of a picture keeps.

/// PictureColours are what is done to a picture's colours: a filter, then
/// saturation, brightness and a tint, then a colour laid over it.
class PictureColours {
  final ImageFilterPreset filter;

  /// saturation and brightness are 1 for unchanged.
  final double saturation;
  final double brightness;

  /// tint multiplies the picture's colours; transparent is none.
  final Color tint;

  /// overlay is a colour laid over the picture, and [blend] how.
  final Color overlay;
  final OverlayBlend blend;

  const PictureColours({
    this.filter = ImageFilterPreset.none,
    this.saturation = 1,
    this.brightness = 1,
    this.tint = const Color(0x00000000),
    this.overlay = const Color(0x00000000),
    this.blend = OverlayBlend.none,
  });

  /// _defaults is one as made: what a saved one means by leaving a field
  /// out.
  static const _defaults = PictureColours();

  PictureColours copyWith({
    ImageFilterPreset? filter,
    double? saturation,
    double? brightness,
    Color? tint,
    Color? overlay,
    OverlayBlend? blend,
  }) =>
      PictureColours(
        filter: filter ?? this.filter,
        saturation: saturation ?? this.saturation,
        brightness: brightness ?? this.brightness,
        tint: tint ?? this.tint,
        overlay: overlay ?? this.overlay,
        blend: blend ?? this.blend,
      );

  /// mapColours maps the tint, hidden while transparent, and the overlay,
  /// hidden without a blend, as each is saved.
  PictureColours mapColours(ColourMap f) {
    var p = ColourPass(f);
    var tint = p(this.tint, shown: this.tint.a > 0);
    var overlay = p(this.overlay, shown: blend != _defaults.blend);
    if (!p.changed) return this;
    return copyWith(tint: tint, overlay: overlay);
  }

  // A picture has always written its colours among its other settings, not
  // together: the tint and fine-tuning before its crop, the filter after its
  // frame, the overlay after its outline (see pictureJson).

  /// toneJson is the tint, saturation and brightness as saved.
  Map<String, dynamic> get toneJson => {
        if (tint.a > 0) "tint": colorToJson(tint),
        if (saturation != _defaults.saturation) "sat": saturation,
        if (brightness != _defaults.brightness) "bri": brightness,
      };

  /// filterJson is the filter as saved.
  Map<String, dynamic> get filterJson => {
        if (filter != _defaults.filter) "filter": filter.name,
      };

  /// overlayJson is the overlay and its blend as saved: under
  /// "overlayBlend", since "blend" is the element's own (ElementBase.blend).
  Map<String, dynamic> get overlayJson => {
        if (blend != _defaults.blend) "overlay": colorToJson(overlay),
        if (blend != _defaults.blend) "overlayBlend": blend.name,
      };

  Map<String, dynamic> toJson() => {...toneJson, ...filterJson, ...overlayJson};

  /// olderOverlay is whether [json] was saved by a build that wrote the
  /// overlay's blend as "blend", over the element's own, which was lost: one
  /// with an overlay and no "overlayBlend".
  static bool olderOverlay(Map<String, dynamic> json) =>
      json.containsKey("overlay") && !json.containsKey("overlayBlend");

  factory PictureColours.fromJson(Map<String, dynamic> json) => PictureColours(
        filter: ImageFilterPreset.fromName(jsonStr(json["filter"])),
        // As far as the picture's colours are drawn (lookMatrix).
        saturation:
            jsonDouble(json["sat"], _defaults.saturation).clamp(0.0, 4.0),
        brightness:
            jsonDouble(json["bri"], _defaults.brightness).clamp(0.0, 4.0),
        tint: colorFromJson(json["tint"], _defaults.tint),
        overlay: colorFromJson(json["overlay"], _defaults.overlay),
        blend: OverlayBlend.fromName(
            jsonStr(json[olderOverlay(json) ? "blend" : "overlayBlend"])),
      );

  @override
  bool operator ==(Object other) =>
      other is PictureColours &&
      other.filter == filter &&
      other.saturation == saturation &&
      other.brightness == brightness &&
      other.tint == tint &&
      other.overlay == overlay &&
      other.blend == blend;

  @override
  int get hashCode =>
      Object.hash(filter, saturation, brightness, tint, overlay, blend);
}

/// PictureLook is one picture as it is drawn in an Image element: which
/// picture, how it fills its place, what of it shows, its colours, outline,
/// shape and warp, and the retouching done to it; and, for a picture layer,
/// where it sits in the frame ([place], in layerUnits), its turn there, and
/// whether it keeps its proportions as it is sized.
class PictureLook {
  final String assetId;
  final ImageFit fit;
  final BackgroundRemoval removal;
  final PictureColours colours;
  final ImageCrop crop;
  final ImageFraming framing;
  final ImageWarp warp;

  /// frame is the shape the picture is cut to, or null for a rectangle.
  final ShapeKind? frame;
  final ImageOutline outline;

  /// mask is what of the picture shows, after [removal] (image_mask.dart).
  final ImageMask mask;

  /// retouch is the retouching done to the picture, in order, under its
  /// mask. See image_strokes.dart.
  final List<StrokeMark> retouch;

  /// place is where a picture layer sits in the frame, in layerUnits.
  final Rect place;

  /// turn is a picture layer's rotation in the frame, in degrees, about its
  /// place's middle.
  final double turn;

  /// keepsProportions holds the picture's proportions as it is sized.
  final bool keepsProportions;

  const PictureLook({
    this.assetId = "",
    this.fit = ImageFit.cover,
    this.removal = const BackgroundRemoval(),
    this.colours = const PictureColours(),
    this.crop = const ImageCrop(),
    this.framing = const ImageFraming(),
    this.warp = const ImageWarp(),
    this.frame,
    this.outline = const ImageOutline(),
    this.mask = const ImageMask(),
    this.retouch = const [],
    this.place = const Rect.fromLTWH(0, 0, 200, 100),
    this.turn = 0,
    this.keepsProportions = false,
  });

  /// fromElement is the picture [e] draws, its own box its place: how a
  /// picture made as an element of its own is put in a layer.
  factory PictureLook.fromElement(ImageElement e) => PictureLook(
        assetId: e.assetId,
        fit: e.fit,
        removal: e.removal,
        colours: e.colours,
        crop: e.crop,
        framing: e.framing,
        warp: e.warp,
        frame: e.frame,
        outline: e.outline,
        mask: e.mask,
        retouch: e.retouch,
        place: Rect.fromLTWH(e.x, e.y, e.width, e.height),
        turn: e.rotation,
        keepsProportions: e.base.lockAspect,
      );

  /// asElement is this picture standing as an element of its own, its place
  /// its box: for code written for a whole picture element. See
  /// lookElementOf.
  ImageElement asElement() => ImageElement(
        ElementBase(
            id: "",
            x: place.left,
            y: place.top,
            width: place.width,
            height: place.height,
            rotation: turn,
            lockAspect: keepsProportions),
        assetId: assetId,
        fit: fit,
        removal: removal,
        tint: colours.tint,
        saturation: colours.saturation,
        brightness: colours.brightness,
        filter: colours.filter,
        overlay: colours.overlay,
        blend: colours.blend,
        crop: crop,
        framing: framing,
        warp: warp,
        frame: frame,
        outline: outline,
        mask: mask,
        retouch: retouch,
      );

  bool get hasImage => assetId.isNotEmpty;

  /// assetIds are the stored pictures it draws: its own and its mask's
  /// subject.
  Set<String> get assetIds => {
        if (assetId.isNotEmpty) assetId,
        if (mask.subject.isNotEmpty) mask.subject,
      };

  PictureLook copyWith({
    String? assetId,
    ImageFit? fit,
    BackgroundRemoval? removal,
    PictureColours? colours,
    ImageCrop? crop,
    ImageFraming? framing,
    ImageWarp? warp,
    ShapeKind? frame,
    bool clearFrame = false,
    ImageOutline? outline,
    ImageMask? mask,
    List<StrokeMark>? retouch,
    Rect? place,
    double? turn,
    bool? keepsProportions,
  }) =>
      PictureLook(
        assetId: assetId ?? this.assetId,
        fit: fit ?? this.fit,
        removal: removal ?? this.removal,
        colours: colours ?? this.colours,
        crop: crop ?? this.crop,
        framing: framing ?? this.framing,
        warp: warp ?? this.warp,
        frame: clearFrame ? null : frame ?? this.frame,
        outline: outline ?? this.outline,
        mask: mask ?? this.mask,
        retouch: retouch ?? this.retouch,
        place: place ?? this.place,
        turn: turn ?? this.turn,
        keepsProportions: keepsProportions ?? this.keepsProportions,
      );

  /// Equal when drawn alike from the same values: the parts with no
  /// equality of their own (a crop, a mask, a removal, each retouching
  /// stroke) are the same when they are the same value, as a value changed
  /// is replaced, not changed in place. What is drawn under an adjustment is
  /// kept against a picture's look (layersFrom).
  @override
  bool operator ==(Object other) =>
      other is PictureLook &&
      other.assetId == assetId &&
      other.fit == fit &&
      other.removal == removal &&
      other.colours == colours &&
      other.crop == crop &&
      other.framing == framing &&
      other.warp == warp &&
      other.frame == frame &&
      other.outline == outline &&
      other.mask == mask &&
      _sameStrokes(other.retouch, retouch) &&
      other.place == place &&
      other.turn == turn &&
      other.keepsProportions == keepsProportions;

  @override
  int get hashCode => Object.hash(
      assetId,
      fit,
      removal,
      colours,
      crop,
      framing,
      warp,
      frame,
      outline,
      mask,
      retouch.length,
      place,
      turn,
      keepsProportions);

  static bool _sameStrokes(List<StrokeMark> a, List<StrokeMark> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// mapColours maps its colours, outline and retouching, as each is saved.
  /// The background removal's key colour is left alone: it must match the
  /// picture's own pixels.
  PictureLook mapColours(ColourMap f) {
    var p = ColourPass(f);
    var colours = p.part(this.colours, (c) => c.mapColours(f));
    var outline = p.part(this.outline, (o) => o.mapColours(f));
    var retouch = p.list(this.retouch, (s) => s.mapColours(f));
    if (!p.changed) return this;
    return copyWith(colours: colours, outline: outline, retouch: retouch);
  }

  /// _box is the box a picture layer's look is saved with: a look was once
  /// saved as a whole element, and a box is what every element writes.
  static const _box = BoxSpec(padding: 0);

  /// toJson is a picture layer's look as it has always been saved, as an
  /// element of its own: no id or name, its place and turn as the element's
  /// box, and the picture's settings under the element's keys.
  Map<String, dynamic> toJson() => {
        "kind": ElementKind.image.name,
        "id": "",
        "name": "",
        "x": place.left,
        "y": place.top,
        "w": place.width,
        "h": place.height,
        if (turn != 0) "rot": turn,
        "aspect": keepsProportions,
        ...pictureJson(this, box: _box.toJson()),
      };

  /// fromJson reads a picture's settings, and a picture layer's place, turn
  /// and proportions, as an element saves them; what else an element saves
  /// is not a picture's and is not read.
  factory PictureLook.fromJson(Map<String, dynamic> json) => PictureLook(
        assetId: jsonId(json["asset"], ""),
        fit: ImageFit.fromName(jsonStr(json["fit"])),
        removal: jsonSpec(json["removal"], BackgroundRemoval.fromJson,
            const BackgroundRemoval()),
        colours: PictureColours.fromJson(json),
        crop: jsonSpec(json["crop"], ImageCrop.fromJson, const ImageCrop()),
        framing: jsonSpec(
            json["framing"], ImageFraming.fromJson, const ImageFraming()),
        warp: jsonSpec(json["warp"], ImageWarp.fromJson, const ImageWarp()),
        frame: json["frame"] is String
            ? ShapeKind.fromName(jsonStr(json["frame"]))
            : null,
        outline: jsonSpec(
            json["outline"], ImageOutline.fromJson, const ImageOutline()),
        mask: jsonSpec(json["mask"], ImageMask.fromJson, const ImageMask()),
        retouch: strokesFromJson(json["retouch"]),
        // Within what any element's box is read as (ElementBase.fromJson).
        place: Rect.fromLTWH(
            jsonDouble(json["x"], 0).clamp(-maxElementPlace, maxElementPlace),
            jsonDouble(json["y"], 0).clamp(-maxElementPlace, maxElementPlace),
            jsonDouble(json["w"], 200).clamp(0.0, maxElementPlace),
            jsonDouble(json["h"], 100).clamp(0.0, maxElementPlace)),
        turn: jsonDouble(json["rot"], 0),
        keepsProportions: jsonBool(json["aspect"], false),
      );
}

/// pictureJson is [look]'s picture settings as a picture saves them, in the
/// order it always has: [box] where an element's box goes, [beforeMask]
/// (an element's arrival and layers) after its overlay, and [after] (an
/// element's own switches) at the end.
Map<String, dynamic> pictureJson(PictureLook look,
        {required Map<String, dynamic> box,
        Map<String, dynamic> beforeMask = const {},
        Map<String, dynamic> after = const {}}) =>
    {
      "asset": look.assetId,
      "fit": look.fit.name,
      "box": box,
      if (look.removal.active) "removal": look.removal.toJson(),
      ...look.colours.toneJson,
      if (!look.crop.isWhole) "crop": look.crop.toJson(),
      if (!look.framing.isDefault) "framing": look.framing.toJson(),
      // The 4s are a new warp's grid.
      if (look.warp.active || look.warp.cols != 4 || look.warp.rows != 4)
        "warp": look.warp.toJson(),
      if (look.frame case var frame?) "frame": frame.name,
      ...look.colours.filterJson,
      if (look.outline.on) "outline": look.outline.toJson(),
      ...look.colours.overlayJson,
      ...beforeMask,
      if (!look.mask.empty) "mask": look.mask.toJson(),
      if (look.retouch.isNotEmpty)
        "retouch": [for (var s in look.retouch) s.toJson()],
      ...after,
    };
