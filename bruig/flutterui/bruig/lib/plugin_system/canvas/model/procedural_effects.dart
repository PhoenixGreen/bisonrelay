import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart';

// procedural_effects.dart is what is done to a generated background after
// the pattern is drawn: grain, a glow, softening, scanlines, where the eye is
// drawn to, where the pattern keeps out of the way, and a colour grade.
// Like the light, they apply to every style without any style knowing.

/// ClearArea is where a background keeps its pattern out of the way, so that
/// what is put on top of it can be read.
enum ClearArea {
  none("None"),
  centre("Middle"),
  left("Left"),
  right("Right"),
  top("Top"),
  bottom("Bottom"),
  band("Across"),
  column("Down");

  final String label;
  const ClearArea(this.label);

  static ClearArea fromName(String? name) =>
      values.firstWhere((a) => a.name == name, orElse: () => ClearArea.none);
}

/// EffectsSpec is the finishing done to a background's pattern. All off by
/// default, so documents without it draw the same.
class EffectsSpec {
  /// opacity is how strongly the pattern is laid over the base colour.
  final double opacity;

  /// grain is film grain over the whole frame, and grainSize how coarse it
  /// is, in thousandths of the shorter side.
  final double grain;
  final double grainSize;

  /// grainMoves is whether the grain changes from frame to frame, as film
  /// grain does, where the background moves.
  final bool grainMoves;

  /// glow is a bloom round the pattern's bright parts; glowSize its spread.
  final double glow;
  final double glowSize;

  /// blur softens the pattern, as if it were behind the lens's focus.
  final double blur;

  /// scanlines are the horizontal lines of a screen, and scanlineSize how far
  /// apart they are, in thousandths of the shorter side.
  final double scanlines;
  final double scanlineSize;

  /// focus is how far the pattern fades away from one point, at
  /// [focusX], [focusY] as fractions of the frame; [focusSize] is how far from
  /// it the pattern stays at full strength, as a fraction of the longer side.
  final double focus;
  final double focusX;
  final double focusY;
  final double focusSize;

  /// clear is where the pattern keeps away from: [clearSize] is how much of
  /// the frame that is, [clearSoftness] how gradually the pattern comes back
  /// at its edge, and [clearAmount] how completely it goes.
  final ClearArea clear;
  final double clearSize;
  final double clearSoftness;
  final double clearAmount;

  /// hue, saturation, contrast and brightness grade the finished frame,
  /// base and all. Hue is in degrees round the wheel; the other three run
  /// from minus one to one, nought leaving it as it is.
  final double hue;
  final double saturation;
  final double contrast;
  final double brightness;

