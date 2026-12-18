import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';

// image_framing.dart is what of a picture shows in its frame and where:
// how it fills the frame, its crop, its framing within the frame and how a
// drift moves it, and the rules a box takes a picture's proportions by.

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

  /// zoom is 1 for just filling the frame, capped at [maxZoom].
  final double zoom;

  /// minZoom and maxZoom bound [zoom], for the model and the panel alike.
  static const double minZoom = 1;
  static const double maxZoom = 8;

  const ImageFraming({this.x = 0.5, this.y = 0.5, this.zoom = 1});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ImageFraming();

  bool get isDefault => x == 0.5 && y == 0.5 && zoom == 1;

  ImageFraming copyWith({double? x, double? y, double? zoom}) => ImageFraming(
        x: (x ?? this.x).clamp(0.0, 1.0),
        y: (y ?? this.y).clamp(0.0, 1.0),
        zoom: (zoom ?? this.zoom).clamp(minZoom, maxZoom),
      );

  Map<String, dynamic> toJson() => {"x": x, "y": y, "zoom": zoom};

  factory ImageFraming.fromJson(Map<String, dynamic> json) => ImageFraming(
        x: jsonDouble(json["x"], _defaults.x).clamp(0.0, 1.0),
        y: jsonDouble(json["y"], _defaults.y).clamp(0.0, 1.0),
        zoom: jsonDouble(json["zoom"], _defaults.zoom).clamp(minZoom, maxZoom),
      );
}

/// driftPerStrength is how much of the picture a drift moves at 1.
const double driftPerStrength = 0.15;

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
