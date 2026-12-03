part of 'canvas_stage.dart';

// The 3D stage's gizmo, and steering the view: scrolling, pinching and zooming.
// The gestures that take a camera or the gizmo are here too: a 3D stage's
// camera orbited or panned, parallax scenery panned, a part of the gizmo
// dragged. Part of CanvasStageState: its fields, lifecycle and build are in
// canvas_stage.dart.

extension Stage3dView on CanvasStageState {
  /// _gizmoReach is how near a part, in page units, the pointer must be.
  double get _gizmoReach => 9 / _scaleOrOne;

  /// _gizmo is the gizmo on the lone selected staged element, or null.
  StageGizmo? _gizmo() {
    if (!controller.showHelpers || controller.canvasLive) {
      return null;
    }
    if (controller.selection.length != 1) return null;
    var e = document.elementById(controller.selection.first);
    if (e == null || e.locked || e.base.spot == null) return null;
    var at = stagedIn(document, e, controller.frame);
    if (at == null) return null;
    return StageGizmo.of(e, at, controller.stageTool, _scale);
  }

  /// _pressGizmo takes a press of the primary button on a part of the
  /// gizmo, to drag it. Another button goes on to what it does elsewhere:
  /// the middle one pans the view, or with the page locked the camera.
  bool _pressGizmo(PointerDownEvent event, Offset doc) {
    if (event.buttons != kPrimaryButton) return false;
    var g = _gizmo();
    if (g == null) return false;
    var part = g.hit(doc, _gizmoReach);
    if (part == null) return false;
    _gesture = _GizmoDrag(
        gizmo: g, part: part, from: doc, elementId: controller.selection.first);
    controller.beginInteraction();
    setState(() => _gizmoHot = part);
    return true;
  }

  /// _gizmoLetGo lights, once a part held is let go with the pointer at
  /// [at], what of the gizmo a mouse is over, as its hover would. A touch
  /// or a pen lifts away and has no hover to put it out, so nothing is lit.
  void _gizmoLetGo(Offset? at) {
    GizmoPart? hot;
    if (at != null && _pointer?.kind == PointerDeviceKind.mouse) {
      hot = _gizmo()?.hit(_toDocument(at), _gizmoReach);
    }
    setState(() => _gizmoHot = hot);
  }

  /// _pressLockedStage takes the stage's camera, with the page locked, for a
  /// press on the stage itself (not on anything standing on it) or the
  /// middle button anywhere: a drag orbits; shifted, or middle, it pans.
  bool _pressLockedStage(PointerDownEvent event, Offset doc) {
    if (!controller.pageLocked) return false;
    var s = controller.steeredStage;
    if (s == null || s.locked) return false;
    var middle = event.buttons == kMiddleMouseButton;
    if (!middle) {
      var hit = _hitElement(doc);
      var onStage = hit == null ||
          hit is StageElement ||
          (hit is BackgroundElement && hit.isStage);
      if (!onStage) return false;
    }
    var from = s.cameraAt(controller.frame);
    // Only the primary button's still press is a click on nothing.
    var primary = event.buttons == kPrimaryButton;
    _gesture = middle || HardwareKeyboard.instance.isShiftPressed
        ? _StagePan(s.id, from, event.localPosition, clickClears: primary)
        : _StageOrbit(s.id, from, event.localPosition, clickClears: primary);
    controller.beginInteraction();
    return true;
  }

  void _steering() {
    if (_steerTimer == null) controller.beginInteraction();
    _steerTimer?.cancel();
    _steerTimer = Timer(const Duration(milliseconds: 350), () {
      _steerTimer = null;
      controller.endInteraction();
    });
  }

