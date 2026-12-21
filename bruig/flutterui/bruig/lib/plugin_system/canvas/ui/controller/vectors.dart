part of '../canvas_controller.dart';

// Part of CanvasController: drawings -- editing a vector element's shapes,
// points and text. Its state is _VectorState, at the end of this file.

extension CanvasVectors on CanvasController {
  /// vectorEditing is the id of the Vector element being edited point by
  /// point, or null; vectorShape its shape picked, vectorPicks its points.
  String? get vectorEditing => _vectorEditing;

  /// vectorSpaceOf is drawing [e] where the painter draws it on this frame:
  /// what a reach asked on the page (a paste's step, a corner's size, a new
  /// text's size) is turned into the drawing's units through, so that it is
  /// that reach as drawn.
  VectorSpace vectorSpaceOf(VectorElement e) {
    var on = placeOnPage(e, _frame, _document, liveMotion);
    return VectorSpace(e, on.place, on.box);
  }

  int get vectorShape => _vectors.hand.shape;

  Set<VectorPick> get vectorPicks => _vectors.hand.picks;

  /// vectorPick is the one point picked, if exactly one: its handles shown.
  VectorPick? get vectorPick =>
      _vectors.hand.picks.length == 1 ? _vectors.hand.picks.first : null;

  /// vectorSolo holds every layer of the drawing being edited but the one
  /// picked, as a picture's Solo does. For this run of the app only.
  bool get vectorSolo => _vectors.solo;

  set vectorSolo(bool on) {
    if (_vectors.solo == on) return;
    _vectors.solo = on;
    if (on) {
      vectorSoloOf = _soloHook;
    } else if (vectorSoloOf == _soloHook) {
      vectorSoloOf = null;
    }
    notifyListeners();
  }

  int? _soloOf(VectorElement e) =>
      _vectors.solo && e.id == _vectorEditing && _vectors.hand.shape >= 0
          ? groupOf(e, _vectors.hand.shape)
          : null;

  /// vectorTool is what a press on the drawing being edited does: pick and
  /// move points, put them down with the pen, scale them, or tint them.
  VectorTool get vectorTool => _vectors.tool;

  set vectorTool(VectorTool tool) {
    if (_vectors.tool == tool) return;
    // The align tool lines up what the last of the two select tools picked.
    if (tool == VectorTool.select || tool == VectorTool.selectShapes) {
      _vectors.lastSelect = tool;
    }
    if (tool != VectorTool.text) stopVectorTyping();
    _vectors.tool = tool;
    // The pen taken out with one point picked carries on from that point.
    _vectors.hand.penFrom = tool == VectorTool.pen && _vectors.hand.picks.length == 1
        ? _vectors.hand.picks.first
        : null;
    // The corner tool taken out with a rounded corner's point picked takes
    // that corner up, to be reshaped.
    if (tool == VectorTool.corner && _vectors.hand.picks.length <= 2) {
      if (_vectors.hand.picks.firstOrNull case var p?) {
        if (editingVector case var e? when cornerAt(e, p) != null) {
          _vectors.tool = tool;
          adoptCorner(p);
          return;
        }
      }
    }
    // The Boolean tool taken out with a shape picked starts from that one.
    var e = editingVector;
    _vectors.hand.combining = tool == VectorTool.boolean &&
            e != null &&
            _vectors.hand.shape >= 0 &&
            _vectors.hand.shape < (e.shapes?.length ?? 0)
        ? {groupOf(e, _vectors.hand.shape)}
        : const {};
    notifyListeners();
  }

  /// vectorPen is whether the pen is out. See vectorTool.
  bool get vectorPen => _vectors.tool == VectorTool.pen;

  set vectorPen(bool on) =>
      vectorTool = on ? VectorTool.pen : VectorTool.select;

  /// vectorPenFrom is the point the pen's next point joins on from, or null
  /// when the next point starts a new shape.
  VectorPick? get vectorPenFrom => _vectors.hand.penFrom;

  /// vectorPenShape is the shape the pen is drawing, or -1.
  int get vectorPenShape => _vectors.hand.penFrom?.shape ?? -1;

  /// penFrom says where the pen's next point joins on from: the point just
  /// put down, or a point picked to carry on from.
  void penFrom(VectorPick? pick) {
    _vectors.hand.penFrom = pick;
    if (pick != null) _vectors.hand.shape = pick.shape;
    notifyListeners();
  }

  /// finishPenShape ends the pen's run; the pen stays out for another.
  void finishPenShape() {
    if (_vectors.hand.penFrom == null) return;
    _vectors.hand.penFrom = null;
    _vectors.hand.picks = const {};
    notifyListeners();
  }

  /// vectorCornerRound is whether the corner tool rounds a corner or cuts
  /// it, and vectorCornerSize how far back along each side it starts, in
  /// canvas units. Both reshape the corner the tool last made while it is
  /// still picked (see vectorCornerActive).
  bool get vectorCornerRound => _vectors.cornerRound;

  set vectorCornerRound(bool on) {
    if (_vectors.cornerRound == on) return;
    _vectors.cornerRound = on;
    if (!reshapeCorner()) notifyListeners();
  }

  double get vectorCornerSize => _vectors.cornerSize;

  set vectorCornerSize(double v) => sizeCorner(v);

  /// sizeCorner sets the corner size and reshapes the corner being made.
  void sizeCorner(double v, {bool transient = false}) {
    if (_vectors.cornerSize == v) return;
    _vectors.cornerSize = v;
    if (!reshapeCorner(transient: transient)) notifyListeners();
  }

  /// vectorCornerActive is whether the corner the tool last made is still
  /// being made: its size and kind reshape it, and a drag on it goes on
  /// shaping it. Picking anything else finishes it.
  bool get vectorCornerActive {
    var c = _vectors.hand.corner;
    return c != null &&
        identical(editingVector, c.after) &&
        c.picks.length == _vectors.hand.picks.length &&
        c.picks.containsAll(_vectors.hand.picks);
  }

  /// vectorCornerPoint is where the corner being made was, or null.
  Offset? get vectorCornerPoint {
    if (!vectorCornerActive) return null;
    var c = _vectors.hand.corner!;
    return vectorNodeAt(c.before, c.at)?.point;
  }

  /// adoptCorner takes up the rounded corner the point at [pick] ends (one
  /// made before, or a rounded box's) as the corner being made, its size set
  /// to its own. Answers whether the point was one.
  bool adoptCorner(VectorPick pick) {
    var e = editingVector;
    if (e == null) return false;
    var found = cornerAt(e, pick);
    if (found == null) return false;
    var (before, at, reach, picks) = found;
    _vectors.hand.corner = (before: before, at: at, after: e, picks: picks);
    _vectors.hand.picks = picks;
    _vectors.hand.shape = pick.shape;
    _vectors.cornerRound = true;
    _vectors.cornerSize = (reach / vectorSpaceOf(e).unitsPer).roundToDouble();
    notifyListeners();
    return true;
  }

  /// roundCorner rounds -- or cuts -- the corner at [at] as the corner
  /// settings say, picking the two points it makes and keeping it open to
  /// reshaping. Answers whether there was a corner there to round.
  bool roundCorner(VectorPick at, {bool transient = false}) {
    var e = editingVector;
    if (e == null) return false;
    return _shapeCorner(e, at, transient: transient);
  }

  /// reshapeCorner makes the corner being made again, from the drawing as it
  /// was before it, at the size and kind now set. Answers whether there was.
  bool reshapeCorner({bool transient = false}) {
    if (!vectorCornerActive) return false;
    var c = _vectors.hand.corner!;
    return _shapeCorner(c.before, c.at, transient: transient);
  }

