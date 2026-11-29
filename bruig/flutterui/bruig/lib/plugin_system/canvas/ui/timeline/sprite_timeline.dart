import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/timeline_columns.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/timeline_view.dart';
import 'package:flutter/material.dart';

// sprite_timeline.dart is a selected sprite's cues on the timeline: a lane
// for the sprite and one for each of its layers, each animation a block from
// its cue to the next; a lane for the lip sync's mouths; and the words said,
// so a pose can be put on a line. Dragging a block moves its cue (snapping to
// a word's start); double-clicking one takes its cue off; an animation
// dragged from the Sprite panel (SpriteCueDrag) is cued where it is dropped.

/// spriteLaneHeight is one lane's.
const double spriteLaneHeight = 20;

/// SpriteCueDrag is an animation dragged from the panel onto a lane: the
/// part (the sprite's id, or a layer's) and the animation's name.
typedef SpriteCueDrag = ({String part, String action});

/// spriteLanesFor is the sprite whose cues have lanes (the one selected,
/// with animations), or null.
SpriteElement? spriteLanesFor(CanvasController controller) {
  var e = controller.selected;
  if (e is! SpriteElement || !e.hasFrames || e.actions.isEmpty) return null;
  return e;
}

/// SpriteLane is one row: a part's cues, the mouths, or the words.
typedef SpriteLane = ({String kind, SpriteElement? part, String label});

/// spriteLanesOf are [e]'s rows, top to bottom.
List<SpriteLane> spriteLanesOf(SpriteElement e, {required bool words}) => [
      if (words) (kind: "words", part: null, label: "Words"),
      (kind: "cues", part: e, label: e.name.isEmpty ? "Sprite" : e.name),
      for (var l in e.layers)
        if (l.hasFrames && l.actions.isNotEmpty) (kind: "cues", part: l, label: l.name.isEmpty ? "Layer" : l.name),
      if (e.mouthLayer case var m? when m.spoken.isNotEmpty) (kind: "mouth", part: m, label: "Mouth (lip sync)"),
    ];

/// cueSpans are [part]'s blocks over [frames]: from each cue (or the start,
/// for the animation it is set to) to the next; cue is the cue's index, or
/// -1 for the opening span.
List<({int from, int to, String action, int cue})> cueSpans(SpriteElement part, int frames) {
  var out = <({int from, int to, String action, int cue})>[];
  var at = 0;
  var action = part.action.isEmpty ? (part.actions.firstOrNull?.name ?? "") : part.action;
  var cue = -1;
  for (var (k, c) in part.cues.indexed) {
    if (c.frame > at) out.add((from: at, to: c.frame, action: action, cue: cue));
    at = math.max(at, c.frame);
    action = c.action;
    cue = k;
  }
  out.add((from: at, to: math.max(at + 1, frames), action: action, cue: cue));
  return out;
}

class SpriteCueLanes extends StatefulWidget {
  final CanvasController controller;
  final TimelineView view;
  const SpriteCueLanes({required this.controller, required this.view, super.key});

  @override
  State<SpriteCueLanes> createState() => _SpriteCueLanesState();
}

class _SpriteCueLanesState extends State<SpriteCueLanes> {
  CanvasController get controller => widget.controller;

  /// _part and _cue are the cue a drag is moving; _offset where on its block
  /// it was taken, in frames from its start.
  String? _part;
  int? _cue;
  int _offset = 0;

  double _x(num frame, double width) => widget.view.xOf(frame, width);
  int _frame(double x, double width) => widget.view.frameAt(x, width, controller.document.frames);

  /// _words are the scene's words, in the scene's frames.
  List<SpokenWord> _words() {
    var d = controller.document;
    var start = d.editingMaster ? 0 : d.startOfScene(d.at);
    return [
      for (var w in d.words)
        if (w.end - start > 0 && w.frame - start < d.frames)
          SpokenWord(text: w.text, frame: w.frame - start, end: w.end - start, from: w.from),
    ];
  }

  /// _snapped is [f] moved onto a word's start within a few pixels, or as is.
  int _snapped(int f, double width) {
    const reach = 6.0;
    var x = _x(f, width);
    for (var w in _words()) {
      if ((_x(w.frame, width) - x).abs() <= reach) return w.frame;
    }
    return f;
  }

