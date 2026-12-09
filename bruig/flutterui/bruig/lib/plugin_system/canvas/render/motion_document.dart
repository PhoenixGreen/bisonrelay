import 'package:bruig/plugin_system/canvas/model/code_timing.dart';
import 'package:bruig/plugin_system/canvas/model/elements/code_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/code_run_element.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/render/model3d/model_scene.dart'
    show ModelPlay;
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/render/camera_aim.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/camera_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/counter_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layout_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stage_element.dart';
import 'package:bruig/plugin_system/canvas/model/audio_tools.dart'
    show channelLevelAt;
import 'package:bruig/plugin_system/canvas/model/instances.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/cubic_segment.dart';
import 'package:bruig/plugin_system/canvas/model/modulation.dart';
import 'package:bruig/plugin_system/canvas/model/motion_devices.dart';
import 'package:bruig/plugin_system/canvas/model/design_device.dart';
import 'package:bruig/plugin_system/canvas/model/own_motion.dart'
    show ownEnd, ownSpan;
import 'package:bruig/plugin_system/canvas/render/motion_pose.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_animation.dart'
    show ChartEase;
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/emphasis.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart'
    show travelPathOf, wholeLoopOf;

// motion_document.dart joins clips to a document: where every placed clip
// in the scene plays, worked out once per scene, and an element's pose with
// its clips' moves on top of its keyframe track. See motion.dart and
// motion_pose.dart.

/// _times keeps each scene's resolved placements, by its list of
/// elements, with what else they were worked out from: the scene's length,
/// rate, markers and cues (and where the scene starts on the run, which the
/// cues count from), and the master's elements.
final Expando<(int, int, Object, Object?, Object, int, MotionTimes)> _times =
    Expando("motionTimes");

/// cueMarkerKey is the marker a clip pinned to cue [id] names: a word's
/// cue (canvas_cues.dart) is a marker any clip's start or end can hold to,
/// so an exit or an emphasis can sit on its own word.
String cueMarkerKey(String id) => "cue:$id";