  bool _shapeCorner(VectorElement before, VectorPick at,
      {bool transient = false}) {
    var done = withCornered(
        before, at, _vectors.cornerSize * vectorSpaceOf(before).unitsPer,
        round: _vectors.cornerRound);
    if (done == null) return false;
    var (after, picks) = done;
    _vectors.hand.corner = (before: before, at: at, after: after, picks: picks);
    _vectors.hand.picks = picks;
    _vectors.hand.shape = at.shape;
    replaceElement(after, transient: transient);
    return true;
  }

  /// vectorHandleDrag is what dragging a handle may change, and
  /// vectorHandleSnap whether it turns in fifteen-degree steps.
  VectorHandleDrag get vectorHandleDrag => _vectors.handleDrag;

  set vectorHandleDrag(VectorHandleDrag d) {
    if (_vectors.handleDrag == d) return;
    _vectors.handleDrag = d;
    notifyListeners();
  }

  bool get vectorHandleSnap => _vectors.handleSnap;

  set vectorHandleSnap(bool on) {
    if (_vectors.handleSnap == on) return;
    _vectors.handleSnap = on;
    notifyListeners();
  }

  /// copyVectorPoints copies the picked points (see copiedShapes), answering
  /// whether there was anything to copy.
  bool copyVectorPoints() {
    var e = editingVector;
    if (e == null) return false;
    // Shapes picked whole: every point of them.
    var picks = _vectors.hand.picks.isEmpty && _picksShapes
        ? itemPicks(e, vectorItems)
        : _vectors.hand.picks;
    if (picks.isEmpty) return false;
    var copied = copiedShapes(e, picks);
    if (copied.isEmpty) return false;
    _vectors.copiedShapes = copied;
    _vectors.pastes = 0;
    return true;
  }

  /// cutVectorPoints copies the points picked and takes them out.
  bool cutVectorPoints() {
    if (!copyVectorPoints()) return false;
    if (_vectors.hand.picks.isEmpty && _picksShapes) {
      if (editingVector case var e?) _vectors.hand.picks = itemPicks(e, vectorItems);
      _vectors.hand.items = const {};
    }
    deleteVectorPoint();
    _vectors.pastes = -1;
    return true;
  }

  /// pasteVectorPoints puts the copied points in the drawing being edited, a
  /// little down and right of where they were, picked. Answers whether any.
  bool pasteVectorPoints() {
    var e = editingVector;
    if (e == null || _vectors.copiedShapes.isEmpty) return false;
    _vectors.pastes++;
    var step = 10 * vectorSpaceOf(e).unitsPer * _vectors.pastes;
    var (next, picks) =
        withPasted(e, _vectors.copiedShapes, Offset(step, step));
    // Picking shapes, what is pasted is picked as shapes -- its box to move
    // it by; picking points, its points.
    if (_picksShapes) {
      _vectors.hand.items = itemsOf(next, picks);
      _vectors.hand.picks = const {};
    } else {
      _vectors.hand.picks = picks;
    }
    _vectors.hand.shape = picks.isEmpty ? -1 : picks.first.shape;
    replaceElement(next);
    return true;
  }

  bool pickAllVectorPoints() {
    var e = editingVector;
    if (e == null) return false;
    if (_picksShapes) {
      _vectors.hand.items = allItems(e);
      notifyListeners();
      return true;
    }
    pickVectorPoints(allPicks(e));
    return true;
  }

  /// editPickedPoints applies [edit] to the drawing and its picked points,
  /// as one undo step.
  void editPickedPoints(
      VectorElement Function(VectorElement, Set<VectorPick>) edit) {
    var e = editingVector;
    if (e == null || _vectors.hand.picks.isEmpty) return;
    var next = edit(e, _vectors.hand.picks);
    if (!identical(next, e)) replaceElement(next);
  }

  /// vectorBrush is the pencil's brush as it is now -- one picked, then
  /// changed or not -- and vectorPencilColour the colour it draws in.
  VectorBrush get vectorBrush => _vectors.brush;

  set vectorBrush(VectorBrush b) {
    _vectors.brush = b;
    notifyListeners();
  }

  /// vectorPencilPoints is whether the drawing's points are shown while the
  /// pencil is out. Off to start with: drawing, they are in the way.
  bool get vectorPencilPoints => _vectors.pencilPoints;

  set vectorPencilPoints(bool on) {
    if (_vectors.pencilPoints == on) return;
    _vectors.pencilPoints = on;
    notifyListeners();
  }

  /// vectorLanes is how much of a drawing's shapes the timeline shows under
  /// its own keyframes: none, the shape picked, or all (see VectorShapeLanes).
  VectorLanes get vectorLanes => _vectors.lanes;

  set vectorLanes(VectorLanes l) {
    if (_vectors.lanes == l) return;
    _vectors.lanes = l;
    notifyListeners();
  }

  /// retimeShapes changes when [e]'s shapes come in by [edit]: their timing
  /// written out in the timeline's frames first (see withTimingBaked), then
  /// the drawing's arrival fitted round them, the timeline lengthened where
  /// needed. [transient] while a drag is still making it.
  void retimeShapes(VectorElement e, VectorElement Function(VectorElement) edit,
      {bool transient = false}) {
    var next = withSpanFitted(
        edit(withTimingBaked(e, _document.frameRate)), _document.frameRate);
    var document = _document;
    if (vectorArrivalSpan(next, _document.frameRate) case (var at, var span)
        when at + span > document.frames - 1) {
      document = document.copyWith(frames: at + span + 1);
    }
    apply(document.withElement(next), transient: transient);
  }

  /// retimeLayers changes when a picture's layers come in by [edit], worked
  /// in the timeline's frames, the arrival fitted round them after and the
  /// scene lengthened where needed. See withLayerTimingBaked.
  void retimeLayers(ImageElement e, ImageElement Function(ImageElement) edit,
      {bool transient = false}) {
    var next = withLayerSpanFitted(
        edit(withLayerTimingBaked(e, _document.frameRate)),
        _document.frameRate);
    var document = _document;
    if (imageArrivalSpan(next, _document.frameRate) case (var at, var span)
        when at + span > document.frames - 1) {
      document = document.copyWith(frames: at + span + 1);
    }
    apply(document.withElement(next), transient: transient);
  }

  /// vectorShapeMade is the shape the shapes tool last drew, while it is
  /// still the one picked: the one its box moves and resizes. -1 with none.
  int get vectorShapeMade =>
      _vectors.hand.shapeMade >= 0 && _vectors.hand.shapeMade == _vectors.hand.shape
          ? _vectors.hand.shapeMade
          : -1;

  set vectorShapeMade(int i) => _vectors.hand.shapeMade = i;

  /// vectorShapeKind is the shape the shapes tool draws; vectorShapeSides a
  /// polygon's sides and a star's points; vectorStarInner a star's inner
  /// points as a share of its outer; vectorShapeCorner a rounded box's
  /// corners as a share of its shorter side.
  VectorShapeKind get vectorShapeKind => _vectors.shapeKind;

  set vectorShapeKind(VectorShapeKind k) {
    if (_vectors.shapeKind == k) return;
    _vectors.shapeKind = k;
    notifyListeners();
  }

  int get vectorShapeSides => _vectors.shapeSides;

  set vectorShapeSides(int n) {
    if (_vectors.shapeSides == n) return;
    _vectors.shapeSides = n;
    notifyListeners();
  }

  double get vectorStarInner => _vectors.starInner;

  set vectorStarInner(double v) {
    if (_vectors.starInner == v) return;
    _vectors.starInner = v;
    notifyListeners();
  }

  double get vectorShapeCorner => _vectors.shapeCorner;

  set vectorShapeCorner(double v) {
    if (_vectors.shapeCorner == v) return;
    _vectors.shapeCorner = v;
    notifyListeners();
  }

