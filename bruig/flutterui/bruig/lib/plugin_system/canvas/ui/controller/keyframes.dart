part of '../canvas_controller.dart';

// Keyframes, and the arrivals and exits laid on them. Part of CanvasController.
// Its state is _KeyframeState, at the end of this file.

/// KeyframeTarget is what the Chain's Keyframes card edits: a team's
/// focused player, a path's points (their times only), or the picked
/// element's own keyframes.
class KeyframeTarget {
  /// name is who it is, kind what ("Image", "Team", "Path").
  final String name;
  final String kind;
  final ElementTrack track;

  /// points is a path's points: timed, holding no values.
  final bool points;

  /// player is the team's player by index, where it is one.
  final int? player;
  const KeyframeTarget(this.name, this.kind, this.track,
      {this.points = false, this.player});
}

extension CanvasKeyframes on CanvasController {
  /// setKeyframe writes the pose at the current frame for one element.
  void setKeyframe(String id, Keyframe key) {
    var element = _document.elementById(id);
    if (element == null) return;
    // Keep what that frame already pinned: a keyframe holds the pose and any
    // channels (a counter's number, a chart's arrival), and writing a pose
    // over it wholesale would throw the channels away.
    var was = element.track?.keyAt(key.frame);
    var merged = was == null || was.values.isEmpty
        ? key
        : key.copyWith(values: {...was.values, ...key.values});
    var track = (element.track ?? ElementTrack.empty).withKey(merged);
    replaceElement(element.withBase(track: track));
  }

  /// applyChartAnimation puts a preset on a chart and lays the two keyframes
  /// that give it a length, as one gesture, since a preset with no
  /// keyframes draws nothing different. They are ordinary keyframes, so the
  /// length is the gap between them.
  ///
  /// A still document is given a second's worth of frames first. [length],
  /// in frames, overrules everything; left out, it comes from the
  /// animation's Length setting if set, else from where the keyframes
  /// already are, so trying one preset after another leaves the timing
  /// alone. applyTextAnimation follows the same rules.
  void applyChartAnimation(ChartElement element, ChartAnimationPreset preset,
          {int? length}) =>
      _layOwn(
          element,
          element.copyWith(
              animation: element.animation.copyWith(preset: preset)),
          MotionKind.arrive,
          none: preset == ChartAnimationPreset.none,
          length: length,
          setLength: element.animation.length);

  /// applyTextAnimation puts a preset on a text element and lays the two
  /// keyframes that give it a length, mirroring applyChartAnimation, so a
  /// headline and a chart arriving together arrive together.
  ///
  /// [length], in frames, overrules everything (zero means the usual two
  /// seconds); it is what the Length setting passes. Left out, it comes from
  /// the animation's Length setting if set, else from where the keyframes
  /// already are.
  void applyTextAnimation(TextElement element, TextAnimationPreset preset,
      {int? length}) {
    var a = element.animation;
    var none = preset == TextAnimationPreset.none;
    // The curve and cutting the preset was designed around, only when the
    // preset changes, so re-laying it does not undo numbers somebody chose.
    // See TextAnimationPreset.wants.
    var changing = !none && preset != a.preset;
    _layOwn(
        element,
        element.copyWith(
            animation: a.copyWith(
                preset: preset,
                ease: changing ? preset.wants : null,
                effect: changing ? preset.effect : null)),
        MotionKind.arrive,
        none: none,
        length: length,
        setLength: a.length);
  }

  /// defaultAnimationFrames is how long an animation runs when nobody has
  /// said: two seconds, as a chart's does.
  int get defaultAnimationFrames =>
      math.max(2, (_document.frameRate * chartAnimationSeconds).round());

  /// keyframeLoop is the picked element's loop as the Keyframes card shows
  /// it (start, stop, cycle and gap), or null where it has none or the card
  /// is on a player or a path.
  (int, int, int, int)? get keyframeLoop {
    var t = keyframeTarget;
    if (t == null || t.points || t.player != null) return null;
    var element = selected;
    if (element == null || !CanvasController.loops(element)) return null;
    var loop = CanvasController.elementLoopOf(element);
    if (!loop.on) return null;
    var (start, end) = loop.span(
        arrived: arrivalEnd(element, document.frameRate),
        last: document.frames - 1);
    return (start, end, loop.cycle, loop.gap);
  }

