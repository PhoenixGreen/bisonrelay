import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';

import 'package:bruig/plugin_system/canvas/model/bone_skin.dart';
import 'package:bruig/plugin_system/canvas/model/bones.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_connect.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart'
    show ImageCrop;
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

// vector_element.dart is a drawing: an .svg kept as vectors to the screen
// and the export, and editable point by point. It is drawn as its file
// until first opened for editing; then it is taken apart into shapes, which
// are drawn and saved from then on. Anything that is not a shape (a
// gradient, words, a filter) is simplified or dropped then, after a warning.

/// VectorNode is one point of a shape's outline and the handles that bend
/// the segments either side, in the drawing's viewBox units. Handles are
/// offsets from the point, so they move with it; both zero is a corner.
class VectorNode {
  final double x;
  final double y;
  final double inX;
  final double inY;
  final double outX;
  final double outY;

  /// smooth keeps the two handles in line; off is a corner.
  final bool smooth;

  /// mirrored, for a smooth point, also keeps the handles the same length.
  final bool mirrored;

  VectorHandles get handles => !smooth
      ? VectorHandles.free
      : mirrored
          ? VectorHandles.mirrored
          : VectorHandles.aligned;

  /// width is the line's thickness here as a multiple of the shape's stroke
  /// width; it tapers between points.
  final double width;

  /// cap and join are this point's own line end and corner, or null for the
  /// shape's.
  final StrokeCap? cap;
  final StrokeJoin? join;

  const VectorNode(
    this.x,
    this.y, {
    this.inX = 0,
    this.inY = 0,
    this.outX = 0,
    this.outY = 0,
    this.smooth = false,
    this.mirrored = false,
    this.width = 1,
    this.cap,
    this.join,
  });

  Offset get point => Offset(x, y);
  Offset get inHandle => Offset(x + inX, y + inY);
  Offset get outHandle => Offset(x + outX, y + outY);
  bool get hasIn => inX != 0 || inY != 0;
  bool get hasOut => outX != 0 || outY != 0;

  VectorNode copyWith({
    double? x,
    double? y,
    double? inX,
    double? inY,
    double? outX,
    double? outY,
    bool? smooth,
    bool? mirrored,
    double? width,
    StrokeCap? cap,
    StrokeJoin? join,
    bool clearCap = false,
    bool clearJoin = false,
  }) =>
      VectorNode(
        x ?? this.x,
        y ?? this.y,
        inX: inX ?? this.inX,
        inY: inY ?? this.inY,
        outX: outX ?? this.outX,
        outY: outY ?? this.outY,
        smooth: smooth ?? this.smooth,
        mirrored: mirrored ?? this.mirrored,
        width: width ?? this.width,
        cap: clearCap ? null : cap ?? this.cap,
        join: clearJoin ? null : join ?? this.join,
      );

  /// reversed is this node on a run read the other way: its handles swap.
  VectorNode get reversed => VectorNode(x, y,
      inX: outX,
      inY: outY,
      outX: inX,
      outY: inY,
      smooth: smooth,
      mirrored: mirrored,
      width: width,
      cap: cap,
      join: join);

  VectorNode moved(Offset to) => copyWith(x: to.dx, y: to.dy);

  /// toJson is a short list, since a drawing can have thousands of points:
  /// x, y, inX, inY, outX, outY, then optionally the smooth flag, width, cap
  /// and join index (-1 for the shape's). Trailing zeros are left off.
  List<num> toJson() {
    // A point worked out as no number is saved as nought, which a file can
    // hold, rather than losing the whole canvas as it is saved.
    num r(double v) => v.isFinite ? double.parse(v.toStringAsFixed(3)) : 0;
    var out = <num>[r(x), r(y), r(inX), r(inY), r(outX), r(outY)];
    if (cap != null || join != null) {
      return [
        ...out,
        _smoothFlag,
        r(width),
        cap?.index ?? -1,
        join?.index ?? -1,
      ];
    }
    if (width != 1) return [...out, _smoothFlag, r(width)];
    if (smooth) return [...out, _smoothFlag];
    while (out.length > 2 && out.last == 0) {
      out.removeLast();
    }
    return out;
  }

  /// _smoothFlag is the seventh number: 0 corner, 1 smooth, 2 mirrored.
  int get _smoothFlag => !smooth ? 0 : (mirrored ? 2 : 1);

  /// maxWidth is the thickest a point is read as, times the shape's line:
  /// five times what the thickness tools set.
  static const maxWidth = 100.0;

  static VectorNode? fromJson(Object? json) {
    if (json is! List || json.length < 2) return null;
    Object? at(int i) => i < json.length ? json[i] : null;
    double place(int i) => _coordinate(at(i));
    var flag = jsonInt(at(6), 0);
    return VectorNode(place(0), place(1),
        inX: place(2),
        inY: place(3),
        outX: place(4),
        outY: place(5),
        smooth: flag == 1 || flag == 2,
        mirrored: flag == 2,
        width: jsonDouble(at(7), 1).clamp(0.0, maxWidth),
        cap: _pick(StrokeCap.values, at(8)),
        join: _pick(StrokeJoin.values, at(9)));
  }
}

/// _strokes reads a list of tint strokes or rub-outs.
List<VectorTint> _strokes(Object? raw, {bool erase = false}) => _counted(
    raw,
    (t) => switch (VectorTint.fromJson(t)) {
          var tint? => erase ? tint.erased : tint,
          null => null,
        },
    maxShapeTints);

/// _pick is [values] at index [i], or null for -1 or anything not an
/// index into it.
T? _pick<T>(List<T> values, Object? i) {
  var n = jsonInt(i, -1);
  return n >= 0 && n < values.length ? values[n] : null;
}

/// _coordinate is [v] as a place or a length in a drawing's units, within
/// [maxDrawingCoordinate] of nought; or [fallback].
double _coordinate(Object? v, [double fallback = 0]) =>
    jsonDouble(v, fallback).clamp(-maxDrawingCoordinate, maxDrawingCoordinate);

/// _point is [v], an [x, y] pair, as a place in a drawing's units, or
/// nought.
Offset _point(Object? v) => v is List && v.length == 2
    ? Offset(_coordinate(v[0]), _coordinate(v[1]))
    : Offset.zero;

/// _colourOrNone is [v] as a colour, or none where it is not a number.
Color? _colourOrNone(Object? v) => jsonNum(v) == null ? null : colorFromJson(v);

/// _upTo is [v] where it is a string of at most [most] characters, or
/// empty: for a name that others find a shape or a bone by, which cut
/// short could name another.
String _upTo(Object? v, int most) => v is String && v.length <= most ? v : "";

/// _pointsLeft is how many more points the drawing being read may take
/// (see maxDrawingPoints), or null while no whole drawing is being read.
int? _pointsLeft;

/// _counted reads the list [v] as [jsonList] does, at most [most] entries
/// and no more than the drawing being read has left; every entry looked at
/// is taken from what it has left, kept or not, so a list of entries that
/// are all thrown away costs as much as one that is kept.
List<T> _counted<T>(Object? v, T? Function(Object? entry) parse, int most) {
  if (v is! List) return const [];
  var take = _pointsFor(most);
  _spend(math.min(v.length, take));
  return jsonList(v, parse, most: take);
}

/// _pointsFor is how many of [most] points the drawing being read may still
/// take, and _spend takes [n] from what it has left.
int _pointsFor(int most) => math.min(most, math.max(0, _pointsLeft ?? most));
void _spend(int n) {
  if (_pointsLeft case var left?) _pointsLeft = left - n;
}

enum VectorHandles {
  /// free: each on its own -- a corner.
  free("Free"),

  /// aligned: in line, each its own length.
  aligned("Aligned"),

  /// mirrored: in line and the same length.
  mirrored("Mirrored");

  final String label;
  const VectorHandles(this.label);
}