  /// vectorShapeFill and vectorShapeLine are the colours a new shape is
  /// drawn in, or null for none; vectorShapeWidth its line's width, in
  /// pixels on screen as it is drawn. A line, an arrow or a mark is always
  /// a line, whatever the fill is set to.
  Color? get vectorShapeFill => _vectors.shapeFill;

  set vectorShapeFill(Color? c) {
    if (_vectors.shapeFill == c) return;
    _vectors.shapeFill = c;
    notifyListeners();
  }

  Color? get vectorShapeLine => _vectors.shapeLine;

  set vectorShapeLine(Color? c) {
    if (_vectors.shapeLine == c) return;
    _vectors.shapeLine = c;
    notifyListeners();
  }

  double get vectorShapeWidth => _vectors.shapeWidth;

  set vectorShapeWidth(double v) {
    if (_vectors.shapeWidth == v) return;
    _vectors.shapeWidth = v;
    notifyListeners();
  }

  /// vectorEraseWhole is whether the eraser takes out whole lines and shapes
  /// it touches rather than rubbing out what it goes over; vectorEraseSize
  /// and vectorEraseSoft are its screen size and edge fade; vectorEraseLine
  /// and vectorEraseFill whether it rubs out lines, fills, or both.
  bool get vectorEraseWhole => _vectors.eraseWhole;

  set vectorEraseWhole(bool on) {
    if (_vectors.eraseWhole == on) return;
    _vectors.eraseWhole = on;
    notifyListeners();
  }

  double get vectorEraseSize => _vectors.eraseSize;

  set vectorEraseSize(double v) {
    if (_vectors.eraseSize == v) return;
    _vectors.eraseSize = v;
    notifyListeners();
  }

  double get vectorEraseSoft => _vectors.eraseSoft;

  set vectorEraseSoft(double v) {
    if (_vectors.eraseSoft == v) return;
    _vectors.eraseSoft = v;
    notifyListeners();
  }

  bool get vectorEraseLine => _vectors.eraseLine;

  set vectorEraseLine(bool on) {
    if (_vectors.eraseLine == on) return;
    _vectors.eraseLine = on;
    notifyListeners();
  }

  bool get vectorEraseFill => _vectors.eraseFill;

  set vectorEraseFill(bool on) {
    if (_vectors.eraseFill == on) return;
    _vectors.eraseFill = on;
    notifyListeners();
  }

  /// clearVectorErasures takes every rub-out off the drawing being edited.
  void clearVectorErasures() {
    var e = editingVector;
    if (e == null || !hasErasures(e)) return;
    replaceElement(withoutErasures(e));
  }

  /// vectorMirrorAcross and vectorMirrorDown are the pencil's symmetry: a
  /// stroke mirrored left to right, top to bottom, or both.
  bool get vectorMirrorAcross => _vectors.mirrorAcross;

  set vectorMirrorAcross(bool on) {
    if (_vectors.mirrorAcross == on) return;
    _vectors.mirrorAcross = on;
    notifyListeners();
  }

  bool get vectorMirrorDown => _vectors.mirrorDown;

  set vectorMirrorDown(bool on) {
    if (_vectors.mirrorDown == on) return;
    _vectors.mirrorDown = on;
    notifyListeners();
  }

  /// vectorQuickFill is whether a pencil click fills the area the lines
  /// close round it (the paint bucket) rather than drawing; vectorFillGap is
  /// the widest opening, in screen pixels, still counted as closed.
  bool get vectorQuickFill => _vectors.quickFill;

  set vectorQuickFill(bool on) {
    if (_vectors.quickFill == on) return;
    _vectors.quickFill = on;
    notifyListeners();
  }

  /// vectorTextStyle is the type new text in a drawing is set in -- its
  /// size in the canvas's own pixels -- and vectorTextColour its colour.
  VectorText get vectorTextStyle => _vectors.textStyle;

  Color get vectorTextColour => _vectors.textColour;

  set vectorTextColour(Color c) {
    _vectors.textColour = c;
    var e = editingVector;
    var i = _vectors.hand.typing >= 0 ? _vectors.hand.typing : _vectors.hand.shape;
    if (e?.shapes case var shapes? when i >= 0 && i < shapes.length) {
      if (shapes[i].liveText != null) {
        replaceElement(e!.withShape(i, shapes[i].copyWith(fill: c)),
            transient: _vectors.hand.typing >= 0);
      }
    }
    notifyListeners();
  }

  /// vectorTyping is the shape being typed into with the text tool, or -1.
  int get vectorTyping => _vectors.hand.typing;

  /// _typedShape is the drawing, shape index and shape being typed into.
  (VectorElement, int, VectorShape)? _typedShape() {
    var e = editingVector;
    var i = _vectors.hand.typing;
    var shapes = e?.shapes;
    if (e == null || shapes == null || i < 0 || i >= shapes.length) {
      return null;
    }
    return (e, i, shapes[i]);
  }

  /// typedText is the text being typed, or the text of the shape picked
  /// where it is still text: what the text tool's settings show.
  VectorText? get typedText {
    if (_typedShape() case (_, _, var s)?) return s.liveText;
    var e = editingVector;
    var i = _vectors.hand.shape;
    if (e?.shapes case var shapes? when i >= 0 && i < shapes.length) {
      return shapes[i].liveText;
    }
    return null;
  }

  /// setVectorTextStyle sets the type new text is set in -- [size] here in
  /// the canvas's pixels -- and the text being typed, or picked, with it.
  /// [live] while a value is dragged: the text picked changes as one undo
  /// step, closed by [endVectorTextStyle] as the drag ends.
  void setVectorTextStyle(VectorText style, {bool live = false}) {
    // The type and nothing else: the words, place and signature belong to
    // the text the settings were showing, and new text started with
    // another's signature could not be typed into.
    _vectors.textStyle = const VectorText().withTypeOf(style);
    var e = editingVector;
    var i = _vectors.hand.typing >= 0 ? _vectors.hand.typing : _vectors.hand.shape;
    var s = e?.shapes != null && i >= 0 && i < e!.shapes!.length
        ? e.shapes![i]
        : null;
    var t = s?.liveText;
    if (e != null && t != null) {
      var px = vectorSpaceOf(e).unitsPer;
      retypeVectorText(i, t.withTypeOf(style, size: style.size * px),
          live: live);
    }
    notifyListeners();
  }

  /// endVectorTextStyle closes the undo step a dragged type setting held
  /// open on the text picked.
  void endVectorTextStyle() {
    if (!_vectors.hand.retyping) return;
    _vectors.hand.retyping = false;
    endInteraction();
  }

  /// retypeVectorText lays shape [shape] out again as [t] -- once its font
  /// is read, which is at once where it has been already. Typed into, the
  /// change is part of the typing's undo step; picked, it is a step of its
  /// own, held open while [live] (see [setVectorTextStyle]).
  void retypeVectorText(int shape, VectorText t, {bool live = false}) {
    var pick = FontFiles.instance.cached(t.family, t.weight, t.italic);
    if (pick == null) {
      // Laid out once the font is read, if the drawing it was for is still
      // on the canvas open: shape [shape] of another is not this one.
      var loads = _loads;
      FontFiles.instance.load(t.family, t.weight, t.italic).then((p) {
        if (p != null && _stillOn(loads)) retypeVectorText(shape, t);
      });
      return;
    }
    var e = editingVector;
    var shapes = e?.shapes;
    if (e == null || shapes == null || shape >= shapes.length) return;
    var s = shapes[shape];
    var origin = s.textOrigin ?? s.text?.origin ?? t.origin;
    // Its own step only where no other gesture holds one open.
    var own = _vectors.hand.typing < 0 && (_vectors.hand.retyping || !interacting);
    if (own) {
      beginInteraction();
      _vectors.hand.retyping = true;
    }
    replaceElement(e.withShape(shape, typed(s, t, origin, pick)),
        transient: true);
    if (own && !live) endVectorTextStyle();
  }