  /// moveKeyframeLoopEnd puts an end of the loop's bar on [frame]: its
  /// start, or ([end]) its stop, never past each other. Transient: the drag
  /// is one change, between beginInteraction and endInteraction.
  void moveKeyframeLoopEnd(bool end, int frame) {
    var element = selected;
    var bar = keyframeLoop;
    if (element == null || bar == null) return;
    var loop = CanvasController.elementLoopOf(element);
    var (start, stop, _, _) = bar;
    setElementLoop(
        element,
        end
            ? loop.copyWith(to: math.max(start, frame - 1), repeats: 0)
            : loop.copyWith(from: math.min(stop, frame)),
        transient: true);
  }

  /// _showOwn shows [element]'s own [kind], just laid down, in the Chain:
  /// its clip picked, so the cards after it are that clip's, not another's.
  void _showOwn(String element, MotionKind kind) {
    var e = _document.elementById(element);
    if (e == null) return;
    if (ownClipOf(e, kind) case (var c, var p)) {
      pickMotion(element, c.id, placement: p.id);
    }
  }

  /// setElementLoop gives [element] [loop], [transient] while a drag on its
  /// bar is still making it. See ElementLoop.
  void setElementLoop(CanvasElement element, ElementLoop loop,
      {bool transient = false}) {
    // Words and charts keep theirs in animations of their own.
    if (element is TextElement) {
      replaceElement(
          element.copyWith(animation: element.animation.copyWith(loop: loop)),
          transient: transient);
      return;
    }
    if (element is ChartElement) {
      replaceElement(
          element.copyWith(animation: element.animation.copyWith(loop: loop)),
          transient: transient);
      return;
    }
    if (!CanvasController.animates(element)) return;
    var was = CanvasController.elementAnimationOf(element);
    replaceElement(
        CanvasController._withElementAnimation(
            element, was.copyWith(loop: loop)),
        transient: transient);
  }

  /// applyElementAnimation puts an arrival on a shape or picture and lays
  /// the keyframe pair that runs it, by [applyTextAnimation]'s rules: what
  /// is already laid down wins, the Length setting is for a new one, and
  /// None takes the keyframes away.
  void applyElementAnimation(
      CanvasElement element, ElementAnimationPreset preset,
      {int? length}) {
    if (!CanvasController.animates(element)) return;
    var was = CanvasController.elementAnimationOf(element);
    var none = preset == ElementAnimationPreset.none;
    // Its own curve and way of cutting, only where the preset is changing:
    // Build up and Break apart differ only in these.
    var changing = !none && preset != was.preset;
    _layOwn(
        element,
        CanvasController._withElementAnimation(
            element,
            was.copyWith(
                preset: preset,
                ease: changing ? preset.wants : null,
                effect: changing ? preset.effect : null)),
        MotionKind.arrive,
        none: none,
        length: length,
        setLength: was.length);
  }

  /// elementAnimationSpan is where [element]'s arrival sits on the timeline:
  /// its start frame and length. See textAnimationSpan, which reads the same
  /// channel.
  (int?, int?) elementAnimationSpan(CanvasElement element) =>
      switch (ownSpan(element, MotionKind.arrive, _document.frameRate)) {
        (var from, var length) => (from, length),
        null => (null, null),
      };

  /// anchorShown is whether [id]'s anchor point is drawn on the stage, to be
  /// dragged unless locked. A way of looking, not part of the design: not
  /// saved, not undone.
  bool anchorShown(String id) => _keyframes.anchorsShown.contains(id);

  void showAnchor(String id, bool shown) {
    if (shown
        ? !_keyframes.anchorsShown.add(id)
        : !_keyframes.anchorsShown.remove(id)) {
      return;
    }
    notifyListeners();
  }