  /// _steerByScroll is the wheel or two fingers with the page locked on a
  /// stage: orbit, Shift to pan, Command or Control (a pinch, to the wheel)
  /// to zoom.
  void _steerByScroll(PointerScrollEvent event) {
    if (!controller.onStage3d) return;
    var keys = HardwareKeyboard.instance;
    var d = event.scrollDelta;
    _steering();
    if (keys.isControlPressed || keys.isMetaPressed) {
      controller.dollyBy(math.exp(d.dy * 0.01), transient: true);
    } else if (keys.isShiftPressed) {
      controller.panCameraBy(-d / _scaleOrOne, transient: true);
    } else {
      controller.orbitBy(-d.dx * 0.4, -d.dy * 0.4, transient: true);
    }
  }

  /// _scrollPhysics holds the page still while locked or over code.
  ScrollPhysics? get _scrollPhysics =>
      controller.pageLocked || _codeOver != null
          ? const NeverScrollableScrollPhysics()
          : null;

  void _onScroll(PointerScrollEvent event) {
    // While reframing, the wheel zooms the picture, not the view: drag to
    // choose what is in shot, scroll to choose how much.
    if (_framing != null) {
      var framed = document.elementById(_framing!);
      if (framed is ImageElement) {
        controller.beginInteraction();
        controller.replaceElement(
            framed.copyWith(
                framing: framed.framing.copyWith(
                    zoom: framed.framing.zoom *
                        (event.scrollDelta.dy > 0 ? 0.94 : 1.06))),
            transient: true);
        _wheelRests?.cancel();
        _wheelRests =
            Timer(const Duration(milliseconds: 400), controller.endInteraction);
        return;
      }
    }

    // A slide more sideways than up or down pans: two fingers on a pen
    // display's glass arrive as scrolls, not as a trackpad's pan.
    var d = event.scrollDelta;
    if (d.dx.abs() > d.dy.abs()) {
      _setPan(_clampedPan - d);
      return;
    }
    // About the pointer, so the corner scrolled in on stays put; by as much
    // as it scrolled, so a pen display's run of small scrolls zooms as
    // smoothly as a wheel's click does (not a tenth per scroll, which ran
    // the view down to its smallest in a moment).
    _zoomAbout(event.localPosition, controller.zoom * scrollZoomFactor(d.dy));
  }

  /// _zoomAbout zooms to [zoom], keeping the page point under [stage] put.
  void _zoomAbout(Offset stage, double zoom,
      {Offset? doc, Offset? pan, double? scale}) {
    var under = doc ?? _toDocument(stage);
    var was = pan ?? _clampedPan;
    var before = scale ?? _scale;
    controller.zoom = zoom;
    var after = _view.fitScale * controller.zoom;
    var middle = Offset(document.size.width / 2, document.size.height / 2);
    var next = was + (under - middle) * (before - after);
    controller.pan = next;
  }

  void _onPinchStart(PointerPanZoomStartEvent e) {
    _codePinch = _codePaneAt(_toDocument(e.localPosition));
    // Locked, the page does not zoom: on a stage the fingers steer the camera
    // instead (see _onPinchUpdate).
    if (controller.pageLocked) {
      _pinchScale = 1;
      return;
    }
    var box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    _pinch = _Pinch(
      zoom: controller.zoom,
      pan: _clampedPan,
      scale: _scale,
      turn: controller.viewTurn,
      doc: _toDocument(e.localPosition),
      at: e.localPosition,
      screen: box.globalToLocal(e.position),
      position: e.position,
    );
  }

