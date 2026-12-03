part of 'canvas_stage.dart';

// The page and the screen: the view (stage_transform.dart) made from the
// controller, the document and the stage's layout, which says where a
// document point is drawn and which point a pointer is over; the scroll kept
// in step with it (stage_scroll.dart); and the selection's box. Part of
// CanvasStageState: its fields, lifecycle and build are in canvas_stage.dart.

extension StageCoordinates on CanvasStageState {
  /// _view is how the page sits in the window now: see StageTransform. Asked
  /// many times a frame, and the facing leaf it reads walks the document's
  /// scenes, so the last one made is kept while what it is made from holds.
  StageTransform get _view {
    var level = _level;
    var rest = (
      controller.fit,
      controller.zoom,
      controller.showOverspill,
      controller.previewAt != null,
      _visible,
      _viewport,
      level,
      _window,
    );
    if (_viewKept case ((var doc, var made), var known)
        when identical(doc, document) && made == rest) {
      return known;
    }
    var view = StageTransform.of(
      document,
      fit: rest.$1,
      zoom: rest.$2,
      overspill: rest.$3,
      previewing: rest.$4,
      visible: _visible,
      viewport: _viewport,
      level: level,
      window: _window == _visible ? null : _window,
    );
    _viewKept = ((document, rest), view);
    return view;
  }

  /// _level is a game scene's reach past the page, in document units, so it
  /// can be scrolled to; null if it fits, for a non-game, and during play.
  Rect? get _level {
    if (!document.game || controller.gaming || document.editingMaster) {
      return null;
    }
    // Asked several times a build: cached per document, frame and live clock.
    var key = (document, controller.frame, controller.liveMotion?.clock);
    if (_levelOf case (var k, var known)
        when identical(k.$1, key.$1) && k.$2 == key.$2 && k.$3 == key.$3) {
      return known;
    }
    var made = _levelNow();
    _levelOf = (key, made);
    return made;
  }

  Rect? _levelNow() {
    var page = Offset.zero & document.size.size;
    var reach = page;
    for (var e in document.elements) {
      // Sounds are kept off the canvas, and a backdrop fills the page.
      if (e is AudioElement || e is BackgroundElement) continue;
      // Where it is drawn, as StageHitTest.posed has it. Not through _hit:
      // its scale comes from the view this level is made into.
      reach = reach.expandToInclude(e.movedBoundsAt(controller.frame, document,
          live: controller.liveMotion));
    }
    return reach == page ? null : reach;
  }

  /// _facingPage is the page drawn beside the edited one, or null when it
  /// stands alone (scenes, facing pages off, a cover, the first leaf, or the
  /// master, which would otherwise look different by where it was opened
  /// from). See CanvasDocument.facingAt. The neighbour is only drawn.
  int? get _facingPage =>
      document.editingMaster ? null : document.facingAt(document.at);

  /// _pageRect is the page on screen: see StageTransform.pageRect.
  Rect get _pageRect => _view.pageRect;

  /// _scale is one document unit on screen: see StageTransform.scale.
  double get _scale => _view.scale;