  /// newVectorText starts new text in the drawing being edited, its first
  /// line at [at] in the drawing's units, and starts typing into it.
  Future<void> newVectorText(Offset at) async {
    stopVectorTyping();
    var e = editingVector;
    if (e == null) return;
    var style = _vectors.textStyle;
    var t = VectorText(origin: at)
        .withTypeOf(style, size: style.size * vectorSpaceOf(e).unitsPer);
    var loads = _loads;
    await FontFiles.instance.load(t.family, t.weight, t.italic);
    e = editingVector;
    if (e == null || !_stillOn(loads)) return;
    var shapes = e.shapes ?? const <VectorShape>[];
    beginInteraction();
    replaceElement(
        e.copyWith(shapes: [
          ...shapes,
          VectorShape(paths: const [], fill: _vectors.textColour, text: t),
        ]),
        transient: true);
    _vectors.hand.typing = shapes.length;
    _vectors.hand.shape = shapes.length;
    _vectors.hand.picks = const {};
    notifyListeners();
  }

  /// startVectorTyping types into shape [shape], text already.
  void startVectorTyping(int shape) {
    if (_vectors.hand.typing == shape) return;
    stopVectorTyping();
    beginInteraction();
    _vectors.hand.typing = shape;
    _vectors.hand.shape = shape;
    _vectors.hand.picks = const {};
    notifyListeners();
  }

  /// stopVectorTyping finishes the typing as one change; empty text goes.
  void stopVectorTyping() {
    if (_vectors.hand.typing < 0) return;
    if (_typedShape() case (var e, var i, var s)?
        when (s.liveText?.text.trim() ?? "x").isEmpty) {
      var shapes = [...e.shapes!]..removeAt(i);
      replaceElement(e.copyWith(shapes: shapes), transient: true);
      if (_vectors.hand.shape == i) _vectors.hand.shape = -1;
    }
    _vectors.hand.typing = -1;
    endInteraction();
    notifyListeners();
  }

  /// sampling is whether the eyedropper is out: the next press on the canvas
  /// gives the colour under it to [_vectors.onSampled]. sampled is its last colour.
  bool get sampling => _vectors.onSampled != null;

  Color? get sampled => _vectors.sampled;

  void startSampling(ValueChanged<Color> onSampled) {
    _vectors.onSampled = onSampled;
    notifyListeners();
  }

  void stopSampling() {
    if (_vectors.onSampled == null) return;
    _vectors.onSampled = null;
    notifyListeners();
  }

  /// sampledColour hands the eyedropper what it took, and puts it away.
  void sampledColour(Color c) {
    var give = _vectors.onSampled;
    _vectors.onSampled = null;
    _vectors.sampled = c;
    give?.call(c);
    notifyListeners();
  }

  /// vectorKnifeGap is the gap the knife leaves in a cut, in canvas pixels.
  double get vectorKnifeGap => _vectors.knifeGap;

  set vectorKnifeGap(double v) {
    if (_vectors.knifeGap == v) return;
    _vectors.knifeGap = v;
    notifyListeners();
  }

  double get vectorFillGap => _vectors.fillGap;

  set vectorFillGap(double v) {
    if (_vectors.fillGap == v) return;
    _vectors.fillGap = v;
    notifyListeners();
  }

  /// vectorPencilFill is the colour a fill brush fills its strokes with, and
  /// the quick fill fills an area with.
  Color get vectorPencilFill => _vectors.pencilFill;

  set vectorPencilFill(Color c) {
    if (_vectors.pencilFill == c) return;
    _vectors.pencilFill = c;
    notifyListeners();
  }

  Color get vectorPencilColour => _vectors.pencilColour;

  set vectorPencilColour(Color c) {
    if (_vectors.pencilColour == c) return;
    _vectors.pencilColour = c;
    notifyListeners();
  }

  /// stylusButtons is what the pen's three buttons do with the pencil out,
  /// in the order the pen reports them (right, middle and back click, as a
  /// tablet's driver sends them); stylusEraser what its other end does.
  List<StylusAction> get stylusButtons => _vectors.stylusButtons;

  void setStylusButton(int index, StylusAction action) {
    if (index < 0 || index >= _vectors.stylusButtons.length) return;
    _vectors.stylusButtons = [
      for (var (i, a) in _vectors.stylusButtons.indexed)
        i == index ? action : a,
    ];
    notifyListeners();
  }

  StylusAction get stylusEraser => _vectors.stylusEraser;

  set stylusEraser(StylusAction a) {
    if (_vectors.stylusEraser == a) return;
    _vectors.stylusEraser = a;
    notifyListeners();
  }

  /// vectorCombining is the shapes picked with the Boolean tool, to be
  /// combined -- each the first of its run of combined shapes.
  Set<int> get vectorCombining => _vectors.hand.combining;

  /// toggleCombining picks shape [shape] for combining, or unpicks it.
  void toggleCombining(int shape) {
    var next = {..._vectors.hand.combining};
    if (!next.remove(shape)) next.add(shape);
    _vectors.hand.combining = next;
    notifyListeners();
  }

  void clearCombining() {
    if (_vectors.hand.combining.isEmpty) return;
    _vectors.hand.combining = const {};
    notifyListeners();
  }

  /// combineVector combines the picked shapes by [op], the result picked.
  void combineVector(VectorCombine op) {
    var e = editingVector;
    if (e == null || _vectors.hand.combining.length < 2) return;
    var (next, at) = withCombined(e, _vectors.hand.combining, op);
    _vectors.hand.combining = at >= 0 ? {at} : const {};
    _vectors.hand.picks = const {};
    _vectors.hand.shape = -1;
    replaceElement(next);
  }

  /// separateVector undoes the combining of every picked result.
  void separateVector() {
    var e = editingVector;
    if (e == null || _vectors.hand.combining.isEmpty) return;
    var next = e;
    for (var base in _vectors.hand.combining) {
      next = withSeparated(next, base);
    }
    _vectors.hand.combining = const {};
    replaceElement(next);
  }

  /// vectorTint is the tint brush's colour -- or gradient, laid across each
  /// stroke as the colour picker sets it.
  PaintSpec get vectorTint => _vectors.tint;

  set vectorTint(PaintSpec p) {
    if (_vectors.tint == p) return;
    _vectors.tint = p;
    notifyListeners();
  }

  /// vectorBrushSize is the tint brush's width on screen, in pixels: the
  /// same brush however far in the canvas is zoomed. vectorBrushSoft is how
  /// far its edge fades, 0 to 1.
  double get vectorBrushSize => _vectors.brushSize;

  set vectorBrushSize(double v) {
    if (_vectors.brushSize == v) return;
    _vectors.brushSize = v;
    notifyListeners();
  }

  double get vectorBrushSoft => _vectors.brushSoft;

  set vectorBrushSoft(double v) {
    if (_vectors.brushSoft == v) return;
    _vectors.brushSoft = v;
    notifyListeners();
  }

  /// vectorTintLine and vectorTintFill are where the brush's tint shows: on
  /// the drawing's lines, in its fills. Both is both.
  bool get vectorTintLine => _vectors.tintLine;

  set vectorTintLine(bool on) {
    if (_vectors.tintLine == on) return;
    _vectors.tintLine = on;
    notifyListeners();
  }

  bool get vectorTintFill => _vectors.tintFill;

  set vectorTintFill(bool on) {
    if (_vectors.tintFill == on) return;
    _vectors.tintFill = on;
    notifyListeners();
  }

