import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart' show elementKeyedSpan;
import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/eyes.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/timeline_view.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;

// sprite_timeline.dart is the lanes under an element's row on the timeline,
// for the parts of its performance that are not motion clips:
//   - Moves: its keyed movement (keys dragged on the canvas) as one clip,
//     first key to last: dragged to move it all, stretched by an end to
//     retime it, double-clicked to open its Chain (keys are edited there);
//   - for a sprite, Poses (its animations, each a block from its cue to the
//     next), a lane for each layer that animates, and its lip sync.
// A block of a pose lane is dragged to move its cue (snapping to a word's
// start) and double-clicked to take the cue off; an animation dragged from
// the Sprite panel (SpriteCueDrag) is cued where it is dropped.

/// spriteLaneHeight is one lane's, at its least.
const double spriteLaneHeight = 20;

/// SpriteCueDrag is an animation dragged from the panel onto a lane: the
/// part (the sprite's id, or a layer's) and the animation's name.
typedef SpriteCueDrag = ({String part, String action});

/// SpriteLane is one lane: its kind ("moves", "cues", "mouth"), the part it
/// shows (a sprite or layer; null for moves) and its label.
typedef SpriteLane = ({String kind, SpriteElement? part, String label});

/// partLanesOf are [e]'s lanes, top to bottom, inside its row under its
/// motion clips; folded, none -- the row's toggle shows and hides them all.
List<SpriteLane> partLanesOf(CanvasElement e, {bool folded = false}) {
  if (folded) return const [];
  var out = <SpriteLane>[
    if (elementKeyedSpan(e) != null) (kind: "moves", part: null, label: "Moves"),
    if (e is SpriteElement && e.hasFrames && e.actions.isNotEmpty) ...[
      (kind: "cues", part: e, label: "Poses"),
      for (var l in e.layers)
        if (l.hasFrames && l.actions.isNotEmpty && !l.isMouth && !l.isEyes)
          (kind: "cues", part: l, label: l.name.isEmpty ? "Layer" : l.name),
      if (e.mouthLayer case var m?) (kind: "mouth", part: m, label: "Lip sync"),
      if (e.eyesLayer case var y?) (kind: "eyes", part: y, label: "Eyes"),
    ],
  ];
  return out;
}

/// hasPartLanes is whether [e] has any lanes of its own in its row.
bool hasPartLanes(CanvasElement e) => partLanesOf(e).isNotEmpty;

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

/// _Grip is what a press on the Moves clip took hold of.
enum _Grip { start, end, body }

class ElementPartLanes extends StatefulWidget {
  final CanvasController controller;
  final TimelineView view;

  /// id is the element whose lanes these are.
  final String id;

  /// laneHeight is each lane's: its share of the row, which grows with it.
  final double laneHeight;
  const ElementPartLanes(
      {required this.controller,
      required this.view,
      required this.id,
      this.laneHeight = spriteLaneHeight,
      super.key});

  @override
  State<ElementPartLanes> createState() => _ElementPartLanesState();
}

class _ElementPartLanesState extends State<ElementPartLanes> {
  CanvasController get controller => widget.controller;

  /// What a drag in hand is moving: a pose cue (_part, _cue), or the Moves
  /// clip (_grip) from the span it had when taken; _offset where on its
  /// block it was taken, in frames from its start.
  String? _part;
  int? _cue;

  /// _mouthKey is the lip-sync key a drag is moving.
  int? _mouthKey;

  /// _eyeKey is the eyes' key a drag is moving.
  int? _eyeKey;

  /// _copying is an Alt-drag: a copy of the pose is dragged, the pose left.
  bool _copying = false;
  _Grip? _grip;
  ({int from, int to})? _was;
  int _offset = 0;

  CanvasElement? get _element => controller.document.elementById(widget.id);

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

  bool get _folded => controller.rowFolded(widget.id);

  List<SpriteLane> _lanes(CanvasElement e) => partLanesOf(e, folded: _folded);

  double get _h => widget.laneHeight;