  /// _tellControllerTheScale reports the fitted scale to the controller after
  /// the frame: notifying during layout is "setState called during build".
  void _tellControllerTheScale() {
    var found = _view.fitScale;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller.reportFitScale(found);
    });
  }

  /// _scrollForNow is the scroll that shows the view as the controller has
  /// it now, on the page as it will be laid out for it -- at the zoom just
  /// set, before the frame that lays it out.
  Offset _scrollForNow() {
    StageTransform at(Size viewport) => StageTransform.of(
          document,
          fit: controller.fit,
          zoom: controller.zoom,
          overspill: controller.showOverspill,
          previewing: controller.previewAt != null,
          visible: _visible,
          viewport: viewport,
          level: _level,
          window: _window == _visible ? null : _window,
        );
    return at(at(_viewport).contentSize).scrollFor(controller.pan);
  }

  /// _clampedPan is the view as CanvasController.pan holds it: the page's
  /// middle from the window's, in screen pixels.
  Offset get _clampedPan => _scroller.panOf(_view);

  /// _setPan moves the view as near [pan] as the page can be scrolled.
  void _setPan(Offset pan) {
    controller.pan = _scroller.moveTo(_view, pan);
  }

  /// _syncScroll scrolls to the view once the page is laid out at its size.
  void _syncScroll() {
    if (!mounted) return;
    _scroller.jumpTo(_view.scrollFor(controller.pan));
  }

  /// _scaleOrOne is a stage length's divisor: see StageTransform.scaleOrOne.
  double get _scaleOrOne => _view.scaleOrOne;

  /// _toDocument is stage point [stage] in document space.
  Offset _toDocument(Offset stage) => _view.toDocument(stage);

  /// _toStage is document point [doc] in stage space.
  Offset _toStage(Offset doc) => _view.toStage(doc);

  /// _onStage is [place] as a matrix of the stage's points: a widget laid
  /// at a part's rectangle on the stage (_toStageRect) and transformed by it
  /// about the stage's top left lands where the painter draws that part on
  /// this frame. The same turn, slant and size; the move scaled with the
  /// page. An element at rest leaves it as it is.
  Matrix4 _onStage(ElementPlace place) {
    var m = place.matrix.storage;
    var o = _toStage(Offset.zero);
    var (a, b, c, d) = (m[0], m[4], m[1], m[5]);
    // By columns, as Matrix4 is kept.
    return Matrix4.fromFloat64List(Float64List.fromList([
      a, c, 0, 0, //
      b, d, 0, 0, //
      0, 0, 1, 0, //
      m[12] * _scale + o.dx - (a * o.dx + b * o.dy),
      m[13] * _scale + o.dy - (c * o.dx + d * o.dy),
      0, 1,
    ]));
  }

  /// _turnedOnStage is a turn of [radians] about stage point [pivot], as a
  /// matrix of the stage's points.
  Matrix4 _turnedOnStage(Offset pivot, double radians) =>
      Matrix4.translationValues(pivot.dx, pivot.dy, 0)
        ..rotateZ(radians)
        ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);

  /// _toStageRect is document rect [doc] on the stage.
  Rect _toStageRect(Rect doc) => _view.toStageRect(doc);

  /// toDocumentPoint is a widget point in document space, for sidebar drops.
  Offset toDocumentPoint(Offset local) => _toDocument(local + _scrolled);

  /// pageRect is the canvas's frame in widget coordinates, for tests: the
  /// canvas is painted, so there is no render box to measure.
  @visibleForTesting
  Rect get pageRect => _pageRect.shift(-_scrolled);

  @visibleForTesting
  Rect get contentRect {
    var view = _view;
    return (view.origin & view.scaledSize).shift(-_scrolled);
  }

  /// spreadRect is the page and facing leaf's frame together, for tests.
  @visibleForTesting
  Rect get spreadRect => _view.viewRect.shift(-_scrolled);

  /// textFlowGrips is a selected text box's overflow dots, for tests.
  @visibleForTesting
  TextFlowGrips? get textFlowGrips => _flowGrips();

  /// textFlowLines is the chain links drawn, for tests.
  @visibleForTesting
  List<FlowLine> get textFlowLines => _flowLines();

  /// gizmo is the gizmo on the selected staged element, for tests.
  @visibleForTesting
  StageGizmo? get gizmo => _gizmo();

  /// toStagePoint is a document point on screen, for tests.
  @visibleForTesting
  Offset toStagePoint(Offset doc) => _toStage(doc) - _scrolled;

  /// handleAt is [handle] on screen, for tests: turned or slanted, it is off
  /// the box's corner.
  @visibleForTesting
  Offset handleAt(StageHandle handle) {
    var bounds = _selectionBounds;
    return bounds == null ? Offset.zero : _handlePosition(handle, bounds);
  }

  List<CanvasElement> get _chosen => chosenOf(controller);

  /// _selectionBounds is the selection's box in document space, before
  /// [_frameOfSelection] turns and slants it about its middle: a lone
  /// element's own box as it is drawn (_loneBox); for several, the upright
  /// box round them as drawn (_drawnReach).
  Rect? get _selectionBounds {
    var elements = _chosen;
    if (elements.isEmpty) return null;
    // A team on a pitch has no box: the pitch places it.
    if (elements.length == 1 &&
        elements.first is TeamElement &&
        (elements.first as TeamElement).linked) {
      return null;
    }
    // A reused element's copies are each outlined and picked alone; a box
    // round them all shows only with every copy picked, as it would be
    // clutter. One copy picked gets its own box to size, turn and move.
    if (_oneCopy case (var e, var i)?) return _placedBox(e, instance: i).$1;
    // A picture piece picked in a text: its own box (stage_text_pieces.dart).
    if (_onePiece case (var e, var i)?) return _pieceBounds(e, i);
    // A Free cell picked in a Layout (stage_layouts.dart).
    if (_oneFreeCell case (var e, var c)?) return _freeCellBox(e, c).$1;
    if (elements.length == 1) {
      var e = elements.first;
      if (e.base.motion.instances case var set? when set.count > 1) {
        if (!controller.allCopiesChosen(e.id) &&
            controller.pickedCopiesOf(e.id).length < set.count) {
          return null;
        }
      }
    }
    if (_loneBox case (var box, _)?) return box;
    // Upright, round each as it is drawn on this frame, turned and all.
    var box = _drawnReach(elements.first);
    for (var e in elements.skip(1)) {
      box = box.expandToInclude(_drawnReach(e));
    }
    return box;
  }

  /// _oneCopy is (element, index) when one copy of the one selected reused
  /// element is picked: the one copy that has a box.
  (CanvasElement, int)? get _oneCopy {
    var elements = _chosen;
    if (elements.length != 1) return null;
    var e = elements.first;
    var set = e.base.motion.instances;
    if (set == null || set.count < 2) return null;
    var picked = controller.pickedCopiesOf(e.id);
    if (picked.length != 1) return null;
    var i = set.items.indexWhere((x) => x.id == picked.first);
    return i < 0 ? null : (e, i);
  }

  /// _placedBox is [e]'s box, or its copy [instance]'s, as the painter lays
  /// it out on this frame: a box the size it is drawn, about where its middle
  /// lands, and the turn and slant it is drawn with there
  /// (ElementPlace.boxOnPage), so the handles sit on its corners however its
  /// motion turns, sizes, squashes or swings it, and about whatever anchor.
  (Rect, BoxFrame) _placedBox(CanvasElement e, {int? instance}) {
    var on = _hit.placed(e, instance: instance);
    return on.place.boxOnPage(on.box);
  }

  /// _loneBox is the lone selection's box laid out as it is drawn
  /// (_placedBox), or one picked copy's. Null where the selection's box is
  /// something else: several selected, a picked text piece or Free cell,
  /// every copy of a reused one (round them all), a line or a path (round
  /// its curve: _boxIsDrawn), a camera (its frame), a team on a pitch, and
  /// what has no size or turn of its own (text on a line, something
  /// standing on a 3D stage: hasOwnGeometry).
  (Rect, BoxFrame)? get _loneBox {
    if (_oneCopy case (var e, var i)?) return _placedBox(e, instance: i);
    if (_onePiece != null || _oneFreeCell != null) return null;
    var elements = _chosen;
    if (elements.length != 1) return null;
    var e = elements.first;
    if (e is StrokedElement ||
        e is CameraElement ||
        (e is TeamElement && e.linked) ||
        !hasOwnGeometry(e, document, controller.frame)) {
      return null;
    }
    if (e.base.motion.instances case var set?) {
      return set.count == 1 ? _placedBox(e, instance: 0) : null;
    }
    return _placedBox(e);
  }

  /// _boxIsNotTheShape marks elements whose selection box is bigger than what
  /// the pointer can land on: see _onPointerDown. A shape is pressed by its
  /// outline (StageHitTest.contains), which leaves its box's corners empty.
  bool _boxIsNotTheShape(CanvasElement e) =>
      e is LineElement ||
      e is PathElement ||
      e is ShapeElement ||
      (e is TextElement && e.wordsSetIn(document) == WordsSet.onLine);

  /// _inSelectionBox is whether document point [doc] is inside the
  /// selection's box as it is drawn, turned and slanted with it.
  bool _inSelectionBox(Offset doc) {
    var bounds = _selectionBounds;
    if (bounds == null) return false;
    var local = _frameOfSelection.invert(doc - bounds.center);
    return local.dx.abs() <= bounds.width / 2 &&
        local.dy.abs() <= bounds.height / 2;
  }

  /// _drawnReach is the upright box round [e] as it is drawn on this frame:
  /// round its box's corners laid on the page (StageHitTest.reach), or for
  /// what keeps an answer of its own, [_visualBounds].
  Rect _drawnReach(CanvasElement e) => _hit.reach(e) ?? _visualBounds(e);

  /// _visualBounds is where an element is drawn: outside its rectangle for a
  /// bowed line, a path or text on a line. See visualBoundsOf.
  Rect _visualBounds(CanvasElement e) =>
      visualBoundsOf(e, document, controller.frame,
          live: controller.liveMotion);

  /// _selectionHasOwnGeometry is whether handles are worth showing. See
  /// hasOwnGeometry.
  bool get _selectionHasOwnGeometry {
    var elements = _chosen;
    if (elements.isEmpty) return false;
    return elements.every((e) => hasOwnGeometry(e, document, controller.frame));
  }

  /// _rotationOfSelection is the lone selection's rotation in radians, or 0.
  double get _rotationOfSelection {
    if (_onePiece case (var e, var i)?) return _pieceTurn(e, i) * math.pi / 180;
    if (_oneFreeCell case (var e, var c)?) {
      return _freeCellBox(e, c).$2.rotation * math.pi / 180;
    }
    if (_loneBox case (_, var frame)?) return frame.rotation * math.pi / 180;
    if (_boxIsDrawn) return 0;
    return _chosen.length == 1
        ? _chosen.first.movedRotationAt(controller.frame, controller.document,
                live: controller.liveMotion) *
            math.pi /
            180
        : 0;
  }

  /// _skewOfSelection is the lone selection's slant in degrees, or zero: a
  /// picked picture piece's as its text draws it, a picked Free cell's as
  /// its layout draws it.
  Offset get _skewOfSelection {
    if (_onePiece case (var e, var i)?) {
      var frame = _pieceBox(e, i).$2;
      return Offset(frame.skewX, frame.skewY);
    }
    if (_onePiece == null) {
      if (_oneFreeCell case (var e, var c)?) {
        var frame = _freeCellBox(e, c).$2;
        return Offset(frame.skewX, frame.skewY);
      }
      if (_loneBox case (_, var frame)?) {
        return Offset(frame.skewX, frame.skewY);
      }
    }
    return _chosen.length == 1 && _onePiece == null && !_boxIsDrawn
        ? Offset(_chosen.first.base.skewX, _chosen.first.base.skewY)
        : Offset.zero;
  }

  /// _boxIsDrawn is whether the lone selection's box is already round it as
  /// it is drawn on the page on this frame, turned, slanted and moved: a
  /// line's or a path's, which is round its curve (visualBoundsOf), so it is
  /// not laid out by the element's turn and slant again. Not one copy of a
  /// reused one, which has a box of its own.
  bool get _boxIsDrawn =>
      _chosen.length == 1 &&
      _chosen.first is StrokedElement &&
      _oneCopy == null;

  /// _frameOfSelection is the selection box's turn and slant on the page.
  BoxFrame get _frameOfSelection {
    if (_onePiece == null && _oneFreeCell == null) {
      if (_loneBox case (_, var frame)?) return frame;
    }
    return BoxFrame(_rotationOfSelection * 180 / math.pi, _skewOfSelection.dx,
        _skewOfSelection.dy);
  }
}