  /// previewSpanOf is the stretch of the scene a Preview of [element] plays:
  /// its arrival, way out and loops (its own and, for a drawing, its
  /// shapes'), twice round, with a moment after. Two seconds from the start
  /// where it has none.
  (int, int) previewSpanOf(CanvasElement element) {
    var last = math.max(0, _document.frames - 1);
    var rate = math.max(1, _document.frameRate);
    int? start, end;
    void take(int a, int b) {
      start = math.min(start ?? a, a);
      end = math.max(end ?? b, b);
    }

    var (at, span) = elementAnimationSpan(element);
    if (at != null && span != null) take(at, at + span);
    if (ownSpan(element, MotionKind.leave, rate) case (var from, var length)) {
      take(from, from + length);
    }
    var arrived = ownEnd(element, rate);
    var loops = [
      CanvasController.elementLoopOf(element),
      if (element is VectorElement)
        for (var d in vectorDrawn(element.shapes ?? const []))
          if (d.style.animation case var own?
              when d.style.owns.contains(ShapeAnimationPart.looping))
            own.loop,
    ];
    for (var loop in loops) {
      if (!loop.on) continue;
      var (from, to) = loop.span(arrived: arrived, last: last);
      take(from, math.min(to, from + 2 * (loop.cycle + loop.gap) - loop.gap));
    }
    var a = start ?? 0;
    var b = end ?? a + rate * 2;
    b = math.min(last, b + (rate * 0.3).round());
    if (b <= a) b = math.min(last, a + 1);
    return (math.min(a, last), b);
  }

  /// previewing is the element being previewed and its frame while a Preview
  /// plays: that element runs through its animation and everything else
  /// stays as at the playhead, which does not move. See previewElement.
  ({String id, int frame})? get previewing => switch (_playheadOn) {
        OnElement(:var id, :var frame) => (id: id, frame: frame),
        Showing() || OnSlots() => null,
      };

  /// previewElement plays [id]'s animation, and nothing else's, once. See
  /// previewing. Anything else playing stops first; pausing stops it.
  void previewElement(String id) {
    var element = _document.elementById(id);
    if (element == null) return;
    pause();
    stopPreview();
    var (from, to) = previewSpanOf(element);
    _playheadOn = OnElement(id: id, frame: from, end: to);
    _startTimer();
    notifyListeners();
  }

  /// applyElementExit is the way out for a shape or picture, on its own
  /// keyframe pair (see newExitSpan).
  void applyElementExit(CanvasElement element, ElementAnimationPreset preset) {
    if (!CanvasController.animates(element)) return;
    var was = CanvasController.elementAnimationOf(element);
    _layOwn(
        element,
        CanvasController._withElementAnimation(
            element, was.copyWith(exit: preset)),
        MotionKind.leave,
        none: preset == ElementAnimationPreset.none,
        setLength: was.length);
  }

  /// applyTextExit is the way out for text, on its own keyframe pair (see
  /// newExitSpan).
  void applyTextExit(TextElement element, TextAnimationPreset preset) =>
      _layOwn(
          element,
          element.copyWith(animation: element.animation.copyWith(exit: preset)),
          MotionKind.leave,
          none: preset == TextAnimationPreset.none,
          setLength: element.animation.length);

  /// applyChartExit puts a closing preset on a chart on its own keyframe
  /// pair (see newExitSpan), never starting before the entrance has
  /// finished (see _afterEntrance).
  void applyChartExit(ChartElement element, ChartAnimationPreset preset) =>
      _layOwn(
          element,
          element.copyWith(animation: element.animation.copyWith(exit: preset)),
          MotionKind.leave,
          none: preset == ChartAnimationPreset.none,
          setLength: element.animation.length);