  /// _onPinchUpdate is two fingers on the page: sliding, they move it;
  /// spreading or closing, they zoom it; twisting, they turn the view -- all
  /// about the page point they landed on, which stays under them.
  void _onPinchUpdate(PointerPanZoomUpdateEvent e) {
    if (_codePinch case var at? when (e.scale - 1).abs() < 0.01) {
      _scrollCodeBy(at, -e.panDelta.dy);
      return;
    }
    if (controller.pageLocked) {
      if (!controller.onStage3d) return;
      _steering();
      var spread = e.scale / (_pinchScale == 0 ? 1 : _pinchScale);
      _pinchScale = e.scale;
      if ((spread - 1).abs() > 0.002) {
        controller.dollyBy(1 / spread, transient: true);
      } else if (HardwareKeyboard.instance.isShiftPressed) {
        controller.panCameraBy(e.panDelta / _scaleOrOne, transient: true);
      } else {
        controller.orbitBy(e.panDelta.dx * 0.4, e.panDelta.dy * 0.4,
            transient: true);
      }
      return;
    }
    // The stage's alone, not the scroll views' (see _scrolling): they
    // waited for a slide to go a way along one direction, and fought the
    // pinch for the view, so it jumped about.
    var p = _pinch;
    if (p == null ||
        !e.scale.isFinite ||
        e.scale <= 0 ||
        !e.rotation.isFinite) {
      return;
    }
    var step = e.scale / p.lastScale;
    var twist = e.rotation - p.lastRotation;
    twist = math.atan2(math.sin(twist), math.cos(twist));
    // Where the fingers are: a trackpad's pointer stays put and says how
    // far they have moved in pan.
    var fingers = e.position + e.pan;
    var moved = fingers - p.lastPosition;
    p.lastScale = e.scale;
    p.lastRotation = e.rotation;
    p.lastPosition = fingers;
    // A leap in one step is a finger landing or lifting, not the fingers
    // moving: the place between them, their spread and their angle all jump.
    // Skipped, the pinch carries on from the next step as it was. Only a
    // real leap: a pen display's steps are coarse, and a step left out is
    // a judder.
    if (step > _Pinch.leap ||
        step < 1 / _Pinch.leap ||
        moved.distance > _Pinch.leapPixels ||
        twist.abs() > _Pinch.leapTurn) {
      return;
    }
    p.spread *= step;
    p.twist += twist;
    p.moved += moved;
    // Spread or turned a little, it is not yet a zoom or a turn: two fingers
    // sliding never quite hold apart or square. Each starts from where it
    // was found, so the view does not jump by the allowance, and catches up
    // over the next few steps.
    var log = math.log(p.spread);
    if (p.zoomedFrom == null && log.abs() > _Pinch.zoomAllowance) {
      p.zoomedFrom = log;
    }
    if (p.turnedFrom == null && p.twist.abs() > _Pinch.turnAllowance) {
      p.turnedFrom = p.twist;
    }
    p.toZoom = log - (p.zoomedFrom ?? log);
    p.toTurn = p.twist - (p.turnedFrom ?? p.twist);
    p.toMove = p.moved;
    if (p.zoomedFrom case var from?) p.zoomedFrom = from * _Pinch.catchUp;
    if (p.turnedFrom case var from?) p.turnedFrom = from * _Pinch.catchUp;
    p.history.add((e.timeStamp, log, p.twist, p.moved));
    _askPinchFrame(p);
  }