/// VectorPath is one unbroken run of points; a ring is two runs, the
/// outside and the hole.
class VectorPath {
  final List<VectorNode> nodes;
  final bool closed;

  /// part is which piece of its cut shape this run is in: a part's runs are
  /// picked and moved together, and the shape stays one shape. Zero for an
  /// uncut shape. See vector_cut.dart.
  final int part;

  const VectorPath(this.nodes, {this.closed = false, this.part = 0});

  VectorPath copyWith({List<VectorNode>? nodes, bool? closed, int? part}) =>
      VectorPath(nodes ?? this.nodes,
          closed: closed ?? this.closed, part: part ?? this.part);

  Map<String, dynamic> toJson() => {
        "n": [for (var n in nodes) n.toJson()],
        if (closed) "c": true,
        if (part != 0) "pt": part,
      };

  static VectorPath? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    // As many points as a picture's brush mark: a pencil line is one run.
    return VectorPath(_counted(json["n"], VectorNode.fromJson, maxMarkPoints),
        closed: json["c"] == true,
        // A piece of a cut shape is one of its runs.
        part: jsonInt(json["pt"], 0).clamp(0, maxShapeRuns));
  }
}

/// ShapeAnimationPart is what a shape can do its own way rather than the
/// drawing's.
enum ShapeAnimationPart { arriving, looping, leaving }

/// VectorShape is one shape of the drawing: one or more runs of points and
/// how they are painted.
class VectorShape {
  final List<VectorPath> paths;

  /// fill and stroke are its colours, or null for none.
  final Color? fill;
  final Color? stroke;

  /// fillFade and strokeFade fade fill and line towards a second colour, or
  /// null for flat.
  final GradientSpec? fillFade;
  final GradientSpec? strokeFade;

  /// strokeWidth is in the drawing's units, so it scales with it.
  final double strokeWidth;
  final StrokeCap cap;
  final StrokeJoin join;

  /// evenOdd is the file's fill-rule: a run inside another is a hole even
  /// when it winds the same way.
  final bool evenOdd;

  /// combine is how this shape combines into the one before (see
  /// VectorCombine), or null for a shape of its own. The first of a combined
  /// run gives the result its fill and stroke; the others give only their
  /// outlines and keep their colours for when they are separated.
  final VectorCombine? combine;

  /// tints and erasures are the tint brush and eraser strokes painted over
  /// this shape, in the drawing's units. Held per shape so a shape drawn
  /// later over the place is not tinted, and a deleted shape takes its tints.
  /// An eraser's paint is never put through mapColours: it is only a mask,
  /// never seen.
  final List<VectorTint> tints;
  final List<VectorTint> erasures;

  /// cue is when this shape comes in, in the playlist (see VectorCue), and
  /// cueGap the frames after the shape before it. Read for the first of a
  /// combined run, which comes in as one.
  final VectorCue cue;
  final int cueGap;

  /// cueLength is the frames this shape takes to come in, or null for the
  /// drawing's own arrival.
  final int? cueLength;

  /// owns is which parts of [animation] this shape has made its own; the
  /// rest follow the drawing. See animatedAs.
  final Set<ShapeAnimationPart> owns;

  /// text is the words this shape is the letters of while it is still text
  /// (from the text tool); once its points are edited it is an ordinary
  /// shape. See liveText.
  final VectorText? text;

  /// animation is this shape's own animation, or null to animate with the
  /// drawing; timing comes from the playlist. Read for the first of a
  /// combined run.
  final ElementAnimation? animation;

  /// hidden leaves the shape out and locked keeps it as it is; neither can be
  /// picked on the canvas. Read for the first of a combined run, as [cue] is.
  final bool hidden;
  final bool locked;

  /// origin is a tag naming what made this shape, kept through every edit;
  /// null for a hand-drawn one. Nothing sets it yet.
  final String? origin;

  /// cueAt is the frame after the drawing starts arriving that this shape
  /// starts on, for [VectorCue.at].
  final int cueAt;

  /// label is words this shape shows as type, in its fill colour, or null.
  /// A shape with a label and no points is just the words.
  final VectorLabel? label;

  /// dash is the line's dashes and gaps, in the drawing's units, or null for
  /// an unbroken line.
  final List<double>? dash;

  /// headStart and headEnd are what an open line ends in; headSize is how
  /// big, times the line's width.
  final VectorHead headStart;
  final VectorHead headEnd;
  final double headSize;

  /// name is what the shape is called in the Layers panel ("Left arm"), or
  /// empty to be numbered there. Kept in a saved drawing (vectorSvg).
  final String name;

  /// bone is the bone (VectorElement.bones) the shape is tied to and moves
  /// with, whole, as it is posed; empty for none. See bones.dart.
  final String bone;

  /// weights are the pulls painted on its points by the weight brush: for
  /// each bone, the points (counted through its runs in order) and how hard
  /// that bone pulls each, 0 to 1. Points not painted go as tied and bent
  /// (bone_skin.dart). Kept in a saved drawing (vectorSvg).
  final Map<String, Map<int, double>> weights;

  /// boneByHand is whether [bone] was chosen by hand (tied, or untied, to
  /// a bone picked): tying each shape to its nearest bone leaves it be.
  final bool boneByHand;

  /// layer joins this shape with the shapes beside it that share it into
  /// one Layers row (a merge, keeping each shape's own fill and line); empty
  /// for a row of its own. Kept in a saved drawing (vectorSvg).
  final String layer;

  /// repeat draws copies of this shape in rows and columns, each coming in
  /// after the one before, or null for one. See vectorShown.
  final VectorRepeat? repeat;

  /// bind stretches this shape by a sheet's value, or null. See VectorBind.
  final VectorBind? bind;

  /// connect makes this shape a connector between two others, its run
  /// worked out from where they are, or null. See vector_connect.dart.
  final VectorConnect? connect;

  const VectorShape({
    required this.paths,
    this.fill,
    this.stroke,
    this.fillFade,
    this.strokeFade,
    this.strokeWidth = 1,
    this.cap = StrokeCap.butt,
    this.join = StrokeJoin.miter,
    this.evenOdd = false,
    this.combine,
    this.tints = const [],
    this.erasures = const [],
    this.cue = VectorCue.together,
    this.cueGap = 12,
    this.cueLength,
    this.animation,
    this.owns = const {},
    this.text,
    this.hidden = false,
    this.locked = false,
    this.origin,
    this.cueAt = 0,
    this.label,
    this.dash,
    this.headStart = VectorHead.none,
    this.headEnd = VectorHead.none,
    this.headSize = 4,
    this.repeat,
    this.bind,
    this.connect,
    this.name = "",
    this.bone = "",
    this.boneByHand = false,
    this.weights = const {},
    this.layer = "",
  });