  void clearVectorTints() {
    var e = editingVector;
    if (e == null || !hasTints(e)) return;
    replaceElement(withoutTints(e));
  }

  /// spritePaint is the Sprite element being painted frame by frame on the
  /// canvas (see sprite_painting.dart); paintSprite starts or (null) stops.
  SpritePaintSession? get spritePaint => _spritePaint;

  void paintSprite(String? id) {
    if (_spritePaint?.id == id) return;
    _spritePaint?.removeListener(notifyListeners);
    _spritePaint?.dispose();
    _spritePaint = id == null
        ? null
        : (SpritePaintSession(this, id)..addListener(notifyListeners));
    spritePaintingOf = _spritePaint == null
        ? null
        : (e) => e.id == _spritePaint?.id ? _spritePaint!.view(e) : null;
    notifyListeners();
  }

  /// tilePaint is the Tile map being painted on the canvas (see
  /// tile_painting.dart); paintTiles starts or (null) stops.
  TilePaintSession? get tilePaint => _tilePaint;

  void paintTiles(String? id) {
    if (_tilePaint?.id == id) return;
    _tilePaint?.removeListener(notifyListeners);
    _tilePaint?.dispose();
    _tilePaint = id == null
        ? null
        : (TilePaintSession(this, id)..addListener(notifyListeners));
    tileMapEditingOf = _tilePaint == null
        ? null
        : (e) => e.id == _tilePaint?.id ? _tilePaint!.view(e) : null;
    notifyListeners();
  }

  /// studio3dDesign is the character the Studio opens with:
  /// [studio3dElement]'s, or null for a new one.
  CharacterDesign? get studio3dDesign {
    var id = studio3dElement;
    var e = id == null ? null : _elementAnywhere(id);
    return e is Character3dElement ? e.design : null;
  }

  /// openStudio3d gives the page to the Character Studio: to change
  /// [element], a 3D character on the canvas, or to make a new character.
  void openStudio3d({String? element}) {
    pause();
    studio3dElement = element;
    studio3dOpen.value = true;
  }

  /// studio3dPerformance is what [studio3dElement] does in its scene, for
  /// the Studio's Test step to try; null where it was opened for none.
  CharacterPerformance? get studio3dPerformance {
    var id = studio3dElement;
    var e = id == null ? null : _elementAnywhere(id);
    return e is Character3dElement ? e.performance : null;
  }

  /// closeStudio3d gives the page back to the canvas. With [kept], every
  /// copy of the character on the canvas, and the element it was opened
  /// for, is made as the Studio kept it; with [performance], that element
  /// does it in its scene as the Test step left it. One step to undo.
  void closeStudio3d(
      [CharacterDesign? kept, CharacterPerformance? performance]) {
    var opened = studio3dElement;
    studio3dElement = null;
    studio3dOpen.value = false;
    if (kept == null && performance == null) return;
    var before = _document;
    // Each copy of the character made as it now is where it is: in its own
    // scene or on the master. An element's id is only its scene's own (a
    // game may have a "vivi" in every scene), so a copy is never written
    // back by id alone. Only the one the Studio was opened for, on the
    // canvas being edited, takes [performance].
    var changed = false;
    List<CanvasElement> remade(List<CanvasElement> list, {required bool here}) {
      var out = <CanvasElement>[];
      for (var e in list) {
        if (e is! Character3dElement) {
          out.add(e);
          continue;
        }
        var mine = here && e.id == opened;
        if (!mine &&
            (kept == null || e.design.id.isEmpty || e.design.id != kept.id)) {
          out.add(e);
          continue;
        }
        var made = kept == null ? e : e.copyWith(design: kept);
        if (mine && performance != null) made = made.performing(performance);
        // Named for the character, unless it was named for itself.
        CanvasElement next = made;
        if (kept != null &&
            (e.base.name.isEmpty || e.base.name == e.design.name)) {
          next = made.rebase(made.base.copyWith(name: kept.name));
        }
        changed = true;
        out.add(next);
      }
      return out;
    }

    var doc = before.copyWith(elements: remade(before.elements, here: true));
    for (var (i, scene) in before.allScenes.indexed) {
      if (!before.editingMaster && i == before.at) continue;
      doc = doc.withScene(
          i, scene.copyWith(elements: remade(scene.elements, here: false)));
    }
    if (before.master case var m? when !before.editingMaster) {
      doc = doc.copyWith(
          master: m.copyWith(elements: remade(m.elements, here: false)));
    }
    if (!changed) return;
    // The Cast's members with them: a copy made as the character now is
    // takes its member along, and the member every other copy.
    doc = castSynced(before, doc);
    _undo.add(before);
    if (_undo.length > _maxUndo) _undo.removeAt(0);
    _redo.clear();
    _document = doc;
    _edits++;
    scheduleAutosave();
    notifyListeners();
  }