  /// _askPinchFrame has the view follow the fingers at the next frame: once
  /// a frame however many steps came in it, which a pen display sends
  /// unevenly.
  void _askPinchFrame(_Pinch p) {
    if (p.frameAsked) return;
    p.frameAsked = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      p.frameAsked = false;
      if (!mounted || !identical(_pinch, p)) return;
      // Eased a little toward the fingers: a pen display's steps come
      // unevenly, and the view went with each jolt.
      bool near(double a, double b, double by) => (a - b).abs() < by;
      p.atZoom += (p.toZoom - p.atZoom) * _Pinch.ease;
      p.atTurn += (p.toTurn - p.atTurn) * _Pinch.ease;
      p.atMove += (p.toMove - p.atMove) * _Pinch.ease;
      var still = near(p.atZoom, p.toZoom, 1e-4) &&
          near(p.atTurn, p.toTurn, 1e-4) &&
          (p.atMove - p.toMove).distance < 0.05;
      if (still) {
        p.atZoom = p.toZoom;
        p.atTurn = p.toTurn;
        p.atMove = p.toMove;
      }
      _pinchShow(p);
      if (!still) _askPinchFrame(p);
    });
  }

  /// _pinchShow puts the view where the pinch has it: zoomed and turned
  /// about the page point the fingers landed on, held under them wherever
  /// they have moved to.
  void _pinchShow(_Pinch p) {
    var zoom = (p.zoom * math.exp(p.atZoom)).clamp(minZoom, maxZoom);
    var turn = p.turn + p.atTurn;
    var middle = _window.center(Offset.zero);
    // Where a point on the window is on the page laid out unturned.
    Offset unturned(Offset at, double t) => _turned(at - middle, -t);
    var shift =
        unturned(p.screen + p.atMove, turn) - unturned(p.screen, p.turn);
    var after = _view.fitScale * zoom;
    var middleOfPage =
        Offset(document.size.width / 2, document.size.height / 2);
    var pan = p.pan + shift + (p.doc - middleOfPage) * (p.scale - after);
    controller.setView(zoom: zoom, pan: pan, turn: turn);
    // Scrolled there now, before the frame is built: see
    // StageScroll.jumpExactly.
    _scroller.jumpExactly(_scrollForNow());
  }

  void _onPinchEnd(PointerPanZoomEndEvent e) {
    var p = _pinch;
    _pinch = null;
    if (p != null) {
      _settlePinch(p);
      // Drawn properly again, now the fingers are off (see _liveOnStage).
      setState(() {});
    }
    _codePinch = null;
  }

  /// _settlePinch puts the view where the fingers left it, without the
  /// easing still to go -- or as it was just before they lifted, where it
  /// leapt as they did: one finger off the glass before the other reads as
  /// the fingers closing, or moving, all at once. And a turn near square is
  /// squared.
  void _settlePinch(_Pinch p) {
    var rawZoom = math.log(p.spread), rawTurn = p.twist;
    p.toMove = p.moved;
    var h = p.history;
    if (h.length >= 3) {
      var end = h.last.$1;
      (Duration, double, double, Offset)? at(Duration back) {
        for (var i = h.length - 1; i >= 0; i--) {
          if (end - h[i].$1 >= back) return h[i];
        }
        return null;
      }

      var before = at(_Pinch.lift), earlier = at(_Pinch.lift * 2);
      if (before != null) {
        var last = h.last;
        var late = (last.$2 - before.$2).abs(),
            steady = earlier == null ? 0.0 : (before.$2 - earlier.$2).abs();
        var lateMove = (last.$4 - before.$4).distance;
        var steadyMove =
            earlier == null ? 0.0 : (before.$4 - earlier.$4).distance;
        if ((late > 0.06 && late > steady * 3 + 0.02) ||
            (lateMove > 40 && lateMove > steadyMove * 3 + 10)) {
          rawZoom = before.$2;
          rawTurn = before.$3;
          p.toMove = before.$4;
        }
      }
    }
    // Where the fingers left it, whatever was still to catch up.
    p.toZoom = p.zoomedFrom == null ? 0 : rawZoom;
    p.toTurn = p.turnedFrom == null ? 0 : rawTurn;
    var turn = p.turn + p.toTurn;
    var square = (turn / (math.pi / 2)).round() * (math.pi / 2);
    if ((turn - square).abs() < 0.07) p.toTurn = square - p.turn;
    p.atZoom = p.toZoom;
    p.atTurn = p.toTurn;
    p.atMove = p.toMove;
    _pinchShow(p);
  }
}

/// _StageCameraDrag is a 3D stage's camera taken by a drag: with Option
/// held anywhere on the stage, or, with the page locked, by a press on the
/// stage itself or the middle button anywhere. One undo step, opened as it
/// begins. Its travel is measured on the stage, in pixels.
sealed class _StageCameraDrag extends StageGesture {
  _StageCameraDrag(this.stageId, this.from, this.start,
      {required this.clickClears});

  /// stageId is the stage whose camera it is.
  final String stageId;

  /// from is the camera when the press began, which every step works from.
  final StageCamera from;

  /// start is where the press began, in stage pixels.
  final Offset start;