  /// _hit is the lane and block under [local].
  (SpriteLane, ({int from, int to, String action, int cue})?)? _hit(
      SpriteElement e, List<SpriteLane> lanes, Offset local, double width) {
    var row = local.dy ~/ spriteLaneHeight;
    if (row < 0 || row >= lanes.length) return null;
    var lane = lanes[row];
    var part = lane.part;
    if (lane.kind != "cues" || part == null) return (lane, null);
    var f = _frame(local.dx, width);
    for (var s in cueSpans(part, controller.document.frames)) {
      if (f >= s.from && f < s.to) return (lane, s);
    }
    return (lane, null);
  }

  /// _write puts [part] back into [e]: itself, or as its layer.
  void _write(SpriteElement e, SpriteElement part, {bool transient = false}) =>
      controller.replaceElement(identical(part, e) || part.id == e.id ? part : e.withLayer(part),
          transient: transient);

  SpriteElement? _partOf(SpriteElement e, String id) => id == e.id ? e : e.layerById(id);

  void _drag(double x, double width) {
    var e = spriteLanesFor(controller);
    var id = _part, k = _cue;
    if (e == null || id == null || k == null) return;
    var part = _partOf(e, id);
    if (part == null || k >= part.cues.length) return;
    var f = _snapped(_frame(x, width) - _offset, width);
    // Kept between its neighbours: cues never pass each other.
    var lo = k > 0 ? part.cues[k - 1].frame + 1 : 0;
    var hi = k < part.cues.length - 1 ? part.cues[k + 1].frame - 1 : controller.document.frames - 1;
    f = f.clamp(lo, math.max(lo, hi));
    var c = part.cues[k];
    if (c.frame == f) return;
    var cues = [...part.cues]..[k] = (frame: f, action: c.action, facing: c.facing);
    _write(e, part.copyWith(cues: cues), transient: true);
  }

  void _finish() {
    if (_cue != null) controller.endInteraction();
    _part = null;
    _cue = null;
  }

  @override
  Widget build(BuildContext context) {
    var e = spriteLanesFor(controller);
    if (e == null) return const SizedBox.shrink();
    var words = _words();
    var lanes = spriteLanesOf(e, words: words.isNotEmpty);
    var theme = Theme.of(context);
    var height = lanes.length * spriteLaneHeight;
    return SizedBox(
      key: const ValueKey("spriteCueLanes"),
      height: height,
      child: Row(children: [
        SizedBox(
          width: leftWidthIn(context, controller),
          child: Column(children: [
            for (var lane in lanes)
              SizedBox(
                height: spriteLaneHeight,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(lane.label,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ),
                ),
              ),
          ]),
        ),
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            var width = constraints.maxWidth;
            return DragTarget<SpriteCueDrag>(
              onWillAcceptWithDetails: (d) => _partOf(e, d.data.part) != null,
              onAcceptWithDetails: (d) {
                var now = spriteLanesFor(controller);
                if (now == null) return;
                var part = _partOf(now, d.data.part);
                if (part == null) return;
                var box = context.findRenderObject() as RenderBox;
                // The drag's feedback is held by its top-left corner.
                var f = _snapped(_frame(box.globalToLocal(d.offset).dx, width), width);
                controller.beginInteraction();
                _write(
                    now,
                    part.copyWith(
                        cues: [
                      for (var c in part.cues)
                        if (c.frame != f) c,
                      (frame: f, action: d.data.action, facing: null),
                    ]..sort((a, b) => a.frame.compareTo(b.frame))));
                controller.endInteraction();
              },
              builder: (context, over, _) => GestureDetector(
                key: const ValueKey("spriteCueLanesPaint"),
                supportedDevices: timelinePointers,
                behavior: HitTestBehavior.opaque,
                onDoubleTapDown: (d) {
                  var hit = _hit(e, lanes, d.localPosition, width);
                  var part = hit?.$1.part;
                  var span = hit?.$2;
                  if (part == null || span == null || span.cue < 0) return;
                  controller.beginInteraction();
                  _write(e, part.copyWith(cues: [...part.cues]..removeAt(span.cue)));
                  controller.endInteraction();
                },
                onDoubleTap: () {},
                onHorizontalDragDown: (d) {
                  var hit = _hit(e, lanes, d.localPosition, width);
                  var span = hit?.$2;
                  if (hit == null || span == null || span.cue < 0) {
                    _part = null;
                    _cue = null;
                    return;
                  }
                  _part = hit.$1.part!.id;
                  _cue = span.cue;
                  _offset = _frame(d.localPosition.dx, width) - span.from;
                },
                onHorizontalDragStart: (d) {
                  if (_cue == null) return;
                  controller.pause();
                  controller.beginInteraction();
                  _drag(d.localPosition.dx, width);
                },
                onHorizontalDragUpdate: (d) => _drag(d.localPosition.dx, width),
                onHorizontalDragEnd: (_) => _finish(),
                onHorizontalDragCancel: _finish,
                child: CustomPaint(
                  size: Size(width, height),
                  painter: _CueLanesPainter(
                    element: e,
                    lanes: lanes,
                    words: words,
                    frames: controller.document.frames,
                    colors: theme.colorScheme,
                    over: over.isNotEmpty,
                    xFor: (f) => _x(f, width),
                  ),
                ),
              ),
            );
          }),
        ),
      ]),
    );
  }
}