  /// _elementAnywhere is element [id] in this scene, the master, or another.
  CanvasElement? _elementAnywhere(String id) {
    var doc = _document;
    for (var e in [
      ...doc.elements,
      ...?doc.master?.elements,
      for (var sc in doc.allScenes) ...sc.elements,
    ]) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// placeCharacter3d puts library character [design] in the scene, at
  /// [center] or in the middle, picked: one step to undo.
  void placeCharacter3d(CharacterDesign design, {Offset? center}) {
    var made = newElement(ElementKind.character3d, _document, center: center)
        as Character3dElement;
    addElement(made
        .copyWith(design: design)
        .rebase(made.base.copyWith(name: design.name)));
  }

  /// editingVector is the drawing being edited, where there is one and it has
  /// been taken apart -- which editing it always has. See startVectorEditing.
  VectorElement? get editingVector {
    var id = _vectorEditing;
    var e = id == null ? null : _document.elementById(id);
    return e is VectorElement && e.edited ? e : null;
  }

  /// editVector starts editing the drawing [id], or stops with null.
  void editVector(String? id) {
    if (_vectorEditing == id) return;
    stopVectorTyping();
    _fitEditedVector();
    _vectorEditing = id;
    _resetVectorEditing();
    // Edited is selected: the drawing being edited is the one thing picked,
    // so the settings beside it are its own. See notifyListeners.
    if (id != null) {
      _selection = {id};
      _backgroundSelected = false;
    }
    notifyListeners();
  }

  /// _resetVectorEditing lets go of what was in hand in the drawing whose
  /// editing ends: everything in _VectorHand, made anew so nothing added to
  /// it is missed. The tool goes back to Select, so the next drawing opens
  /// picking; the tools' settings stay.
  void _resetVectorEditing() {
    // Typing, or a type setting being dragged, ends with the editing: left
    // open, it would swallow every later change into one undo step.
    if (_vectors.hand.typing >= 0 || _vectors.hand.retyping) endInteraction();
    if (_vectors.solo) {
      _vectors.solo = false;
      if (vectorSoloOf == _soloHook) vectorSoloOf = null;
    }
    _vectors.hand = _VectorHand();
    _vectors.tool = VectorTool.select;
    _vectors.lastSelect = VectorTool.select;
  }

  /// vectorHandAtStart is whether nothing is in hand in the drawing tools:
  /// everything in _VectorHand as a fresh one has it.
  @visibleForTesting
  bool get vectorHandAtStart => _vectors.hand.sameAs(_VectorHand());

  /// vectorItems is what the select shapes tool has picked: whole shapes,
  /// and pieces of cut ones. See VectorItem.
  Set<VectorItem> get vectorItems {
    var e = editingVector;
    if (e == null) return const {};
    return liveItems(e, _vectors.hand.items);
  }

  /// pickVectorItem picks [item] alone -- or, with [toggle], adds it to
  /// what is picked or takes it out; null lets everything go.
  ///
  /// A shape merged into a layer brings the rest of its layer with it.
  void pickVectorItem(VectorItem? item, {bool toggle = false}) {
    var e = editingVector;
    var whole = item == null || e == null ? <VectorItem>{if (item != null) item} : layerItems(e, item);
    if (item == null) {
      _vectors.hand.items = const {};
    } else if (toggle) {
      var next = {...vectorItems};
      if (next.containsAll(whole)) {
        next.removeAll(whole);
      } else {
        next.addAll(whole);
      }
      _vectors.hand.items = next;
    } else {
      _vectors.hand.items = whole;
    }
    // The shape's own settings follow the last one picked.
    _vectors.hand.shape = item?.shape ?? -1;
    _vectors.hand.picks = const {};
    notifyListeners();
  }

  /// vectorAlignsShapes is whether the align tool lines up shapes -- the
  /// select shapes tool was the last select tool used -- or points.
  bool get vectorAlignsShapes => _vectors.lastSelect == VectorTool.selectShapes;

  /// _picksShapes is whether what is picked is shapes rather than points:
  /// the select shapes tool, or the align tool after it.
  bool get _picksShapes =>
      _vectors.tool == VectorTool.selectShapes ||
      (_vectors.tool == VectorTool.align && vectorAlignsShapes);

  /// vectorPickSeveral is whether a click with the shapes tool adds a shape
  /// to those picked, or takes it out, as Shift and a click do.
  bool get vectorPickSeveral => _vectors.hand.pickSeveral;

  set vectorPickSeveral(bool on) {
    if (_vectors.hand.pickSeveral == on) return;
    _vectors.hand.pickSeveral = on;
    notifyListeners();
  }

  /// vectorPickedRows is where each Layers row with a shape picked starts:
  /// what the select shapes tool has picked, or else the one picked shape's
  /// row. What the Layers panel lights up, and Merge merges.
  Set<int> get vectorPickedRows {
    var e = editingVector;
    if (e == null) return const {};
    var items = vectorItems;
    if (items.isNotEmpty) {
      return {
        for (var i in items)
          if (rowOf(e, i.shape) case var r?) r.start
      };
    }
    var at = _vectors.hand.shape;
    if (at < 0 || at >= (e.shapes?.length ?? 0)) return const {};
    if (rowOf(e, at) case var r?) return {r.start};
    return const {};
  }

  /// pickVectorRow picks the Layers row starting at [start] for the select
  /// shapes tool -- or, with [toggle], adds it to what is picked or takes it
  /// out -- so it is boxed on the canvas, ready to move or merge.
  void pickVectorRow(int start, {bool toggle = false}) {
    var e = editingVector;
    var row = e == null ? null : rowOf(e, start);
    if (e == null || row == null) return;
    var items = {for (var g in rowGroups(row)) (shape: g, part: 0)};
    var next = <VectorItem>{};
    if (toggle) {
      // Already picked as the one shape, without the shapes tool: that
      // counts as picked.
      next = {...vectorItems};
      if (next.isEmpty && _vectors.hand.shape >= 0) {
        if (rowOf(e, _vectors.hand.shape) case var r? when r.start != start) {
          next.addAll({for (var g in rowGroups(r)) (shape: g, part: 0)});
        }
      }
      if (next.containsAll(items)) {
        next.removeAll(items);
      } else {
        next.addAll(items);
      }
    } else {
      next = items;
    }
    if (_vectors.tool != VectorTool.selectShapes) {
      vectorTool = VectorTool.selectShapes;
    }
    _vectors.hand.items = next;
    _vectors.hand.shape = next.isEmpty ? -1 : start;
    _vectors.hand.picks = const {};
    notifyListeners();
  }

  /// mergeVectorRows makes the Layers rows picked one layer called [name]:
  /// their shapes side by side where the frontmost was, each keeping its own
  /// fill and line, and the layer picked. Answers whether it did (two or
  /// more rows picked).
  bool mergeVectorRows(String name) {
    var e = editingVector;
    if (e == null) return false;
    var rows = vectorPickedRows;
    var made = withRowsMerged(e, rows, name);
    if (made == null) return false;
    var (next, at) = made;
    var row = rowOf(next, at)!;
    _vectors.hand.picks = const {};
    _vectors.hand.items = {for (var g in rowGroups(row)) (shape: g, part: 0)};
    _vectors.hand.shape = at;
    replaceElement(next);
    return true;
  }

  /// pickVectorItems picks [items] -- or, with [add], adds them.
  void pickVectorItems(Set<VectorItem> items, {bool add = false}) {
    var e = editingVector;
    if (e != null) items = {for (var i in items) ...layerItems(e, i)};
    _vectors.hand.items = add ? {...vectorItems, ...items} : {...items};
    _vectors.hand.shape = items.isEmpty ? _vectors.hand.shape : items.first.shape;
    _vectors.hand.picks = const {};
    notifyListeners();
  }

  /// alignVectorItems lines the shapes picked up as [how] says.
  void alignVectorItems(VectorAlign how) {
    var e = editingVector;
    var items = vectorItems.toList();
    if (e == null || items.length < 2) return;
    replaceElement(withItemsAligned(e, items, how));
  }

  /// placeDrawingIn lays drawing [assetId], from the library, inside
  /// drawing [id] -- taken apart into shapes -- a quarter of its size, in
  /// its middle, as one Layers row named [name]; picked after, where the
  /// drawing is being edited, to be moved into place. What stopped it, or
  /// null.
  Future<String?> placeDrawingIn(String id, String assetId,
      {String name = ""}) async {
    var bytes = await CanvasMedia.load(MediaKind.vector, assetId);
    var read = bytes == null
        ? null
        : await importSvgAsync(utf8.decode(bytes, allowMalformed: true));
    if (read == null || read.shapes.isEmpty) {
      return "That drawing could not be read.";
    }
    // The drawing as it is now: the read took time.
    var e = _document.elementById(id);
    if (e is! VectorElement || e.shapes == null) {
      return "Take the drawing apart into shapes first.";
    }
    var shapes = e.shapes!;
    var placed = placedShapes(read.shapes, e.viewBox,
        layer: freshLayer(shapes),
        name: name.isEmpty ? "Placed drawing" : name);
    if (placed.isEmpty) return "That drawing has nothing in it to place.";
    var next = [...shapes, ...placed];
    replaceElement(e.copyWith(shapes: next));
    if (editingVector?.id == id) {
      vectorTool = VectorTool.selectShapes;
      pickVectorItems({
        for (var i = shapes.length; i < next.length; i++) (shape: i, part: 0)
      });
    }
    return null;
  }

  /// vectorConnectable is whether two shapes are picked to connect.
  bool get vectorConnectable {
    var e = editingVector;
    if (e == null) return false;
    var picked = vectorItems.map((i) => groupOf(e, i.shape)).toSet();
    return picked.length == 2 &&
        picked.every((i) => e.shapes![i].connect == null);
  }

  /// vectorConnector is the connector picked, alone, and its place.
  (int, VectorShape)? get vectorConnector {
    var e = editingVector;
    var picked = vectorSelectedShapes;
    if (e == null || picked.length != 1) return null;
    var shape = e.shapes![picked.single];
    return shape.connect == null ? null : (picked.single, shape);
  }

  /// connectVectorShapes joins the two shapes picked with a connector, an
  /// arrow from the first to the second, laid [route]; each is named, if it
  /// has no name, so the connector can keep hold of it. The connector is
  /// picked after.
  void connectVectorShapes({ConnectRoute route = ConnectRoute.straight}) {
    var e = editingVector;
    if (e == null || !vectorConnectable) return;
    var ends = [
      for (var i in vectorItems.map((i) => groupOf(e, i.shape)).toSet()) i
    ];
    var shapes = [...e.shapes!];
    var names = {for (var s in shapes) s.name};
    String nameOf(int i) {
      var s = shapes[i];
      if (s.name.isNotEmpty) return s.name;
      var n = i + 1;
      while (names.contains("Shape $n")) {
        n++;
      }
      names.add("Shape $n");
      shapes[i] = s.copyWith(name: "Shape $n");
      return "Shape $n";
    }

    var from = nameOf(ends[0]), to = nameOf(ends[1]);
    // Its line as thick as the shapes' own, a little heavier than a hair.
    var width = math.max(2.0, shapes[ends[0]].strokeWidth);
    shapes.add(VectorShape(
      paths: const [],
      stroke: shapes[ends[0]].stroke ?? const Color(0xFF333333),
      strokeWidth: width,
      cap: ui.StrokeCap.round,
      join: ui.StrokeJoin.round,
      headEnd: VectorHead.arrow,
      name: "$from to $to",
      connect: VectorConnect(from: from, to: to, route: route),
    ));
    replaceElement(e.copyWith(shapes: shapes));
    _vectors.hand.items = {(shape: shapes.length - 1, part: 0)};
    _vectors.hand.shape = shapes.length - 1;
    _vectors.hand.picks = const {};
    notifyListeners();
  }

  /// editVectorConnector changes the connector picked: its way, or its
  /// label ([label] empty takes it off).
  void editVectorConnector({ConnectRoute? route, String? label}) {
    var e = editingVector;
    var picked = vectorConnector;
    if (e == null || picked == null) return;
    var (i, shape) = picked;
    var next = shape;
    if (route != null) {
      next = next.copyWith(connect: next.connect!.copyWith(route: route));
    }
    if (label != null) {
      var size = math.max(12.0, e.viewBox.height / 30);
      next = label.isEmpty
          ? next.copyWith(clearLabel: true)
          : next.copyWith(
              label: (shape.label ??
                      VectorLabel(
                          size: size,
                          width: size * 12,
                          color: shape.stroke,
                          align: ui.TextAlign.center))
                  .copyWith(text: label));
    }
    var shapes = [...e.shapes!];
    shapes[i] = next;
    replaceElement(e.copyWith(shapes: shapes));
  }

  /// vectorSelectedShapes is the shapes picked -- each the first of its
  /// run of combined shapes -- whichever select tool picked them: what the
  /// tint, the rub-out and the pencil work on, where any are. Empty for
  /// none, when they work on whatever they go over.
  Set<int> get vectorSelectedShapes {
    var e = editingVector;
    if (e == null) return const {};
    var items = vectorItems;
    if (items.isNotEmpty) return {for (var i in items) groupOf(e, i.shape)};
    if (_vectors.hand.shape >= 0 && _vectors.hand.shape < (e.shapes?.length ?? 0)) {
      return {groupOf(e, _vectors.hand.shape)};
    }
    return const {};
  }

  void pickVectorShape(int shape) {
    if (_vectors.hand.shape == shape && _vectors.hand.picks.isEmpty) return;
    _vectors.hand.shape = shape;
    _vectors.hand.picks = const {};
    notifyListeners();
  }

  /// pickVectorPoint picks [pick] alone -- or, with [toggle], adds it to the
  /// points picked or takes it out, which is Shift and a click.
  void pickVectorPoint(VectorPick? pick, {bool toggle = false}) {
    Set<VectorPick> next;
    if (pick == null) {
      next = const {};
    } else if (toggle) {
      next = {..._vectors.hand.picks};
      if (!next.remove(pick)) next.add(pick);
    } else {
      next = {pick};
    }
    if (setEquals(next, _vectors.hand.picks)) return;
    _vectors.hand.picks = next;
    if (pick != null) _vectors.hand.shape = pick.shape;
    notifyListeners();
  }

  /// pickVectorPoints picks [picks] at once: a box dragged across them.
  void pickVectorPoints(Set<VectorPick> picks) {
    _vectors.hand.picks = {...picks};
    if (picks.isNotEmpty) _vectors.hand.shape = picks.first.shape;
    notifyListeners();
  }

  /// deleteVectorPoint takes out the picked points, answering whether any.
  bool deleteVectorPoint() {
    var e = editingVector, picks = _vectors.hand.picks;
    if (e == null) return false;
    // Shapes picked with the shapes tool: every point of each of them. Not
    // just the last one picked, and let go of once gone -- left, the picks
    // pointed at the shapes that moved up into their places, which then
    // looked picked but were not, and Delete did nothing (the owner).
    if (picks.isEmpty && _vectors.hand.items.isNotEmpty) {
      picks = itemPicks(e, vectorItems);
    }
    // A shape picked whole, with no points: every point of it.
    if (picks.isEmpty && _vectors.hand.shape >= 0) {
      var shape = e.shapes?.elementAtOrNull(_vectors.hand.shape);
      if (shape != null) {
        picks = {
          for (var (p, run) in shape.paths.indexed)
            for (var n = 0; n < run.nodes.length; n++)
              VectorPick(_vectors.hand.shape, p, n),
        };
      }
    }
    if (picks.isEmpty) return false;
    var next = withoutPoints(e, picks);
    _vectors.hand.picks = const {};
    _vectors.hand.items = const {};
    _vectors.hand.penFrom = null;
    if ((next.shapes?.length ?? 0) < (e.shapes?.length ?? 0)) {
      _vectors.hand.shape = -1;
    }
    replaceElement(next);
    return true;
  }

  /// _leaveVectorIfUnpicked stops editing a drawing that is no longer the one
  /// selected: picking something else is how editing is finished.
  void _leaveVectorIfUnpicked() {
    var id = _vectorEditing;
    if (id == null) return;
    if (_selection.length == 1 && _selection.first == id) return;
    _fitEditedVector();
    _vectorEditing = null;
    _resetVectorEditing();
  }

  /// _fitEditedVector grows the box of the drawing being left to take in
  /// whatever the editing carried past it. See boxedToDrawing.
  void _fitEditedVector() {
    var e = editingVector;
    if (e == null) return;
    // A sprite's frame open on the canvas keeps the frame's own box: fitted
    // to what is drawn, the frame would be saved cropped and moved.
    if (_panelState.frameEdit?.vector == e.id) return;
    if (_panelState.frameEditsOthers.any((f) => f.vector == e.id)) return;
    var fitted = boxedToDrawing(e);
    if (identical(fitted, e)) return;
    apply(_document.withElement(fitted));
  }

  /// isOnlySelected is whether [id] is the one element selected.
  bool isOnlySelected(String id) =>
      _selection.length == 1 && _selection.first == id;

  /// selectAlone selects [id] alone unless it already is the one element
  /// selected, when it leaves the selection as it is: a press on a control
  /// of the element picked keeps what else selectOnly would clear.
  void selectAlone(String id) {
    if (!isOnlySelected(id)) selectOnly(id);
  }

  void selectOnly(String id) {
    if (_selection.length == 1 &&
        _selection.first == id &&
        !_backgroundSelected &&
        _offCanvas.isEmpty) {
      return;
    }
    _backgroundSelected = false;
    _offCanvas = const {};
    _selection = {id};
    _leaveVectorIfUnpicked();
    _focusedPlayer = null;
    // One of several sprite frames open together, tapped: drawn on now.
    if (_panelState.frameEditsOthers.any((f) => f.vector == id)) {
      switchSpriteFrameEdit(id);
      return;
    }
    notifyListeners();
  }

  /// selectMany picks out a set at once, for the things that work on several
  /// -- the alignment tools, and a sweep over empty space.
  void selectMany(Set<String> ids) {
    _backgroundSelected = false;
    _offCanvas = const {};
    _selection = {...ids};
    _leaveVectorIfUnpicked();
    _focusedPlayer = null;
    notifyListeners();
  }

  void toggleSelected(String id) {
    _backgroundSelected = false;
    _selection = {..._selection};
    _selection.contains(id) ? _selection.remove(id) : _selection.add(id);
    notifyListeners();
  }

  /// clipSelection is every clip picked on the timeline: the selection, and
  /// the clips picked on another canvas (another scene's, or the master's
  /// seen from a scene). Those are not in the selection, which is only ever
  /// the canvas in front of the reader, but are lit and moved with the rest.
  Set<String> get clipSelection =>
      _offCanvas.isEmpty ? _selection : {..._selection, ..._offCanvas};

  bool _onCanvas(String id) => _document.indexOf(id) >= 0;

  /// pickClip picks the clip [id] on the timeline, wherever it is -- or,
  /// with [toggle], adds it to what is picked or takes it out.
  void pickClip(String id, {bool toggle = false}) {
    if (_onCanvas(id)) {
      toggle ? toggleSelected(id) : selectOnly(id);
      return;
    }
    if (toggle) {
      var next = {..._offCanvas};
      if (!next.remove(id)) next.add(id);
      _offCanvas = next;
    } else {
      _backgroundSelected = false;
      _focusedPlayer = null;
      _selection = {};
      _offCanvas = {id};
    }
    notifyListeners();
  }

  /// pickedClip is the one clip picked on the timeline from another canvas
  /// -- the master's music, seen from a scene -- when it is the only thing
  /// picked, so its settings can be shown and changed from here.
  CanvasElement? get pickedClip {
    if (_selection.isNotEmpty || _offCanvas.length != 1) return null;
    var id = _offCanvas.single;
    CanvasElement? found;
    _everyElement(_document, (e, _) {
      if (e.id == id) found = e;
      return e;
    });
    return found;
  }

  /// replaceAnywhere changes element [next] wherever it is: here, on the
  /// master or in another scene.
  void replaceAnywhere(CanvasElement next, {bool transient = false}) {
    var doc = _replacedAnywhere(_document, next);
    if (doc == null) return;
    apply(doc, transient: transient);
  }

  /// pickClips picks [ids] on the timeline, wherever each is: a lanes box.
  void pickClips(Set<String> ids) {
    _backgroundSelected = false;
    _focusedPlayer = null;
    _selection = {
      for (var id in ids)
        if (_onCanvas(id)) id
    };
    _offCanvas = {
      for (var id in ids)
        if (!_onCanvas(id)) id
    };
    notifyListeners();
  }
}

/// _VectorState is what CanvasVectors keeps between calls. Its own fields
/// are the drawing tools' settings: the tool in hand and what the person
/// chose for each tool, what was copied, the eyedropper's. They stay from
/// one drawing to the next. What is in hand in the drawing edited is
/// [hand], made anew when its editing ends (_resetVectorEditing). The
/// controller holds one, as _vectors. Most fields are read and set through
/// CanvasVectors' getters and setters above, which say what each is.
class _VectorState {
  /// hand is what is picked and under way in the drawing edited.
  _VectorHand hand = _VectorHand();