  const EffectsSpec({
    this.opacity = 1,
    this.grain = 0,
    this.grainSize = 1.5,
    this.grainMoves = true,
    this.glow = 0,
    this.glowSize = 0.4,
    this.blur = 0,
    this.scanlines = 0,
    this.scanlineSize = 4,
    this.focus = 0,
    this.focusX = 0.5,
    this.focusY = 0.5,
    this.focusSize = 0.3,
    this.clear = ClearArea.none,
    this.clearSize = 0.4,
    this.clearSoftness = 0.5,
    this.clearAmount = 1,
    this.hue = 0,
    this.saturation = 0,
    this.contrast = 0,
    this.brightness = 0,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = EffectsSpec();

  /// masks is whether anything decides where the pattern shows.
  bool get masks => focus > 0 || (clear != ClearArea.none && clearAmount > 0);

  /// grades is whether the colour of the finished frame is changed.
  bool get grades =>
      hue != 0 || saturation != 0 || contrast != 0 || brightness != 0;

  bool get any =>
      opacity < 1 ||
      grain > 0 ||
      glow > 0 ||
      blur > 0 ||
      scanlines > 0 ||
      masks ||
      grades;

  EffectsSpec copyWith({
    double? opacity,
    double? grain,
    double? grainSize,
    bool? grainMoves,
    double? glow,
    double? glowSize,
    double? blur,
    double? scanlines,
    double? scanlineSize,
    double? focus,
    double? focusX,
    double? focusY,
    double? focusSize,
    ClearArea? clear,
    double? clearSize,
    double? clearSoftness,
    double? clearAmount,
    double? hue,
    double? saturation,
    double? contrast,
    double? brightness,
  }) =>
      EffectsSpec(
        opacity: opacity ?? this.opacity,
        grain: grain ?? this.grain,
        grainSize: grainSize ?? this.grainSize,
        grainMoves: grainMoves ?? this.grainMoves,
        glow: glow ?? this.glow,
        glowSize: glowSize ?? this.glowSize,
        blur: blur ?? this.blur,
        scanlines: scanlines ?? this.scanlines,
        scanlineSize: scanlineSize ?? this.scanlineSize,
        focus: focus ?? this.focus,
        focusX: focusX ?? this.focusX,
        focusY: focusY ?? this.focusY,
        focusSize: focusSize ?? this.focusSize,
        clear: clear ?? this.clear,
        clearSize: clearSize ?? this.clearSize,
        clearSoftness: clearSoftness ?? this.clearSoftness,
        clearAmount: clearAmount ?? this.clearAmount,
        hue: hue ?? this.hue,
        saturation: saturation ?? this.saturation,
        contrast: contrast ?? this.contrast,
        brightness: brightness ?? this.brightness,
      );

  /// toJson writes only what differs from the default.
  Map<String, dynamic> toJson() => {
        if (opacity != _defaults.opacity) "opacity": opacity,
        if (grain != _defaults.grain) "grain": grain,
        if (grainSize != _defaults.grainSize) "grainSize": grainSize,
        if (grainMoves != _defaults.grainMoves) "grainMoves": grainMoves,
        if (glow != _defaults.glow) "glow": glow,
        if (glowSize != _defaults.glowSize) "glowSize": glowSize,
        if (blur != _defaults.blur) "blur": blur,
        if (scanlines != _defaults.scanlines) "scanlines": scanlines,
        if (scanlineSize != _defaults.scanlineSize)
          "scanlineSize": scanlineSize,
        if (focus != _defaults.focus) "focus": focus,
        if (focusX != _defaults.focusX) "focusX": focusX,
        if (focusY != _defaults.focusY) "focusY": focusY,
        if (focusSize != _defaults.focusSize) "focusSize": focusSize,
        if (clear != _defaults.clear) "clear": clear.name,
        if (clearSize != _defaults.clearSize) "clearSize": clearSize,
        if (clearSoftness != _defaults.clearSoftness)
          "clearSoftness": clearSoftness,
        if (clearAmount != _defaults.clearAmount) "clearAmount": clearAmount,
        if (hue != _defaults.hue) "hue": hue,
        if (saturation != _defaults.saturation) "saturation": saturation,
        if (contrast != _defaults.contrast) "contrast": contrast,
        if (brightness != _defaults.brightness) "brightness": brightness,
      };

  factory EffectsSpec.fromJson(Map<String, dynamic> json) => EffectsSpec(
        opacity: Amounts.unit.read(json["opacity"], _defaults.opacity),
        grain: Amounts.unit.read(json["grain"], _defaults.grain),
        grainSize:
            Amounts.grainSize.read(json["grainSize"], _defaults.grainSize),
        grainMoves: jsonBool(json["grainMoves"], _defaults.grainMoves),
        glow: Amounts.glow.read(json["glow"], _defaults.glow),
        glowSize: Amounts.unit.read(json["glowSize"], _defaults.glowSize),
        blur: Amounts.unit.read(json["blur"], _defaults.blur),
        scanlines: Amounts.unit.read(json["scanlines"], _defaults.scanlines),
        scanlineSize: Amounts.scanlineGap
            .read(json["scanlineSize"], _defaults.scanlineSize),
        focus: Amounts.unit.read(json["focus"], _defaults.focus),
        focusX: Amounts.place.read(json["focusX"], _defaults.focusX),
        focusY: Amounts.place.read(json["focusY"], _defaults.focusY),
        focusSize:
            Amounts.focusSize.read(json["focusSize"], _defaults.focusSize),
        clear: ClearArea.fromName(jsonStr(json["clear"])),
        clearSize: Amounts.unit.read(json["clearSize"], _defaults.clearSize),
        clearSoftness:
            Amounts.unit.read(json["clearSoftness"], _defaults.clearSoftness),
        clearAmount:
            Amounts.unit.read(json["clearAmount"], _defaults.clearAmount),
        hue: Amounts.hue.read(json["hue"], _defaults.hue),
        saturation:
            Amounts.grade.read(json["saturation"], _defaults.saturation),
        contrast: Amounts.grade.read(json["contrast"], _defaults.contrast),
        brightness:
            Amounts.grade.read(json["brightness"], _defaults.brightness),
      );
}
