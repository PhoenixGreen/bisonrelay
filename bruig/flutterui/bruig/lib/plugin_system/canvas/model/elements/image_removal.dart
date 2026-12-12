import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';

// image_removal.dart is a picture's background taken out: how (a colour
// key, a flood from the edges, by brightness, learnt from marks), the
// brush that takes out or puts back by hand, and the key that names the
// cut-out a picture store keeps (imaging/background_removal.dart does it).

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

/// RemovalStroke is one sweep of the background-removal brush. Points are
/// fractions of the picture's width and height, the radius of its shorter
/// side, so a stroke stays put when the element is resized or recropped. It
/// has no pressure and does all it can (its strength is 1). Strokes are
/// values: two alike are equal, so a picture's cut-out is known by them.
class RemovalStroke extends BrushPath {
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
    required super.points,
    required super.radius,
    required this.keep,
    super.hardness = 0.35,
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

  @override
  bool operator ==(Object other) =>
      other is RemovalStroke &&
      other.radius == radius &&
      other.hardness == hardness &&
      other.keep == keep &&
      other.snap == snap &&
      other.fill == fill &&
      other.fillInside == fillInside &&
      _samePoints(other.points, points);

  @override
  int get hashCode => _hashes[this] ??= Object.hash(
      Object.hashAll(points), radius, hardness, keep, snap, fill, fillInside);

  /// _hashes keeps each stroke's hash, worked out once: a picture is drawn
  /// every frame, and its cut-out is looked up by every stroke's points.
  static final _hashes = Expando<int>("removalStrokeHash");

  static bool _samePoints(List<Offset> a, List<Offset> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Map<String, dynamic> toJson() => {
        // Flat pairs, a stroke being hundreds of points; never rounded, as
        // the other brushes' are, so a saved stroke cuts the same pixels.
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
    var path = BrushPath.readJson(json,
        radius: 0.05, hardness: 0.35, hardnessKey: "hard");
    return RemovalStroke(
      points: path.points,
      radius: path.radius,
      keep: jsonBool(json["keep"], false),
      hardness: path.hardness,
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
  /// holds the brush marks so any change to a stroke shows. See [_marksKey].
  String cacheKey(String assetId) => "$assetId|${mode.name}|"
      "${colorToJson(keyColor)}|$tolerance|$softness|$threshold|$invert|$edge|"
      "${_marks[this] ??= "${_marksKey(strokes)}|${_marksKey(hints)}"}";

  /// _marks keeps each removal's marks' key, worked out once: it is asked
  /// for every time the picture is drawn.
  static final _marks = Expando<String>("removalMarksKey");

  /// _marksKey names brush marks by count, a hash of every stroke, and how
  /// far the last one has got: a key holding every point would be longer
  /// than the document.
  static String _marksKey(List<RemovalStroke> marks) => marks.isEmpty
      ? "0"
      : "${marks.length}:${Object.hashAll(marks).toRadixString(36)}:"
          "${marks.last.points.length}:"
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