  /// _layOwn chooses any element's own arrival or leaving ([kind]): [next]
  /// is [element] with it chosen. None takes its clip away and nothing else,
  /// so a move or fade made by hand stays. Otherwise its clip is laid where
  /// it already is, keeping its length, so trying presets leaves the timing
  /// alone; with none, an arrival goes from the playhead, [length] frames
  /// long (or [setLength], or two seconds), and a leaving clear of the
  /// arrival (see newExitSpan). A still document is given frames first.
  void _layOwn(CanvasElement element, CanvasElement next, MotionKind kind,
      {required bool none, int? length, int setLength = 0}) {
    beginInteraction();
    if (none) {
      replaceElement(withoutOwn(next, kind));
      endInteraction();
      return;
    }
    var leaving = kind == MotionKind.leave;
    var document = _document;
    if (!document.isAnimated) {
      document = document.copyWith(
          frames: math.max(2,
              document.frameRate * chartAnimationSeconds * (leaving ? 2 : 1)));
    }
    var rate = document.frameRate;
    var had = ownSpan(element, kind, rate);
    var wanted = setLength > 0 ? setLength : defaultAnimationFrames;
    int from, to;
    if (leaving) {
      (from, to) = switch (had) {
        (var f, var l) when l > 0 => (f, f + l),
        _ => newExitSpan(ownEnd(element, rate) ?? 0, wanted, document),
      };
    } else {
      from = had?.$1 ?? _frame.clamp(0, document.frames - 2);
      var span = had?.$2 ?? length ?? wanted;
      span = math.max(1, span == 0 ? defaultAnimationFrames : span);
      if (document.frames - 1 < from + span) {
        document = document.copyWith(frames: from + span + 1);
      }
      to = from + span;
      if (to <= from) {
        from = 0;
        to = document.frames - 1;
      }
    }
    apply(document.withElement(withOwnSpan(next, kind, from, to, rate)));
    endInteraction();
    _showOwn(element.id, kind);
  }

  /// shiftKeyframes moves a band of keyframes by [delta] frames: the two
  /// ends of an animation are one thing. Refused, not clamped, when either
  /// end would run off the timeline, so the band never silently squashes.
  void shiftKeyframes(String id, List<int> frames, int delta) {
    if (delta == 0 || frames.isEmpty) return;
    var element = _document.elementById(id);
    var track = element?.track;
    if (element == null || track == null) return;

    var moving = [
      for (var frame in frames)
        if (track.keyAt(frame) != null) track.keyAt(frame)!,
    ];
    if (moving.length != frames.length) return;
    for (var key in moving) {
      var at = key.frame + delta;
      if (at < 0 || at > _document.frames - 1) return;
    }

    var next = track;
    for (var key in moving) {
      next = next.withoutFrame(key.frame);
    }
    for (var key in moving) {
      next = next.withKey(key.copyWith(frame: key.frame + delta));
    }
    replaceElement(element.withBase(track: next));
  }

  /// keyedSpan is the stretch [e]'s keyed movement runs over -- its first
  /// key to its last -- and how many keys, or null when its keys move
  /// nothing. Drawn on the timeline as a Moves clip.
  ({int from, int to, int keys})? keyedSpan(CanvasElement e) => elementKeyedSpan(e);

  /// retimeKeys moves and stretches element [id]'s keys from [from] to [to]
  /// onto [newFrom] to [newTo], each in proportion: a Moves clip dragged
  /// (the same length) or stretched by an end. Keys outside are kept; two
  /// keys landing on one frame keep the later. Frames stay on the canvas.
  void retimeKeys(String id, int from, int to, int newFrom, int newTo, {bool transient = false}) {
    var e = _document.elementById(id);
    var track = e?.track;
    if (e == null || track == null || to < from) return;
    var last = math.max(0, _document.frames - 1);
    newFrom = newFrom.clamp(0, last);
    newTo = newTo.clamp(newFrom, last);
    int place(int f) => to == from
        ? newFrom
        : (newFrom + (f - from) * (newTo - newFrom) / (to - from)).round();
    var kept = [
      for (var k in track.keys)
        if (k.frame < from || k.frame > to) k,
    ];
    var moved = [
      for (var k in track.keys)
        if (k.frame >= from && k.frame <= to) k.copyWith(frame: place(k.frame)),
    ];
    var next = ElementTrack([
      for (var k in kept)
        if (!moved.any((m) => m.frame == k.frame)) k,
      ...{for (var m in moved) m.frame: m}.values,
    ]);
    replaceElement(e.withBase(track: next), transient: transient);
  }

  /// setKeyframeEasing writes how the element travels *out* of a keyframe:
  /// easing belongs to the keyframe it leaves, so copied keyframes keep it.
  /// [all] sets every keyframe on the element; [channel] narrows that to
  /// keyframes carrying one thing (a counter's number, say), leaving a move
  /// laid by hand alone.
  void setKeyframeEasing(
    CanvasElement element,
    KeyframeEasing easing, {
    bool all = false,
    String? channel,
  }) {
    var track = element.track;
    if (track == null) return;
    var next = track;
    for (var key in track.keys) {
      if (!all && key.frame != _frame) continue;
      if (channel != null && !key.values.containsKey(channel)) continue;
      next = next.withKey(key.copyWith(easing: easing));
    }
    if (identical(next, track)) return;
    replaceElement(element.withBase(track: next));
  }