  /// _mouthAt is the lip sync's key on [f] of [mouth]: its index and the
  /// stretch it holds, or null before the first.
  ({int k, int from, int to})? _mouthAt(SpriteElement mouth, int f) {
    var keys = mouth.spoken;
    for (var k = keys.length - 1; k >= 0; k--) {
      if (keys[k].frame <= f) {
        var to = k + 1 < keys.length ? keys[k + 1].frame : keys[k].frame + 2;
        return f < to ? (k: k, from: keys[k].frame, to: to) : null;
      }
    }
    return null;
  }

  /// _eyesAt is the eyes' key on [f]: its index and the stretch it holds,
  /// or null before the first.
  ({int k, int from, int to})? _eyesAt(SpriteElement eyes, int f) {
    var keys = eyes.looked;
    for (var k = keys.length - 1; k >= 0; k--) {
      if (keys[k].frame <= f) {
        var to = k + 1 < keys.length ? keys[k + 1].frame : keys[k].frame + 2;
        return f < to ? (k: k, from: keys[k].frame, to: to) : null;
      }
    }
    return null;
  }

  /// _writeEyes puts [looked] on [e]'s eyes.
  void _writeEyes(SpriteElement e, SpriteElement eyes, List<EyeKey> looked, {bool transient = false}) =>
      _write(e, eyes.copyWith(looked: looked), transient: transient);

