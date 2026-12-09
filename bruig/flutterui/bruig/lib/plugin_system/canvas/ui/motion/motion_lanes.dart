import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/model/code_timing.dart';
import 'package:bruig/plugin_system/canvas/model/elements/code_element.dart';
import 'package:bruig/plugin_system/canvas/render/code_painter.dart'
    show codeMark;
import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/camera_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/video_element.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart'
    show AssetKind;
import 'package:bruig/plugin_system/canvas/ui/timeline/sprite_timeline.dart'
    show
        ElementPartLanes,
        ElementRowSummary,
        RowSoundSpan,
        SpriteLane,
        hasPartLanes,
        movesColour,
        partLanesOf,
        rowSummaryShows;
import 'package:bruig/plugin_system/canvas/ui/picking/asset_elements.dart'
    show droppedAsset, droppedKind;
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/sound/element_sound.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_player.dart'
    show MotionSlotState;
import 'package:bruig/plugin_system/canvas/ui/timeline/timeline_view.dart';
import 'package:bruig/plugin_system/canvas/ui/mixer/slots_window.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/timeline_columns.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/row_header.dart';
import 'package:bruig/plugin_system/canvas/ui/mixer/slot_face.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// motion_lanes.dart is the elements' rows on the timeline: a group for each
// element with clips (and the one picked), a lane per layer used plus one
// to drop onto, its sound's lane under them. Clips are bars coloured by
// kind: clicked to open, dragged to move, stretched by their ends, cut by
// the knife; a double-click on empty ground makes one. Laid out as the
// channels under it, since it scrolls with them (CanvasChannels.leading).

/// motionLaneHeight is one lane's height, before the text's size.
const double motionLaneHeight = 22;

/// MotionSlotDrag is a clip dragged from a slot: to a slot, or the timeline.
class MotionSlotDrag {
  final String element;
  final int slot;
  final String clip;
  const MotionSlotDrag(this.element, this.slot, this.clip);
}

/// motionKindColours are the clips' colours, by what they are for.
const Map<MotionKind, Color> motionKindColours = {
  MotionKind.arrive: Color(0xFF2BB3A3),
  MotionKind.loop: Color(0xFF8B7CF6),
  MotionKind.leave: Color(0xFFE5677D),
  MotionKind.action: Color(0xFFE3A21A),
  MotionKind.emphasis: Color(0xFFF26B3A),
  MotionKind.model: Color(0xFF4F8FE6),
  MotionKind.camera: Color(0xFFD06AD8),
  MotionKind.sound: Color(0xFF3F9F6B),
};

/// motionRowsOf are the elements that have rows: those with clips, and the
/// one picked. Not the sound channels, which have their own lanes.
List<CanvasElement> motionRowsOf(CanvasController c) {
  // Those with a sound channel of their own: its lane goes under theirs.
  var owners = {
    for (var e in c.document.elements)
      if (e is AudioElement && e.clip.channel.startsWith("snd-"))
        e.clip.channel.substring(4)
      // A video on its own channel: the channel and its motion one row.
      else if (e is VideoElement && ownsChannel(e))
        e.id,
  };
  return [
    for (var e in c.document.elements)
      if (!(e is AudioElement && e.clip.timed) &&
          (e.base.motion.channelled ||
              // A Code panel's lesson: a clip of its own on its row.
              (e is CodeElement && lessonSpan(e) != null) ||
              e.base.motion.instances != null ||
              // Keyed movement, a sprite's poses: lanes under its row.
              hasPartLanes(e) ||
              owners.contains(e.id) ||
              c.selection.contains(e.id)))
        e,
  ];
}

/// motionLayerName is what layer [l] of [m] is called, on the mixer's chip
/// and beside its band on the timeline: the clip on it (the first placed
/// there, else the first made for it), or L1, L2 ...
String motionLayerName(ElementMotion m, int l) {
  for (var p in m.placed) {
    if (p.layer == l) {
      if (m.clip(p.clip) case var c? when c.name.isNotEmpty) return c.name;
    }
  }
  for (var c in m.clips) {
    if (c.layer == l && c.name.isNotEmpty) return c.name;
  }
  return "L${l + 1}";
}

List<int> motionLanesOf(CanvasElement e, {bool folded = false}) {
  if (folded) return const [];
  var m = e.base.motion;
  var used = {
    for (var p in m.placed)
      if (p.layer < motionLayers) p.layer
  };
  var top = used.isEmpty ? 0 : used.reduce(math.max) + 1;
  return [
    for (var l = 0; l <= math.min(top, motionLayers - 1); l++) l,
  ];
}

/// clipStacks is which stack each of [placed] is in, counted within its
/// layer, or across every layer with [together] for a folded row. A clip
/// starting before another in its stack has ended goes into the next stack
/// down, so overlapping clips are drawn one under another, none hidden.
Map<String, int> clipStacks(List<ClipPlacement> placed, MotionTimes times,
    {bool together = false}) {
  var groups = <int, List<(ClipPlacement, ClipSpan)>>{};
  for (var p in placed) {
    var s = times.span(p.id);
    if (s == null) continue;
    groups.putIfAbsent(together ? 0 : p.layer, () => []).add((p, s));
  }
  var out = <String, int>{};
  for (var group in groups.values) {
    group.sort((a, b) => a.$2.start.compareTo(b.$2.start));
    var ends = <double>[];
    for (var (p, s) in group) {
      var k = ends.indexWhere((end) => end <= s.start + 1e-6);
      if (k < 0) {
        ends.add(s.end);
        k = ends.length - 1;
      } else {
        ends[k] = s.end;
      }
      out[p.id] = k;
    }
  }
  return out;
}

/// MotionTrack is one lane of an unfolded row: a layer and its stack.
typedef MotionTrack = ({int layer, int stack});

/// motionTracksOf are [e]'s lanes unfolded, top to bottom: for each layer
/// (motionLanesOf) a lane for every stack its clips need.
List<MotionTrack> motionTracksOf(CanvasElement e, MotionTimes times) {
  var placed = e.base.motion.placed;
  var stacks = clipStacks(placed, times);
  return [
    for (var l in motionLanesOf(e))
      for (var k = 0;
          k <=
              [
                for (var p in placed)
                  if (p.layer == l) stacks[p.id] ?? 0
              ].fold(0, math.max);
          k++)
        (layer: l, stack: k),
  ];
}

/// motionClipRect is where placement [p] of a row is drawn, [left] to
/// [right], the row starting [y] down and [rowHeight] tall: unfolded, on
/// its track's lane ([lane] tall); folded, its stacks laid over each other
/// in one band, each a step lower than the one before. The painter and the
/// press both ask here, so a clip is pressed where it is drawn.
Rect? motionClipRect(
  ClipPlacement p, {
  required bool folded,
  required List<MotionTrack> tracks,
  required Map<String, int> stacks,
  required double lane,
  required double y,
  required double rowHeight,
  required double left,
  required double right,
}) {
  var stack = stacks[p.id] ?? 0;
  right = math.max(right, left + 6);
  if (folded) {
    var count = stacks.values.fold(0, math.max) + 1;
    var step = sharedStep(count, rowHeight);
    return Rect.fromLTRB(left, y + 3 + stack * step, right, y + rowHeight - 3);
  }
  var row = tracks.indexOf((layer: p.layer, stack: stack));
  if (row < 0) return null;
  var top = y + 2 + row * lane + 1;
  return Rect.fromLTRB(left, top, right, top + lane - 2);
}