  /// clickClears is whether a click (the press let go without travelling)
  /// is a click on nothing, which clears the selection: for a press of the
  /// primary button that took the camera because the page is locked. The
  /// middle button pans, and Option takes the camera over what is there.
  final bool clickClears;

  @override
  bool get opensUndoStep => true;

  @override
  bool get waitsToTravel => true;

  @override
  MouseCursor get cursor => SystemMouseCursors.grabbing;

  @override
  void release(CanvasStageState stage, Offset at,
      {required bool travelled, required bool clicked}) {
    if (!clickClears || !clicked) return;
    // The camera's step is closed first: letting go of the selection can
    // finish editing a drawing, which changes the document, and that is
    // not the camera's to take back.
    stage.controller.endInteraction();
    stage.controller.clearSelection();
  }

  @override
  void cancel(CanvasStageState stage) {}
}

/// _StageOrbit is a 3D stage's camera swung round it: across turns it,
/// down looks from higher.
class _StageOrbit extends _StageCameraDrag {
  _StageOrbit(super.stageId, super.from, super.start,
      {required super.clickClears});

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) {
    var c = stage.controller;
    if (c.stageOf(stageId) case var s?) {
      var d = at - start;
      var yaw = from.yaw + d.dx * CanvasOrbitPad.degreesPerPixel * 0.5;
      var pitch = (from.pitch + d.dy * CanvasOrbitPad.degreesPerPixel * 0.5)
          .clamp(-10.0, 89.0);
      c.putStage(
          c.stageFilmed(
              s, from.copyWith(yaw: (yaw * 10).round() / 10, pitch: pitch)),
          transient: true);
    }
  }
}

/// _StagePan is a 3D stage's camera slid sideways and up, by a shifted or
/// middle-button drag. Only the page locked begins one.
class _StagePan extends _StageCameraDrag {
  _StagePan(super.stageId, super.from, super.start,
      {required super.clickClears});

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) {
    var c = stage.controller;
    if (c.stageOf(stageId) case var s?) {
      var d = (at - start) / stage._scaleOrOne;
      c.putStage(c.stageFilmed(s, StageView(s.bounds, from).panned(d)),
          transient: true);
    }
  }
}

/// _ParallaxPan is parallax scenery's camera moved by an Option-drag on it.
/// One undo step, opened as it begins.
class _ParallaxPan extends StageGesture {
  _ParallaxPan(this.sceneryId, this.from, this.start);

  /// sceneryId is the scenery whose camera it is.
  final String sceneryId;

  /// from is the camera when the press began, which every step works from.
  final ParallaxCamera from;

  /// start is where the press began, in stage pixels.
  final Offset start;

  @override
  bool get opensUndoStep => true;

  @override
  bool get waitsToTravel => true;

  @override
  MouseCursor get cursor => SystemMouseCursors.grabbing;

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) {
    var c = stage.controller;
    if (c.parallaxOf(sceneryId) case var p?) {
      // Against the drag, in design units: dragging the scenery left moves
      // the camera right.
      var d = (at - start) / stage._scaleOrOne;
      c.putBackdrop(
          c.parallaxFilmed(
              p,
              from.copyWith(
                  x: (from.x - d.dx).roundToDouble(),
                  y: (from.y - d.dy).roundToDouble())),
          transient: true);
    }
  }

  @override
  void release(CanvasStageState stage, Offset at,
      {required bool travelled, required bool clicked}) {}

  @override
  void cancel(CanvasStageState stage) {}
}

/// _GizmoDrag is a part of the stage gizmo dragged, moving, turning or
/// sizing the element it is on (see StageGizmo.dragged), worked out from
/// where it stood when pressed. One undo step, opened as it begins. The
/// part held is drawn lit while it runs.
class _GizmoDrag extends StageGesture {
  _GizmoDrag(
      {required this.gizmo,
      required this.part,
      required this.from,
      required this.elementId});

  /// gizmo is the gizmo when it was pressed.
  final StageGizmo gizmo;

  /// part is the part held.
  final GizmoPart part;

