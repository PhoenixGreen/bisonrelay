import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

// picture_colours.dart is what is done to a picture's colours, as one value:
// a filter, saturation, brightness and a tint, then a colour laid over it.
// An action's copy of a picture keeps these, and nothing else of it.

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

  /// maxTone is the most saturation and brightness go to, as far as the
  /// picture's colours are drawn (lookMatrix): what a saved one is held to
  /// and what the panel offers.
  static const maxTone = 4.0;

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

  /// olderOverlay is whether [json] is in the older form, which saved the
  /// overlay's blend as "blend", where the element's own blend goes, and so
  /// kept no blend of the element's: one with an overlay and no
  /// "overlayBlend".
  static bool olderOverlay(Map<String, dynamic> json) =>
      json.containsKey("overlay") && !json.containsKey("overlayBlend");

  factory PictureColours.fromJson(Map<String, dynamic> json) => PictureColours(
        filter: ImageFilterPreset.fromName(jsonStr(json["filter"])),
        saturation:
            jsonDouble(json["sat"], _defaults.saturation).clamp(0.0, maxTone),
        brightness:
            jsonDouble(json["bri"], _defaults.brightness).clamp(0.0, maxTone),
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