/// motionRowKey is element [id]'s row among the lane heights kept by
/// CanvasController.laneHeights: dragged by its bottom edge.
String motionRowKey(String id) => "motion:$id";

class MotionLanes extends StatefulWidget {
  final CanvasController controller;
  final TimelineView view;

  /// only is the one element whose rows these are (its sound channel under
  /// them, as CanvasChannels lays them), or null for every one.
  final String? only;

  /// alt is whether this is one of the timeline's tinted alternate rows.
  final bool alt;

  /// onBoxStart, onBox and onBoxEnd are a press on an empty lane dragged:
  /// the box the timeline picks clips with, sounds and motion alike, given
  /// the pointer on screen (see CanvasChannels).
  final void Function(Offset global)? onBoxStart;
  final void Function(Offset global)? onBox;
  final VoidCallback? onBoxEnd;

  const MotionLanes(
      {required this.controller,
      required this.view,
      this.only,
      this.alt = false,
      this.onBoxStart,
      this.onBox,
      this.onBoxEnd,
      super.key});

  @override
  State<MotionLanes> createState() => _MotionLanesState();
}

enum _Grip { start, end, bar }

/// _live are the motion lanes on screen, for the box: see motionPlacementsIn.
final Set<_MotionLanesState> _live = {};

/// motionPlacementsIn are the clips the box [global] (on screen) touches on
/// every motion lane showing, as (element, placement).
Set<(String, String)> motionPlacementsIn(Rect global) => {
      for (var lanes in _live) ...lanes._placementsIn(global),
    };

/// _Hit is what a press landed on: a lane, and a clip and its part, if any.
typedef _Hit = ({
  CanvasElement element,
  int layer,
  ClipPlacement? placement,
  _Grip? grip,
});

class _MotionLanesState extends State<MotionLanes> {
  CanvasController get controller => widget.controller;

  final GlobalKey _paint = GlobalKey();

  /// _boxing is whether the press under way is the box (from an empty lane).
  bool _boxing = false;

  /// _others are the other clips picked with the one dragged, and where
  /// each started: motion placements by their seconds, sounds as the
  /// channels move them (see CanvasChannels._group).
  List<(String, String, double)> _others = const [];
  List<(CanvasElement, MediaClip, int?)> _sounds = const [];

  @override
  void initState() {
    super.initState();
    _live.add(this);
  }

  @override
  void dispose() {
    _live.remove(this);
    super.dispose();
  }

  /// _placementsIn are this lane's clips the box [global] touches.
  Iterable<(String, String)> _placementsIn(Rect global) sync* {
    var box = _paint.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    var origin = box.localToGlobal(Offset.zero);
    var width = box.size.width;
    var y = 0.0;
    for (var e in _rows) {
      for (var p in e.base.motion.placed) {
        var r = _clipRect(e, p, y, width);
        if (r != null && r.shift(origin).overlaps(global)) yield (e.id, p.id);
      }
      y += _rowHeight(e);
    }
  }

  List<CanvasElement> get _rows => [
        for (var e in motionRowsOf(controller))
          if (widget.only == null || e.id == widget.only) e
      ];

  /// _isFolded is whether [e]'s row is folded (CanvasController.rowFolded).
  bool _isFolded(CanvasElement e) => controller.rowFolded(e.id);

  /// _gripFrom and _gripHeight are a row edge press's place and row height.
  double _gripFrom = 0, _gripHeight = 0;

  _Hit? _press;

  /// _linkFrom is the sound the pressed clip is linked to, and where it was
  /// then: dragged, it moves with the clip.
  (TimedLane, int)? _linkFrom;
  double _pressSeconds = 0;
  ClipSpan? _pressSpan;
  bool _dragged = false;
  bool _unpinned = false;

  double get _scale => math.max(1.0, MediaQuery.textScalerOf(context).scale(1));

  /// _lane is one layer's lane: taller at the button's largest.
  double get _lane =>
      motionLaneHeight * _scale * (controller.laneSize == 2 ? 1.6 : 1);

  /// _rowHeight is [e]'s row: as tall as its bottom edge was dragged, else
  /// a lane folded, and a lane a layer open and a lane each of its parts
  /// (its keyed movement, a sprite's poses and lip sync).
  double _rowHeight(CanvasElement e) {
    if (controller.laneHeights[motionRowKey(e.id)] case var h?) {
      return math.max(h, _least(e));
    }
    return _isFolded(e)
        ? _lane + 4
        : math.max(_lane * 1.6, _tracks(e).length * _lane) +
            _parts(e).length * _lane +
            4;
  }

  /// _least is as short as [e]'s row is dragged: a thin lane a layer or a
  /// part open.
  double _least(CanvasElement e) => _isFolded(e)
      ? 18
      : (_tracks(e).length + _parts(e).length) * 14.0 + 4;

  /// _laneOf is one of [e]'s lanes: its share of a row dragged taller, the
  /// parts' lanes as much as the layers'.
  double _laneOf(CanvasElement e) {
    if (_isFolded(e) ||
        !controller.laneHeights.containsKey(motionRowKey(e.id))) {
      return _lane;
    }
    return (_rowHeight(e) - 4) /
        math.max(1, _tracks(e).length + _parts(e).length);
  }

  /// _parts are [e]'s lanes that are not clips, in its row under them:
  /// none folded (see partLanesOf).
  List<SpriteLane> _parts(CanvasElement e) =>
      partLanesOf(e, folded: _isFolded(e));

  /// _partsTop is how far down [e]'s row its parts' lanes start.
  double _partsTop(CanvasElement e) =>
      _rowHeight(e) - 2 - _parts(e).length * _laneOf(e);

  MotionTimes get _times => motionTimesOf(controller.document);

  /// _tracks are [e]'s lanes unfolded: see motionTracksOf.
  List<MotionTrack> _tracks(CanvasElement e) => motionTracksOf(e, _times);

  /// _clipRect is where placement [p] of [e] is drawn (motionClipRect).
  Rect? _clipRect(CanvasElement e, ClipPlacement p, double y, double width) {
    var s = _times.span(p.id);
    if (s == null) return null;
    var folded = _isFolded(e);
    return motionClipRect(p,
        folded: folded,
        tracks: folded ? const [] : _tracks(e),
        stacks: clipStacks(e.base.motion.placed, _times, together: folded),
        lane: _laneOf(e),
        y: y,
        rowHeight: _rowHeight(e),
        left: _x(s.start, width),
        right: _x(s.end, width));
  }

  int get _fps => math.max(1, controller.document.frameRate);
  double _x(double seconds, double width) =>
      widget.view.xOf(seconds * _fps, width);
  double _seconds(double x, double width) =>
      widget.view.frameAt(x, width, 1 << 30) / _fps;