  VectorShape copyWith({
    List<VectorPath>? paths,
    Color? fill,
    Color? stroke,
    GradientSpec? fillFade,
    bool flatFill = false,
    GradientSpec? strokeFade,
    bool flatStroke = false,
    bool clearFill = false,
    bool clearStroke = false,
    double? strokeWidth,
    StrokeCap? cap,
    StrokeJoin? join,
    bool? evenOdd,
    VectorCombine? combine,
    bool clearCombine = false,
    List<VectorTint>? tints,
    List<VectorTint>? erasures,
    VectorCue? cue,
    int? cueGap,
    int? cueLength,
    bool clearCueLength = false,
    ElementAnimation? animation,
    Set<ShapeAnimationPart>? owns,
    bool clearAnimation = false,
    VectorText? text,
    bool clearText = false,
    bool? hidden,
    bool? locked,
    String? origin,
    bool clearOrigin = false,
    int? cueAt,
    VectorLabel? label,
    bool clearLabel = false,
    List<double>? dash,
    bool clearDash = false,
    VectorHead? headStart,
    VectorHead? headEnd,
    double? headSize,
    VectorRepeat? repeat,
    bool clearRepeat = false,
    VectorBind? bind,
    bool clearBind = false,
    VectorConnect? connect,
    bool clearConnect = false,
    String? name,
    String? bone,
    bool? boneByHand,
    Map<String, Map<int, double>>? weights,
    String? layer,
  }) =>
      VectorShape(
        paths: paths ?? this.paths,
        fill: clearFill ? null : fill ?? this.fill,
        stroke: clearStroke ? null : stroke ?? this.stroke,
        fillFade: flatFill || clearFill ? null : fillFade ?? this.fillFade,
        strokeFade:
            flatStroke || clearStroke ? null : strokeFade ?? this.strokeFade,
        strokeWidth: strokeWidth ?? this.strokeWidth,
        cap: cap ?? this.cap,
        join: join ?? this.join,
        evenOdd: evenOdd ?? this.evenOdd,
        combine: clearCombine ? null : combine ?? this.combine,
        tints: tints ?? this.tints,
        erasures: erasures ?? this.erasures,
        cue: cue ?? this.cue,
        cueGap: cueGap ?? this.cueGap,
        cueLength: clearCueLength ? null : cueLength ?? this.cueLength,
        animation: clearAnimation ? null : animation ?? this.animation,
        owns: clearAnimation ? const {} : owns ?? this.owns,
        text: clearText ? null : text ?? this.text,
        hidden: hidden ?? this.hidden,
        locked: locked ?? this.locked,
        origin: clearOrigin ? null : origin ?? this.origin,
        cueAt: cueAt ?? this.cueAt,
        label: clearLabel ? null : label ?? this.label,
        dash: clearDash ? null : dash ?? this.dash,
        headStart: headStart ?? this.headStart,
        headEnd: headEnd ?? this.headEnd,
        headSize: headSize ?? this.headSize,
        repeat: clearRepeat ? null : repeat ?? this.repeat,
        bind: clearBind ? null : bind ?? this.bind,
        connect: clearConnect ? null : connect ?? this.connect,
        name: name ?? this.name,
        bone: bone ?? this.bone,
        boneByHand: boneByHand ?? this.boneByHand,
        weights: weights ?? this.weights,
        layer: layer ?? this.layer,
      );

  /// mapColours maps the shape's fill and line (none stays none; the line
  /// hidden with no width), their fades, its tints, its words' own colour,
  /// its copies' colours and its own arrival, all hidden while the shape is.
  /// Its erasers are left alone.
  VectorShape mapColours(ColourMap f) {
    var g = f.shownOnlyIf(!hidden);
    var p = ColourPass(g);
    var fill = p.orNone(this.fill);
    var stroke = p.orNone(this.stroke, shown: strokeWidth > 0);
    var fillFade = p.partOrNone(this.fillFade, (x) => x.mapColours(g));
    var strokeFade = p.partOrNone(
        this.strokeFade, (x) => x.mapColours(g.shownOnlyIf(strokeWidth > 0)));
    var tints = p.list(this.tints, (t) => t.mapColours(g));
    var label = p.partOrNone(this.label, (l) => l.mapColours(g));
    var repeat = p.partOrNone(this.repeat, (r) => r.mapColours(g));
    var animation = p.partOrNone(this.animation, (a) => a.mapColours(g));
    if (!p.changed) return this;
    return copyWith(
      fill: fill,
      stroke: stroke,
      fillFade: fillFade,
      strokeFade: strokeFade,
      tints: tints,
      label: label,
      repeat: repeat,
      animation: animation,
    );
  }

  /// holdsFill is whether a fill shows in the shape: a closed run, text, or
  /// words alone, which take the fill as their colour. An open line or a
  /// connector is a line, and a fill colour for every shape passes it by.
  bool get holdsFill =>
      connect == null &&
      (text != null ||
          paths.any((p) => p.closed) ||
          (paths.isEmpty && label != null));

  /// tapered is whether any point's width differs (see VectorNode.width).
  bool get tapered => paths.any((p) => p.nodes.any((n) => n.width != 1));

  /// ownLine is whether the line must be drawn point by point: tapered or
  /// with per-point caps or joins, which one stroke cannot draw.
  bool get ownLine =>
      tapered ||
      paths.any((p) => p.nodes.any((n) => n.cap != null || n.join != null));

  /// path is the outline as one path, in the drawing's units.
  Path get path {
    var out = Path()
      ..fillType = evenOdd ? PathFillType.evenOdd : PathFillType.nonZero;
    for (var run in paths) {
      var nodes = run.nodes;
      if (nodes.isEmpty) continue;
      out.moveTo(nodes.first.x, nodes.first.y);
      void segment(VectorNode a, VectorNode b) {
        if (!a.hasOut && !b.hasIn) {
          out.lineTo(b.x, b.y);
        } else {
          var c1 = a.outHandle, c2 = b.inHandle;
          out.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, b.x, b.y);
        }
      }

      for (var i = 1; i < nodes.length; i++) {
        segment(nodes[i - 1], nodes[i]);
      }
      if (run.closed && nodes.length > 1) {
        segment(nodes.last, nodes.first);
        out.close();
      }
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
        "p": [for (var p in paths) p.toJson()],
        if (fill != null) "f": colorToJson(fill!),
        if (stroke != null) "s": colorToJson(stroke!),
        if (fillFade != null) "ff": fillFade!.toJson(),
        if (strokeFade != null) "sf": strokeFade!.toJson(),
        if (strokeWidth != 1) "w": strokeWidth,
        if (cap != StrokeCap.butt) "cap": cap.name,
        if (join != StrokeJoin.miter) "join": join.name,
        if (evenOdd) "eo": true,
        if (combine != null) "op": combine!.name,
        if (tints.isNotEmpty) "tints": [for (var t in tints) t.toJson()],
        if (erasures.isNotEmpty) "rub": [for (var t in erasures) t.toJson()],
        if (cue != VectorCue.together) "cue": cue.name,
        if (cueGap != 12) "cueGap": cueGap,
        if (cueLength != null) "cueLength": cueLength,
        if (animation != null) "anim": animation!.toJson(),
        if (animation != null) "animOwn": [for (var p in owns) p.name],
        if (liveText case var t?) "text": t.toJson(),
        if (hidden) "hid": true,
        if (locked) "lock": true,
        if (origin != null) "from": origin,
        if (cue == VectorCue.at) "cueAt": cueAt,
        if (label != null) "label": label!.toJson(),
        if (dash != null) "dash": dash,
        if (headStart != VectorHead.none) "head0": headStart.name,
        if (headEnd != VectorHead.none) "head1": headEnd.name,
        if (headSize != 4) "headSize": headSize,
        if (repeat != null) "repeat": repeat!.toJson(),
        if (bind != null) "bind": bind!.toJson(),
        if (connect != null) "connect": connect!.toJson(),
        if (name.isNotEmpty) "name": name,
        if (bone.isNotEmpty) "bone": bone,
        if (boneByHand) "boneHand": true,
        if (weights.isNotEmpty) "wt": weightsJson(weights),
        if (layer.isNotEmpty) "layer": layer,
      };

  /// liveText is [text] while the shape is still its letters as laid out
  /// (perhaps moved), or null once edited.
  VectorText? get liveText {
    var t = text;
    if (t == null || t.signature != pathSignature(paths)) return null;
    return t;
  }

  /// textOrigin is where [liveText]'s first line starts on its baseline,
  /// wherever the shape has moved.
  Offset? get textOrigin {
    var t = liveText;
    if (t == null) return null;
    var first = paths.where((r) => r.nodes.isNotEmpty).firstOrNull;
    return first == null ? t.origin : first.nodes.first.point + t.fromFirst;
  }