  /// withoutOwnPreset is [e] with its own arrival (or way out) removed and
  /// that setting back to None, so the next preset is laid afresh.
  CanvasElement withoutOwnPreset(CanvasElement e, MotionKind kind) {
    var arrive = kind == MotionKind.arrive;
    var out = withoutOwn(e, kind);
    if (out is TextElement) {
      return out.copyWith(
          animation: out.animation.copyWith(
              preset: arrive ? TextAnimationPreset.none : null,
              exit: arrive ? null : TextAnimationPreset.none));
    }
    if (out is ChartElement) {
      return out.copyWith(
          animation: out.animation.copyWith(
              preset: arrive ? ChartAnimationPreset.none : null,
              exit: arrive ? null : ChartAnimationPreset.none));
    }
    if (!CanvasController.animates(out)) return out;
    var was = CanvasController.elementAnimationOf(out);
    return CanvasController._withElementAnimation(
        out,
        arrive
            ? was.copyWith(preset: ElementAnimationPreset.none)
            : was.copyWith(exit: ElementAnimationPreset.none));
  }

  /// withTrackOrNone is [element] with [next] as its keyframes, or none at
  /// all if [next] is empty, so no empty track is saved.
  CanvasElement withTrackOrNone(CanvasElement element, ElementTrack next) =>
      next.isEmpty
          ? element.withBase(clearTrack: true)
          : element.withBase(track: next);

  // ---- the Chain's Keyframes card ----------------------------------------

  /// keyframeTarget is what the Keyframes card edits, or null: nothing
  /// picked, or what is picked moved by a path, whose points are its timing.
  KeyframeTarget? get keyframeTarget {
    var team = focusedTeam;
    var index = focusedPlayer;
    if (team != null && index != null && index < team.players.length) {
      if (pathDriving(team.id, playerIndex: index) != null) return null;
      var spot = team.players[index];
      var teamName = team.base.name.isEmpty ? team.id : team.base.name;
      return KeyframeTarget(
          "$teamName · ${spot.name}", "Team", spot.track ?? ElementTrack.empty,
          player: index);
    }
    var e = selected;
    if (e == null) return null;
    var name = e.base.name.isEmpty ? e.id : e.base.name;
    if (e is PathElement) {
      return KeyframeTarget(name, "Path",
          ElementTrack([for (var n in e.nodes) Keyframe(frame: n.frame)]),
          points: true);
    }
    if (pathDriving(e.id) != null) return null;
    return KeyframeTarget(name, e.kind.label, e.track ?? ElementTrack.empty);
  }

  /// writeTargetTrack puts [track] back on the Keyframes card's target, or
  /// no track if it is empty. Not for a path, whose points are written by
  /// moveTargetKeyframes.
  void writeTargetTrack(ElementTrack track) {
    var team = focusedTeam;
    var index = focusedPlayer;
    if (team != null && index != null && index < team.players.length) {
      var spot = team.players[index];
      replaceElement(team.withPlayer(
          index,
          track.isEmpty
              ? spot.copyWith(clearTrack: true)
              : spot.copyWith(track: track)));
      return;
    }
    var e = selected;
    if (e == null || e is PathElement) return;
    replaceElement(withTrackOrNone(e, track));
  }

  /// moveTargetKeyframes moves the keyframes at [frames] by [by], keeping
  /// their spacing: all of them, or none (returning false) where one would
  /// land on another keyframe or off the scene.
  bool moveTargetKeyframes(List<int> frames, int by) {
    var t = keyframeTarget;
    if (t == null || frames.isEmpty) return false;
    if (by == 0) return true;
    var moving = frames.toSet();
    var last = _document.frames - 1;
    var rest = {
      for (var k in t.track.keys)
        if (!moving.contains(k.frame)) k.frame
    };
    for (var f in moving) {
      var to = f + by;
      if (to < 0 || to > last || rest.contains(to)) return false;
    }
    var e = selected;
    if (t.points && e is PathElement) {
      // One point at a time, the far end first, so none passes another.
      var order = moving.toList()..sort();
      if (by > 0) order = order.reversed.toList();
      var path = e;
      for (var f in order) {
        var i = path.nodeIndexAtFrame(f);
        if (i == null) return false;
        path = path.retimeNode(i, f + by);
      }
      replaceElement(path);
      applyPathFollow(path);
      return true;
    }
    var next = t.track;
    var keys = [
      for (var f in moving)
        if (t.track.keyAt(f) case var k?) k
    ];
    for (var k in keys) {
      next = next.withoutFrame(k.frame);
    }
    for (var k in keys) {
      next = next.withKey(k.copyWith(frame: k.frame + by));
    }
    writeTargetTrack(next);
    return true;
  }