  /// _snap is [s] on the timeline's beat grid (a half beat) unless Alt is
  /// held; where the canvas has no tempo, a frame.
  double _snap(double s) {
    if (HardwareKeyboard.instance.isAltPressed) return s;
    var spb = controller.document.audio.secondsPerBeat;
    var step = spb > 0 ? spb / 2 : 1 / _fps;
    return (s / step).round() * step;
  }

  _Hit? _hit(Offset local, double width) {
    var y = 0.0;
    for (var e in _rows) {
      var h = _rowHeight(e);
      if (local.dy >= y && local.dy < y + h) {
        // The topmost drawn first: the last drawn, back to the first.
        const reach = 6.0;
        for (var p in e.base.motion.placed.reversed) {
          var r = _clipRect(e, p, y, width);
          if (r == null) continue;
          if (local.dy < r.top || local.dy > r.bottom) continue;
          if (local.dx < r.left - reach || local.dx > r.right + reach) {
            continue;
          }
          var grip = (local.dx - r.right).abs() <= reach
              ? _Grip.end
              : (local.dx - r.left).abs() <= reach
                  ? _Grip.start
                  : _Grip.bar;
          return (element: e, layer: p.layer, placement: p, grip: grip);
        }
        // Nothing there: the lane under the press, to drop onto.
        if (_isFolded(e)) {
          return (element: e, layer: 0, placement: null, grip: null);
        }
        var tracks = _tracks(e);
        var row = ((local.dy - y - 2) / _laneOf(e)).floor();
        var track = tracks[row.clamp(0, tracks.length - 1)];
        return (element: e, layer: track.layer, placement: null, grip: null);
      }
      y += h;
    }
    return null;
  }

  /// _open picks placement [p] in the Chain if out; with [show] (a
  /// double-click) it brings the Chain out. A single click never opens it.
  void _open(CanvasElement e, ClipPlacement p, {bool show = false}) {
    controller.pickMotion(e.id, p.clip, placement: p.id);
    var out = controller.animationOpen || controller.effectsOpen;
    if (!show && !out) return;
    var c = e.base.motion.clip(p.clip);
    if (c != null && c.isSound) {
      controller.effectsOpen = true;
    } else {
      controller.animationOpen = true;
    }
  }

  /// _codePress is a Code panel's lesson bar pressed: the panel as it was,
  /// which end (or all of it), and whether it has moved.
  ({CodeElement code, _Grip grip})? _codePress;

  /// _codeAt is the Code panel whose lesson bar is at [local], and which
  /// part of it: its typing's end, or the bar.
  ({CodeElement code, _Grip grip})? _codeAt(Offset local, double width) {
    var y = 0.0;
    for (var e in _rows) {
      var h = _rowHeight(e);
      if (e is CodeElement && local.dy >= y && local.dy < y + h) {
        var span = lessonSpan(e);
        if (span == null) return null;
        var folded = _isFolded(e);
        var r = codeLessonRect(e,
            y: y,
            rowHeight: h,
            lane: _laneOf(e),
            tracks: folded ? 0 : _tracks(e).length,
            folded: folded,
            left: _x(span.$1, width),
            right: _x(span.$2, width));
        if (local.dy < r.top || local.dy > r.bottom) return null;
        const reach = 6.0;
        if (local.dx < r.left - reach || local.dx > r.right + reach) {
          return null;
        }
        // The typing's end: dragged, faster or slower.
        if (e.typing.on &&
            (local.dx - _x(codePlan(e).end, width)).abs() <= reach) {
          return (code: e, grip: _Grip.end);
        }
        return (code: e, grip: _Grip.bar);
      }
      y += h;
    }
    return null;
  }

  void _down(Offset local, Offset global, double width) {
    _codePress = _codeAt(local, width);
    if (_codePress != null) {
      _press = null;
      _boxing = false;
      _dragged = false;
      _pressSeconds = _seconds(local.dx, width);
      return;
    }
    var hit = _hit(local, width);
    // An empty spot, dragged: the box, as on the sound lanes.
    _boxing = hit != null &&
        hit.placement == null &&
        controller.timelineTool == TimelineTool.select &&
        widget.onBoxStart != null;
    if (_boxing) {
      widget.onBoxStart!(global);
      _press = null;
      return;
    }
    _press = hit;
    _linkFrom = null;
    if (hit?.placement case var p?) {
      if (controller.linkedSound(hit!.element.id, p.id) case var l?) {
        _linkFrom = (l, l.clip.at);
      }
    }
    _dragged = false;
    _unpinned = false;
    _pressSeconds = _seconds(local.dx, width);
    _pressSpan =
        hit?.placement == null ? null : controller.spanOf(hit!.placement!.id);
  }

  void _tap(Offset local, double width) {
    if (_codeAt(local, width) case var code?) {
      controller.selectOnly(code.code.id);
      return;
    }
    var hit = _hit(local, width);
    if (hit == null) return;
    if (hit.placement case var p?) {
      if (controller.timelineTool == TimelineTool.knife) {
        controller.cutPlacement(
            hit.element.id, p.id, _snap(_seconds(local.dx, width)));
        return;
      }
      // Shift adds it to what is picked, or takes it out.
      if (HardwareKeyboard.instance.isShiftPressed) {
        controller.toggleMotionPick(hit.element.id, p.id);
        return;
      }
      _open(hit.element, p);
    } else {
      controller.pickMotion(hit.element.id, null);
    }
  }

