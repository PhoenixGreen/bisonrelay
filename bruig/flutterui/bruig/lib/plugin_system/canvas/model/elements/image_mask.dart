import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';

// image_mask.dart is the mask every picture (the element's and each picture
// layer) has: a found subject, then marks painted, lassoed and faded by
// hand, the edge refined last; BackgroundRemoval is applied first. A recipe
// except for the subject, stored as a grey picture: it comes from an OS
// model a later OS might run differently, and a cut-out must not change.

enum MaskMarkKind {
  /// brush is a painted stroke, its width following pen pressure.
  brush,

  /// lasso is a shape drawn round something, filled.
  lasso,

  /// fade is a gradient across a line or away from a middle.
  fade;

  static MaskMarkKind fromName(String? name) => values
      .firstWhere((k) => k.name == name, orElse: () => MaskMarkKind.brush);
}

/// MaskMark is one mark on a mask, in order; points are fractions of the
/// picture, so it stays put however the picture is resized or cropped. Its
/// points are a brush's path, a lasso's outline, or a fade's two ends (for
/// a radial fade, its middle and a point on its rim); its radius and
/// hardness are a brush's; its strength a brush's or fade's most opacity.
class MaskMark extends BrushPath {
  final MaskMarkKind kind;

  /// hide is true for a mark that takes the picture away.
  final bool hide;

  /// radial makes a fade spread from a middle rather than across a line.
  final bool radial;

  const MaskMark({
    required this.kind,
    required super.points,
    this.hide = true,
    super.pressure,
    super.radius = 0.03,
    super.hardness = 0.6,
    super.strength,
    this.radial = false,
  });

  MaskMark copyWith(
          {List<Offset>? points, List<double>? pressure, double? radius}) =>
      MaskMark(
        kind: kind,
        points: points ?? this.points,
        hide: hide,
        pressure: pressure ?? this.pressure,
        radius: radius ?? this.radius,
        hardness: hardness,
        strength: strength,
        radial: radial,
      );

  Map<String, dynamic> toJson() => {
        "k": kind.name,
        "p": pointsJson,
        if (!hide) "show": true,
        if (pressure.isNotEmpty) "pr": pressureJson,
        if (kind == MaskMarkKind.brush) "r": radius,
        if (kind == MaskMarkKind.brush) "h": hardness,
        if (strength != 1) "s": strength,
        if (radial) "radial": true,
      };

  factory MaskMark.fromJson(Map<String, dynamic> json) {
    var path = BrushPath.readJson(json, radius: 0.03, hardness: 0.6);
    return MaskMark(
      kind: MaskMarkKind.fromName(jsonStr(json["k"])),
      points: path.points,
      hide: !jsonBool(json["show"], false),
      pressure: path.pressure,
      radius: path.radius,
      hardness: path.hardness,
      strength: path.strength,
      radial: jsonBool(json["radial"], false),
    );
  }
}

/// MaskRefine is what is done to the mask's edge, last. Distances are in
/// the picture's own pixels, so they mean the same at every drawn size.
class MaskRefine {
  /// shift moves the edge out (above nought) or in (below), to take a halo
  /// off or give back a rim that was cut too close.
  final double shift;

  /// smooth rounds off a jagged edge without softening it.
  final double smooth;

  final double feather;

  /// contrast hardens a soft edge, 0 to 1.
  final double contrast;

  /// decontaminate takes the background's colour out of the edge (a green
  /// fringe from a pitch), 0 to 1.
  final double decontaminate;

  const MaskRefine({
    this.shift = 0,
    this.smooth = 0,
    this.feather = 0,
    this.contrast = 0,
    this.decontaminate = 0,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = MaskRefine();

  bool get any =>
      shift != 0 ||
      smooth > 0 ||
      feather > 0 ||
      contrast > 0 ||
      decontaminate > 0;

  MaskRefine copyWith({
    double? shift,
    double? smooth,
    double? feather,
    double? contrast,
    double? decontaminate,
  }) =>
      MaskRefine(
        shift: (shift ?? this.shift).clamp(-100.0, 100.0),
        smooth: (smooth ?? this.smooth).clamp(0.0, 100.0),
        feather: (feather ?? this.feather).clamp(0.0, 200.0),
        contrast: (contrast ?? this.contrast).clamp(0.0, 1.0),
        decontaminate: (decontaminate ?? this.decontaminate).clamp(0.0, 1.0),
      );

  Map<String, dynamic> toJson() => {
        if (shift != _defaults.shift) "shift": shift,
        if (smooth > 0) "smooth": smooth,
        if (feather > 0) "feather": feather,
        if (contrast > 0) "contrast": contrast,
        if (decontaminate > 0) "decon": decontaminate,
      };

  factory MaskRefine.fromJson(Map<String, dynamic> json) =>
      const MaskRefine().copyWith(
        shift: jsonDouble(json["shift"], _defaults.shift),
        smooth: jsonDouble(json["smooth"], _defaults.smooth),
        feather: jsonDouble(json["feather"], _defaults.feather),
        contrast: jsonDouble(json["contrast"], _defaults.contrast),
        decontaminate: jsonDouble(json["decon"], _defaults.decontaminate),
      );
}

/// ImageMask is a picture's mask; see the top of this file.
class ImageMask {
  /// subject is the picture-store id of the found subject's grey mask (white
  /// kept), or empty to start from the whole picture.
  final String subject;

  /// marks are made over the subject, in order.
  final List<MaskMark> marks;

  final MaskRefine refine;

  /// invert swaps what the mask shows and hides.
  final bool invert;

  /// on is false to see the picture whole without losing the mask.
  final bool on;

  const ImageMask({
    this.subject = "",
    this.marks = const [],
    this.refine = const MaskRefine(),
    this.invert = false,
    this.on = true,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ImageMask();

  bool get empty => subject.isEmpty && marks.isEmpty && !invert && !refine.any;

  /// active is whether it changes what is drawn.
  bool get active => on && !empty;

  ImageMask copyWith({
    String? subject,
    List<MaskMark>? marks,
    MaskRefine? refine,
    bool? invert,
    bool? on,
  }) =>
      ImageMask(
        subject: subject ?? this.subject,
        marks: marks ?? this.marks,
        refine: refine ?? this.refine,
        invert: invert ?? this.invert,
        on: on ?? this.on,
      );

  ImageMask withMark(MaskMark mark) => copyWith(marks: [...marks, mark]);

  /// withLastMark is this mask with its last mark replaced by [mark]: a
  /// stroke growing as it is drawn.
  ImageMask withLastMark(MaskMark mark) => marks.isEmpty
      ? withMark(mark)
      : copyWith(marks: [...marks.sublist(0, marks.length - 1), mark]);

  Map<String, dynamic> toJson() => {
        if (subject.isNotEmpty) "subject": subject,
        if (marks.isNotEmpty) "marks": [for (var m in marks) m.toJson()],
        if (refine.any) "refine": refine.toJson(),
        if (invert) "invert": true,
        if (!on) "off": true,
      };

  factory ImageMask.fromJson(Map<String, dynamic> json) => ImageMask(
        // A picture-store id.
        subject: jsonId(json["subject"], _defaults.subject),
        marks:
            jsonObjects(json["marks"], MaskMark.fromJson, most: maxMaskMarks),
        refine: jsonSpec(json["refine"], MaskRefine.fromJson, _defaults.refine),
        invert: jsonBool(json["invert"], false),
        on: !jsonBool(json["off"], false),
      );
}