  /// removeTargetKeyframes deletes the keyframes at [frames] (a path's
  /// points there).
  void removeTargetKeyframes(Iterable<int> frames) {
    var t = keyframeTarget;
    if (t == null) return;
    var e = selected;
    if (t.points && e is PathElement) {
      var path = e;
      for (var f in frames.toList()..sort((a, b) => b - a)) {
        var i = path.nodeIndexAtFrame(f);
        if (i != null) path = path.withoutNode(i);
      }
      replaceElement(path);
      applyPathFollow(path);
      return;
    }
    var next = t.track;
    for (var f in frames) {
      next = next.withoutFrame(f);
    }
    writeTargetTrack(next);
  }

  /// toggleTargetKeyframe is the card's diamond: removes the keyframe at the
  /// playhead, or adds one holding the pose there (a point, on a path). Its
  /// values are set in the element's settings, or in Curves.
  void toggleTargetKeyframe() {
    var t = keyframeTarget;
    if (t == null) return;
    var e = selected;
    if (t.points && e is PathElement) {
      var i = e.nodeIndexAtFrame(_frame);
      var next = i == null ? e.insertAtFrame(_frame) : e.withoutNode(i);
      if (identical(next, e)) return;
      replaceElement(next);
      applyPathFollow(next);
      return;
    }
    if (t.track.keyAt(_frame) != null) {
      writeTargetTrack(t.track.withoutFrame(_frame));
    } else {
      writeTargetTrack(t.track.withKey(t.track.isEmpty
          ? Keyframe(frame: _frame)
          : t.track.at(_frame).copyWith(frame: _frame)));
    }
  }

  // ---- marks: a key on one row of the Keys strip, or in the Curves -------

  /// _markOwner is whose keys the marks picked are: the element the Keys
  /// strip edits, or the team's player.
  String? get _markOwner {
    var team = focusedTeam;
    var index = focusedPlayer;
    if (team != null && index != null) return "${team.id}#$index";
    return selected?.id;
  }

  /// pickedMarks are the keys picked on the Keys strip or in the Curves, of
  /// what they edit now: none once another element is picked. Kept here, not
  /// in either, so a drag on the canvas can move them (see
  /// pickedLocationFrames) and they outlive the strip being rebuilt.
  Set<KeyMark> get pickedMarks {
    var owner = _markOwner;
    if (owner != _keyframes.marksOf) {
      _keyframes.marksOf = owner;
      _keyframes.marks.clear();
    }
    return _keyframes.marks;
  }

  set pickedMarks(Iterable<KeyMark> marks) {
    var now = {...marks};
    pickedMarks
      ..clear()
      ..addAll(now);
  }

  /// pickedLocationFrames are the frames of the Location keys picked on
  /// [id], where there are two or more: a drag of it on the canvas moves them
  /// all, so a keyed path is moved whole rather than given a key more.
  List<int>? pickedLocationFrames(String id) {
    if (_markOwner != id || _keyframes.marksOf != id) return null;
    var frames = [
      for (var m in _keyframes.marks)
        if (m.row == KeyProp.location.name || m.row == allRow) m.frame
    ];
    var track = _document.elementById(id)?.track;
    if (track == null) return null;
    frames = [
      for (var f in frames)
        if (track.keyAt(f)?.pinsProp(KeyProp.location) ?? false) f
    ];
    return frames.length >= 2 ? frames : null;
  }

  /// targetRows are the Keys strip's rows for what it edits: a path's points
  /// are one row.
  List<String> get targetRows {
    var t = keyframeTarget;
    if (t == null) return const [];
    if (t.points) return t.track.isEmpty ? const [] : const [allRow];
    return t.track.rows;
  }