  void _drag(Offset local, Offset global, double width) {
    if (_codePress case var code?) {
      if (!_dragged) {
        _dragged = true;
        controller.pause();
        controller.beginInteraction();
      }
      var by = _seconds(local.dx, width) - _pressSeconds;
      var was = code.code;
      CodeElement next;
      if (code.grip == _Grip.end) {
        next = lessonTypedBy(was, _snap(codePlan(was).end + by));
      } else {
        var start = lessonSpan(was)!.$1;
        next = lessonMoved(was, _snap(start + by) - start);
      }
      controller.replaceElement(next, transient: true);
      return;
    }
    if (_boxing) {
      widget.onBox?.call(global);
      return;
    }
    var hit = _press, span = _pressSpan;
    if (hit == null || span == null || hit.placement == null) return;
    if (controller.timelineTool == TimelineTool.knife) return;
    var p = hit.placement!;
    if (!_dragged) {
      _dragged = true;
      controller.pause();
      controller.beginInteraction();
      // One of several picked, moved by its bar: all of them go together,
      // the other clips by as many seconds, the sounds by as many frames.
      var mine = (hit.element.id, p.id);
      var picks = controller.motionPicks;
      var together = hit.grip == _Grip.bar &&
          picks.contains(mine) &&
          (picks.length > 1 || controller.clipSelection.isNotEmpty);
      _others = !together
          ? const []
          : [
              for (var (el, id) in picks)
                if ((el, id) != mine)
                  if (controller.spanOf(id) case var s?) (el, id, s.start),
            ];
      var sounds = together ? controller.clipSelection : const <String>{};
      _sounds = [
        for (var l in controller.timedLanes)
          if (sounds.contains(l.element.id))
            (l.element, l.clip, controller.clipRunStart(l.element.id)),
      ];
    }
    var now = _seconds(local.dx, width);
    var by = now - _pressSeconds;
    switch (hit.grip) {
      case _Grip.end:
        controller.stretchPlacement(hit.element.id, p.id,
            end: _snap(math.max(span.start + 0.05, span.end + by)),
            transient: true);
      case _Grip.start:
        controller.stretchPlacement(hit.element.id, p.id,
            start: _snap(span.start + by), transient: true);
      default:
        var over = _hit(local, width);
        var layer = over != null &&
                over.element.id == hit.element.id &&
                (over.layer == soundLayer) == (p.layer == soundLayer)
            ? over.layer
            : null;
        var to = _snap(span.start + by);
        if (controller.movePlacement(hit.element.id, p.id, to,
            layer: _others.isEmpty && _sounds.isEmpty ? layer : null,
            transient: true)) {
          _unpinned = true;
        }
        var moved = math.max(0.0, to) - span.start;
        for (var (el, id, start) in _others) {
          controller.movePlacement(el, id, math.max(0.0, start + moved),
              transient: true);
        }
        var frames = (moved * controller.document.frameRate).round();
        for (var (e, clip, run) in _sounds) {
          if (run == null) {
            controller.setTimedClip(
                e, clip.copyWith(at: math.max(0, clip.at + frames)),
                transient: true);
          } else {
            controller.placeTimedClip(e, clip, run + frames, transient: true);
          }
        }
        // Linked: its sound by as much.
        if (_linkFrom case (var l, var at)) {
          var fps = controller.document.frameRate;
          var moved = (math.max(0.0, to) - span.start) * fps;
          controller.setTimedClip(
              l.element, l.clip.copyWith(at: math.max(0, at + moved.round())),
              transient: true);
        }
    }
  }