  /// maxHeadSize is the biggest a line's end is read as, times the line's
  /// width: five times what the panel offers.
  static const maxHeadSize = 100.0;

  /// maxDashes is the most lengths a dash is read with: the panel makes
  /// two, and a file's dash array rarely more than six.
  static const maxDashes = 8;

  static VectorShape? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return VectorShape(
      paths: _counted(json["p"], VectorPath.fromJson, maxShapeRuns),
      fill: _colourOrNone(json["f"]),
      stroke: _colourOrNone(json["s"]),
      fillFade: jsonSpec<GradientSpec?>(json["ff"], GradientSpec.fromJson, null),
      strokeFade:
          jsonSpec<GradientSpec?>(json["sf"], GradientSpec.fromJson, null),
      strokeWidth: _coordinate(json["w"], 1).clamp(0.0, maxDrawingCoordinate),
      cap: StrokeCap.values.firstWhere((c) => c.name == json["cap"],
          orElse: () => StrokeCap.butt),
      join: StrokeJoin.values.firstWhere((j) => j.name == json["join"],
          orElse: () => StrokeJoin.miter),
      evenOdd: json["eo"] == true,
      combine:
          VectorCombine.values.where((c) => c.name == json["op"]).firstOrNull,
      tints: _strokes(json["tints"]),
      erasures: _strokes(json["rub"], erase: true),
      cue: VectorCue.values.where((c) => c.name == json["cue"]).firstOrNull ??
          VectorCue.together,
      // Frames either way (a gap below nought overlaps the shape before),
      // no further than a scene runs.
      cueGap: jsonInt(json["cueGap"], 12).clamp(-maxFrameCount, maxFrameCount),
      cueLength: jsonNum(json["cueLength"]) == null
          ? null
          : jsonInt(json["cueLength"], 0).clamp(0, maxFrameCount),
      text: jsonSpec<VectorText?>(json["text"], VectorText.fromJson, null),
      animation:
          jsonSpec<ElementAnimation?>(json["anim"], ElementAnimation.fromJson, null),
      hidden: json["hid"] == true,
      locked: json["lock"] == true,
      origin: switch (json["from"]) {
        String from => jsonLabel(from, ""),
        _ => null,
      },
      cueAt: jsonInt(json["cueAt"], 0).clamp(-maxFrameCount, maxFrameCount),
      label: VectorLabel.fromJson(json["label"]),
      dash: json["dash"] is List
          ? jsonList(
              json["dash"],
              (d) => switch (jsonNum(d)) {
                    var n? when n > 0 => n
                        .toDouble()
                        .clamp(minDashLength, maxDrawingCoordinate),
                    _ => null,
                  },
              most: maxDashes)
          : null,
      headStart: VectorHead.fromName(jsonStr(json["head0"])),
      headEnd: VectorHead.fromName(jsonStr(json["head1"])),
      headSize: jsonDouble(json["headSize"], 4).clamp(0.0, maxHeadSize),
      repeat: VectorRepeat.fromJson(json["repeat"]),
      bind: VectorBind.fromJson(json["bind"]),
      connect: VectorConnect.fromJson(json["connect"]),
      name: _upTo(json["name"], maxNameLength),
      bone: _upTo(json["bone"], maxBoneIdLength),
      boneByHand: json["boneHand"] == true,
      weights: weightsFromJson(json["wt"],
          most: _pointsFor(maxDrawingPoints), looked: _spend),
      layer: _upTo(json["layer"], maxLayerLength),
      owns: {
        ...jsonList(
            json["animOwn"],
            (n) => ShapeAnimationPart.values.where((p) => p.name == n).firstOrNull,
            most: ShapeAnimationPart.values.length),
      },
    );
  }

  /// maxNameLength and maxLayerLength are the longest a shape's name and its
  /// layer's are read as: a connector finds a shape by its name, and a layer
  /// is one row's name in the Layers panel.
  static const maxNameLength = 80, maxLayerLength = 40;
}

/// VectorCue is when a shape comes in: with the one before, as it
/// finishes, or a number of frames after. With every shape together (the
/// default) the drawing comes in as one.
enum VectorCue {
  together("With previous"),
  after("After previous"),
  gap("After a gap"),

  /// at starts the shape a set number of frames (VectorShape.cueAt) after
  /// the drawing starts arriving. Once any shape is set so, every shape's
  /// times are real frames: the arrival's length no longer stretches them.
  at("At a set time");

  final String label;
  const VectorCue(this.label);

  /// next is the next of the cues that follow the one before -- together,
  /// after, after a gap -- round again; a set time isn't one of them.
  VectorCue get next => switch (this) {
        together => after,
        after => gap,
        gap || at => together,
      };
}

/// VectorHead is what an open line ends in.
enum VectorHead {
  none("None"),
  arrow("Arrow"),
  dot("Dot"),
  bar("Bar");

  final String label;
  const VectorHead(this.label);

  static VectorHead fromName(String? name) =>
      values.where((h) => h.name == name).firstOrNull ?? VectorHead.none;
}

/// DashKind is which of the panel's dashes a shape's line is drawn in, each
/// in proportion to the line's width. A dash read from a file that is none
/// of these is taken as the nearest.
enum DashKind {
  none("None"),
  dashed("Dashed"),
  long("Long"),
  dotted("Dotted");

  final String label;
  const DashKind(this.label);

  /// of is which kind [s]'s dash is.
  static DashKind of(VectorShape s) {
    var d = s.dash;
    if (d == null || d.length < 2) return none;
    if (d[0] < 0.1 * d[1]) return dotted;
    // Measured against the width [on] dashes by, so a line thinner than one
    // unit reads back as the kind it was given.
    return d[0] / math.max(1.0, s.strokeWidth) > 4.5 ? long : dashed;
  }

  /// on is [s] dashed as this kind; dots are round, so a dotted line's ends
  /// are rounded too.
  VectorShape on(VectorShape s) {
    var w = math.max(1.0, s.strokeWidth);
    return switch (this) {
      none => s.copyWith(clearDash: true),
      dashed => s.copyWith(dash: [w * 3, w * 2]),
      long => s.copyWith(dash: [w * 6, w * 3]),
      dotted => s.copyWith(dash: [w * 0.01, w * 2], cap: StrokeCap.round),
    };
  }
}

/// StrokeCapLabel is the panel's name for how a line ends.
extension StrokeCapLabel on StrokeCap {
  String get label => switch (this) {
        StrokeCap.butt => "Flat",
        StrokeCap.round => "Round",
        StrokeCap.square => "Square",
      };
}

/// StrokeJoinLabel is the panel's name for how a line turns a corner.
extension StrokeJoinLabel on StrokeJoin {
  String get label => switch (this) {
        StrokeJoin.miter => "Sharp",
        StrokeJoin.round => "Round",
        StrokeJoin.bevel => "Cut",
      };
}

/// VectorLabel is words a shape shows as type -- set in a font, not traced
/// into points, so they stay words: editable, and the same in every export.
/// They sit in a box [width] wide from [at] (its top left), in the
/// drawing's units, so they scale and move with the drawing.
class VectorLabel {
  final String text;
  final String family;
  final double size;
  final int weight;
  final TextAlign align;
  final Offset at;
  final double width;
  final double spacing;
  final double leading;

  /// color is the words' own colour, or null for the shape's fill: a pale
  /// box can carry dark words.
  final Color? color;

  const VectorLabel({
    this.text = "",
    this.family = "Inter",
    this.size = 24,
    this.weight = 600,
    this.align = TextAlign.left,
    this.at = Offset.zero,
    this.width = 200,
    this.spacing = 0,
    this.leading = 1.2,
    this.color,
  });