  /// moveTargetMarks moves [marks] [by] frames, keeping their spacing: all
  /// of them, or none (false) where one would land on a key of its own row
  /// or off the scene.
  bool moveTargetMarks(Iterable<KeyMark> marks, int by) {
    var t = keyframeTarget;
    if (t == null) return false;
    if (t.points) {
      return moveTargetKeyframes({for (var m in marks) m.frame}.toList(), by);
    }
    var next = t.track.moveMarks(marks, by, last: _document.frames - 1);
    if (next == null) return false;
    if (!identical(next, t.track)) writeTargetTrack(next);
    return true;
  }

  /// removeTargetMarks takes [marks] away; a keyframe left holding nothing
  /// goes with them.
  void removeTargetMarks(Iterable<KeyMark> marks) {
    var t = keyframeTarget;
    if (t == null) return;
    if (t.points) {
      removeTargetKeyframes({for (var m in marks) m.frame});
      return;
    }
    writeTargetTrack(t.track.withoutMarks(marks));
  }

  /// toggleTargetRow is a double-click on [row]: its key at the playhead
  /// taken away, or laid there holding what the row has on that frame.
  void toggleTargetRow(String row) {
    var t = keyframeTarget;
    if (t == null) return;
    if (t.points || row == allRow && t.track.isEmpty) {
      toggleTargetKeyframe();
      return;
    }
    writeTargetTrack(t.track.toggled(row, _frame));
  }

  /// copyTargetMarks keeps [marks], relative to the first, to paste at the
  /// playhead -- on this element or another -- and returns how many.
  int copyTargetMarks(Iterable<KeyMark> marks) {
    var t = keyframeTarget;
    if (t == null || t.points) return 0;
    var copied = t.track.copyMarks(marks);
    if (copied.isEmpty) return 0;
    _KeyframeState.copied = copied;
    _KeyframeState.copiedLast = true;
    return {
      for (var m in marks)
        if (t.track.keyAt(m.frame) case var k?
            when TrackMarks.pinsRow(k, m.row))
          m
    }.length;
  }

  /// hasCopiedKeys is whether there are keys to paste.
  bool get hasCopiedKeys => _KeyframeState.copied.isNotEmpty;

  /// pastesKeys is whether a paste (⌘V anywhere on the page) lays keys
  /// rather than elements: keys were copied after any element was, and
  /// something is picked to have them.
  bool get pastesKeys =>
      _KeyframeState.copiedLast &&
      hasCopiedKeys &&
      (keyframeTarget?.points == false || _keyedSelection.isNotEmpty);

  /// _keyedSelection are the elements picked that keys can be pasted onto:
  /// a path's are its points, and an element a path drives has its points.
  List<CanvasElement> get _keyedSelection => [
        for (var e in selectedElements)
          if (e is! PathElement && pathDriving(e.id) == null) e
      ];

  /// pasteTargetMarks lays the copied keys from the playhead, keeping their
  /// spacing, over whatever is there (the same properties replaced, the rest
  /// kept), on what the Keys strip edits -- or, with several elements
  /// picked, on each. The marks laid on the first, or why not.
  (List<KeyMark>, String?) pasteTargetMarks() {
    var copied = _KeyframeState.copied;
    if (copied.isEmpty) return (const [], null);
    var at = _frame;
    if (at + copied.last.$1 > _document.frames - 1) {
      return (const [], "There is not room for that before the scene ends.");
    }
    var frames = {for (var (offset, _) in copied) at + offset};
    List<KeyMark> landedOn(ElementTrack track) => [
          for (var r in track.rows)
            for (var f in frames)
              if (track.keyAt(f) case var k? when TrackMarks.pinsRow(k, r))
                (row: r, frame: f)
        ];
    var t = keyframeTarget;
    if (t != null && !t.points) {
      var next = t.track.pasted(copied, at);
      writeTargetTrack(next);
      return (landedOn(next), null);
    }
    var many = _keyedSelection;
    if (many.isEmpty) {
      return (const [], "Pick an element to paste the keys onto.");
    }
    var doc = _document;
    for (var e in many) {
      doc = doc.withElement(e.withBase(
          track: (e.track ?? ElementTrack.empty).pasted(copied, at)));
    }
    apply(doc);
    return (const [], null);
  }

