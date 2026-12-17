import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart' show BoxSpec;

// picture_look.dart is what a picture draws, apart from the element it is
// in: the base picture of an Image element and each picture layer over it
// are one of these, drawn by the same painter.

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

  bool get hasImage => assetId.isNotEmpty;

  /// assetIds are the stored pictures it draws: its own and its mask's
  /// subject.
  Set<String> get assetIds => {
        if (assetId.isNotEmpty) assetId,
        if (mask.subject.isNotEmpty) mask.subject,
      };

  /// shownOf is the size of what this look shows of a [picture]-sized
  /// file: the part its crop keeps. A picture's proportions are these.
  Size shownOf(Size picture) =>
      Size(picture.width * crop.width, picture.height * crop.height);

  /// withPictureProportions is this look with its place given the
  /// proportions of what it shows of a [picture]-sized file (shownOf), in a
  /// frame at [inner], keeping its width and middle.
  PictureLook withPictureProportions(Rect inner, Size picture) {
    var shown = shownOf(picture);
    if (shown.isEmpty) return this;
    var rect = layerRect(inner, place);
    return copyWith(
        place: layerPlace(inner, fittedToPicture(rect, shown, BoxHolds.width)));
  }

  /// croppedTo is this look with [next] as its crop and its place trimmed to
  /// match, so what is left of the picture stays where it was, however the
  /// look is turned (a crop alone would refit the rest to the same place: a
  /// zoom). [unit] is how large one of the place's units is where it is
  /// drawn, across and down: a layer's place is in layerUnits of its frame.
  /// [flipX] and [flipY] say the picture is mirrored in its place.
  PictureLook croppedTo(ImageCrop next,
          {bool flipX = false,
          bool flipY = false,
          Size unit = const Size(1, 1)}) =>
      copyWith(
          crop: next,
          place: croppedPlace(place, crop, next,
              flipX: flipX,
              flipY: flipY,
              unit: unit,
              turned: BoxFrame(turn, 0, 0)));

  /// withProportionsKept is this look with its proportions held as it is
  /// sized, or let go: let go, a covering picture becomes stretched, so
  /// pulling a side squashes rather than trims it. Held again, the fit is
  /// left alone.
  PictureLook withProportionsKept(bool keep) => copyWith(
      keepsProportions: keep,
      fit: !keep && fit == ImageFit.cover ? ImageFit.stretch : null);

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

  /// _box is the box a picture layer's look is saved with: a look is saved
  /// in the form of a whole element, and a box is what every element
  /// writes.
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

/// croppedPlace is [place] trimmed as a crop from [was] to [next] trims the
/// picture in it, so what is left stays where it was drawn; null where that
/// would leave it under 8 units across or down where drawn, too small to
/// grab. [unit] is how large one of the place's units is where it is drawn,
/// across and down; [turned] is the turn and slant it is drawn with about its
/// middle, which a trimmed place's new middle would otherwise carry what is
/// left away by. [flipX] and [flipY] say the picture is mirrored in it, its
/// left on its right.
Rect? croppedPlace(Rect place, ImageCrop was, ImageCrop next,
    {bool flipX = false,
    bool flipY = false,
    Size unit = const Size(1, 1),
    BoxFrame? turned}) {
  var perX = place.width / was.width;
  var perY = place.height / was.height;

  // How far each side comes in, and on which side of the place.
  var inL = (next.left - was.left) * perX;
  var inR = (was.right - next.right) * perX;
  var inT = (next.top - was.top) * perY;
  var inB = (was.bottom - next.bottom) * perY;
  if (flipX) (inL, inR) = (inR, inL);
  if (flipY) (inT, inB) = (inB, inT);
  var trimmed = Rect.fromLTRB(
      place.left + inL, place.top + inT, place.right - inR, place.bottom - inB);
  if (trimmed.width * unit.width < 8 || trimmed.height * unit.height < 8) {
    return null;
  }
  if (turned == null || turned.upright) return trimmed;
  if (unit.width <= 0 || unit.height <= 0) return trimmed;
  // Measured where drawn, as the turn is.
  var moved = Offset((trimmed.center.dx - place.center.dx) * unit.width,
      (trimmed.center.dy - place.center.dy) * unit.height);
  var d = turned.apply(moved) - moved;
  return trimmed.translate(d.dx / unit.width, d.dy / unit.height);
}