  VectorLabel copyWith(
          {String? text,
          String? family,
          double? size,
          int? weight,
          TextAlign? align,
          Offset? at,
          double? width,
          double? spacing,
          double? leading,
          Color? color,
          bool clearColor = false}) =>
      VectorLabel(
          text: text ?? this.text,
          family: family ?? this.family,
          size: size ?? this.size,
          weight: weight ?? this.weight,
          align: align ?? this.align,
          at: at ?? this.at,
          width: width ?? this.width,
          spacing: spacing ?? this.spacing,
          leading: leading ?? this.leading,
          color: clearColor ? null : color ?? this.color);

  /// box is where the words sit: [width] across, a line's height for each
  /// line down.
  Rect get box => Rect.fromLTWH(at.dx, at.dy, width,
      size * leading * (text.split("\n").length.clamp(1, 1000)));

  VectorLabel moved(Offset by) => copyWith(at: at + by);

  /// mapColours maps the words' own colour; none (the shape's fill) stays
  /// none.
  VectorLabel mapColours(ColourMap f) {
    var p = ColourPass(f);
    var color = p.orNone(this.color);
    return p.changed ? copyWith(color: color) : this;
  }

  Map<String, dynamic> toJson() => {
        "t": text,
        if (family != "Inter") "font": family,
        "size": size,
        if (weight != 600) "weight": weight,
        if (align != TextAlign.left) "align": align.name,
        "at": [at.dx, at.dy],
        "w": width,
        if (spacing != 0) "ls": spacing,
        if (leading != 1.2) "lh": leading,
        if (color != null) "c": colorToJson(color!),
      };

  static VectorLabel? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    var at = json["at"];
    return VectorLabel(
      text: jsonString(json["t"], ""),
      family: jsonLabel(json["font"], "Inter"),
      size: jsonDouble(json["size"], 24).clamp(1, 1000).toDouble(),
      weight: jsonInt(json["weight"], 600).clamp(100, 900),
      align:
          TextAlign.values.where((a) => a.name == json["align"]).firstOrNull ??
              TextAlign.left,
      at: _point(at),
      width: jsonDouble(json["w"], 200).clamp(1, 1e5).toDouble(),
      // As far apart, or together, as the largest letters are high.
      spacing: jsonDouble(json["ls"], 0).clamp(-1000.0, 1000.0),
      leading: jsonDouble(json["lh"], 1.2).clamp(0.5, 5).toDouble(),
      color: _colourOrNone(json["c"]),
    );
  }
}

/// VectorRepeat draws a shape [count] times, [columns] to a row, each copy
/// [step] on from the last along the row and [rowStep] down per row. Each
/// copy comes in after the one before, taking [each] frames (or the shape's
/// own cue length). [colours], if any, colour the copies in turn (fill, and
/// line where the shape has one).
class VectorRepeat {
  final int count;
  final int columns;
  final Offset step;
  final double rowStep;
  final List<Color> colours;
  final int? each;

  const VectorRepeat({
    this.count = 1,
    this.columns = 1,
    this.step = Offset.zero,
    this.rowStep = 0,
    this.colours = const [],
    this.each,
  });

  /// maxCount bounds a repeat read from a file.
  static const maxCount = 2000;

  /// copyWith is this repeat with what is given changed; [clearEach] gives
  /// the copies the shape's own cue length again.
  VectorRepeat copyWith({
    int? count,
    int? columns,
    Offset? step,
    double? rowStep,
    List<Color>? colours,
    int? each,
    bool clearEach = false,
  }) =>
      VectorRepeat(
        count: count ?? this.count,
        columns: columns ?? this.columns,
        step: step ?? this.step,
        rowStep: rowStep ?? this.rowStep,
        colours: colours ?? this.colours,
        each: clearEach ? null : each ?? this.each,
      );

  /// offsetOf is where copy [i] sits from the first.
  Offset offsetOf(int i) {
    var cols = columns < 1 ? 1 : columns;
    return Offset(
        step.dx * (i % cols), step.dy * (i % cols) + rowStep * (i ~/ cols));
  }

  /// mapColours maps the colours the copies take in turn.
  VectorRepeat mapColours(ColourMap f) {
    var p = ColourPass(f);
    var colours = p.list(this.colours, (c) => p(c));
    if (!p.changed) return this;
    return copyWith(colours: colours);
  }

  Map<String, dynamic> toJson() => {
        "n": count,
        if (columns != 1) "cols": columns,
        "dx": step.dx,
        if (step.dy != 0) "dy": step.dy,
        if (rowStep != 0) "row": rowStep,
        if (colours.isNotEmpty)
          "colors": [for (var c in colours) colorToJson(c)],
        if (each != null) "each": each,
      };

  static VectorRepeat? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    var n = jsonInt(json["n"], 0);
    if (n < 1) return null;
    return VectorRepeat(
      count: n.clamp(1, maxCount),
      columns: jsonInt(json["cols"], 1).clamp(1, maxCount),
      step: Offset(_coordinate(json["dx"]), _coordinate(json["dy"])),
      rowStep: _coordinate(json["row"]),
      // One for each copy at most: past that none is used.
      colours: _counted(json["colors"], _colourOrNone, maxCount),
      each: jsonNum(json["each"]) == null
          ? null
          : jsonInt(json["each"], 1).clamp(1, maxFrameCount),
    );
  }
}

/// VectorBind stretches a shape by a number in one of the canvas's sheets:
/// [value] / [max] of its size, from its left edge (axis x) or its foot
/// (axis y) -- a bar that is its data. [value] is the sheet's number as last
/// read (see bindVectors), kept so the drawing draws without the sheets.
class VectorBind {
  final String sheet;
  final String cell;
  final double max;
  final bool vertical;
  final double? value;

  const VectorBind({
    this.sheet = "",
    this.cell = "",
    this.max = 100,
    this.vertical = false,
    this.value,
  });

  /// copyWith is this bind with what is given changed, its value as last
  /// read kept: [withValue] reads it again.
  VectorBind copyWith(
          {String? sheet, String? cell, double? max, bool? vertical}) =>
      VectorBind(
          sheet: sheet ?? this.sheet,
          cell: cell ?? this.cell,
          max: max ?? this.max,
          vertical: vertical ?? this.vertical,
          value: value);

  VectorBind withValue(double? v) => VectorBind(
      sheet: sheet, cell: cell, max: max, vertical: vertical, value: v);

  /// share is how much of its drawn size the shape keeps, 0 to 1, or null
  /// with nothing read yet.
  double? get share {
    var v = value;
    if (v == null || max <= 0 || !v.isFinite) return null;
    return (v / max).clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() => {
        "sheet": sheet,
        "cell": cell,
        "max": max,
        if (vertical) "axis": "y",
        if (value != null) "v": value,
      };

  static VectorBind? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return VectorBind(
      sheet: jsonId(json["sheet"], ""),
      cell: jsonId(json["cell"], ""),
      // A sheet's number may be any size, so the full mark and the value
      // last read are only held to being finite.
      max: jsonDouble(json["max"], 100),
      vertical: json["axis"] == "y",
      value: jsonNum(json["v"])?.toDouble(),
    );
  }
}

/// VectorCombine is the Boolean tool's operators. Kept live rather than
/// applied once, so every shape keeps its points and stays editable.
enum VectorCombine {
  /// unite joins it on: the outline round both.
  unite("Unite", PathOperation.union),

  /// subtract cuts it out: a hole, or a bite.
  subtract("Subtract", PathOperation.difference),

  /// intersect keeps only where it overlaps.
  intersect("Intersect", PathOperation.intersect),

  /// exclude keeps where one or the other is, but not both.
  exclude("Exclude", PathOperation.xor);

  final String label;
  final PathOperation operation;
  const VectorCombine(this.label, this.operation);
}

/// VectorTint is one tint brush (or eraser) stroke, seen only on a shape's
/// lines, fills, or both. Held by the shapes it was painted over, in the
/// drawing's units so it moves and scales with them.
class VectorTint {
  /// points is the brush's path; one point is a dab.
  final List<Offset> points;