  /// from is the page point taken.
  final Offset from;

  /// elementId is the element the gizmo is on.
  final String elementId;

  @override
  bool get opensUndoStep => true;

  @override
  bool get waitsToTravel => true;

  @override
  MouseCursor get cursor => SystemMouseCursors.grabbing;

  @override
  void move(CanvasStageState stage, Offset at, Offset doc) {
    var document = stage.document;
    if (document.elementById(elementId) case var e?) {
      var guides = document.guides;
      var snap = guides.stageSnap && stage._snapReach != null;
      var spot = gizmo.dragged(part, from, doc,
          pageScale: stage._scale,
          step: snap ? guides.stageStep : 0,
          turn: snap ? guides.stageTurn : 0);
      stage.controller
          .replaceElement(stage.controller.spotted(e, spot), transient: true);
    }
  }

  /// release lights what the pointer is over now, not the part it held:
  /// see _gizmoLetGo.
  @override
  void release(CanvasStageState stage, Offset at,
          {required bool travelled, required bool clicked}) =>
      stage._gizmoLetGo(at);

  @override
  void cancel(CanvasStageState stage) =>
      stage._gizmoLetGo(stage._pointer?.localPosition);
}

/// _turnedRoom is a box that covers [window] turned [angle] radians.
/// The same box at every angle, its side the window's diagonal: so a turn
/// moves only the picture, never the page's layout under it.
Size _turnedRoom(Size window, double angle) {
  var side =
      math.sqrt(window.width * window.width + window.height * window.height);
  return Size(side, side);
}

/// _turned is [v] turned [angle] radians clockwise (on the screen, y down).
Offset _turned(Offset v, double angle) {
  var c = math.cos(angle), sn = math.sin(angle);
  return Offset(v.dx * c - v.dy * sn, v.dx * sn + v.dy * c);
}

/// _Pinch is two fingers on the trackpad or a pen display's glass: the view
/// when they landed, and how far they have spread, turned and moved since,
/// added up step by step so a leap can be left out; and how far the view
/// has followed them.
class _Pinch {
  _Pinch({
    required this.zoom,
    required this.pan,
    required this.scale,
    required this.turn,
    required this.doc,
    required this.at,
    required this.screen,
    required Offset position,
  }) : lastPosition = position;

  /// leap, leapPixels and leapTurn are the most one step spreads (as a
  /// ratio), moves or turns the fingers: more is a finger landing or
  /// lifting.
  static const double leap = 1.5;
  static const double leapPixels = 200;
  static const double leapTurn = 0.8;

  /// zoomAllowance and turnAllowance are how far the fingers spread (as a
  /// log) or turn (radians) before it is a zoom or a turn.
  static const double zoomAllowance = 0.04;
  static const double turnAllowance = 0.10;

  /// catchUp is what is left of the allowance after each step, once a
  /// zoom or turn has begun.
  static const double catchUp = 0.8;

  /// ease is how much of the way to the fingers the view goes each frame.
  static const double ease = 0.6;

  /// lift is how long before the fingers left that the view is put back to
  /// when it leapt in that time (see _settlePinch).
  static const Duration lift = Duration(milliseconds: 60);

  final double zoom, scale, turn;
  final Offset pan, doc, at;

  /// screen is where the fingers landed on the window.
  final Offset screen;

  double lastScale = 1, lastRotation = 0;
  Offset lastPosition;

  double spread = 1, twist = 0;
  Offset moved = Offset.zero;
  double? zoomedFrom, turnedFrom;

  /// toZoom (a log), toTurn and toMove are where the fingers have the view;
  /// atZoom, atTurn and atMove where it has got to.
  double toZoom = 0, toTurn = 0, atZoom = 0, atTurn = 0;
  Offset toMove = Offset.zero, atMove = Offset.zero;
  bool frameAsked = false;

  /// history is where the fingers were at each step: when, spread (a log),
  /// turn and move.
  final List<(Duration, double, double, Offset)> history = [];
}
