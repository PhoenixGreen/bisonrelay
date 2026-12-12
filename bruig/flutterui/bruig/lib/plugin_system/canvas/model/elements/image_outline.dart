import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

// image_outline.dart is the line traced round what is left of a picture.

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