/// cuesInScene are the run's cues inside [doc]'s open scene, each with its
/// frame on the scene's clock, in order.
List<(TimelineCue, int)> cuesInScene(CanvasDocument doc) {
  var start = doc.editingMaster ? 0 : doc.startOfScene(doc.at);
  var out = [
    for (var c in doc.cues)
      if (c.frame - start >= 0 && c.frame - start <= doc.frames)
        (c, c.frame - start),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return out;
}

/// _cueMarkers are [cues] as markers, in seconds on a clock that starts
/// [start] frames into the run.
Map<String, double> _cueMarkers(List<TimelineCue> cues, int start, int rate) =>
    {for (var c in cues) cueMarkerKey(c.id): (c.frame - start) / rate};

/// motionTimesOf is where every placed clip among [doc]'s elements plays,
/// and the master's, which play under the scene.
MotionTimes motionTimesOf(CanvasDocument doc) {
  var elements = doc.elements;
  var master = doc.editingMaster ? null : doc.masterScene?.elements;
  // The run's cues on this scene's clock: the master edited is the run's.
  var start = doc.editingMaster ? 0 : doc.startOfScene(doc.at);
  if (_times[elements]
      case (var f, var r, var a, var m, var cues, var s, var known)
      when f == doc.frames &&
          r == doc.frameRate &&
          identical(a, doc.actions) &&
          identical(m, master) &&
          identical(cues, doc.cues) &&
          s == start) {
    return known;
  }
  var rate = math.max(1, doc.frameRate);
  var times = MotionTimes(
    sceneEnd: doc.frames / rate,
    markers: {
      ..._cueMarkers(doc.cues, start, rate),
      for (var a in doc.actions) markerKey(a): a.frame / rate,
    },
    placements: {
      for (var e in [...?master, ...elements])
        for (var p in e.base.motion.placed)
          if (e.base.motion.clip(p.clip) case var c?) p.id: (p, c),
    },
  );
  _times[elements] =
      (doc.frames, doc.frameRate, doc.actions, master, doc.cues, start, times);
  return times;
}

/// masterTimesOf is where the master's own clips play under a run of
/// scenes: on the run's clock (its length the end, its markers the master's
/// own), as paintCanvasDocument draws it, not the scene's. Null where the
/// master is not on that clock: no scenes, a book, or the master edited.
MotionTimes? masterTimesOf(CanvasDocument doc) {
  var master = doc.masterScene;
  if (master == null || doc.editingMaster || !doc.hasScenes || doc.isPages) {
    return null;
  }
  var elements = master.elements;
  if (_masterTimes[elements] case (var f, var r, var a, var cues, var known)
      when f == doc.sequenceFrames &&
          r == doc.frameRate &&
          identical(a, master.actions) &&
          identical(cues, doc.cues)) {
    return known;
  }
  var rate = math.max(1, doc.frameRate);
  var times = MotionTimes(
    sceneEnd: doc.sequenceFrames / rate,
    markers: {
      ..._cueMarkers(doc.cues, 0, rate),
      for (var a in master.actions) markerKey(a): a.frame / rate,
    },
    placements: {
      for (var e in elements)
        for (var p in e.base.motion.placed)
          if (e.base.motion.clip(p.clip) case var c?) p.id: (p, c),
    },
  );
  _masterTimes[elements] =
      (doc.sequenceFrames, doc.frameRate, master.actions, doc.cues, times);
  _onMaster[elements] = {for (var e in elements) e.id};
  return times;
}

final Expando<(int, int, Object, Object, MotionTimes)> _masterTimes =
    Expando("masterTimes");
final Expando<Set<String>> _onMaster = Expando("onMaster");

/// _timesFor is where [e]'s clips play: the master's own clock for one on
/// the master under a run of scenes, else the scene's.
MotionTimes _timesFor(CanvasDocument doc, CanvasElement e) {
  if (masterTimesOf(doc) case var m?) {
    if (_onMaster[doc.masterScene!.elements]?.contains(e.id) ?? false) {
      return m;
    }
  }
  return motionTimesOf(doc);
}

/// placedPlaying is whether a placement of clip [clipId] on [e]'s timeline
/// is playing on [frame] (the playhead inside its span, its pins followed),
/// so its slot lights as a launched one does.
bool placedPlaying(
    CanvasDocument doc, CanvasElement e, String clipId, int frame) {
  var placed = [
    for (var p in e.base.motion.placed)
      if (p.clip == clipId) p,
  ];
  if (placed.isEmpty) return false;
  var times = _timesFor(doc, e);
  var t = frame / math.max(1, doc.frameRate);
  for (var p in placed) {
    if (times.span(p.id) case var s? when t >= s.start && t < s.end) {
      return true;
    }
  }
  return false;
}

/// settledFrameOf is the frame [doc] opens on: everything arrived.
int settledFrameOf(CanvasDocument doc) {
  var last = 0;
  var times = motionTimesOf(doc);
  var rate = math.max(1, doc.frameRate);
  for (var e in doc.elements) {
    // A Code panel has arrived once typed in, and its Run panel once it has
    // run: a page or a book shows the code whole, and what it made.
    if (e is CodeElement && e.typing.on) {
      last = math.max(last, (codePlan(e).end * rate).ceil());
    }
    if (e is CodeRunElement) {
      var code = doc.elementById(e.code);
      if (runAt(e, code is CodeElement ? code : null) case var at?) {
        last = math.max(last, (at * rate).ceil());
      }
    }
    var m = e.base.motion;
    for (var p in m.placed) {
      var c = m.clip(p.clip);
      if (c == null || !(c.kind == MotionKind.arrive || revealsIn(c))) continue;
      if (times.span(p.id) case var s?) {
        last = math.max(last, (s.end * rate).ceil());
      }
    }
  }
  return last.clamp(0, math.max(0, doc.frames - 1)).toInt();
}

Rect boxOf(CanvasElement e) => Rect.fromLTWH(e.x, e.y, e.width, e.height);

/// motionSceneOf is what places are worked out against in [doc]: its page,
/// its elements' boxes, and, for "on", where each is drawn on [frame],
/// including what it plays from its slots in [live].
MotionScene motionSceneOf(CanvasDocument doc, int frame,
        {int depth = 0, LiveMotion? live}) =>
    MotionScene(
      page: doc.size.size,
      boundsOf: (id) => switch (doc.elementById(id)) {
        var o? => boxOf(o),
        null => null,
      },
      // Where another element is drawn now; one level deep, so two that
      // follow each other do not go round for ever.
      drawnAt: depth > 0
          ? null
          : (id) {
              var o = doc.elementById(id);
              if (o == null) return null;
              var p = motionPoseIn(doc, o, frame,
                  depth: depth + 1,
                  live: live?.of(o.id),
                  clock: live?.clock ?? 0,
                  all: live);
              var k = o.track?.at(frame) ?? Keyframe.rest;
              return boxOf(o).center + Offset(k.dx + p.dx, k.dy + p.dy);
            },
    );

/// motionPoseIn is what [e]'s placed clips make of it on [frame] of [doc];
/// [live] is what it plays from its slots, [all] what everything does.
MotionPose motionPoseIn(CanvasDocument doc, CanvasElement e, int frame,
    {MotionLive? live, double clock = 0, int depth = 0, LiveMotion? all}) {
  var motion = e.base.motion;
  if (motion.isEmpty) return MotionPose.rest;
  var rate = math.max(1, doc.frameRate);
  return motionPose(motion, frame / rate, boxOf(e), _timesFor(doc, e),
      motionSceneOf(doc, frame, depth: depth, live: all),
      live: live,
      clock: clock,
      replaces: motion.clips.any((c) => c.kind == MotionKind.camera));
}

/// LiveMotion is what each element plays from its slots now, on [clock]
/// (motion_player.dart). An export plays nothing, drawn from the timeline.
abstract class LiveMotion {
  double get clock;

  /// running is how long the game has been going, in seconds, or null
  /// outside a game. What moves for ever (a Wiggle, a Follow path's laps,
  /// an LFO) goes by it in a game rather than by the timeline's frame: a
  /// level plays on through a stop on its timeline and past its end.
  double? get running;

  /// pointer is where the pointer is over the page, for a Look at that
  /// faces it; null off the page, or in an export.
  Offset? get pointer;

  /// of is what [element] plays from its slots, or null if on its timeline.
  MotionLive? of(String element);
}

/// MotionPreview is what plays live, with one element's motion chain as it
/// stands at one join (its first [upto] pose devices), for the Chain's
/// "Preview from here". An export has none, and draws every chain whole.
class MotionPreview implements LiveMotion {
  final LiveMotion? playing;
  final String element;
  final int upto;
  final Offset? pointerAt;
  const MotionPreview(this.playing, this.element, this.upto, {this.pointerAt});

  @override
  double get clock => playing?.clock ?? 0;

  @override
  double? get running => playing?.running;

  @override
  Offset? get pointer => playing?.pointer ?? pointerAt;

  @override
  MotionLive? of(String element) => playing?.of(element);
}

/// liveShifted is [live] seen [seconds] later (earlier, negative): the same
/// plays, its clock moved. For asking where something live was a moment ago.
LiveMotion liveShifted(LiveMotion live, double seconds) =>
    _ShiftedLive(live, seconds);

/// liveForCopy is [live] as a copy of a reused element sees it, so launched
/// copies do not move as one: each clip later by [start] and at [speed],
/// holding its first moment until then. A one-shot ends for the copy only
/// once its own share has; its clips are read from [motion].
LiveMotion liveForCopy(
        LiveMotion live, double start, double speed, ElementMotion motion) =>
    start == 0 && speed == 1 ? live : _CopyLive(live, start, speed, motion);

class _CopyLive implements LiveMotion {
  final LiveMotion live;
  final double start, speed;
  final ElementMotion motion;
  _CopyLive(this.live, this.start, this.speed, this.motion);

  @override
  double get clock => live.clock;

  /// A copy's own time, later by its start and at its speed, as the
  /// Instances device times it on the timeline.
  @override
  double? get running => switch (live.running) {
        var r? => math.max(0.0, r - start) * speed,
        null => null,
      };

  @override
  Offset? get pointer => live.pointer;

  @override
  MotionLive? of(String element) {
    var m = live.of(element);
    if (m == null) return null;
    var now = live.clock;
    LivePlay? copied(LivePlay? p) {
      if (p == null) return null;
      var played = math.max(0.0, now - p.start - start) * speed;
      var clip = motion.clip(p.clip);
      // Ended for the element; for a later copy, once through its own way.
      var ended = p.ended &&
          (clip == null ||
              clip.loop ||
              played * clip.speed >= clip.length - 1e-6);
      return LivePlay(p.clip, now - played, ended: ended);
    }

    return MotionLive(
        plays: [for (var p in m.plays) copied(p)], carry: m.carry);
  }
}

/// _CopyPlays is [live] as one copy of element [id] sees it: what the copy
/// plays of its own, by [key] in [raw], laid over the element's layer by
/// layer; an empty layer of the copy's is the element's.
class _CopyPlays implements LiveMotion {
  final LiveMotion live, raw;
  final String id, key;
  _CopyPlays(this.live, this.raw, this.id, this.key);

  @override
  double get clock => live.clock;

  @override
  double? get running => live.running;

  @override
  Offset? get pointer => live.pointer;

  @override
  MotionLive? of(String element) {
    var base = live.of(element);
    if (element != id) return base;
    var own = raw.of(key);
    if (own == null) return base;
    if (base == null) return own;
    var n = math.max(own.plays.length, base.plays.length);
    return MotionLive(plays: [
      for (var i = 0; i < n; i++) own.play(i) ?? base.play(i),
    ], carry: [
      for (var i = 0; i < n; i++)
        own.play(i) != null ? own.left(i) : base.left(i),
    ]);
  }
}

class _ShiftedLive implements LiveMotion {
  final LiveMotion live;
  final double by;
  _ShiftedLive(this.live, this.by);

  @override
  double get clock => live.clock + by;

  @override
  double? get running => switch (live.running) {
        var r? => r + by,
        null => null,
      };

  @override
  Offset? get pointer => live.pointer;

  @override
  MotionLive? of(String element) => live.of(element);
}

/// poseWithMotion is [e]'s pose on [frame]: its track's, if kept, with its
/// clips' moves on top (from its slots where [live] has it off its
/// timeline), then its pose devices', each asking those to its left
/// (motion_devices.dart); with [upto], only that many. Without [doc] (a lone
/// element), its track alone. [instance] is which copy of a reused element
/// (instances.dart), null for the element; [frameRate] a lone element's.
Keyframe poseWithMotion(CanvasElement e, int frame, CanvasDocument? doc,
    {LiveMotion? live, int? upto, int? instance, int? frameRate}) {
  if (doc == null) {
    return _withLoop(e, frame, frameRate ?? defaultFrameRate, 1 << 30,
        e.track?.at(frame) ?? Keyframe.rest, instance);
  }
  if (live case MotionPreview p when upto == null && p.element == e.id) {
    upto = p.upto;
  }
  var devices = e.base.motion.poseDevices;
  if (upto != null && upto < devices.length) {
    devices = devices.sublist(0, upto.clamp(0, devices.length));
  }
  var pose = devices.isEmpty
      ? _clipPose(e, frame, doc, live)
      : _pulled(e, frame, doc, live, devices, devices.length - 1, instance);
  pose = _withLoop(
      e, frame, math.max(1, doc.frameRate), doc.frames - 1, pose, instance,
      times: e.base.motion.placed.isEmpty ? null : motionTimesOf(doc));
  // Its Design's move, turn, size and fade (design_device.dart).
  if (upto == null || upto >= e.base.motion.poseDevices.length) {
    for (var d in e.base.motion.designs) {
      pose = designPose(
          pose,
          motionModulated(d, e.base.motion.devices, _seconds(frame, doc, live),
              doc: doc, spans: phaseSpansOf(e, doc)));
    }
  }
  // Drawn at its Drawing's size, a copy's own where it has one.
  var m = e.base.motion;
  var size = m.drawSize;
  if (m.instances case var set?
      when instance != null && instance >= 0 && instance < set.count) {
    size = set.items[instance].own["drawSize"] ?? size;
  }
  return size == 1 ? pose : pose.copyWith(scale: pose.scale * size);
}

/// stampsCopies is whether [e]'s copies can be drawn once and stamped at each
/// place (InstanceSet.uniform): alike in their own values, with nothing working
/// each one out from where or who it is (a Wiggle each its own, a Look at, a
/// Follow path, a Spring after another element, a key at a place, a copy
/// playing a clip of its own). Stamped, those would all move as one.
bool stampsCopies(CanvasElement e, LiveMotion? live) {
  var m = e.base.motion;
  var set = m.instances;
  if (set == null || !set.uniform) return false;
  for (var d in m.devices) {
    if (!d.on) continue;
    switch (d.kind) {
      case MotionDeviceKind.wiggle when d.value("seed").round() == 1:
      case MotionDeviceKind.lookAt:
      case MotionDeviceKind.followPath:
      case MotionDeviceKind.link:
      case MotionDeviceKind.spring when d.value("follows").round() == 1:
        return false;
      default:
    }
  }
  for (var c in m.clips) {
    for (var keys in c.keys.values) {
      if (keys.any((k) => k.value is MotionPlace)) return false;
    }
  }
  if (live != null) {
    for (var item in set.items) {
      if (live.of(instanceKey(e.id, item.id)) != null) return false;
    }
  }
  return true;
}

/// _seconds is the time on [frame] for what moves for ever: in a game, the
/// game's time (LiveMotion.running); otherwise the timeline's.
double _seconds(int frame, CanvasDocument doc, LiveMotion? live) =>
    live?.running ?? frame / math.max(1, doc.frameRate);

/// phaseSpansOf is when [e]'s arrival, leaving and loop play, in seconds,
/// timing its devices' phase keys. The loop runs from the arrival's end to
/// the leaving's start (or as its loop says), a cycle or two seconds long.
/// None where no device has phase keys or plays in a clip.
PhaseSpans phaseSpansOf(CanvasElement e, CanvasDocument? doc) {
  var m = e.base.motion;
  if (!m.devices.any((d) =>
      d.phaseKeys.isNotEmpty || d.plays.any((p) => p != MotionPhase.free))) {
    return PhaseSpans.none;
  }
  return elementPhaseSpans(e, doc);
}

/// elementPhaseSpans is when [e]'s arrival, leaving and loop play, whether
/// or not anything is keyed in them: what the Chain's Keys strip shows.
PhaseSpans elementPhaseSpans(CanvasElement e, CanvasDocument? doc) {
  var rate = math.max(1, doc?.frameRate ?? defaultFrameRate);
  var last = doc == null ? null : doc.frames - 1;
  var key = (rate, last);
  if (_spansKept[e] case (var k, var spans) when k == key) return spans;
  (double, double)? secs((int, int)? span) => switch (span) {
        (var from, var length) => (from / rate, (from + length) / rate),
        null => null,
      };
  var arrive = secs(ownSpan(e, MotionKind.arrive, rate));
  var leave = secs(ownSpan(e, MotionKind.leave, rate));
  var end = last == null ? double.infinity : (last + 1) / rate;
  var loop = wholeLoopOf(e);
  var cycle = 2.0;
  (double, double) loopSpan = (arrive?.$2 ?? 0, leave?.$1 ?? end);
  if (loop != null && loop.on) {
    cycle = math.max(1, loop.cycle) / rate;
    if (loop.from != null || loop.to != null) {
      var (a, b) = loop.span(arrived: ownEnd(e, rate), last: last ?? (1 << 30));
      loopSpan = (a / rate, (b + 1) / rate);
    }
  }
  var spans = PhaseSpans(
      arrive: arrive,
      leave: leave,
      loop: loopSpan.$2 > loopSpan.$1 ? loopSpan : null,
      cycle: cycle);
  _spansKept[e] = (key, spans);
  return spans;
}

final Expando<((int, int?), PhaseSpans)> _spansKept = Expando("phaseSpans");

/// designedNow is [e] with its own settings as its Design devices have
/// them on [frame] (see designed): itself where they change nothing.
CanvasElement designedNow(CanvasElement e, int frame, CanvasDocument? doc,
    {LiveMotion? live, int frameRate = defaultFrameRate}) {
  var designs = e.base.motion.designs;
  if (designs.isEmpty) return e;
  var t =
      doc == null ? frame / math.max(1, frameRate) : _seconds(frame, doc, live);
  var spans = phaseSpansOf(e, doc);
  var out = e;
  for (var d in designs) {
    out = designed(out, d, t, spans: spans);
  }
  return out;
}

/// movesAtAll is whether anything moves [e] beyond its keyframes: its
/// motion (see ElementMotion.moves), or a loop that moves it.
bool movesAtAll(CanvasElement e) {
  if (e.base.motion.moves) return true;
  var loop = wholeLoopOf(e);
  return loop != null && loop.on && loop.preset.moves;
}

/// _withLoop is [pose] with [e]'s moving loop on it (see ElementLoop): its
/// move and fade the pose's own, so what follows the element (a Look at, a
/// Spring, its trail, its stage box, a copy) sees them; its turn and size
/// about the loop's pivot as channels the renderer turns it by. The loop is
/// not put on again as it is drawn. A copy's loop starts as late as it does.
Keyframe _withLoop(CanvasElement e, int frame, int rate, int last,
    Keyframe pose, int? instance,
    {MotionTimes? times}) {
  var loop = wholeLoopOf(e);
  var looping = loop != null && loop.on && loop.preset.moves;
  if (!looping && e.base.motion.placed.isEmpty) return pose;
  var at = frame;
  if (e.base.motion.instances case var set?
      when instance != null && instance >= 0 && instance < set.count) {
    at -= (set.startOf(instance) * rate).round();
  }
  var swing = looping
      ? loop.poseAt(at, arrived: arrivalEnd(e, rate), last: last)
      : null;
  // Its emphases' moves on top: a pulse on a word, over a float.
  if (emphasisPoseAt(e, at, rate, times: times) case var stress?) {
    swing = joinPoses(swing, stress);
  }
  if (swing == null) return pose;
  var box = boxOf(e);
  return pose.copyWith(
    dx: pose.dx + swing.dx * box.width,
    dy: pose.dy + swing.dy * box.height,
    opacity: pose.opacity * swing.opacity,
    values: {
      ...pose.values,
      KeyframeChannel.loopTurn: swing.turn,
      KeyframeChannel.loopSx: swing.sx,
      KeyframeChannel.loopSy: swing.sy,
      KeyframeChannel.loopPivotX: swing.pivot.dx,
      KeyframeChannel.loopPivotY: swing.pivot.dy,
    },
  );
}

/// withOwnValues is [d] as copy [instance] of [set] has it: each knob it has
/// its own value for (see deviceOwnKey) set to that.
MotionDevice withOwnValues(MotionDevice d, InstanceSet? set, int? instance) {
  if (set == null || instance == null || instance < 0) return d;
  if (instance >= set.count) return d;
  var own = set.items[instance].own;
  if (own.isEmpty) return d;
  var out = d;
  for (var p in d.kind.params) {
    if (own[deviceOwnKey(d.id, p.id)] case var v?) {
      out = out.withValue(p.id, v);
    }
  }
  return out;
}

/// _pulled is [e]'s pose on [frame] after pose device [i] of [devices]: what
/// the device makes of what those to its left give it, asked for another
/// moment by a device that changes time.
Keyframe _pulled(CanvasElement e, int frame, CanvasDocument doc,
    LiveMotion? live, List<MotionDevice> devices, int i, int? instance) {
  if (i < 0) return _clipPose(e, frame, doc, live);
  // Kept for this document, where nothing plays live: a Spring asks for the
  // sixteen frames before each, a Squash and a Time the one before, and the
  // next frame asks for nearly all of them again. Not where Follow sound
  // reads a recording's shape from outside the document.
  if (live != null ||
      devices.any((d) => d.kind == MotionDeviceKind.followSound)) {
    return _pulledNow(e, frame, doc, live, devices, i, instance);
  }
  var kept = _pulledKept[e];
  if (kept == null ||
      !identical(kept.$1, doc) ||
      !identical(kept.$2, devices)) {
    kept = (doc, devices, <(int?, int, int, int), Keyframe>{});
    _pulledKept[e] = kept;
  }
  var known = kept.$3[(instance, i, frame, -1)] ??
      kept.$3[(instance, i, frame, _asking)];
  if (known != null) return known;
  if (kept.$3.length > 4096) kept.$3.clear();
  var cuts = _cuts;
  var pose = _pulledNow(e, frame, doc, null, devices, i, instance);
  return kept.$3[(instance, i, frame, _keptFor(cuts))] = pose;
}

/// _pulledKept is each element's poses worked out by _pulled, for the
/// document and chain they were worked out in: by copy, device, frame and
/// the depth they are kept for (see _keptFor).
final Expando<
    (
      CanvasDocument,
      List<MotionDevice>,
      Map<(int?, int, int, int), Keyframe>
    )> _pulledKept = Expando("pulled");

Keyframe _pulledNow(CanvasElement e, int frame, CanvasDocument doc,
    LiveMotion? live, List<MotionDevice> devices, int i, int? instance) {
  // Its knobs where its LFOs have them now, and, for one copy of a reused
  // element, where that copy has its own (see instances.dart).
  var d = withOwnValues(
      motionModulated(
          devices[i], e.base.motion.devices, _seconds(frame, doc, live),
          doc: doc, spans: phaseSpansOf(e, doc)),
      e.base.motion.instances,
      instance);
  switch (d.kind) {
    case MotionDeviceKind.instances:
      var set = e.base.motion.instances;
      if (set == null || instance == null || instance < 0) {
        return _pulled(e, frame, doc, live, devices, i - 1, null);
      }
      if (instance >= set.count) {
        return _pulled(e, frame, doc, live, devices, i - 1, null);
      }
      // What is left is the same for every instance, asked at this one's
      // moment: later by its start (holding its first frame before then,
      // never wrapping round) and at its own speed.
      var rate = math.max(1, doc.frameRate).toDouble();
      var t = frame / rate;
      var at = math.max(0.0, t - set.startOf(instance)) * set.speedOf(instance);
      // Live from its slots, on their own clock: each clip playing seen as
      // this copy plays it, later by its start, at its speed.
      var shifted = live == null
          ? null
          : liveForCopy(live, set.startOf(instance), set.speedOf(instance),
              e.base.motion);
      // And what this copy plays of its own (a coin's pop when it alone is
      // taken) over the element's, layer by layer, on the real clock.
      var own = instanceKey(e.id, set.items[instance].id);
      if (live != null && shifted != null && live.of(own) != null) {
        shifted = _CopyPlays(shifted, live, e.id, own);
      }
      // Its clips worked out from where this copy stands: "off the left
      // edge" is past the page's edge from the copy, not from the element.
      var item = set.items[instance];
      var here = item.dx == 0 && item.dy == 0
          ? e
          : e.withBase(x: e.base.x + item.dx, y: e.base.y + item.dy);
      var left = _pulled(
          here, (at * rate).round(), doc, shifted, devices, i - 1, null);
      return left.copyWith(
          dx: left.dx + item.dx,
          dy: left.dy + item.dy,
          scale: left.scale * set.sizeOf(instance),
          rotate: left.rotate + set.turnOf(instance),
          opacity: left.opacity * set.opacityOf(instance));
    case MotionDeviceKind.time:
      var rate = math.max(1, doc.frameRate).toDouble();
      var t = frame / rate, tt = retimed(d, t);
      // Continue: past its stretch, on at the speed it ended going (its last
      // two frames inside it, as what ends there may let go at once).
      var every = d.value("every");
      var last = (every * rate).round() - 1;
      if (d.value("loop").round() == 3 && tt * rate > last && last > 0) {
        var end = _pulled(
            e,
            last,
            doc,
            live == null ? null : liveShifted(live, last / rate - t),
            devices,
            i - 1,
            instance);
        var before = _pulled(
            e,
            last - 1,
            doc,
            live == null ? null : liveShifted(live, (last - 1) / rate - t),
            devices,
            i - 1,
            instance);
        var steps = tt * rate - last;
        return end.copyWith(
            dx: end.dx + (end.dx - before.dx) * steps,
            dy: end.dy + (end.dy - before.dy) * steps,
            rotate: end.rotate + (end.rotate - before.rotate) * steps,
            scale:
                math.max(0.0, end.scale + (end.scale - before.scale) * steps));
      }
      // What plays live is asked at its own clock, moved alike.
      var shifted = live == null ? null : liveShifted(live, tt - t);
      return _pulled(
          e, (tt * rate).round(), doc, shifted, devices, i - 1, instance);
    case MotionDeviceKind.wiggle:
      var p = _pulled(e, frame, doc, live, devices, i - 1, instance);
      var t = _seconds(frame, doc, live);
      var f = d.value("speed"), a = d.value("amount");
      // Each instance its own wiggle, when asked.
      var seed = d.value("seed").round() == 1 && (instance ?? -1) >= 0
          ? instance! * 7.31 + 1
          : 0.0;
      double nz(double x) =>
          math.sin(x * 2.1) * 0.5 +
          math.sin(x * 4.7 + 1.3) * 0.3 +
          math.sin(x * 9.3 + 2.1) * 0.2;
      var at = t * f + seed * 3;
      return p.copyWith(
          dx: p.dx + nz(at) * a,
          dy: p.dy + nz(at + 40) * a,
          rotate: p.rotate + nz(at + 80) * d.value("turn"));
    case MotionDeviceKind.oscillate:
      var p = _pulled(e, frame, doc, live, devices, i - 1, instance);
      var t = _seconds(frame, doc, live);
      var s = math.sin(2 * math.pi * (d.value("rate") * t + d.value("phase")));
      var a = d.value("amount");
      return switch (d.value("moves").round()) {
        1 => p.copyWith(dx: p.dx + s * a),
        // Size: the amount a share, a hundred to the whole.
        2 => p.copyWith(scale: p.scale * math.max(0.0, 1 + s * a / 100)),
        3 => p.copyWith(rotate: p.rotate + s * a),
        _ => p.copyWith(dy: p.dy + s * a),
      };
    case MotionDeviceKind.spring:
      // What is to its left, followed by a spring: the moments before this
      // one, each weighed by how a spring answers a push that long ago.
      var rate = math.max(1, doc.frameRate).toDouble();
      var mass = math.max(0.2, d.value("mass"));
      var w0 = d.value("stiffness") * 0.9 / math.sqrt(mass);
      var z = (d.value("damping") / math.sqrt(mass)).clamp(0.03, 0.95);
      var wd = w0 * math.sqrt(1 - z * z);
      var dt = 1 / rate;
      var base = _pulled(e, frame, doc, live, devices, i - 1, instance);
      // Following another: where it was, a moment ago and before, chased.
      if (d.value("follows").round() == 1 && d.target.isNotEmpty) {
        var me = Offset(e.x + e.width / 2, e.y + e.height / 2);
        var fx = 0.0, fy = 0.0, fsum = 0.0;
        for (var j = 0; j < 16; j++) {
          var tau = j * dt;
          var h = math.exp(-z * w0 * tau) * math.sin(wd * (tau + dt));
          var at = _centreOf(doc, d.target, frame - j,
              live: live == null ? null : liveShifted(live, -tau));
          if (at == null) return base;
          fx += (at.dx - me.dx) * h;
          fy += (at.dy - me.dy) * h;
          fsum += h;
        }
        if (fsum.abs() < 1e-4) return base;
        return base.copyWith(dx: fx / fsum, dy: fy / fsum);
      }
      var dx = 0.0, dy = 0.0, sc = 0.0, turn = 0.0, sum = 0.0;
      for (var j = 0; j < 16; j++) {
        var tau = j * dt;
        var h = math.exp(-z * w0 * tau) * math.sin(wd * (tau + dt));
        var q = j == 0
            ? base
            : _pulled(
                e,
                frame - j,
                doc,
                live == null ? null : liveShifted(live, -tau),
                devices,
                i - 1,
                instance);
        dx += q.dx * h;
        dy += q.dy * h;
        sc += q.scale * h;
        turn += q.rotate * h;
        sum += h;
      }
      if (sum.abs() < 1e-4) return base;
      return base.copyWith(
          dx: dx / sum, dy: dy / sum, scale: sc / sum, rotate: turn / sum);
    case MotionDeviceKind.followPath:
      var p = _pulled(e, frame, doc, live, devices, i - 1, instance);
      var host = doc.elementById(d.target);
      var points = _askingInside(
          () => travelPathOf(host, d.value("shape").round(), frame, doc, live));
      if (points == null || points.length < 2) return p;
      var t = math.max(0.0, _seconds(frame, doc, live) - d.value("wait"));
      var u = d.value("start") + t / d.value("lap");
      // Round again from the start, stopped at the end, or there and back:
      // a patrol, facing back the way it comes where it turns with the path.
      var loop = d.value("loop").round();
      var back = loop == 2 && u % 2 > 1;
      u = switch (loop) {
        // Once, smoothly where asked: easing off as it sets off and lands.
        1 when d.value("ease").round() == 1 =>
          ChartEase.easeInOut.apply(u.clamp(0.0, 1.0)),
        1 => u.clamp(0.0, 1.0),
        2 => 1 - ((u % 2) - 1).abs(),
        _ => u % 1,
      };
      var (point, angle) = PointsAlong(points).heading(u);
      if (back) angle += math.pi;
      var turned = d.value("turns").round() == 1;
      return p.copyWith(
          dx: point.dx - (e.x + e.width / 2),
          dy: point.dy - (e.y + e.height / 2),
          rotate: turned ? p.rotate + angle * 180 / math.pi : p.rotate);
    case MotionDeviceKind.lookAt:
      var p = _pulled(e, frame, doc, live, devices, i - 1, instance);
      var aim = switch (d.target) {
        lookAtCamera => _cameraCentre(doc, frame, live: live),
        lookAtPointer => live?.pointer,
        var id => _centreOf(doc, id, frame, live: live),
      };
      if (aim == null || d.target == e.id) return p;
      var me = Offset(e.x + e.width / 2 + p.dx, e.y + e.height / 2 + p.dy);
      // Facing right when it looks straight ahead, as it is drawn.
      var want = math.atan2(aim.dy - me.dy, aim.dx - me.dx) * 180 / math.pi +
          d.value("offset") -
          e.rotation;
      var smooth = d.value("smooth");
      return p.copyWith(
          rotate: p.rotate + (want - p.rotate) * (1 - smooth * 0.8));
    case MotionDeviceKind.link:
      var p = _pulled(e, frame, doc, live, devices, i - 1, instance);
      var other = doc.elementById(d.target);
      if (other == null || other.id == e.id) return p;
      var rate = math.max(1, doc.frameRate).toDouble();
      var late = d.value("delay");
      // How far the other has come from where it stands, so long ago: a
      // pose is a move from its place, so its rest is nought.
      var them = _askingInside(() => _tooDeep
          ? Keyframe.rest
          : poseWithMotion(other, frame - (late * rate).round(), doc,
              live: live == null ? null : liveShifted(live, -late)));
      var read = switch (d.value("from").round()) {
        1 => them.dy,
        2 => (them.scale - 1) * 100,
        3 => them.rotate,
        4 => (them.opacity - 1) * 100,
        _ => them.dx,
      };
      var by = read * d.value("amount");
      return switch (d.value("to").round()) {
        1 => p.copyWith(dy: p.dy + by),
        2 => p.copyWith(scale: p.scale * math.max(0.0, 1 + by / 100)),
        3 => p.copyWith(rotate: p.rotate + by),
        4 => p.copyWith(opacity: (p.opacity * (1 + by / 100)).clamp(0.0, 1.0)),
        _ => p.copyWith(dx: p.dx + by),
      };
    case MotionDeviceKind.squash:
      var p = _pulled(e, frame, doc, live, devices, i - 1, instance);
      var rate = math.max(1, doc.frameRate).toDouble();
      var q = _pulled(
          e,
          frame - 1,
          doc,
          live == null ? null : liveShifted(live, -1 / rate),
          devices,
          i - 1,
          instance);
      var vx = (p.dx - q.dx) * rate, vy = (p.dy - q.dy) * rate;
      var speed = math.sqrt(vx * vx + vy * vy);
      // Six hundred pixels a second, all by speed, squashes it most.
      var k = math.min(0.8, speed / 600 * d.value("bySpeed"));
      if (k <= 0) return p;
      return p.copyWith(values: {
        ...p.values,
        KeyframeChannel.squash: 1 + k * d.value("amount"),
        KeyframeChannel.squashAngle: math.atan2(vy, vx),
      });
    case MotionDeviceKind.followSound:
      var p = _pulled(e, frame, doc, live, devices, i - 1, instance);
      var peaks = motionSoundPeaks;
      if (peaks == null || d.target.isEmpty) return p;
      var t = frame / math.max(1, doc.frameRate);
      var level = channelLevelAt(doc, d.target, t, peaks,
              window: d.value("smooth") * 0.5) *
          d.value("amount");
      if (level <= 0) return p;
      return switch (d.value("moves").round()) {
        1 => p.copyWith(dy: p.dy - level * 40),
        2 => p.copyWith(rotate: p.rotate + level * 30),
        3 =>
          p.copyWith(opacity: (p.opacity * (1 - level * 0.5)).clamp(0.0, 1.0)),
        _ => p.copyWith(scale: p.scale * (1 + level * 0.45)),
      };
    default:
      // A look is not a pose device; it passes the pose on.
      return _pulled(e, frame, doc, live, devices, i - 1, instance);
  }
}

/// motionSoundPeaks is where Follow sound reads a recording's loudness, by
/// asset: the editor's. Null (a lone element drawn) follows nothing.
Float32List? Function(String assetId)? motionSoundPeaks;

/// _asking is how many poses deep the work is in asking where another element
/// is from inside a pose: a Look at's or a Spring's target, the camera a Look
/// at faces, the path Follow path rides. Two elements asking after each other
/// would ask for ever, so past [_deepest] the answer is cut short: a target's
/// resting middle, a path's keys alone. One count for every such question,
/// since one kind of question can ask another (a Look at's target riding a
/// path that looks back at it).
int _asking = 0;

/// _deepest is how many rounds of asking from inside a pose are answered in
/// full.
const _deepest = 4;

/// _cuts is how many answers have been cut short, so what is worked out can
/// tell whether any part of it was.
int _cuts = 0;

/// _askingInside is [ask] counted as one round deeper of asking from inside
/// a pose.
T _askingInside<T>(T Function() ask) {
  _asking++;
  try {
    return ask();
  } finally {
    _asking--;
  }
}

/// _tooDeep is whether the work is past [_deepest], counting a cut if so.
bool get _tooDeep {
  if (_asking <= _deepest) return false;
  _cuts++;
  return true;
}

/// _keptFor is the depth an answer worked out since [cutsBefore] is kept
/// for, -1 for any. One worked out whole is the same however deep it is
/// asked. One cut short is the answer only as deep as it was asked: asked a
/// round deeper, the same question is cut a round sooner. So it is kept for
/// that depth alone, and the painter, asking from outside any pose, is never
/// handed one worked out from inside one.
int _keptFor(int cutsBefore) => _cuts == cutsBefore ? -1 : _asking;

/// lookAtCamera is the target a Look at is given to face the camera.
const lookAtCamera = "@camera";

/// lookAtPointer is the target it is given to face the pointer, while it
/// is over the page (see LiveMotion.pointer).
const lookAtPointer = "@pointer";

/// PointerLive is nothing playing from slots, with the pointer over the
/// page, for a Look at the pointer; with [running], a game going.
class PointerLive implements LiveMotion {
  @override
  final Offset? pointer;
  @override
  final double? running;
  const PointerLive(this.pointer, {this.running});

  @override
  double get clock => 0;

  @override
  MotionLive? of(String element) => null;
}

/// facesPointer is whether anything in [doc] looks at the pointer: only then is
/// the pointer handed to the renderer, and the stage drawn again as it moves.
bool facesPointer(CanvasDocument doc) => [
      ...doc.elements,
      ...?doc.masterScene?.elements,
    ].any((e) => e.base.motion.devices.any((d) =>
        d.on &&
        d.kind == MotionDeviceKind.lookAt &&
        d.target == lookAtPointer));

/// _cameraCentre and _centreOf are where the camera looks (else the page's
/// middle) and where element [id] is on [frame], moved by what plays from
/// slots ([live]) too, so a Look at a launched element follows it.
Offset? _cameraCentre(CanvasDocument doc, int frame, {LiveMotion? live}) =>
    _askingInside(() => _tooDeep
        ? doc.size.rect.center
        : sceneFraming(doc, frame, live: live)?.$2 ?? doc.size.rect.center);

Offset? _centreOf(CanvasDocument doc, String id, int frame,
    {LiveMotion? live}) {
  var t = doc.elementById(id);
  if (t == null) return null;
  return _askingInside(() => _tooDeep
      ? t.bounds.center
      : t.boundsWith(poseWithMotion(t, frame, doc, live: live)).center);
}

/// motionSpeedAt is how fast [e] is going on [frame], in page pixels a
/// second, as its chain stands after its first [upto] pose devices (for the
/// meters between them), with the pose there.
(double, Keyframe) motionSpeedAt(CanvasElement e, int frame, CanvasDocument doc,
    {int? upto, LiveMotion? live}) {
  var rate = math.max(1, doc.frameRate).toDouble();
  var now = poseWithMotion(e, frame, doc, live: live, upto: upto ?? 1 << 20);
  var before = poseWithMotion(e, frame - 1, doc,
      live: live == null ? null : liveShifted(live, -1 / rate),
      upto: upto ?? 1 << 20);
  var dx = now.dx - before.dx, dy = now.dy - before.dy;
  return (math.sqrt(dx * dx + dy * dy) * rate, now);
}

/// motionModulated is [d] with what [chain]'s modulators add to its knobs
/// [t] seconds in (modulation.dart): LFOs and followers of [doc]'s channels.
MotionDevice motionModulated(MotionDevice d, List<MotionDevice> chain, double t,
    {CanvasDocument? doc, PhaseSpans spans = PhaseSpans.none}) {
  // Its keyed settings as they are now, then moved by its modulators.
  d = d.at(t, spans: spans);
  if (d.kind.params.isEmpty || d.id.isEmpty) return d;
  Map<String, double>? add;
  for (var l in chain) {
    if (!l.on || !l.modulates || l.mods.isEmpty) continue;
    double? v;
    for (var m in l.mods) {
      if (m.device != d.id || !d.kind.params.any((p) => p.id == m.param)) {
        continue;
      }
      v ??= switch (l.kind) {
        MotionDeviceKind.lfo => lfoValue(
            l.value("shape").round(),
            lfoRate(l.value,
                        bpm: doc?.audio.tempo ?? 120,
                        beatsPerBar: doc?.audio.beatsPerBar ?? 4) *
                    t +
                l.value("phase")),
        MotionDeviceKind.follower => _followed(l, t, doc),
        _ => 0.0,
      };
      // A macro's each by its own knob, nought to all the way.
      var by = l.kind == MotionDeviceKind.macro
          ? macroValue(l.value, m.from) * 2
          : v;
      (add ??= {})[m.param] = (add[m.param] ?? 0) + m.depth * by;
    }
  }
  if (add == null) return d;
  var next = d;
  for (var MapEntry(key: id, value: by) in add.entries) {
    next = next.withValue(id, modulated(d.kind.param(id), d.value(id), by));
  }
  return next;
}

/// _followed is how loud follower [l]'s channel is at [t], times gain, 0..1.
double _followed(MotionDevice l, double t, CanvasDocument? doc) {
  var peaks = motionSoundPeaks;
  if (doc == null || peaks == null || l.target.isEmpty) return 0;
  return (channelLevelAt(doc, l.target, t, peaks,
              window: l.value("smooth") * 0.5) *
          l.value("gain"))
      .clamp(0.0, 1.0);
}

/// retimed is the moment a Time device asks the devices to its left for, at
/// [t] seconds: shifted, sped or slowed, held to every few frames (as stop
/// motion is), and looped over its Every.
double retimed(MotionDevice d, double t) {
  var tt = (t + d.value("offset")) * d.value("speed");
  var every = d.value("every");
  switch (d.value("loop").round()) {
    case 1:
      tt = tt % every;
    case 2:
      var q = tt % (2 * every);
      tt = q > every ? 2 * every - q : q;
    default:
      tt = math.max(0.0, tt);
  }
  var hold = d.value("hold").round();
  // Held in steps of so many frames of a 24 a second film.
  if (hold > 1) tt = (tt * 24 / hold).floor() / (24 / hold);
  return tt;
}

/// _clipPose is [e]'s pose on [frame] from its track and its clips: the
/// start of its chain, before any pose device.
Keyframe _clipPose(
    CanvasElement e, int frame, CanvasDocument doc, LiveMotion? live) {
  var pose = e.track?.at(frame) ?? Keyframe.rest;
  if (e.base.motion.isEmpty) return pose;
  var off = live?.of(e.id);
  var moved =
      motionPoseIn(doc, e, frame, live: off, clock: live?.clock ?? 0, all: live)
          .onto(pose);
  // The stretch its arrival plays over, in this document's frames.
  if (moved.values[revealFrom] case var from?) {
    var rate = math.max(1, doc.frameRate);
    moved = moved.copyWith(values: {
      ...moved.values,
      revealFrom: from * rate,
      revealTo: (moved.values[revealTo] ?? from) * rate,
    });
  }
  return moved;
}

/// ElementOnPage is an element as paintElement lays it out on a frame:
/// [drawn], the element with its Design's settings on it then; [pose], its
/// pose there (its keys, clips, devices, loop and Design); [box], the box
/// it is drawn in before it is laid on the page (its bounds, or a page
/// number mirrored onto a left-hand page across the page); and [place],
/// where that box is laid on the page by that pose (ElementPlace).
class ElementOnPage {
  final CanvasElement drawn;
  final Keyframe pose;
  final ElementPlace place;
  final Rect box;

  /// kept is whether this is an answer placeOnPage keeps, with nothing read
  /// from outside the document. What is worked out from it can be kept
  /// beside it while placeOnPage hands back this same answer.
  final bool kept;

  ElementOnPage(this.drawn, this.pose, this.place,
      {this.kept = false, Rect? box})
      : box = box ?? drawn.bounds;
}

/// placeOnPage is [e] as paintElement lays it out on [frame] of [doc]: the
/// pose it is drawn in and the place that pose lays its box on the page.
/// The painter lays the canvas out by it, and whatever asks where a part of
/// an element is drawn (a stroke's curve, a path's points, a layout's
/// cells) asks it, so none can part from what is drawn. Docked in a
/// Layout's cell, it is carried as the layout is carried on that frame from
/// where it rests (_dockCarry), so it is drawn in its cell's place. [instance] is which
/// copy of an element reused (instances.dart), null for the element itself;
/// [frameRate] a lone element's, drawn with no [doc].
///
/// The stage asks at every move of the pointer and every paint, of the same
/// document on the same frame, so the answer is kept for the element, the
/// document, the frame and the copy. Not while slots play ([live]), nor for
/// an element following a sound, which is read from outside the document.
/// One cut short by asking too many rounds deep from inside a pose is kept
/// only for as deep as it was asked (see _keptFor).
ElementOnPage placeOnPage(
    CanvasElement e, int frame, CanvasDocument? doc, LiveMotion? live,
    {int? instance, int frameRate = defaultFrameRate}) {
  var keeps = live == null &&
      !e.base.motion.devices.any((d) => d.kind == MotionDeviceKind.followSound);
  var copies = <(int?, int), ElementOnPage>{};
  if (keeps) {
    if (_placesKept[e] case (var d, var f, var r, var known)
        when identical(d, doc) && f == frame && r == frameRate) {
      if (known[(instance, -1)] ?? known[(instance, _asking)] case var on?) {
        return on;
      }
      copies = known;
    } else {
      _placesKept[e] = (doc, frame, frameRate, copies);
    }
  }
  var cuts = _cuts;
  // Asked from inside its own pose past a few rounds (a path following
  // what follows it), its keys alone answer.
  var pose = _tooDeep
      ? e.poseAt(frame)
      : poseWithMotion(e, frame, doc,
          live: live, instance: instance, frameRate: frameRate);
  var drawn = designedNow(e, frame, doc, live: live, frameRate: frameRate);
  var box = drawn.bounds;
  if (drawn is CounterElement && doc != null) {
    box =
        drawn.drawnBox(box, page: doc.size.rect, leftHand: doc.pageIsLeftHand);
  }
  var place = drawn.placedIn(box, pose);
  if (doc != null && e.base.dock.isNotEmpty) {
    if (_dockCarry(e, frame, doc, live) case (var rest, var now, var kept)) {
      place = place.carriedBy(rest, now);
      // Its layout's answer read from outside the document, so is this.
      keeps = keeps && kept;
    }
  }
  var on = ElementOnPage(drawn, pose, place, kept: keeps, box: box);
  if (keeps) copies[(instance, _keptFor(cuts))] = on;
  return on;
}

/// _carrying are the layouts whose place is being asked for what is docked
/// in them, so one docked, at whatever remove, in something docked in it is
/// not asked about again.
final _carrying = <String>{};

/// _dockCarry is where the layout [e] is docked in rests and where it is
/// drawn on [frame] of [doc], and whether that answer is one placeOnPage
/// keeps: what carries [e] in its cell. Null where it is docked in no cell
/// the layout has (layoutsSynced carries only what is in one). A layout
/// hidden, or an element let out over its cell's edge, is carried all the
/// same: either is still docked, and drawn whole where its cell is.
(ElementPlace, ElementPlace, bool)? _dockCarry(
    CanvasElement e, int frame, CanvasDocument doc, LiveMotion? live) {
  var dock = e.base.docked;
  if (dock == null) return null;
  var layout = doc.elementById(dock.layout);
  if (layout is! LayoutElement ||
      !layout.shownCells.any((c) => c.id == dock.cell) ||
      !_carrying.add(layout.id)) {
    return null;
  }
  try {
    var on = placeOnPage(layout, frame, doc, live);
    return (on.drawn.placedIn(on.box, Keyframe.rest), on.place, on.kept);
  } finally {
    _carrying.remove(layout.id);
  }
}

/// _placesKept is each element's answers from placeOnPage, by copy and the
/// depth they are kept for (see _keptFor), with the document, frame and
/// frame rate they were for.
final Expando<(CanvasDocument?, int, int, Map<(int?, int), ElementOnPage>)>
    _placesKept = Expando("placeOnPage");

/// MovedElement is where an element is with its clips' moves on it, so the
/// selection box, the handles and the hit-test agree with what is drawn.
extension MovedElement on CanvasElement {
  /// movedBoundsAt is boundsAt with [doc]'s placed clips moving it too. A
  /// camera's is the frame it shows: closer, smaller.
  Rect movedBoundsAt(int frame, CanvasDocument doc, {LiveMotion? live}) {
    if (this case CameraElement cam) {
      return cameraFrame(cam, frame, doc, live: live);
    }
    if (!movesAtAll(this)) return boundsAt(frame);
    // An element reused is all of its instances.
    if (base.motion.instances case var set?) {
      Rect? all;
      for (var i = 0; i < set.count; i++) {
        var b = boundsWith(
            poseWithMotion(this, frame, doc, live: live, instance: i));
        all = all == null ? b : all.expandToInclude(b);
      }
      if (all != null) return all;
    }
    return boundsWith(poseWithMotion(this, frame, doc, live: live));
  }

  /// drawnPoseAt is the pose paintElement draws this element in on [frame]:
  /// see placeOnPage.
  Keyframe drawnPoseAt(int frame, CanvasDocument? doc, {LiveMotion? live}) =>
      placeOnPage(this, frame, doc, live).pose;

  /// placeAt is where paintElement lays this element's box on the page on
  /// [frame] (ElementPlace), as the element itself, not one of its copies:
  /// see placeOnPage.
  ElementPlace placeAt(int frame, CanvasDocument? doc, {LiveMotion? live}) =>
      placeOnPage(this, frame, doc, live).place;

  /// movedRotationAt is rotationAt with the clips' turn added.
  double movedRotationAt(int frame, CanvasDocument doc, {LiveMotion? live}) =>
      !base.motion.moves
          ? rotationAt(frame)
          : rotation + poseWithMotion(this, frame, doc, live: live).rotate;
}

/// cameraOf is [doc]'s camera: the first one shown, if there is one.
CameraElement? cameraOf(CanvasDocument doc) => cameraAmong(doc.elements);

/// cameraAmong is the Camera that frames a scene of [elements]: the first
/// shown in their order. Any other shown is drawn on the canvas but frames
/// nothing.
CameraElement? cameraAmong(Iterable<CanvasElement> elements) =>
    elements.whereType<CameraElement>().where((c) => c.visible).firstOrNull;

/// poseAimAt is how far [cam] is keyed to turn to its aim, or null.
double? poseAimAt(CameraElement cam, int frame, CanvasDocument doc) =>
    poseWithMotion(cam, frame, doc).values[KeyframeChannel.aimMix];

// The last aimed framing worked out: a frame asks for it more than once.
((CameraElement, int, CanvasDocument), (double, Offset))? _aimedLast;

/// cameraFraming is how [cam] frames the page on [frame]: a zoom (never
/// under one, so the page is always filled) and the point it is centred on,
/// held in far enough that the picture stays on the page. Its box's width is
/// how much it shows (see CameraElement). Rolled, it comes in close enough
/// that the turned frame's corners stay on the page too.
(double, Offset) cameraFraming(CameraElement cam, int frame, CanvasDocument doc,
    {LiveMotion? live}) {
  var page = doc.size.rect;
  var pose = poseWithMotion(cam, frame, doc, live: live);
  var box = cam.bounds;
  var zoom = math.max(
      1.0, page.width / math.max(1.0, box.width) * math.max(0.01, pose.scale));
  var roll = cam.rotation + pose.rotate;
  var c = box.center + Offset(pose.dx, pose.dy);
  // Turned to the part of a chart it aims at, as far as its keyed aimMix
  // says (camera_aim.dart).
  if (cam.aim.isNotEmpty) {
    var key = (cam, frame, doc);
    if (_aimedLast?.$1 == key) {
      (zoom, c) = _aimedLast!.$2;
    } else {
      (zoom, c) = aimedFraming(
          cam, zoom, c, frame, doc, pose.values[KeyframeChannel.aimMix] ?? 1.0);
      _aimedLast = (key, (zoom, c));
    }
  }
  zoom = math.max(zoom, cameraRollCover(roll, page.size));
  var (hx, hy) = cameraHalfExtents(zoom, roll, page.size);
  return (
    zoom,
    Offset(c.dx.clamp(page.left + hx, page.right - hx),
        c.dy.clamp(page.top + hy, page.bottom - hy)),
  );
}

/// cameraRollCover is how close a camera rolled [degrees] has to be for its
/// turned frame to fit inside a [page]-shaped page: one, unrolled.
double cameraRollCover(double degrees, Size page) {
  if (degrees % 360 == 0) return 1;
  var a = degrees * math.pi / 180;
  var c = math.cos(a).abs(), s = math.sin(a).abs();
  return math.max(
      1.0,
      math.max((page.width * c + page.height * s) / page.width,
          (page.width * s + page.height * c) / page.height));
}

/// cameraHalfExtents are half the width and height, on the page, of what a
/// camera [zoom] times close and rolled [degrees] takes in.
(double, double) cameraHalfExtents(double zoom, double degrees, Size page) {
  var w = page.width / zoom, h = page.height / zoom;
  if (degrees % 360 == 0) return (w / 2, h / 2);
  var a = degrees * math.pi / 180;
  var c = math.cos(a).abs(), s = math.sin(a).abs();
  return ((w * c + h * s) / 2, (w * s + h * c) / 2);
}

/// CameraLook is a camera's lens on one frame: its settings, with what its
/// keyframes pin by name (KeyframeChannel's focus, blur and vignette), and
/// its roll.
class CameraLook {
  final double roll;
  final double focus;
  final double blur;
  final double parallax;
  final double vignette;
  final double vignetteSoft;
  final double motionBlur;
  const CameraLook(
      {this.roll = 0,
      this.focus = 0,
      this.blur = 0,
      this.parallax = 0,
      this.vignette = 0,
      this.vignetteSoft = 0.5,
      this.motionBlur = 0});

  /// blurAt is how soft something at [depth] is, in the page's units.
  double blurAt(double depth) => blur * (depth - focus).abs();

  /// sways is whether something at [depth] moves other than the page does.
  bool sways(double depth) => parallax > 0 && depth != 0;
}

/// cameraLookAt is [cam]'s lens on [frame]. See CameraLook.
CameraLook cameraLookAt(CameraElement cam, int frame, CanvasDocument doc,
    {LiveMotion? live}) {
  var pose = poseWithMotion(cam, frame, doc, live: live);
  double v(String k, double rest) => pose.values[k] ?? rest;
  var on = cam.focusOn.isEmpty ? null : doc.elementById(cam.focusOn);
  return CameraLook(
    roll: cam.rotation + pose.rotate,
    // What a key holds is read as any keyframe's value is, unbounded, so
    // it is held here, where it reaches a blur filter and its layer.
    focus: on?.base.depth ??
        v(KeyframeChannel.focus, cam.focus)
            .clamp(-CameraElement.maxKeyedFocus, CameraElement.maxKeyedFocus)
            .toDouble(),
    blur: v(KeyframeChannel.blur, cam.blur)
        .clamp(0.0, CameraElement.readBlur)
        .toDouble(),
    parallax: cam.parallax,
    vignette:
        v(KeyframeChannel.vignette, cam.vignette).clamp(0.0, 1.0).toDouble(),
    vignetteSoft: cam.vignetteSoft,
    motionBlur: cam.motionBlur,
  );
}

/// parallaxed is how something at [depth] is framed through a camera [zoom]
/// times close, centred on [focus], with [strength] of parallax: the far
/// closer to still, the near more. The camera's own framing where flat.
(double, Offset) parallaxed(
    double zoom, Offset focus, Rect page, double depth, double strength) {
  var k = (1 - strength * depth).clamp(0.05, 3.0);
  var mid = page.center;
  return (math.max(0.05, 1 + (zoom - 1) * k), mid + (focus - mid) * k);
}

/// cameraFrame is the part of the page [cam] shows on [frame], page-shaped.
Rect cameraFrame(CameraElement cam, int frame, CanvasDocument doc,
    {LiveMotion? live}) {
  var page = doc.size.rect;
  var (zoom, at) = cameraFraming(cam, frame, doc, live: live);
  return Rect.fromCenter(
      center: at, width: page.width / zoom, height: page.height / zoom);
}

/// sceneFraming is how [doc]'s scene is framed on [frame]: through its
/// Camera, which takes over where there is one; else its slow move, if it
/// has one (SceneCamera); else null, the whole page.
(double, Offset)? sceneFraming(CanvasDocument doc, int frame,
    {LiveMotion? live}) {
  if (cameraOf(doc) case var cam?) {
    // On a 3D stage it is the stage's camera, not a frame on the page.
    if (isStageScene(doc)) return null;
    return cameraFraming(cam, frame, doc, live: live);
  }
  return doc.scene.camera?.at(
      frame / math.max(1, doc.frames - 1), doc.size.rect,
      seconds: frame / math.max(1, doc.frameRate));
}

/// cameraMostZoom is the closest [doc]'s camera ever comes (one if never
/// closer), so what is drawn ahead is sharp under it.
double cameraMostZoom(CanvasDocument doc) {
  var cam = cameraOf(doc);
  if (cam == null) return 1;
  var most = 1.0;
  for (var c in cam.base.motion.clips) {
    for (var k in c.keys[MotionProp.scale] ?? const <MotionKey>[]) {
      if (k.value case MotionNumber(:var value)) most = math.max(most, value);
    }
  }
  var base = doc.size.rect.width / math.max(1.0, cam.width);
  return (math.max(1.0, base) * most).clamp(1.0, 8.0);
}

/// isStageScene is whether [doc]'s scene is played on a 3D stage (its
/// background's, or a Background element showing one): a Camera there
/// lives in the scene rather than framing the page. See camera_3d.dart.
bool isStageScene(CanvasDocument doc) =>
    doc.drawnBackground.isStage ||
    doc.elements.any((e) => e is BackgroundElement && e.isStage);

/// sceneStageOf is the 3D stage [doc]'s scene is played on, where
/// [isStageScene]: its background's, stretched to the page, or else the
/// first Background element showing one. Null on the page.
StageElement? sceneStageOf(CanvasDocument doc) {
  var drawn = doc.drawnBackground;
  if (drawn.isStage) return drawn.stageOn(doc.size.rect);
  return doc.elements
      .whereType<BackgroundElement>()
      .where((b) => b.isStage)
      .firstOrNull
      ?.staged;
}

/// stageCameraOf is where the camera of [doc]'s 3D stage stands at the
/// start: where a Camera put on the scene stands until it is given a place
/// of its own. Null on the page.
StageCamera? stageCameraOf(CanvasDocument doc) =>
    sceneStageOf(doc)?.ownCameraAt(0);

/// modelPlaysAt is which of [e]'s model's own animations its clips play on
/// [frame], how far into each and how much each counts: see ModelScene.
List<ModelPlay> modelPlaysAt(CanvasElement e, int frame, CanvasDocument doc,
    {LiveMotion? live}) {
  var motion = e.base.motion;
  if (motion.isEmpty) return const [];
  var off = live?.of(e.id);
  var pose = motionPoseIn(doc, e, frame,
      live: off, clock: live?.clock ?? 0, all: live);
  return [
    for (var s in pose.sources)
      if (s.clip.kind == MotionKind.model)
        (
          s.clip.inside["animation"] is String
              ? s.clip.inside["animation"] as String
              : s.clip.name,
          s.time,
          motion.weight(s.layer),
        ),
  ];
}