  /// solo is the layer shown alone, with its painter hook: let go of with
  /// the editing, but by hand, as the hook must go too.
  bool solo = false;

  VectorTool tool = VectorTool.select;

  bool cornerRound = true;

  double cornerSize = 20;

  VectorHandleDrag handleDrag = VectorHandleDrag.any;

  bool handleSnap = false;

  /// copiedShapes is the last points copied, and pastes how many times
  /// they have been pasted since: each paste lands a step further off.
  List<VectorShape> copiedShapes = const [];
  int pastes = 0;

  VectorBrush brush = builtInBrushes.first;

  bool pencilPoints = false;

  VectorLanes lanes = VectorLanes.none;

  VectorShapeKind shapeKind = VectorShapeKind.box;

  int shapeSides = 5;

  double starInner = 0.45;

  double shapeCorner = 0.2;

  Color? shapeFill = const Color(0xFF8AB4F8);

  Color? shapeLine = const Color(0xFF202124);

  double shapeWidth = 3;

  bool eraseWhole = false;

  double eraseSize = 20;

  double eraseSoft = 0;

  bool eraseLine = true;

  bool eraseFill = true;

  bool mirrorAcross = false;

  bool mirrorDown = false;

  bool quickFill = false;

  VectorText textStyle = const VectorText();