  void _up() {
    if (_codePress case var code?) {
      _codePress = null;
      if (_dragged) {
        // The scene long enough for where the lesson now ends.
        var now = controller.document.elementById(code.code.id);
        if (now is CodeElement) {
          var rate = controller.document.frameRate;
          var need = ((lessonLength(now) + 1) * rate).ceil();
          if (need > controller.document.frames) {
            controller.setSceneLength(need, transient: true);
          }
        }
        controller.endInteraction();
      }
      _dragged = false;
      return;
    }
    if (_boxing) {
      _boxing = false;
      widget.onBoxEnd?.call();
      return;
    }
    _others = const [];
    _sounds = const [];
    if (_dragged) {
      controller.endInteraction();
      if (_unpinned && mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
            content: Text("Moved by hand, it let go of what it was pinned "
                "to: it stays where it was put. Pin it again in Timing.")));
      }
    }
    _press = null;
    _dragged = false;
  }

  /// _make is a double-click on a row: on a clip, that clip opened in the
  /// Chain; on an empty spot, a short clip made there at once and picked,
  /// to be set up in the Chain with a further double-click.
  void _make(Offset local, double width) {
    // A Code panel's lesson bar is its settings', not a place for a clip.
    if (_codeAt(local, width) != null) return;
    var hit = _hit(local, width);
    if (hit == null) return;
    if (hit.placement case var p?) {
      _open(hit.element, p, show: true);
      return;
    }
    var e = hit.element;
    var seconds = math.max(0.0, _snap(_seconds(local.dx, width)));
    var kind = hit.layer == soundLayer
        ? MotionKind.sound
        : e is CameraElement
            ? MotionKind.camera
            : MotionKind.action;
    controller.beginInteraction();
    var clip = controller.newClip(e.id, kind: kind, layer: hit.layer);
    var placed =
        controller.placeClip(e.id, clip, seconds: seconds, layer: hit.layer);
    controller.endInteraction();
    var now = controller.document.elementById(e.id);
    var p = now?.base.motion.placement(placed);
    if (now != null && p != null) _open(now, p);
  }

  @override
  Widget build(BuildContext context) {
    var rows = _rows;
    if (rows.isEmpty) return const SizedBox.shrink();
    var theme = ThemeNotifier.of(context);
    var colors = theme.colors;
    var height = rows.fold(0.0, (a, e) => a + _rowHeight(e));
    var label = TextStyle(
        fontSize: 11, color: colors.onSurface, fontWeight: FontWeight.w600);
    return SizedBox(
      key: const ValueKey("motionLanes"),
      height: height,
      child: Row(children: [
        SizedBox(
          width: controller.headerWidth,
          child: Column(children: [
            for (var e in rows)
              SizedBox(
                key: ValueKey("motionRow-${e.id}"),
                height: _rowHeight(e),
                child: Stack(children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // The element and its own channel, for its mixer strip.
                      onTap: () {
                        controller.selectOnly(e.id);
                        var own = e is VideoElement && ownsChannel(e) ||
                                hasOwnSound(controller.document, e.id)
                            ? ownChannelOf(controller.document, e.id)
                            : null;
                        controller
                            .selectChannels(own == null ? const {} : {own});
                      },
                      // Right-clicked: its row's colour.
                      onSecondaryTapUp: (d) =>
                          _colourMenu(context, e.id, d.globalPosition),
                      child: _header(e, colors, label),
                    ),
                  ),
                  // Its bottom edge, dragged: the row's height, as a sound's.
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 5,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.resizeUpDown,
                      child: GestureDetector(
                        key: ValueKey("motionGrip-${e.id}"),
                        // Not the trackpad: its two-finger scroll would
                        // resize rows scrolled past.
                        supportedDevices: timelinePointers,
                        behavior: HitTestBehavior.opaque,
                        dragStartBehavior: DragStartBehavior.down,
                        onVerticalDragStart: (d) {
                          _gripFrom = d.globalPosition.dy;
                          _gripHeight = _rowHeight(e);
                        },
                        onVerticalDragUpdate: (d) => controller.setLaneHeight(
                            motionRowKey(e.id),
                            (_gripHeight + d.globalPosition.dy - _gripFrom)
                                .clamp(_least(e), 400.0)
                                .toDouble()),
                      ),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
        // Its slots beside its rows, a cue each, when they are.
        if (slotsWidthIn(context, controller) > 0)
          SizedBox(
            width: slotsWidthIn(context, controller),
            child: Column(children: [
              for (var e in rows)
                SizedBox(
                    height: _rowHeight(e),
                    child: _RowSlots(controller: controller, element: e)),
            ]),
          ),
        // The frames, unless this is the slots shown alone.
        if (!lanesIn(context))
          const Spacer()
        else
          Expanded(
            child: LayoutBuilder(builder: (context, constraints) {
              var width = constraints.maxWidth;
              // A clip dragged from a slot (in the mixer, or beside the
              // rows) let go on a row: placed on the lane it is let go on.
              // Another element's is copied to this one first.
              return DragTarget<Object>(
                // A sound let go on its rows: on its own channel, there.
                onWillAcceptWithDetails: (d) =>
                    d.data is MotionSlotDrag ||
                    droppedKind(d.data) == AssetKind.audio,
                onAcceptWithDetails: (d) async {
                  var box = context.findRenderObject() as RenderBox?;
                  if (box == null) return;
                  var local = box.globalToLocal(d.offset);
                  if (d.data case MotionSlotDrag drag) {
                    _dropped(drag, local, width);
                    return;
                  }
                  var hit = _hit(local, width);
                  var asset = await droppedAsset(d.data);
                  if (hit == null || asset == null || !mounted) return;
                  var frame =
                      (math.max(0.0, _snap(_seconds(local.dx, width))) * _fps)
                          .round();
                  controller.addElementSound(
                      hit.element.id, asset.source, frame);
                },
                builder: (context, over, _) {
                  var lanes =
                      _lanes(over.isNotEmpty, rows, height, width, colors);
                  // A row playing from its slots, striped (row_header.dart).
                  var top = 0.0;
                  var striped = <Widget>[];
                  // Under its clips, a folded row's outline of what is on
                  // it, so a row folded is never seen as empty.
                  var below = <Widget>[];
                  for (var e in rows) {
                    var h = _rowHeight(e);
                    if (_isFolded(e)) {
                      var sounds = _hiddenSounds(e);
                      if (rowSummaryShows(e, sounds)) {
                        below.add(Positioned(
                            left: 0,
                            right: 0,
                            top: top,
                            height: h,
                            child: ElementRowSummary(
                                controller: controller,
                                view: widget.view,
                                element: e,
                                sounds: sounds,
                                colour: controller.rowColour(e.id))));
                      }
                    }
                    // Its parts' lanes, in its row under its clips.
                    var parts = _parts(e);
                    if (parts.isNotEmpty) {
                      striped.add(Positioned(
                          left: 0,
                          right: 0,
                          top: top + _partsTop(e),
                          height: parts.length * _laneOf(e),
                          child: ElementPartLanes(
                              key: ValueKey("partLanesIn-${e.id}"),
                              controller: controller,
                              view: widget.view,
                              id: e.id,
                              laneHeight: _laneOf(e))));
                    }
                    if (controller.fromSlotsOf(e.id) != null) {
                      striped.add(Positioned(
                          left: 0,
                          right: 0,
                          top: top,
                          height: h,
                          child: SlotsStripes(
                              key: ValueKey("rowFromSlots-${e.id}"))));
                    }
                    top += h;
                  }
                  if (striped.isEmpty && below.isEmpty) return lanes;
                  return Stack(children: [...below, lanes, ...striped]);
                },
              );
            }),
          ),
      ]),
    );
  }

  /// _header is [e]'s row header (row_header.dart): its name, what it is, and
  /// the motion, sound and solo buttons (the sound and solo its own sound's,
  /// whose rows follow as the same row from the channel height M up); each
  /// motion layer's label level with its lane, a bar of how much of it plays.
  Widget _header(CanvasElement e, ColorScheme colors, TextStyle label) {
    var own = controller.soundChannelOf(e.id);
    var heard = own != null &&
        controller.laneSize > 0 &&
        controller.timelineShow != TimelineShow.animation;
    var m = e.base.motion;
    var layers = {
      for (var p in m.placed)
        if (p.layer < motionLayers) p.layer
    }.length;
    var copies = m.instances?.count ?? 1;
    void mute(TimelineChannel own) {
      var now = controller.mixNow(own);
      controller.beginInteraction();
      controller.changeChannelMix(own, now, now.copyWith(mute: !now.mute),
          transient: true);
      controller.endInteraction();
    }

    return RowHeader(
      colour: controller.rowColour(e.id),
      width: controller.headerWidth,
      height: _rowHeight(e),
      selected: controller.selection.contains(e.id),
      joinsBelow: heard,
      back: switch (controller.fromSlotsOf(e.id)) {
        var item? => SlotsReturn(
            key: ValueKey("rowBack-${e.id}"),
            onTap: () => controller.backToTimelineFor(item)),
        _ => null,
      },
      fold: RowFold(
          key: ValueKey("motionFold-${e.id}"),
          folded: _isFolded(e),
          onTap: () => controller.toggleRowFold(e.id)),
      name: Text(e.name.isEmpty ? e.id : e.name,
          maxLines: 1, overflow: TextOverflow.ellipsis, style: label),
      kind: [
        layers == 0 ? "Motion" : "$layers layer${layers == 1 ? "" : "s"}",
        if (own != null) "sound",
      ].join(" · "),
      badges: [
        if (copies > 1)
          Container(
            key: ValueKey("rowCopies-${e.id}"),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(6)),
            child: Text("×$copies",
                style: const TextStyle(
                    fontSize: 9, height: 1.4, color: Color(0xFFE2B04A))),
          ),
      ],
      // Its motion, switched off and on: drawn as if it had none.
      motion: RowToggle(ValueKey("rowMotion-${e.id}"),
          on: !m.off, onTap: () => controller.switchMotion(e.id, m.off)),
      sound: own == null
          ? null
          : RowToggle(ValueKey("rowMute-${e.id}"),
              on: !controller.mixNow(own).mute, onTap: () => mute(own)),
      solo: own == null
          ? null
          : RowToggle(ValueKey("rowSolo-${e.id}"),
              on: controller.solo.contains(own.key),
              onTap: () => controller.toggleSolo(own.key)),
      // At L a band for each layer, by its name, its bar striped where it
      // is pinned; at S and M one band, "Motion" or how many layers.
      bands: _isFolded(e)
          ? [
              RowBand(2, _rowHeight(e) - 4,
                  layers > 1 ? "$layers layers" : "Motion", motionColour),
            ]
          : [
              // A band each lane: a layer's name on its first, then unnamed.
              for (var (i, t) in _tracks(e).indexed)
                RowBand(
                    2 + i * _laneOf(e),
                    _laneOf(e),
                    t.stack == 0 ? motionLayerName(m, t.layer) : "",
                    motionColour,
                    weight: m.weight(t.layer),
                    pinned: m.isPinned(t.layer)),
              // Then its parts', each by its name.
              for (var (i, p) in _parts(e).indexed)
                RowBand(_partsTop(e) + i * _laneOf(e), _laneOf(e), p.label,
                    _partColour(p)),
            ],
    );
  }

  /// _hiddenSounds are [e]'s own sounds where its row folds them away (at
  /// channel height S): outlined in the folded row instead.
  List<RowSoundSpan> _hiddenSounds(CanvasElement e) {
    if (controller.laneSize > 0 || e is VideoElement) return const [];
    var rate = math.max(1, controller.document.frameRate);
    return [
      for (var l in controller.soundChannelOf(e.id)?.lanes ?? const <TimedLane>[])
        if (l.clip.playlist.isNotEmpty)
          (
            from: l.clip.at - l.offset,
            to: l.clip.at - l.offset + (l.clip.runLength * rate).round()
          ),
    ];
  }

  /// _partColour is the dot by a part's lane in the header.
  static Color _partColour(SpriteLane p) => switch (p.kind) {
        "moves" => movesColour,
        "mouth" => const Color(0xFFE07AA6),
        _ => const Color(0xFF6BB0E0),
      };

  /// _linkMenu is a clip's right-click menu: linked with a picked sound of
  /// its element's own, the two move together; or unlinked.
  Future<void> _linkMenu(
      BuildContext context, Offset local, Offset at, double width) async {
    var hit = _hit(local, width);
    var p = hit?.placement;
    if (hit == null || p == null) return;
    var e = hit.element;
    var own = ownChannelOf(controller.document, e.id);
    var picked = controller.timedLanes
        .where((l) =>
            l.channelKey == own &&
            controller.clipSelection.contains(l.element.id))
        .firstOrNull;
    var items = <PopupMenuEntry<String>>[
      if (picked != null && picked.element.id != p.link)
        const PopupMenuItem(
            key: ValueKey("placementLink"),
            value: "link",
            height: 32,
            child: Text("Link with the picked sound",
                style: TextStyle(fontSize: 12.5))),
      if (p.link.isNotEmpty)
        const PopupMenuItem(
            key: ValueKey("placementUnlink"),
            value: "unlink",
            height: 32,
            child: Text("Unlink from its sound",
                style: TextStyle(fontSize: 12.5))),
    ];
    if (items.isEmpty) {
      items.add(const PopupMenuItem(
          enabled: false,
          height: 32,
          child: Text("Pick one of its sounds too, to link the two",
              style: TextStyle(fontSize: 12.5))));
    }
    var choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: items,
    );
    if (choice == "link") {
      controller.linkPlacement(e.id, p.id, picked!.element.id);
    } else if (choice == "unlink") {
      controller.linkPlacement(e.id, p.id, "");
    }
  }

  /// _colourMenu is a row's right-click menu: its colours.
  Future<void> _colourMenu(BuildContext context, String id, Offset at) async {
    var choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: rowColourMenu(controller.rowColour(id)),
    );
    var (picked, colour) = rowColourPicked(choice);
    if (picked) controller.setRowColour(id, colour);
  }

  void _dropped(MotionSlotDrag drag, Offset local, double width) {
    var hit = _hit(local, width);
    if (hit == null) return;
    var into = hit.element.id;
    var seconds = math.max(0.0, _snap(_seconds(local.dx, width)));
    controller.beginInteraction();
    var clip = into == drag.element
        ? drag.clip
        : controller.copyClipTo(drag.element, drag.clip, into);
    if (clip == null) {
      controller.endInteraction();
      return;
    }
    var c = controller.motionOf(into).clip(clip);
    var layer =
        c == null || c.isSound || hit.layer == soundLayer ? null : hit.layer;
    var placed =
        controller.placeClip(into, clip, seconds: seconds, layer: layer);
    controller.endInteraction();
    var now = controller.document.elementById(into);
    var p = now?.base.motion.placement(placed);
    if (now != null && p != null) _open(now, p);
  }

  Widget _lanes(bool over, List<CanvasElement> rows, double height,
      double width, ColorScheme colors) {
    return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
            border: over ? Border.all(color: colors.primary, width: 2) : null),
        child: GestureDetector(
          supportedDevices: timelinePointers,
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _tap(d.localPosition, width),
          onDoubleTapDown: (d) => _make(d.localPosition, width),
          onDoubleTap: () {},
          // Pan, not just across: the box is dragged up and down too.
          onPanDown: (d) => _down(d.localPosition, d.globalPosition, width),
          onSecondaryTapUp: (d) =>
              _linkMenu(context, d.localPosition, d.globalPosition, width),
          onPanUpdate: (d) => _drag(d.localPosition, d.globalPosition, width),
          onPanEnd: (_) => _up(),
          onPanCancel: _up,
          child: MouseRegion(
            cursor: controller.timelineTool == TimelineTool.knife
                ? SystemMouseCursors.precise
                : SystemMouseCursors.basic,
            child: KeyedSubtree(
              key: _paint,
              child: CustomPaint(
                key: ValueKey(widget.only == null
                    ? "motionLanesPaint"
                    : "motionLanesPaint-${widget.only}"),
                size: Size(width, height),
                painter: _LanesPainter(
                  colourOf: (e) => controller.rowColour(e.id),
                  alt: widget.alt,
                  rows: rows,
                  folded: {
                    for (var e in rows)
                      if (_isFolded(e)) e.id
                  },
                  tracksOf: _tracks,
                  laneOf: _laneOf,
                  rowHeight: _rowHeight,
                  times: motionTimesOf(controller.document),
                  sceneEnd: controller.document.frames /
                      math.max(1, controller.document.frameRate),
                  x: (s) => _x(s, width),
                  picked: {
                    if (controller.pickedPlacement case var p?) p,
                    for (var (_, p) in controller.motionPicks) p,
                  },
                  colors: colors,
                  textScaler: MediaQuery.textScalerOf(context),
                ),
              ),
            ),
          ),
        ));
  }
}