  /// easeTargetKeyframes sets how each keyframe at [frames] eases to the
  /// next.
  void easeTargetKeyframes(Iterable<int> frames, KeyframeEasing easing) {
    var t = keyframeTarget;
    if (t == null || t.points) return;
    var next = t.track;
    for (var f in frames) {
      if (t.track.keyAt(f) case var k?) {
        next = next.withKey(k.copyWith(easing: easing));
      }
    }
    writeTargetTrack(next);
  }

  /// staggerArrivals has elements [ids] arrive [gap] frames apart, left to
  /// right or, [downwards], top to bottom. The first keeps its timing; the
  /// rest have their keyframes shifted to start [gap] after the one before.
  void staggerArrivals(List<String> ids, int gap, {bool downwards = false}) {
    var rate = math.max(1, _document.frameRate);
    // Its arrival's start; or, with none, its first keyframe or clip.
    int? arrivalOf(CanvasElement e) {
      if (ownSpan(e, MotionKind.arrive, rate) case (var at, _)) return at;
      var keys = e.base.track?.keys ?? const <Keyframe>[];
      if (keys.isNotEmpty) return keys.first.frame;
      var placed = e.base.motion.placed;
      if (placed.isEmpty) return null;
      return (placed.map((p) => p.start).reduce(math.min) * rate).round();
    }

    var picked = [
      for (var id in ids)
        if (_document.elementById(id) case var e? when arrivalOf(e) != null) e,
    ];
    if (picked.length < 2) return;
    picked.sort((a, b) => downwards
        ? a.base.y.compareTo(b.base.y)
        : a.base.x.compareTo(b.base.x));

    var first = arrivalOf(picked.first)!;
    var next = _document;
    for (var (i, e) in picked.indexed) {
      var by = first + i * gap - arrivalOf(e)!;
      if (by == 0) continue;
      // Keyframes and clips alike: whatever it does moves with it.
      var track = e.base.track;
      next = next.withElement(e.withBase(
          track: track == null || track.isEmpty ? track : _shifted(track, by),
          motion: e.base.motion.shiftedBy(by / rate)));
    }
    apply(next);
  }

  /// _runStartOf is where [id]'s frames count from: its scene's start, or 0.
  int _runStartOf(String id) {
    for (var (i, scene) in _document.allScenes.indexed) {
      if (scene.elements.any((e) => e.id == id)) {
        return _document.hasScenes ? _document.startOfScene(i) : 0;
      }
    }
    return 0;
  }
}

/// exitHoldSeconds is how long something is up between its arrival and a
/// new exit laid for it.
const double exitHoldSeconds = 2;

/// newExitSpan is where a new exit [span] frames long goes after an arrival
/// ending at [entranceEnds]: exitHoldSeconds after it, so what arrives is
/// up long enough to read, or at the scene's end where it is too short.
(int, int) newExitSpan(int entranceEnds, int span, CanvasDocument document) {
  var last = math.max(1, document.frames - 1);
  var from = entranceEnds + 1 + (exitHoldSeconds * document.frameRate).round();
  if (from + span <= last) return (from, from + span);
  var to = last;
  from = math.max(entranceEnds + 1, to - span);
  if (from >= to) from = math.max(0, to - 1);
  return (from, to);
}

/// _KeyframeState is what CanvasKeyframes keeps between calls, here beside the code that
/// uses it. The controller holds one, as _keyframes; most fields are read and
/// set through CanvasKeyframes's getters and setters above, which say what each is.
class _KeyframeState {
  /// copied are the keys last copied on the Keys strip or in the Curves,
  /// each holding only what was copied and relative to the first: see
  /// copyTargetMarks. The app's, as the element clipboard is, so they paste
  /// into another canvas too.
  static List<(int, Keyframe)> copied = const [];

  /// copiedLast is whether keys were copied after any element was: what a
  /// paste anywhere on the page lays (see pastesKeys).
  static bool copiedLast = false;

  /// marks are the keys picked, of [marksOf]: see pickedMarks.
  final Set<KeyMark> marks = {};
  String? marksOf;

  final Set<String> anchorsShown = {};
}