/// spriteActionColour is the colour an animation's blocks are drawn in: the
/// same name always the same colour.
Color spriteActionColour(String name, ColorScheme colors) {
  var palette = [
    colors.primary,
    colors.tertiary,
    colors.secondary,
    const Color(0xFFE0866B),
    const Color(0xFF6BB0E0),
    const Color(0xFFB08AE0),
    const Color(0xFF7CC48A),
    const Color(0xFFE0C36B),
  ];
  var h = 0;
  for (var c in name.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return palette[h % palette.length];
}

class _CueLanesPainter extends CustomPainter {
  final SpriteElement element;
  final List<SpriteLane> lanes;
  final List<SpokenWord> words;
  final int frames;
  final ColorScheme colors;
  final bool over;
  final double Function(num) xFor;

  _CueLanesPainter(
      {required this.element,
      required this.lanes,
      required this.words,
      required this.frames,
      required this.colors,
      required this.over,
      required this.xFor});

  void _label(Canvas canvas, String text, Rect r, Color ink) {
    if (r.width < 14) return;
    var tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: 10, color: ink, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: "…",
    )..layout(maxWidth: math.max(0, r.width - 8));
    tp.paint(canvas, Offset(r.left + 4, r.center.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    for (var (row, lane) in lanes.indexed) {
      var top = row * spriteLaneHeight;
      var band = Rect.fromLTWH(0, top + 2, size.width, spriteLaneHeight - 4);
      switch (lane.kind) {
        case "words":
          for (var w in words) {
            var r = Rect.fromLTRB(xFor(w.frame), band.top, math.max(xFor(w.end), xFor(w.frame) + 2), band.bottom);
            canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)),
                Paint()..color = colors.onSurfaceVariant.withValues(alpha: 0.14));
            _label(canvas, w.text, r, colors.onSurfaceVariant);
          }
        case "mouth":
          var keys = lane.part!.spoken;
          for (var (k, m) in keys.indexed) {
            var to = k + 1 < keys.length ? keys[k + 1].frame : m.frame + 2;
            var r = Rect.fromLTRB(xFor(m.frame), band.top + 3, xFor(to), band.bottom - 3);
            canvas.drawRect(
                r, Paint()..color = colors.tertiary.withValues(alpha: m.shape.name == "rest" ? 0.12 : 0.4));
            if (r.width >= 9) _label(canvas, m.shape.letter, r, colors.onSurface);
          }
        default:
          for (var s in cueSpans(lane.part!, frames)) {
            var r = Rect.fromLTRB(xFor(s.from) + 1, band.top, xFor(s.to) - 1, band.bottom);
            if (r.width <= 0) continue;
            var ink = spriteActionColour(s.action, colors);
            canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(4)),
                Paint()..color = ink.withValues(alpha: s.cue < 0 ? 0.16 : 0.32));
            // A cue's start is a handle to drag.
            if (s.cue >= 0) {
              canvas.drawRect(Rect.fromLTWH(r.left, r.top, 2, r.height), Paint()..color = ink);
            }
            _label(canvas, s.action, r, colors.onSurface);
          }
      }
    }
    if (over) {
      canvas.drawRect(
          (Offset.zero & size).deflate(1),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = colors.primary);
    }
  }

  @override
  bool shouldRepaint(_CueLanesPainter old) =>
      !identical(old.element, element) ||
      old.lanes.length != lanes.length ||
      old.words.length != words.length ||
      old.frames != frames ||
      old.colors != colors ||
      old.over != over ||
      old.xFor != xFor;
}