/// _RowSlots are an element's slots beside its rows, a cue each, as on its
/// mixer strip: its triangle launches it (an empty one stops the element's
/// clips); its name, clicked, opens it in the Animation panel; dragged, it
/// goes onto the timeline or into another slot.
class _RowSlots extends StatelessWidget {
  final CanvasController controller;
  final CanvasElement element;
  const _RowSlots({required this.controller, required this.element});

  @override
  Widget build(BuildContext context) {
    var c = controller;
    var colors = ThemeNotifier.of(context).colors;
    var m = element.base.motion;
    Widget cell(int i) {
      var clip = m.slot(i);
      var state = c.motionSlotState(element.id, i);
      var lit = state == MotionSlotState.playing ||
          state == MotionSlotState.stopping ||
          state == MotionSlotState.queued;
      // The launch: pressed, it plays (an empty one stops the row's).
      var launch = Listener(
        key: ValueKey("rowSlot-${element.id}-$i"),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => c.pressMotionSlot(element.id, i),
        onPointerUp: (_) {
          if (clip != null) c.releaseMotionClip(element.id, clip.id);
        },
        child: clip == null
            ? Icon(Icons.stop, size: 9, color: colors.onSurfaceVariant)
            : SizedBox.expand(
                child: Icon(Icons.play_arrow,
                    size: 10, color: lit ? slotPlayingInk : slotInk)),
      );
      // One design everywhere (slot_face.dart): cut-cornered, teal-edged.
      Widget box;
      if (clip == null) {
        box = Stack(children: [
          Positioned.fill(
              child: SlotFace(side: SlotSide.motion, empty: launch)),
          // Empty: double-clicked, a new clip in it, opened, as in the mixer.
          Positioned(
            left: 20,
            top: 0,
            right: 0,
            bottom: 0,
            child: GestureDetector(
              key: ValueKey("rowSlotNew-${element.id}-$i"),
              behavior: HitTestBehavior.opaque,
              // Double-clicked: a new clip in it, picked.
              onDoubleTap: () {
                var id = c.newClip(element.id,
                    kind: element is CameraElement
                        ? MotionKind.camera
                        : MotionKind.action,
                    slot: i);
                c.pickMotion(element.id, id);
              },
            ),
          ),
        ]);
      } else {
        var picked = c.pickedMotion != null && c.pickedMotion == clip.id;
        box = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
              border: picked ? Border.all(color: colors.onSurface) : null),
          child: SlotFace(
            side: SlotSide.motion,
            colour: c.rowColour(element.id),
            playing: lit,
            seed: clip.id,
            go: launch,
            // Clicked, it has the keyboard: Delete empties the slot, not
            // the canvas's selection (the element and its channel).
            label: SlotFocus(
              key: ValueKey("rowSlotKeys-${element.id}-$i"),
              onDelete: () {
                c.beginInteraction();
                c.clearMotionSlot(element.id, i);
                c.endInteraction();
              },
              builder: (focus) => GestureDetector(
                key: ValueKey("rowSlotName-${element.id}-$i"),
                behavior: HitTestBehavior.opaque,
                // A click picks it; a double-click opens it in the Chain.
                onTap: () {
                  c.pickMotion(element.id, clip.id);
                  if (c.effectsOpen) c.animationOpen = true;
                  focus.requestFocus();
                },
                onDoubleTap: () {
                  c.pickMotion(element.id, clip.id);
                  c.animationOpen = true;
                },
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(clip.name.isEmpty ? "Clip" : clip.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
          ),
        );
      }
      if (clip == null) return box;
      return Draggable<Object>(
        data: MotionSlotDrag(element.id, i, clip.id),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: Material(
          color: motionKindColours[clip.kind],
          borderRadius: BorderRadius.circular(3),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(clip.name,
                style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0E0F12))),
          ),
        ),
        child: box,
      );
    }

    return SlotsWindow(controller: c, cell: cell);
  }
}