  /// _eyesMenu is the Eyes lane's dropdown: a look from the frame clicked,
  /// a blink there, or the look there taken off.
  Future<void> _eyesMenu(BuildContext context, Offset global, int f) async {
    var e = _element;
    if (e is! SpriteElement) return;
    var eyes = e.eyesLayer;
    if (eyes == null) return;
    var hit = _eyesAt(eyes, f);
    if (hit != null && f - hit.from <= 1) f = hit.from;
    var overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    var shape = hit == null ? null : eyes.looked[hit.k].shape;
    var theme = Theme.of(context);
    var muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    var picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(global & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(enabled: false, height: 26, child: Text("The eyes from frame ${f + 1}", style: muted)),
        for (var look in EyeShape.values)
          PopupMenuItem(
              key: ValueKey("eyesMenu-${look.name}"),
              value: "shape:${look.name}",
              height: 34,
              child: Row(children: [
                SizedBox(width: 64, child: Text(look.label + (look == shape ? " ✓" : ""))),
                Flexible(child: Text(look.about, overflow: TextOverflow.ellipsis, style: muted)),
              ])),
        const PopupMenuItem(key: ValueKey("eyesMenu-blink"), value: "blink", height: 32, child: Text("A blink here")),
        if (hit != null) ...[
          const PopupMenuDivider(),
          const PopupMenuItem(key: ValueKey("eyesMenu-remove"), value: "remove", height: 28, child: Text("Remove this look")),
        ],
      ],
    );
    if (picked == null) return;
    var now = _element;
    if (now is! SpriteElement || now.eyesLayer == null) return;
    var y = now.eyesLayer!;
    var keys = [...y.looked];
    controller.beginInteraction();
    if (picked.startsWith("shape:")) {
      var made = EyeShape.fromName(picked.substring(6));
      keys = [
        for (var k in keys)
          if (k.frame != f) k,
        (frame: f, shape: made),
      ];
    } else if (picked == "blink") {
      // Half, shut, half, a twelfth of a second each, then open.
      var step = math.max(1, (controller.document.frameRate / 12).round());
      var span = step * (eyeBlink.length + 1);
      keys = [
        for (var k in keys)
          if (k.frame < f || k.frame > f + span) k,
        for (var (i, look) in eyeBlink.indexed) (frame: f + i * step, shape: look),
        (frame: f + eyeBlink.length * step, shape: EyeShape.open),
      ];
    } else if (picked == "remove" && hit != null && hit.k < keys.length) {
      keys.removeAt(hit.k);
    }
    keys.sort((a, b) => a.frame.compareTo(b.frame));
    _writeEyes(now, y, keys);
    controller.endInteraction();
  }

  /// _writeMouth puts [spoken] on [e]'s mouth.
  void _writeMouth(SpriteElement e, SpriteElement mouth, List<MouthKey> spoken, {bool transient = false}) =>
      _write(e, mouth.copyWith(spoken: spoken), transient: transient);

  /// _mouthMenu is a lip-sync block's dropdown: the nine shapes, a split at
  /// the frame clicked, taking it off, and laying its stretch again.
  Future<void> _mouthMenu(BuildContext context, Offset global, int f) async {
    var e = _element;
    if (e is! SpriteElement) return;
    var mouth = e.mouthLayer;
    if (mouth == null) return;
    // Anywhere on the lane: the mouth there, if any, and a new one put from
    // the frame clicked -- split and set in one.
    var hit = _mouthAt(mouth, f);
    // Clicked at a mouth's very start: that mouth, changed whole.
    if (hit != null && f - hit.from <= 1) f = hit.from;
    var overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    var shape = hit == null ? null : mouth.spoken[hit.k].shape;
    var voice = controller.voiceOfSprite(e);
    var theme = Theme.of(context);
    var muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    var picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(global & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(
            enabled: false,
            height: 26,
            child: Text(hit != null && hit.from == f ? "This mouth, from frame ${f + 1}" : "A mouth from frame ${f + 1}",
                style: muted)),
        for (var m in MouthShape.values)
          PopupMenuItem(
              key: ValueKey("mouthMenu-${m.name}"),
              value: "shape:${m.name}",
              height: 34,
              child: Row(children: [
                SizedBox(width: 18, child: Text(m.letter, style: const TextStyle(fontWeight: FontWeight.w700))),
                SizedBox(width: 64, child: Text(m.name + (m == shape ? " ✓" : ""))),
                Flexible(child: Text(m.said, overflow: TextOverflow.ellipsis, style: muted)),
              ])),
        if (hit != null) ...[
          const PopupMenuDivider(),
          const PopupMenuItem(key: ValueKey("mouthMenu-remove"), value: "remove", height: 28, child: Text("Remove this mouth")),
          if (voice != null)
            const PopupMenuItem(
                key: ValueKey("mouthMenu-again"), value: "again", height: 28, child: Text("Lip sync this stretch again")),
        ],
      ],
    );
    if (picked == null) return;
    var now = _element;
    if (now is! SpriteElement || now.mouthLayer == null) return;
    var m = now.mouthLayer!;
    var keys = [...m.spoken];
    if (picked.startsWith("shape:")) {
      // From the frame clicked: the key there changed, or a new one put in.
      var made = MouthShape.fromName(picked.substring(6));
      controller.beginInteraction();
      _writeMouth(now, m, [
        for (var k in keys)
          if (k.frame != f) k,
        (frame: f, shape: made),
      ]..sort((a, b) => a.frame.compareTo(b.frame)));
      controller.endInteraction();
      return;
    }
    if (hit == null || hit.k >= keys.length) return;
    if (picked == "again" && voice != null) {
      // The stretch between the rests either side: a word or a line.
      var a = hit.k, b = hit.k;
      while (a > 0 && keys[a - 1].shape != MouthShape.rest) {
        a--;
      }
      while (b < keys.length - 1 && keys[b].shape != MouthShape.rest) {
        b++;
      }
      controller.beginInteraction();
      try {
        await controller.lipSync(now, voice, only: (from: keys[a].frame, to: keys[b].frame));
      } finally {
        controller.endInteraction();
      }
      return;
    }
    controller.beginInteraction();
    if (picked == "remove") keys.removeAt(hit.k);
    _writeMouth(now, m, keys);
    controller.endInteraction();
  }

  /// _write puts [part] back into [e]: itself, or as its layer.
  void _write(SpriteElement e, SpriteElement part, {bool transient = false}) =>
      controller.replaceElement(part.id == e.id ? part : e.withLayer(part), transient: transient);

  SpriteElement? _partOf(SpriteElement e, String id) => id == e.id ? e : e.layerById(id);

  void _dragCue(double x, double width) {
    var e = _element;
    var id = _part, k = _cue;
    if (e is! SpriteElement || id == null || k == null) return;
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

  void _dragMoves(double x, double width) {
    var e = _element, was = _was, grip = _grip;
    if (e == null || was == null || grip == null) return;
    var f = _frame(x, width);
    var (from, to) = switch (grip) {
      _Grip.body => (f - _offset, f - _offset + was.to - was.from),
      _Grip.start => (math.min(f, was.to), was.to),
      _Grip.end => (was.from, math.max(f, was.from)),
    };
    var last = controller.document.frames - 1;
    if (grip == _Grip.body) {
      // Moved whole: kept on the canvas, its length kept.
      var shift = from < 0 ? -from : (to > last ? last - to : 0);
      from += shift;
      to += shift;
    }
    var now = controller.keyedSpan(e);
    if (now == null || (now.from == from && now.to == to)) return;
    controller.retimeKeys(e.id, now.from, now.to, from, to, transient: true);
  }

  /// _startCopy puts a copy of the pose taken one frame on, and drags that.
  void _startCopy() {
    _copying = false;
    var e = _element, id = _part, k = _cue;
    if (e is! SpriteElement || id == null || k == null) return;
    var part = _partOf(e, id);
    if (part == null) return;
    var c = part.cues[k];
    var at = c.frame + 1;
    if (part.cues.any((x) => x.frame == at)) return;
    var cues = [...part.cues, (frame: at, action: c.action, facing: c.facing)]
      ..sort((a, b) => a.frame.compareTo(b.frame));
    _write(e, part.copyWith(cues: cues), transient: true);
    // Held where the pose was taken: the copy moves as the pose would.
    _cue = cues.indexWhere((x) => x.frame == at);
  }

  void _dragMouth(double x, double width) {
    var e = _element, k = _mouthKey;
    if (e is! SpriteElement || k == null) return;
    var m = e.mouthLayer;
    if (m == null || k >= m.spoken.length) return;
    var keys = m.spoken;
    var f = _snapped(_frame(x, width) - _offset, width);
    var lo = k > 0 ? keys[k - 1].frame + 1 : 0;
    var hi = k < keys.length - 1 ? keys[k + 1].frame - 1 : controller.document.frames - 1;
    f = f.clamp(lo, math.max(lo, hi));
    if (keys[k].frame == f) return;
    _writeMouth(e, m, [...keys]..[k] = (frame: f, shape: keys[k].shape), transient: true);
  }

  void _dragEyes(double x, double width) {
    var e = _element, k = _eyeKey;
    if (e is! SpriteElement || k == null) return;
    var y = e.eyesLayer;
    if (y == null || k >= y.looked.length) return;
    var keys = y.looked;
    var f = _snapped(_frame(x, width) - _offset, width);
    var lo = k > 0 ? keys[k - 1].frame + 1 : 0;
    var hi = k < keys.length - 1 ? keys[k + 1].frame - 1 : controller.document.frames - 1;
    f = f.clamp(lo, math.max(lo, hi));
    if (keys[k].frame == f) return;
    _writeEyes(e, y, [...keys]..[k] = (frame: f, shape: keys[k].shape), transient: true);
  }

  void _dragAny(double x, double width) {
    if (_cue != null) {
      _dragCue(x, width);
    } else if (_grip != null) {
      _dragMoves(x, width);
    } else if (_mouthKey != null) {
      _dragMouth(x, width);
    } else if (_eyeKey != null) {
      _dragEyes(x, width);
    }
  }

  void _finish() {
    _copying = false;
    if (_cue != null || _grip != null || _mouthKey != null || _eyeKey != null) controller.endInteraction();
    _mouthKey = null;
    _eyeKey = null;
    _part = null;
    _cue = null;
    _grip = null;
    _was = null;
  }

  /// _menu is a pose block's dropdown, opened where it was clicked: the
  /// animations to make it, a split at the frame clicked, and taking it off.
  Future<void> _menu(BuildContext context, Offset global, Offset local, double width) async {
    var e = _element;
    if (e is! SpriteElement) return;
    var hit = _hit(e, _lanes(e), local, width);
    var part = hit?.$1.part, span = hit?.$2;
    if (hit == null || hit.$1.kind != "cues" || part == null || span == null) return;
    var at = _frame(local.dx, width);
    var overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    var picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(global & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        for (var a in part.actions)
          PopupMenuItem(
              key: ValueKey("poseMenu-${a.name}"),
              value: "make:${a.name}",
              height: 30,
              child: Text(a.name == span.action ? "${a.name}  ✓" : a.name)),
        const PopupMenuDivider(),
        if (at > span.from) const PopupMenuItem(key: ValueKey("poseMenu-split"), value: "split", height: 30, child: Text("Split here")),
        if (span.cue >= 0)
          const PopupMenuItem(key: ValueKey("poseMenu-remove"), value: "remove", height: 30, child: Text("Remove")),
      ],
    );
    if (picked == null) return;
    var now = _element;
    if (now is! SpriteElement) return;
    var p = _partOf(now, part.id);
    if (p == null) return;
    controller.beginInteraction();
    if (picked.startsWith("make:")) {
      var name = picked.substring(5);
      // The opening stretch is the animation it is set to; any other, its cue.
      _write(
          now,
          span.cue < 0
              ? p.copyWith(action: name)
              : p.copyWith(cues: [
                  for (var (k, c) in p.cues.indexed)
                    k == span.cue ? (frame: c.frame, action: name, facing: c.facing) : c
                ]));
    } else if (picked == "split") {
      _write(
          now,
          p.copyWith(
              cues: [
            for (var c in p.cues)
              if (c.frame != at) c,
            (frame: at, action: span.action, facing: null),
          ]..sort((a, b) => a.frame.compareTo(b.frame))));
    } else if (picked == "remove" && span.cue >= 0) {
      _write(now, p.copyWith(cues: [...p.cues]..removeAt(span.cue)));
    }
    controller.endInteraction();
  }

  /// _hit is the lane under [local], and on a pose lane the block; on the
  /// Moves lane, the part of the clip.
  (SpriteLane, ({int from, int to, String action, int cue})?, _Grip?)? _hit(
      CanvasElement e, List<SpriteLane> lanes, Offset local, double width) {
    var row = local.dy ~/ _h;
    if (row < 0 || row >= lanes.length) return null;
    var lane = lanes[row];
    if (lane.kind == "moves") {
      var span = controller.keyedSpan(e);
      if (span == null) return (lane, null, null);
      var a = _x(span.from, width), b = _x(math.max(span.to, span.from + 1), width);
      const reach = 6.0;
      if ((local.dx - b).abs() <= reach) return (lane, null, _Grip.end);
      if ((local.dx - a).abs() <= reach) return (lane, null, _Grip.start);
      if (local.dx > a && local.dx < b) return (lane, null, _Grip.body);
      return (lane, null, null);
    }
    var part = lane.part;
    if (lane.kind != "cues" || part == null) return (lane, null, null);
    var f = _frame(local.dx, width);
    for (var s in cueSpans(part, controller.document.frames)) {
      if (f >= s.from && f < s.to) return (lane, s, null);
    }
    return (lane, null, null);
  }

  @override
  Widget build(BuildContext context) {
    var e = _element;
    if (e == null) return const SizedBox.shrink();
    var lanes = _lanes(e);
    if (lanes.isEmpty) return const SizedBox.shrink();
    var theme = Theme.of(context);
    var height = lanes.length * _h;
    return SizedBox(
      key: ValueKey("partLanes-${e.id}"),
      height: height,
      child: Row(children: [
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            var width = constraints.maxWidth;
            return DragTarget<SpriteCueDrag>(
              onWillAcceptWithDetails: (d) => e is SpriteElement && _partOf(e, d.data.part) != null,
              onAcceptWithDetails: (d) {
                var now = _element;
                if (now is! SpriteElement) return;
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
                key: ValueKey("partLanesPaint-${e.id}"),
                supportedDevices: timelinePointers,
                behavior: HitTestBehavior.opaque,
                onDoubleTapDown: (d) {
                  var now = _element;
                  if (now == null) return;
                  var hit = _hit(now, _lanes(now), d.localPosition, width);
                  if (hit == null) return;
                  // An eyes' look taken off: the one before carries on.
                  if (hit.$1.kind == "eyes" && now is SpriteElement && now.eyesLayer != null) {
                    var y = now.eyesLayer!;
                    if (_eyesAt(y, _frame(d.localPosition.dx, width)) case var at?) {
                      controller.beginInteraction();
                      _writeEyes(now, y, [...y.looked]..removeAt(at.k));
                      controller.endInteraction();
                    }
                    return;
                  }
                  // A lip-sync key taken off: the one before carries on.
                  if (hit.$1.kind == "mouth" && now is SpriteElement && now.mouthLayer != null) {
                    var m = now.mouthLayer!;
                    if (_mouthAt(m, _frame(d.localPosition.dx, width)) case var at?) {
                      controller.beginInteraction();
                      _writeMouth(now, m, [...m.spoken]..removeAt(at.k));
                      controller.endInteraction();
                    }
                    return;
                  }
                  // The Moves clip: its keys are edited in the Chain.
                  if (hit.$1.kind == "moves" && hit.$3 != null) {
                    controller.showInChain(now.id, null);
                    return;
                  }
                  var part = hit.$1.part;
                  var span = hit.$2;
                  if (now is! SpriteElement || part == null || span == null || span.cue < 0) return;
                  controller.beginInteraction();
                  _write(now, part.copyWith(cues: [...part.cues]..removeAt(span.cue)));
                  controller.endInteraction();
                },
                onDoubleTap: () {},
                onTapUp: (d) {
                  var now = _element;
                  if (now == null) return;
                  var row = d.localPosition.dy ~/ _h;
                  var lanes = _lanes(now);
                  if (row < 0 || row >= lanes.length) return;
                  if (lanes[row].kind == "mouth") {
                    _mouthMenu(context, d.globalPosition, _frame(d.localPosition.dx, width));
                  } else if (lanes[row].kind == "eyes") {
                    _eyesMenu(context, d.globalPosition, _frame(d.localPosition.dx, width));
                  } else {
                    _menu(context, d.globalPosition, d.localPosition, width);
                  }
                },
                onHorizontalDragDown: (d) {
                  _part = null;
                  _cue = null;
                  _grip = null;
                  var now = _element;
                  if (now == null) return;
                  var hit = _hit(now, _lanes(now), d.localPosition, width);
                  if (hit == null) return;
                  _mouthKey = null;
                  _eyeKey = null;
                  var f = _frame(d.localPosition.dx, width);
                  if (hit.$1.kind == "eyes" && now is SpriteElement && now.eyesLayer != null) {
                    if (_eyesAt(now.eyesLayer!, f) case var m?) {
                      _eyeKey = m.k;
                      _offset = f - m.from;
                    }
                    return;
                  }
                  if (hit.$1.kind == "mouth" && now is SpriteElement && now.mouthLayer != null) {
                    if (_mouthAt(now.mouthLayer!, f) case var m?) {
                      _mouthKey = m.k;
                      _offset = f - m.from;
                    }
                    return;
                  }
                  if (hit.$3 case var grip?) {
                    var span = controller.keyedSpan(now)!;
                    _grip = grip;
                    _was = (from: span.from, to: span.to);
                    _offset = _frame(d.localPosition.dx, width) - span.from;
                    return;
                  }
                  var span = hit.$2;
                  var part = hit.$1.part;
                  if (span == null || part == null) return;
                  // Taken by its right edge: the next pose's start moves.
                  const reach = 6.0;
                  var edge = (d.localPosition.dx - _x(span.to, width)).abs() <= reach;
                  var next = span.cue + 1;
                  if (edge && next < part.cues.length) {
                    _part = part.id;
                    _cue = next;
                    _offset = 0;
                    return;
                  }
                  if (span.cue < 0) return;
                  _part = part.id;
                  _cue = span.cue;
                  _offset = _frame(d.localPosition.dx, width) - span.from;
                  _copying = HardwareKeyboard.instance.isAltPressed;
                },
                onHorizontalDragStart: (d) {
                  if (_cue == null && _grip == null && _mouthKey == null) return;
                  controller.pause();
                  controller.beginInteraction();
                  if (_copying) _startCopy();
                  _dragAny(d.localPosition.dx, width);
                },
                onHorizontalDragUpdate: (d) => _dragAny(d.localPosition.dx, width),
                onHorizontalDragEnd: (_) => _finish(),
                onHorizontalDragCancel: _finish,
                child: CustomPaint(
                  size: Size(width, height),
                  painter: _PartLanesPainter(
                    laneHeight: _h,
                    element: e,
                    keyed: controller.keyedSpan(e),
                    lanes: lanes,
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

/// movesColour is the Moves clip's: the same blue in every theme, as the
/// motion clips' kinds are.
const Color movesColour = Color(0xFF7AA2FF);

class _PartLanesPainter extends CustomPainter {
  final double laneHeight;
  final CanvasElement element;
  final ({int from, int to, int keys})? keyed;
  final List<SpriteLane> lanes;
  final int frames;
  final ColorScheme colors;
  final bool over;
  final double Function(num) xFor;

  _PartLanesPainter(
      {required this.laneHeight,
      required this.element,
      required this.keyed,
      required this.lanes,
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
      var top = row * laneHeight;
      var band = Rect.fromLTWH(0, top + 2, size.width, laneHeight - 4);
      switch (lane.kind) {
        case "moves":
          var k = keyed;
          if (k == null) break;
          var r = Rect.fromLTRB(xFor(k.from), band.top, math.max(xFor(k.to), xFor(k.from) + 6), band.bottom);
          canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(4)),
              Paint()..color = movesColour.withValues(alpha: 0.55));
          // Its ends are grips: stretched, the movement is retimed.
          for (var x in [r.left, r.right - 3]) {
            canvas.drawRect(Rect.fromLTWH(x, r.top, 3, r.height), Paint()..color = movesColour);
          }
          _label(canvas, "Moves · ${k.keys} keys", r, colors.onSurface);
        case "mouth":
          var keys = lane.part!.spoken;
          for (var (k, m) in keys.indexed) {
            var to = k + 1 < keys.length ? keys[k + 1].frame : m.frame + 2;
            var r = Rect.fromLTRB(xFor(m.frame), band.top + 3, xFor(to), band.bottom - 3);
            canvas.drawRect(
                r, Paint()..color = colors.tertiary.withValues(alpha: m.shape.name == "rest" ? 0.12 : 0.4));
            if (r.width >= 9) _label(canvas, m.shape.letter, r, colors.onSurface);
          }
        case "eyes":
          var keys = lane.part!.looked;
          for (var (k, m) in keys.indexed) {
            var to = k + 1 < keys.length ? keys[k + 1].frame : m.frame + 2;
            var r = Rect.fromLTRB(xFor(m.frame), band.top + 3, xFor(to), band.bottom - 3);
            canvas.drawRect(
                r, Paint()..color = colors.secondary.withValues(alpha: m.shape == EyeShape.open ? 0.12 : 0.4));
            if (r.width >= 9) _label(canvas, m.shape.label[0], r, colors.onSurface);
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
  bool shouldRepaint(_PartLanesPainter old) =>
      !identical(old.element, element) ||
      old.keyed != keyed ||
      old.laneHeight != laneHeight ||
      old.lanes.length != lanes.length ||
      old.frames != frames ||
      old.colors != colors ||
      old.over != over ||
      old.xFor != xFor;
}

/// RowSoundSpan is a sound on an element's own channel, by frames of the
/// scene, as a folded row outlines it.
typedef RowSoundSpan = ({int from, int to});

/// rowSummaryOf is what a folded row of [e] would outline: whether it has
/// anything to (poses, keyed movement, lip sync, or [sounds]).
bool rowSummaryShows(CanvasElement e, List<RowSoundSpan> sounds) => sounds.isNotEmpty || hasPartLanes(e);

/// ElementRowSummary is a folded row's outline of what is on it, under its
/// motion clips: a sprite's poses as faint blocks, its keyed movement as an
/// outlined span, ticks where its mouth moves, and -- where its sound's part
/// of the row is folded away too -- a bar under it all for each sound.
/// Seen, not pressed: presses go to the row.
class ElementRowSummary extends StatelessWidget {
  final CanvasController controller;
  final TimelineView view;
  final CanvasElement element;
  final List<RowSoundSpan> sounds;

  /// colour is the row's, which its sounds are drawn in.
  final Color colour;
  const ElementRowSummary(
      {required this.controller,
      required this.view,
      required this.element,
      required this.sounds,
      required this.colour,
      super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: LayoutBuilder(
          builder: (context, room) {
            var width = room.maxWidth;
            return CustomPaint(
              key: ValueKey("rowSummary-${element.id}"),
              size: Size(width, room.maxHeight),
              painter: _SummaryPainter(
                element: element,
                keyed: controller.keyedSpan(element),
                sounds: sounds,
                sound: Color.lerp(colour, Colors.white, 0.35)!,
                frames: controller.document.frames,
                colors: Theme.of(context).colorScheme,
                xFor: (f) => view.xOf(f, width),
              ),
            );
          },
        ),
      );
}

class _SummaryPainter extends CustomPainter {
  final CanvasElement element;
  final ({int from, int to, int keys})? keyed;
  final List<RowSoundSpan> sounds;
  final Color sound;
  final int frames;
  final ColorScheme colors;
  final double Function(num) xFor;

  _SummaryPainter(
      {required this.element,
      required this.keyed,
      required this.sounds,
      required this.sound,
      required this.frames,
      required this.colors,
      required this.xFor});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    // The sounds' bar along the bottom, the rest above it.
    var bar = sounds.isEmpty ? 0.0 : math.max(3.0, size.height * 0.18);
    var band = Rect.fromLTRB(0, 3, size.width, size.height - 3 - (bar > 0 ? bar + 2 : 0));
    var e = element;
    if (e is SpriteElement && e.hasFrames && e.actions.isNotEmpty) {
      for (var s in cueSpans(e, frames)) {
        var r = Rect.fromLTRB(xFor(s.from) + 1, band.top, xFor(s.to) - 1, band.bottom);
        if (r.width <= 0) continue;
        var ink = spriteActionColour(s.action, colors);
        var shape = RRect.fromRectAndRadius(r, const Radius.circular(4));
        canvas.drawRRect(shape, Paint()..color = ink.withValues(alpha: 0.2));
        canvas.drawRRect(
            shape,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = ink.withValues(alpha: 0.65));
        if (r.width > 40 && band.height >= 12) {
          var tp = TextPainter(
            text: TextSpan(
                text: s.action,
                style: TextStyle(fontSize: 9.5, color: colors.onSurface.withValues(alpha: 0.7))),
            textDirection: TextDirection.ltr,
            maxLines: 1,
            ellipsis: "…",
          )..layout(maxWidth: r.width - 8);
          tp.paint(canvas, Offset(r.left + 4, band.top + 1));
        }
      }
      // Where the mouth moves: a tick for each shape that is not at rest.
      if (e.mouthLayer case var m?) {
        var tick = Paint()..color = const Color(0xFFE07AA6).withValues(alpha: 0.85);
        var h = math.max(2.0, band.height * 0.22);
        for (var (k, key) in m.spoken.indexed) {
          if (key.shape == MouthShape.rest) continue;
          var to = k + 1 < m.spoken.length ? m.spoken[k + 1].frame : key.frame + 2;
          canvas.drawRect(
              Rect.fromLTRB(xFor(key.frame), band.bottom - h, math.max(xFor(to), xFor(key.frame) + 1), band.bottom),
              tick);
        }
      }
    }
    // Its keyed movement, outlined over the poses.
    if (keyed case var k?) {
      var r = Rect.fromLTRB(xFor(k.from), band.top, math.max(xFor(k.to), xFor(k.from) + 4), band.bottom);
      canvas.drawRRect(
          RRect.fromRectAndRadius(r.deflate(0.5), const Radius.circular(4)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = movesColour.withValues(alpha: 0.9));
    }
    for (var s in sounds) {
      var r = Rect.fromLTRB(xFor(s.from), size.height - 3 - bar, math.max(xFor(s.to), xFor(s.from) + 2), size.height - 3);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2)), Paint()..color = sound);
    }
  }

  @override
  bool shouldRepaint(_SummaryPainter old) =>
      !identical(old.element, element) ||
      old.keyed != keyed ||
      old.sound != sound ||
      !listEquals(old.sounds, sounds) ||
      old.frames != frames ||
      old.colors != colors ||
      old.xFor != xFor;
}