  Color textColour = const Color(0xFF000000);

  ValueChanged<Color>? onSampled;

  Color? sampled;

  double knifeGap = 1;

  double fillGap = 3;

  Color pencilFill = const Color(0xFF8AB4F8);

  Color pencilColour = const Color(0xFF202124);

  List<StylusAction> stylusButtons = const [
    StylusAction.pickColour,
    StylusAction.pan,
    StylusAction.undo,
  ];

  StylusAction stylusEraser = StylusAction.erase;

  PaintSpec tint = const PaintSpec(Color(0xFFE5484D));

  double brushSize = 24;

  double brushSoft = 0.5;

  bool tintLine = true;

  bool tintFill = true;

  /// The bone tool's: building (Rig) or posing, and which way a reached
  /// limb bends. See bone_editing.dart.
  bool boneRig = true;
  bool boneTie = false;

  /// Painting weights (between Rig and Pose): the brush's size on screen,
  /// how hard each pass paints, and whether it takes the pull away.
  bool bonePaint = false;
  double boneBrush = 30;
  double boneBrushStrength = 0.5;
  bool boneBrushErase = false;

  VectorTool lastSelect = VectorTool.select;
}

/// _VectorHand is what is in hand while one drawing is edited: what is
/// picked and what a tool has under way. Its editing ending makes a fresh
/// one (_resetVectorEditing), so a field added here starts again with each
/// drawing without anyone listing it. Most are read and set through
/// CanvasVectors' getters and setters above, which say what each is.
class _VectorHand {
  int shape = -1;

  Set<VectorPick> picks = const {};

  /// items is what the select shapes tool has picked.
  Set<VectorItem> items = const {};

  VectorPick? penFrom;

  Set<int> combining = const {};

  int shapeMade = -1;

  /// pickSeveral is whether a click with the shapes tool adds to what is
  /// picked, as Shift does: on a pen display there is no Shift to hold.
  bool pickSeveral = false;

  /// corner is the corner the corner tool last made: the drawing before,
  /// the point, the drawing after and its two new points. Still in the
  /// making while those points alone are picked and the drawing unchanged.
  ({
    VectorElement before,
    VectorPick at,
    VectorElement after,
    Set<VectorPick> picks
  })? corner;

  /// typing is the text shape being typed into, or -1.
  int typing = -1;

  /// retyping is whether the text picked is being set in another type as a
  /// value is dragged, its undo step held open.
  bool retyping = false;

  /// The bone tool's chain under way (its last joint, and the bone the
  /// next hangs from) and the bone picked. See bone_editing.dart.
  Offset? bonePending;
  String bonePendingParent = "";
  String? bonePicked;

  /// sameAs is whether [o] holds the same in every field: see
  /// vectorHandAtStart. Every field is named here, which
  /// canvas_vector_hand_test holds.
  bool sameAs(_VectorHand o) =>
      shape == o.shape &&
      setEquals(picks, o.picks) &&
      setEquals(items, o.items) &&
      penFrom == o.penFrom &&
      setEquals(combining, o.combining) &&
      shapeMade == o.shapeMade &&
      pickSeveral == o.pickSeveral &&
      corner == o.corner &&
      typing == o.typing &&
      retyping == o.retyping &&
      bonePending == o.bonePending &&
      bonePendingParent == o.bonePendingParent &&
      bonePicked == o.bonePicked;
}