class _LanesPainter extends CustomPainter {
  final List<CanvasElement> rows;
  final Set<String> folded;

  /// colourOf is each row's colour: its clips are drawn in it.
  final Color Function(CanvasElement) colourOf;

  /// laneOf is one lane of a row: see _MotionLanesState._laneOf.
  final double Function(CanvasElement) laneOf;

  /// tracksOf are a row's lanes unfolded: see motionTracksOf.
  final List<MotionTrack> Function(CanvasElement) tracksOf;
  final double Function(CanvasElement) rowHeight;
  final MotionTimes times;
  final double Function(double seconds) x;

  /// sceneEnd is where the scene stops, in seconds: an arrival still going
  /// then never settles, and the part past it is shaded (see _unsettled).
  final double sceneEnd;

  /// picked are the placements picked, outlined.
  final Set<String> picked;
  final ColorScheme colors;
  final TextScaler textScaler;
  final bool alt;

  _LanesPainter({
    this.alt = false,
    required this.colourOf,
    required this.rows,
    required this.folded,
    required this.laneOf,
    required this.tracksOf,
    required this.rowHeight,
    required this.times,
    required this.sceneEnd,
    required this.x,
    required this.picked,
    required this.colors,
    required this.textScaler,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // A clip starting before the frames shown, zoomed in, is drawn from
    // where it starts: kept to the lanes, not over the strips beside them.
    canvas.clipRect(Offset.zero & size);
    // Every other row tinted, a faint line every second, as sound lanes are.
    if (alt) {
      canvas.drawRect(Offset.zero & size,
          Paint()..color = colors.onSurface.withValues(alpha: 0.025));
    }
    var x0 = x(0), step = x(1) - x0;
    if (step > 8) {
      var grid = Paint()
        ..color = colors.outlineVariant.withValues(alpha: 0.35)
        ..strokeWidth = 1;
      for (var s = math.max(0, (-x0 / step).ceil());; s++) {
        var gx = x0 + s * step;
        if (gx > size.width) break;
        canvas.drawLine(Offset(gx, 0), Offset(gx, size.height), grid);
      }
    }
    var y = 0.0;
    var line = Paint()..color = colors.outlineVariant.withValues(alpha: 0.5);
    for (var e in rows) {
      var h = rowHeight(e);
      var isFolded = folded.contains(e.id);
      var lane = laneOf(e);
      var tracks = isFolded ? const <MotionTrack>[] : tracksOf(e);
      canvas.drawLine(
          Offset(0, y + h - 0.5), Offset(size.width, y + h - 0.5), line);
      // The lanes' own lines, faint; the sound's lane tinted.
      for (var (i, t) in tracks.indexed) {
        var top = y + 2 + i * lane;
        if (t.layer == soundLayer) {
          canvas.drawRect(Rect.fromLTWH(0, top, size.width, lane),
              Paint()..color = const Color(0x143F9F6B));
        } else if (i > 0) {
          canvas.drawLine(Offset(0, top), Offset(size.width, top),
              Paint()..color = colors.outlineVariant.withValues(alpha: 0.2));
        }
      }
      var m = e.base.motion;
      var stacks = clipStacks(m.placed, times, together: isFolded);
      // Folded, a stack over the next: drawn from the first up.
      var order = isFolded
          ? ([...m.placed]..sort((a, b) {
              var byStack = (stacks[a.id] ?? 0) - (stacks[b.id] ?? 0);
              return byStack != 0 ? byStack : a.layer - b.layer;
            }))
          : m.placed;
      // Where it starts to leave, which an arrival should have settled by.
      var leaves = [
        for (var p in m.placed)
          if (m.clip(p.clip)?.kind == MotionKind.leave)
            if (times.span(p.id) case var s?) s.start
      ].fold<double?>(null, (a, b) => a == null ? b : math.min(a, b));
      for (var p in order) {
        var c = m.clip(p.clip);
        var s = times.span(p.id);
        if (c == null || s == null) continue;
        var rect = motionClipRect(p,
            folded: isFolded,
            tracks: tracks,
            stacks: stacks,
            lane: lane,
            y: y,
            rowHeight: h,
            left: x(s.start),
            right: x(s.end));
        if (rect == null || rect.right < 0 || rect.left > size.width) continue;
        _clip(canvas, rect, c, p, s, colourOf(e));
        if (c.kind == MotionKind.arrive) {
          _unsettled(canvas, rect, s, math.min(sceneEnd, leaves ?? sceneEnd),
              size.width);
        }
      }
      if (e is CodeElement) {
        _code(canvas, e, y, h, lane, tracks.length, isFolded, size.width);
      }
      // An element reused: where each copy's clips start, as short amber
      // ticks along the top of its row from its first clip, only with a
      // clip on the timeline for them to start.
      if (m.instances case var set? when set.count > 1) {
        var from = [
          for (var p in m.placed)
            if (times.span(p.id) case var s?) s.start
        ].fold<double?>(null, (a, b) => a == null ? b : math.min(a, b));
        var starts = [for (var i = 0; i < set.count; i++) set.startOf(i)];
        if (from != null && starts.any((t) => t > 0)) {
          var tick = Paint()
            ..color = colors.primary.withValues(alpha: 0.8)
            ..strokeWidth = 1;
          for (var t in starts) {
            var tx = x(from + t);
            if (tx < 0 || tx > size.width) continue;
            canvas.drawLine(Offset(tx, y), Offset(tx, y + 5), tick);
          }
        }
      }
      y += h;
    }
  }

  /// _code draws Code panel [e]'s lesson: a bar from its typing's start to
  /// its last lit lines' end, the typing's part filled, a line where it
  /// ends and a mark where each lit step starts.
  void _code(Canvas canvas, CodeElement e, double y, double h, double lane,
      int tracks, bool isFolded, double width) {
    var span = lessonSpan(e);
    if (span == null) return;
    var rect = codeLessonRect(e,
        y: y,
        rowHeight: h,
        lane: lane,
        tracks: tracks,
        folded: isFolded,
        left: x(span.$1),
        right: math.max(x(span.$2), x(span.$1) + 4));
    if (rect.right < 0 || rect.left > width) return;
    var shape = cutCornersPath(rect, 4);
    canvas.drawPath(
        shape,
        Paint()
          ..color =
              Color.lerp(codeLessonColour, const Color(0xFF0E2A24), 0.35)!);
    canvas.save();
    canvas.clipPath(shape);
    var typedTo = e.typing.on ? codePlan(e).end : span.$1;
    if (typedTo > span.$1) {
      canvas.drawRect(
          Rect.fromLTRB(rect.left, rect.top, x(typedTo), rect.bottom),
          Paint()..color = codeLessonColour);
      canvas.drawRect(Rect.fromLTWH(x(typedTo) - 1, rect.top, 2, rect.height),
          Paint()..color = const Color(0xCCFFFFFF));
    }
    canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, 3, rect.height),
        Paint()..color = const Color(0xFF7FD3FF));
    for (var step in e.steps) {
      var sx = x(step.at);
      canvas.drawRect(
          Rect.fromLTRB(sx, rect.bottom - 4,
              math.max(sx + 2, x(step.at + step.length)), rect.bottom - 1),
          Paint()..color = codeMark);
    }
    var lit = e.steps.length;
    var tp = labelPainter(
        [
          if (e.typing.on) "Typing",
          if (lit > 0) "$lit lit",
        ].join(" · "),
        size: textScaler.scale(10.5),
        colour: slotInk,
        weight: FontWeight.w600,
        maxLines: 1);
    tp.paint(canvas, Offset(rect.left + 6, rect.center.dy - tp.height / 2 - 1));
    canvas.restore();
  }

  /// _unsettled shades the part of an arrival still going at [by] (the
  /// scene's end, or its leave starting): its bar the length it really is,
  /// what is never seen finished marked so, and a red edge where it is cut.
  void _unsettled(
      Canvas canvas, Rect rect, ClipSpan s, double by, double width) {
    if (s.end <= by + 1e-6) return;
    var cut = x(by).clamp(rect.left, rect.right).toDouble();
    if (rect.right - cut < 1) return;
    // From a little before the cut, so the mark shows where the timeline
    // stops at the scene's end and what runs past it is off the edge.
    var from = math.max(rect.left, math.min(cut, width) - 10);
    var past = Rect.fromLTRB(from, rect.top, rect.right, rect.bottom);
    canvas.save();
    canvas.clipPath(cutCornersPath(rect, 4));
    canvas.drawRect(Rect.fromLTRB(cut, rect.top, rect.right, rect.bottom),
        Paint()..color = const Color(0x8C000000));
    // Hatched, so it reads as cut off rather than a darker clip.
    var hatch = Paint()
      ..color = const Color(0x73000000)
      ..strokeWidth = 1.5;
    for (var hx = past.left - past.height; hx < past.right; hx += 5) {
      canvas.drawLine(
          Offset(hx, past.bottom), Offset(hx + past.height, past.top), hatch);
    }
    var edge = math.min(cut, width) - 1;
    canvas.drawRect(Rect.fromLTWH(edge - 1, rect.top, 2, rect.height),
        Paint()..color = const Color(0xFFFF5F52));
    canvas.restore();
  }

  void _clip(Canvas canvas, Rect rect, MotionClip c, ClipPlacement p,
      ClipSpan s, Color row) {
    // As its slot is: corners cut, a teal edge, its curve drawn faint in it.
    var colour = Color.lerp(row, const Color(0xFF0E2A24), 0.22)!;
    var shape = cutCornersPath(rect, 4);
    canvas.drawPath(shape, Paint()..color = colour);
    canvas.save();
    canvas.clipPath(shape);
    paintSlotArt(canvas, rect, SlotSide.motion, p.id, opacity: 0.5);
    canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, 3, rect.height),
        Paint()..color = motionColour);
    // A loop's repeats, where they are far enough apart to see.
    if (c.loop && c.span > 0 && x(s.start + c.span) - x(s.start) >= 3) {
      var tick = Paint()..color = const Color(0x73FFFFFF);
      for (var t = s.start + c.span; t < s.end - 0.01; t += c.span) {
        canvas.drawLine(
            Offset(x(t), rect.top + 3), Offset(x(t), rect.bottom - 3), tick);
      }
    }
    var name = c.name.isEmpty ? c.kind.label : c.name;
    var pace = !c.loop && !c.isSound && (s.speed - c.speed).abs() > 0.02
        ? "  ${s.speed.toStringAsFixed(2)}×"
        : "";
    // Shared and kept (labelPainter), at the reader's text size: drawn
    // afresh for every clip on every paint, it was most of the lanes' time.
    var tp = labelPainter("$name$pace",
        size: textScaler.scale(10.5),
        colour: slotInk,
        weight: FontWeight.w600,
        maxLines: 1);
    var left = rect.left + (p.startPin != null ? 12 : 6);
    tp.paint(canvas, Offset(left, rect.center.dy - tp.height / 2));
    canvas.restore();
    if (p.link.isNotEmpty && rect.width >= 30) {
      paintLinkMark(canvas, Offset(rect.right - 14, rect.top + 2), slotInk);
    }
    if (picked.contains(p.id)) {
      canvas.drawPath(
          cutCornersPath(rect.inflate(1.5), 5),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = colors.onSurface);
    }
    var dot = Paint()..color = slotInk;
    if (p.startPin != null) {
      canvas.drawCircle(Offset(rect.left + 5, rect.top + 5), 3, dot);
    }
    if (p.endPin != null) {
      canvas.drawCircle(Offset(rect.right - 5, rect.top + 5), 3, dot);
    }
  }

  @override
  bool shouldRepaint(_LanesPainter old) => true;
}

/// codeLessonRect is where Code panel [e]'s lesson is drawn on its row,
/// [y] down and [rowHeight] tall, from [left] to [right]: the whole row,
/// or its last (empty) lane where it has motion clips too.
Rect codeLessonRect(CodeElement e,
    {required double y,
    required double rowHeight,
    required double lane,
    required int tracks,
    required bool folded,
    required double left,
    required double right}) {
  if (folded || e.base.motion.placed.isEmpty || tracks < 2) {
    return Rect.fromLTRB(left, y + 3, right, y + rowHeight - 3);
  }
  var top = y + 2 + (tracks - 1) * lane;
  return Rect.fromLTRB(left, top + 1, right, top + lane - 1);
}

/// codeLessonColour is a Code panel lesson's bar.
const codeLessonColour = Color(0xFF2F8FBF);

/// sharedStep is how much lower each stack's clips are drawn than the one
/// before's, laid over each other in a folded row [rowHeight] tall.
double sharedStep(int lanes, double rowHeight) =>
    math.max(2.0, (rowHeight - 4 - 10) / math.max(1, lanes));