  /// paint is one colour, or a gradient laid across the stroke.
  final PaintSpec paint;

  /// width is the brush's width, in the drawing's units.
  final double width;

  /// soft is how far the edge fades: 0 hard, 1 from the middle out.
  final double soft;

  /// line and fill are where it shows.
  final bool line;
  final bool fill;

  /// erase takes tint off rather than putting it on.
  final bool erase;

  const VectorTint({
    required this.points,
    required this.paint,
    this.width = 10,
    this.soft = 0.5,
    this.line = true,
    this.fill = true,
    this.erase = false,
  });

  VectorTint get erased => erase
      ? this
      : VectorTint(
          points: points,
          paint: paint,
          width: width,
          soft: soft,
          line: line,
          fill: fill,
          erase: true);

  /// bounds is round its points, out by half its width.
  Rect get bounds {
    var r = Rect.fromPoints(points.first, points.first);
    for (var p in points) {
      r = r.expandToInclude(Rect.fromPoints(p, p));
    }
    return r.inflate(width / 2);
  }

  VectorTint withPoint(Offset p) => VectorTint(
      points: [...points, p],
      paint: paint,
      width: width,
      soft: soft,
      line: line,
      fill: fill,
      erase: erase);

  /// mapColours maps the tint's paint, hidden where it lands on neither line
  /// nor fill. An eraser's is left alone: it is a mask.
  VectorTint mapColours(ColourMap f) {
    if (erase) return this;
    var next = paint.mapColours(f.shownOnlyIf(line || fill));
    if (identical(next, paint)) return this;
    return VectorTint(
        points: points,
        paint: next,
        width: width,
        soft: soft,
        line: line,
        fill: fill,
        erase: erase);
  }

  /// mapped is this stroke with every point put through [f], for when the
  /// points under it move or scale.
  VectorTint mapped(Offset Function(Offset) f, {double scale = 1}) =>
      VectorTint(
          points: [for (var p in points) f(p)],
          paint: paint,
          width: width * scale,
          soft: soft,
          line: line,
          fill: fill,
          erase: erase);

  Map<String, dynamic> toJson() {
    // A number worked out as no number is saved as nought, which a file can
    // hold, rather than losing the whole canvas as it is saved.
    num r(double v) => v.isFinite ? double.parse(v.toStringAsFixed(2)) : 0;
    return {
      "p": [
        for (var p in points) ...[r(p.dx), r(p.dy)]
      ],
      "c": paint.toJson(),
      "w": r(width),
      if (soft != 0.5) "soft": soft,
      if (!line) "line": false,
      if (!fill) "fill": false,
      if (erase) "erase": true,
    };
  }

  static VectorTint? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    var raw = json["p"];
    if (raw is! List || raw.length < 2) return null;
    // As many points as a picture's brush mark, two numbers each, and every
    // pair looked at taken from what the drawing being read has left.
    var pairs = math.min(raw.length ~/ 2, _pointsFor(maxMarkPoints));
    _spend(pairs);
    var points = <Offset>[
      for (var i = 0; i < pairs * 2; i += 2)
        if ((jsonNum(raw[i]), jsonNum(raw[i + 1])) case (var x?, var y?))
          Offset(_coordinate(x), _coordinate(y)),
    ];
    if (points.isEmpty) return null;
    return VectorTint(
      points: points,
      paint: PaintSpec.fromJson(json["c"], const Color(0xFFE5484D)),
      width: _coordinate(json["w"], 10).clamp(0.0, maxDrawingCoordinate),
      soft: jsonDouble(json["soft"], 0.5).clamp(0.0, 1.0),
      line: json["line"] != false,
      fill: json["fill"] != false,
      erase: json["erase"] == true,
    );
  }
}

enum VectorFit {
  /// contain is the whole drawing, as large as fits, never squashed.
  contain("Fit"),

  /// cover fills the box unsquashed, cut off where it does not fit.
  cover("Fill"),

  /// stretch fills the box, the drawing taking its shape.
  stretch("Stretch");

  final String label;
  const VectorFit(this.label);

  static VectorFit fromName(String? name) =>
      values.firstWhere((f) => f.name == name, orElse: () => VectorFit.contain);
}

/// defaultHandleColor is the edit handles' colour until one is chosen: a
/// blue that reads on light and dark drawings.
const Color defaultHandleColor = Color(0xFF2F80ED);

/// VectorElement is a drawing on the canvas; see the note at the top.
class VectorElement extends CanvasElement {
  /// assetId is the file the drawing came from, in the Vectors store.
  final String assetId;

  /// viewBox is the drawing's coordinate space, fitted to the box. Empty
  /// until first taken apart; until then it is read from the file.
  final Rect viewBox;

  /// shapes is the drawing taken apart, or null while drawn as its file.
  final List<VectorShape>? shapes;

  final VectorFit fit;

  /// handleColor and handleSize are how edit points are drawn, so they can be
  /// told from the drawing whatever its colours. Not put through mapColours:
  /// the colour is the editor's, not the design's.
  final Color handleColor;
  final double handleSize;

  /// tint is one colour laid over the whole drawing (alpha kept), or null for
  /// its own colours. Recolours without taking it apart, so it stays a small
  /// reference to its file.
  final Color? tint;

  /// crop is which part of the drawing is shown, as fractions, like a
  /// picture's crop. Separate from [viewBox], which is rewritten when the
  /// drawing is taken apart or reverted; the crop must survive both.
  final ImageCrop crop;

  final ElementAnimation animation;

  /// bones are its skeleton, at rest (see bones.dart); empty for none.
  final List<VectorBone> bones;

  /// pose is how the skeleton is posed: drawn so, its points kept at rest.
  final BonePose pose;

  /// pins are the bones whose tips stay put while the root is moved (a
  /// foot on the floor).
  final Set<String> pins;

  /// poses are poses kept by name, to put back ("Contact", "Passing").
  final Map<String, BonePose> poses;

  const VectorElement(
    super.base, {
    this.assetId = "",
    this.viewBox = Rect.zero,
    this.shapes,
    this.fit = VectorFit.contain,
    this.handleColor = defaultHandleColor,
    this.handleSize = 8,
    this.tint,
    this.crop = const ImageCrop(),
    this.animation = const ElementAnimation(),
    this.bones = const [],
    this.pose = BonePose.rest,
    this.pins = const {},
    this.poses = const {},
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = VectorElement(ElementBase(id: ""));

  @override
  ElementKind get kind => ElementKind.vector;

  bool get edited => shapes != null;

  bool get hasDrawing => assetId.isNotEmpty || (shapes?.isNotEmpty ?? false);

  /// placement is the scale and offset that fit the drawing's units into
  /// [box]. [view] is the whole drawing; the part [crop] leaves is fitted.
  ({double sx, double sy, double dx, double dy}) placement(
      Rect box, Rect view) {
    view = croppedView(view);
    if (view.width <= 0 || view.height <= 0) {
      return (sx: 1, sy: 1, dx: box.left, dy: box.top);
    }
    var sx = box.width / view.width, sy = box.height / view.height;
    if (fit == VectorFit.contain) {
      var s = sx < sy ? sx : sy;
      sx = sy = s;
    } else if (fit == VectorFit.cover) {
      var s = sx > sy ? sx : sy;
      sx = sy = s;
    }
    var dx = box.left + (box.width - view.width * sx) / 2 - view.left * sx;
    var dy = box.top + (box.height - view.height * sy) / 2 - view.top * sy;
    return (sx: sx, sy: sy, dx: dx, dy: dy);
  }

  /// croppedView is the part of [whole] (the drawing's space) [crop] shows.
  Rect croppedView(Rect whole) => crop.isWhole
      ? whole
      : Rect.fromLTRB(
          whole.left + whole.width * crop.left,
          whole.top + whole.height * crop.top,
          whole.left + whole.width * crop.right,
          whole.top + whole.height * crop.bottom);

  /// shownIn is where the cropped drawing lands in [box], to clip to; null
  /// when uncropped.
  Rect? shownIn(Rect box, Rect whole) {
    if (crop.isWhole || whole.width <= 0 || whole.height <= 0) return null;
    var p = placement(box, whole);
    var v = croppedView(whole);
    return Rect.fromLTWH(v.left * p.sx + p.dx, v.top * p.sy + p.dy,
        v.width * p.sx, v.height * p.sy);
  }

  /// croppedTo is this drawing with [next] as its crop and its box trimmed
  /// so the drawing stays put on the canvas, as ImageElement.croppedTo.
  /// Worked from where the drawing lands, since a fitted drawing may not fill
  /// its box. [whole] is the drawing's own space.
  VectorElement croppedTo(ImageCrop next, Rect whole) {
    if (whole.width <= 0 || whole.height <= 0) return copyWith(crop: next);
    var p = placement(bounds, whole);
    var v = Rect.fromLTRB(
        whole.left + whole.width * next.left,
        whole.top + whole.height * next.top,
        whole.left + whole.width * next.right,
        whole.top + whole.height * next.bottom);
    var left = v.left * p.sx + p.dx, top = v.top * p.sy + p.dy;
    var w = v.width * p.sx, h = v.height * p.sy;
    // Never so small it cannot be grabbed again.
    if (w < 8 || h < 8) return copyWith(crop: next);
    return copyWith(crop: next).withBase(x: left, y: top, width: w, height: h)
        as VectorElement;
  }

  @override
  VectorElement rebase(ElementBase base) => VectorElement(base,
      assetId: assetId,
      viewBox: viewBox,
      shapes: shapes,
      fit: fit,
      handleColor: handleColor,
      handleSize: handleSize,
      tint: tint,
      crop: crop,
      animation: animation,
      bones: bones,
      pose: pose,
      pins: pins,
      poses: poses);

  VectorElement copyWith({
    String? assetId,
    Rect? viewBox,
    List<VectorShape>? shapes,
    bool clearShapes = false,
    VectorFit? fit,
    Color? handleColor,
    double? handleSize,
    Color? tint,
    bool clearTint = false,
    ImageCrop? crop,
    ElementAnimation? animation,
    List<VectorBone>? bones,
    BonePose? pose,
    Set<String>? pins,
    Map<String, BonePose>? poses,
  }) =>
      VectorElement(base,
          assetId: assetId ?? this.assetId,
          viewBox: viewBox ?? this.viewBox,
          // Its connectors follow the shapes they join (routeConnectors).
          shapes: clearShapes
              ? null
              : shapes == null
                  ? this.shapes
                  : routeConnectors(shapes),
          fit: fit ?? this.fit,
          handleColor: handleColor ?? this.handleColor,
          handleSize: handleSize ?? this.handleSize,
          tint: clearTint ? null : tint ?? this.tint,
          crop: crop ?? this.crop,
          animation: animation ?? this.animation,
          bones: bones ?? this.bones,
          pose: pose ?? this.pose,
          pins: pins ?? this.pins,
          poses: poses ?? this.poses);

  /// hasBones is whether it has a skeleton.
  bool get hasBones => bones.isNotEmpty;

  /// posedShapes are its shapes as its pose has them: each tied to a bone
  /// moved with it, whole -- or, meeting another bone at a smooth joint or
  /// painted, bent point by point (bone_skin.dart); the rest as they are.
  /// Worked out once a pose.
  List<VectorShape>? get posedShapes {
    var list = shapes;
    if (list == null || bones.isEmpty || pose.isRest) return list;
    var kept = _posedKept[this];
    if (kept != null) return kept;
    var turns = boneTurns(bones, pose);
    var skin = BoneSkin(bones);
    var out = [
      for (var s in list)
        if (skin.bends(s))
          skin.skinned(s, turns)
        else if (s.bone.isEmpty || turns[s.bone] == null)
          s
        else
          shapeMovedBy(s, turns[s.bone]!.apply),
    ];
    // Its connectors to where the posed shapes are.
    out = routeConnectors(out);
    _posedKept[this] = out;
    return out;
  }

  /// baked is this stood as its pose has it, as its rest: shapes and bones
  /// moved, the pose let go. What a sprite's frame is saved as.
  VectorElement get baked {
    if (bones.isEmpty || pose.isRest) return this;
    return copyWith(shapes: posedShapes, bones: bakedBones(bones, pose), pose: BonePose.rest);
  }

  /// mapOwnColours maps the drawing's shapes and its tint (none is its own
  /// colours, and stays none). The edit handles' colour is left alone.
  @override
  VectorElement mapOwnColours(ColourMap f) {
    var p = ColourPass(f);
    var shapes =
        p.partOrNone(this.shapes, (l) => mappedList(l, (s) => s.mapColours(f)));
    var tint = p.orNone(this.tint);
    var animation = p.part(this.animation, (a) => a.mapColours(f));
    if (!p.changed) return this;
    return copyWith(shapes: shapes, tint: tint, animation: animation);
  }

  VectorElement withShape(int index, VectorShape shape) {
    var list = [...?shapes];
    if (index < 0 || index >= list.length) return this;
    // Renamed, its connectors keep hold of it by its new name.
    var was = list[index].name;
    list[index] = shape;
    if (was.isNotEmpty && shape.name != was) {
      list = renamedInConnectors(list, was, shape.name);
    }
    return copyWith(shapes: list);
  }

  // The file is in the Vectors store, so it is a media id, not a picture's.
  @override
  Set<String> get mediaIds => assetId.endsWith(".svg") ? {assetId} : const {};

  @override
  Map<String, dynamic> props() => {
        if (assetId.isNotEmpty) "asset": assetId,
        if (viewBox != _defaults.viewBox)
          "vb": [viewBox.left, viewBox.top, viewBox.width, viewBox.height],
        if (shapes != null) "shapes": [for (var s in shapes!) s.toJson()],
        if (fit != _defaults.fit) "fit": fit.name,
        if (handleColor != _defaults.handleColor)
          "handle": colorToJson(handleColor),
        if (handleSize != _defaults.handleSize) "handleSize": handleSize,
        if (tint != null) "tint": colorToJson(tint!),
        if (!crop.isWhole) "crop": crop.toJson(),
        if (animation.any) "anim": animation.toJson(),
        if (bones.isNotEmpty) "bones": [for (var b in bones) b.toJson()],
        if (!pose.isRest) "pose": pose.toJson(),
        if (pins.isNotEmpty) "pins": [...pins],
        if (poses.isNotEmpty) "poses": {for (var e in poses.entries) e.key: e.value.toJson()},
      };

  /// maxHandleSize is the biggest an edit point is read as being drawn,
  /// in the screen's pixels: past that it hides what it marks.
  static const maxHandleSize = 100.0;

  /// maxPoses is the most poses kept by name a drawing is read with, and
  /// maxPoseNameLength the longest name: each is a row in the Bones panel.
  static const maxPoses = 100, maxPoseNameLength = 60;

  factory VectorElement.fromJson(Map<String, dynamic> json, ElementBase b) {
    var vb = json["vb"];
    return VectorElement(b,
        assetId: jsonId(json["asset"], _defaults.assetId),
        viewBox: vb is List && vb.length == 4 && vb.every((v) => jsonNum(v) != null)
            ? Rect.fromLTWH(_coordinate(vb[0]), _coordinate(vb[1]),
                _coordinate(vb[2]), _coordinate(vb[3]))
            : Rect.zero,
        shapes: _shapesFromJson(json["shapes"]),
        fit: VectorFit.fromName(jsonStr(json["fit"])),
        handleColor: colorFromJson(json["handle"], _defaults.handleColor),
        handleSize: jsonDouble(json["handleSize"], _defaults.handleSize)
            .clamp(1.0, maxHandleSize),
        tint: _colourOrNone(json["tint"]),
        crop: jsonSpec(json["crop"], ImageCrop.fromJson, _defaults.crop),
        animation: jsonSpec(
            json["anim"], ElementAnimation.fromJson, _defaults.animation),
        bones: jsonList(json["bones"], VectorBone.fromJson, most: maxBones),
        pose: BonePose.fromJson(json["pose"]),
        pins: {
          ...jsonList(
              json["pins"],
              (p) => switch (_upTo(p, maxBoneIdLength)) {
                    "" => null,
                    var id => id,
                  },
              most: maxBones),
        },
        poses: {
          if (json["poses"] case Map raw)
            for (var e in raw.entries.take(maxPoses))
              if (e.key case String name when name.length <= maxPoseNameLength)
                name: BonePose.fromJson(e.value),
        });
  }

  /// _shapesFromJson is a drawing's shapes, or null for none taken apart:
  /// at most [maxDrawingShapes], holding no more than [maxDrawingPoints]
  /// points between them.
  static List<VectorShape>? _shapesFromJson(Object? raw) {
    if (raw is! List) return null;
    var was = _pointsLeft;
    _pointsLeft = maxDrawingPoints;
    try {
      return _counted(raw, VectorShape.fromJson, maxDrawingShapes);
    } finally {
      _pointsLeft = was;
    }
  }
}

final Expando<List<VectorShape>> _posedKept = Expando<List<VectorShape>>();

/// shapeMovedBy is [s] with every point and handle moved by [move].
VectorShape shapeMovedBy(VectorShape s, Offset Function(Offset) move) => s.copyWith(paths: [
      for (var run in s.paths)
        run.copyWith(nodes: [
          for (var n in run.nodes)
            () {
              var at = move(Offset(n.x, n.y));
              var inn = move(n.inHandle) - at;
              var out = move(n.outHandle) - at;
              return n.copyWith(x: at.dx, y: at.dy, inX: inn.dx, inY: inn.dy, outX: out.dx, outY: out.dy);
            }(),
        ]),
    ]);

/// animatedAs is how a shape animates: the [drawing] animation, with the
/// parts [own] names taken from [mine].
ElementAnimation animatedAs(ElementAnimation drawing, ElementAnimation? mine,
    Set<ShapeAnimationPart> own) {
  if (mine == null || own.isEmpty) return drawing;
  var a = drawing;
  if (own.contains(ShapeAnimationPart.arriving)) {
    a = a.copyWith(
        preset: mine.preset,
        ease: mine.ease,
        scale: mine.scale,
        effect: mine.effect,
        direction: mine.direction,
        clearDirection: mine.direction == null,
        strength: mine.strength);
  }
  if (own.contains(ShapeAnimationPart.looping)) a = a.copyWith(loop: mine.loop);
  if (own.contains(ShapeAnimationPart.leaving)) {
    a = a.copyWith(
        exit: mine.exit,
        exitDirection: mine.exitDirection,
        exitStrength: mine.exitStrength);
  }
  return a;
}

/// pathSignature hashes [runs]' shape relative to their first point, so
/// moving them all keeps it and changing any point does not.
int pathSignature(List<VectorPath> runs) {
  var first = runs.where((r) => r.nodes.isNotEmpty).firstOrNull?.nodes.first;
  if (first == null) return 0;
  // A point worked out as no number (a scale by nought, a turn of an
  // infinite run) still hashes, as nought, rather than throwing as the
  // drawing is saved.
  int r(double v) {
    var hundredths = v * 100;
    return hundredths.isFinite ? hundredths.round() : 0;
  }

  return Object.hashAll([
    for (var run in runs) ...[
      run.nodes.length,
      run.closed,
      for (var n in run.nodes) ...[
        r(n.x - first.x),
        r(n.y - first.y),
        r(n.inX),
        r(n.inY),
        r(n.outX),
        r(n.outY),
      ],
    ],
  ]);
}

/// VectorTextAlign is how a drawing's text lines line up on their start.
enum VectorTextAlign {
  left("Left"),
  centre("Centre"),
  right("Right");

  final String label;
  const VectorTextAlign(this.label);
}

/// VectorText is text in a drawing. [size] is in the drawing's units;
/// [spacing] is between letters as a share of the size; [leading] is line
/// to line as a share of the font's own.
class VectorText {
  final String text;
  final String family;
  final int weight;
  final bool italic;
  final double size;
  final double spacing;
  final double leading;
  final VectorTextAlign align;

  /// origin is where the first line started on its baseline when laid out;
  /// fromFirst is that from the runs' first point, so it moves with them.
  final Offset origin;
  final Offset fromFirst;

  /// signature is the runs' [pathSignature] as laid out: while it still
  /// matches, the shape is still this text.
  final int signature;

  const VectorText({
    this.text = "",
    this.family = "Inter",
    this.weight = 400,
    this.italic = false,
    this.size = 48,
    this.spacing = 0,
    this.leading = 1,
    this.align = VectorTextAlign.left,
    this.origin = Offset.zero,
    this.fromFirst = Offset.zero,
    this.signature = 0,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = VectorText();

  VectorText copyWith({
    String? text,
    String? family,
    int? weight,
    bool? italic,
    double? size,
    double? spacing,
    double? leading,
    VectorTextAlign? align,
    Offset? origin,
    Offset? fromFirst,
    int? signature,
  }) =>
      VectorText(
        text: text ?? this.text,
        family: family ?? this.family,
        weight: weight ?? this.weight,
        italic: italic ?? this.italic,
        size: size ?? this.size,
        spacing: spacing ?? this.spacing,
        leading: leading ?? this.leading,
        align: align ?? this.align,
        origin: origin ?? this.origin,
        fromFirst: fromFirst ?? this.fromFirst,
        signature: signature ?? this.signature,
      );

  /// withTypeOf is this text set in [other]'s type (its face, weight,
  /// slant, size, spacing, line spacing and alignment) at [size] where
  /// given, keeping its own words, place and signature.
  VectorText withTypeOf(VectorText other, {double? size}) => copyWith(
        family: other.family,
        weight: other.weight,
        italic: other.italic,
        size: size ?? other.size,
        spacing: other.spacing,
        leading: other.leading,
        align: other.align,
      );

  Map<String, dynamic> toJson() => {
        "t": text,
        "font": family,
        if (weight != _defaults.weight) "weight": weight,
        if (italic) "italic": true,
        "size": size,
        if (spacing != _defaults.spacing) "spacing": spacing,
        if (leading != _defaults.leading) "leading": leading,
        if (align != _defaults.align) "align": align.name,
        "at": [origin.dx, origin.dy],
        "from": [fromFirst.dx, fromFirst.dy],
        "sig": signature,
      };

  static VectorText fromJson(Map<String, dynamic> json) {
    return VectorText(
      text: jsonString(json["t"], _defaults.text),
      family: jsonLabel(json["font"], _defaults.family),
      weight: jsonInt(json["weight"], _defaults.weight).clamp(100, 900),
      italic: json["italic"] == true,
      // Fifty times what the panel offers either way: words typed at its
      // largest in a drawing made larger still keep their size.
      size: jsonDouble(json["size"], _defaults.size).clamp(0.1, 1e5),
      spacing: jsonDouble(json["spacing"], _defaults.spacing).clamp(-10.0, 10.0),
      leading: jsonDouble(json["leading"], _defaults.leading).clamp(0.1, 10.0),
      align: VectorTextAlign.values
              .where((a) => a.name == json["align"])
              .firstOrNull ??
          VectorTextAlign.left,
      origin: _point(json["at"]),
      fromFirst: _point(json["from"]),
      signature: jsonInt(json["sig"], 0),
    );
  }
}
