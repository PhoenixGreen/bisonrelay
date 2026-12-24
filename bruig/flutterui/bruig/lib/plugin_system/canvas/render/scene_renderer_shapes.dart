part of 'scene_renderer.dart';

// Shapes, lines and paths: a shape's painter and where its words go
// (labelRoom), a stroke's painter, and where a line's or a path's curve is
// on the page (strokeOnPage, curveOfElement), which the selection box, the
// press, text riding it and Follow path all ask. With them, where any
// element is drawn (visualBoundsOf, hasOwnGeometry), since a stroke, text on
// a line and an element on a stage are where that is not its box. Part of
// scene_renderer.dart.

/// visualBoundsOf is where [element] is drawn, which differs from its moved
/// box on a stage, for a line or a path (round its curve as drawn, with
/// room for its width and ends), and for text on a line. The selection box
/// of a stroke, of text on a line, of something on a stage and of several
/// selected, and the on-canvas text editor, use it; a lone element's own is
/// its box laid out by its place (ElementPlace.boxOnPage).
Rect visualBoundsOf(CanvasElement element, CanvasDocument? doc, int frame,
    {LiveMotion? live}) {
  // With its clips' moves on it: see movedBoundsAt.
  Rect moved() => doc == null
      ? element.boundsAt(frame)
      : element.movedBoundsAt(frame, doc, live: live);
  if (element.base.spot != null && doc != null) {
    if (stagedIn(doc, element, frame) case var at?) return at.box;
  }
  if (element is TextElement) {
    var curve = _curveFor(element, doc, frame);
    if (curve != null) {
      // Slid along the line where the pose says, as the painter places them
      // (_paintTextBody).
      var on = element.curve!;
      var slide = poseWithMotion(element, frame, doc, live: live)
          .values[KeyframeChannel.slide];
      var glyphs = placeTextOnPath(element.displayText, element.textSpec, curve,
          slide == null ? on : on.copyWith(offset: slide),
          parts: element.drawnParts);
      var box = textOnPathBounds(glyphs, element.curve!);
      // No letters placed (empty, or slid off the end): the line itself.
      return box ?? _boundsOfPoints(curve) ?? moved();
    }
    return moved();
  }

  if (element is StrokedElement) {
    var drawn = strokeOnPage(element, frame, doc, live);
    var box = _boundsOfPoints(drawn?.curve);
    if (drawn == null || box == null) return moved();
    // Room for the stroke, centred on the curve, and as far as the ends it
    // draws reach from its tips (EndMark.reach, measured on each mark), both
    // as wide as the pose draws them; then round each mark's ink laid on
    // the page, which a slant can carry further than that.
    var stroke = element.drawnStroke;
    var width = math.max(stroke.strokeWidth, 1);
    var marks = strokeEndMarks(drawn.shaped.curve, stroke);
    var reach = marks.fold(0.0, (far, m) => math.max(far, m.reach));
    var room = box.inflate(drawn.place.stretch *
        width *
        math.max(reach / math.max(stroke.strokeWidth, 1e-9), 1.5));
    for (var mark in marks) {
      for (var p in mark.ink) {
        var at = drawn.place.place(p);
        room = room.expandToInclude(Rect.fromLTWH(at.dx, at.dy, 0, 0));
      }
    }
    return room;
  }

  // A mirrored page number is drawn across the page: see drawnBox.
  if (element is CounterElement && doc != null) {
    return element.drawnBox(moved(),
        page: doc.size.rect, leftHand: doc.pageIsLeftHand);
  }

  return moved();
}

Rect? _boundsOfPoints(List<Offset>? points) {
  if (points == null || points.isEmpty) return null;
  var left = points.first.dx, right = points.first.dx;
  var top = points.first.dy, bottom = points.first.dy;
  for (var p in points) {
    left = math.min(left, p.dx);
    right = math.max(right, p.dx);
    top = math.min(top, p.dy);
    bottom = math.max(bottom, p.dy);
  }
  return Rect.fromLTRB(left, top, right, bottom);
}

/// hasOwnGeometry is whether an element's size and angle are its own: not
/// for text riding a line, whose place, size and turn are the line's.
bool hasOwnGeometry(CanvasElement element, CanvasDocument? doc, int frame,
        {Staging? staging}) =>
    !(element is TextElement && _curveFor(element, doc, frame) != null) &&
    // Nor for something standing on a stage: the camera sizes and turns it.
    !(element.base.spot != null &&
        doc != null &&
        (staging ?? Staging.of(doc, frame)).of(element) != null);

/// placesItsBox is whether [element] is drawn as its box laid on the page by
/// its place (placeOnPage), so that its outline is that box's corners laid
/// so (ElementPlace.corners) and the upright box round it is round them
/// (reachOnPage).
/// Not a line or a path (round its curve), text on a line or something
/// standing on a 3D stage (see hasOwnGeometry), a camera (its frame) or a
/// team on a pitch (the pitch places it), which keep answers of their own.
bool placesItsBox(CanvasElement element, CanvasDocument? doc, int frame,
        {Staging? staging}) =>
    element is! StrokedElement &&
    element is! CameraElement &&
    !(element is TeamElement && element.linked) &&
    hasOwnGeometry(element, doc, frame, staging: staging);

/// reachOnPage is the upright box round [element] as it is drawn on
/// [frame], round its box's corners laid on the page: for one reused, round
/// every copy's. What a marquee takes, what a move snaps to and by,
/// several selected and align and spread measure. Null where it does not
/// place its box (placesItsBox), whose own answer stands.
Rect? reachOnPage(CanvasElement element, int frame, CanvasDocument doc,
    {LiveMotion? live}) {
  if (!placesItsBox(element, doc, frame)) return null;
  Rect one(int? i) {
    var on = placeOnPage(element, frame, doc, live, instance: i);
    return on.place.reach(on.box);
  }

  if (element.base.motion.instances case var set? when set.count > 0) {
    var all = one(0);
    for (var i = 1; i < set.count; i++) {
      all = all.expandToInclude(one(i));
    }
    return all;
  }
  return one(null);
}

/// StrokeOnPage is a line or a path as paintElement draws it on a frame:
/// [shaped] by its pose (a line bowed as the pose keys it), its box laid on
/// the page by [place], and its curve there, as points along it, [curve].
typedef StrokeOnPage = ({
  StrokedElement shaped,
  ElementPlace place,
  List<Offset> curve,
});

/// strokeOnPage is where [element]'s stroke is drawn on [frame] of [doc]:
/// with everything that moves it then (its keys, clips and devices, about
/// its anchor, through its turn and slant), or as it rests with no frame
/// given. Null for anything not a stroke, or a stroke with no curve. The
/// selection box, the press, text set on a line and Follow path all ask it,
/// and it is laid out by the pose and the place the painter lays the
/// element out by (placeOnPage), so they cannot part.
StrokeOnPage? strokeOnPage(CanvasElement? element,
    [int? frame, CanvasDocument? doc, LiveMotion? live]) {
  if (element is! StrokedElement) return null;
  if (frame == null) {
    if (_restingKept[element] case (var known,)) return known;
    var resting = _strokeOn(
        ElementOnPage(element, Keyframe.rest, element.placedBy(Keyframe.rest)));
    _restingKept[element] = (resting,);
    return resting;
  }
  // Kept beside the answer placeOnPage keeps, while it hands back that one:
  // the stage asks at every move of the pointer and every paint.
  var on = placeOnPage(element, frame, doc, live);
  if (_strokesKept[element] case (var from, var known)
      when identical(from, on)) {
    return known;
  }
  var drawn = _strokeOn(on);
  if (on.kept) _strokesKept[element] = (on, drawn);
  return drawn;
}

/// _strokesKept is each stroke's last answer from strokeOnPage on a frame,
/// with the place it was worked out from; _restingKept its answer as it
/// rests.
final Expando<(ElementOnPage, StrokeOnPage?)> _strokesKept =
    Expando("strokeOnPage");
final Expando<(StrokeOnPage?,)> _restingKept = Expando("strokeAtRest");

/// _strokeOn is the stroke [on] lays out: bowed by its pose, and its curve
/// laid on the page by its place.
StrokeOnPage? _strokeOn(ElementOnPage on) {
  var element = on.drawn;
  if (element is! StrokedElement) return null;
  var shaped = element.bowedBy(on.pose);
  var curve = shaped.curvePlaced(on.place);
  if (curve.isEmpty) return null;
  return (shaped: shaped, place: on.place, curve: curve);
}

/// curveOfElement is [strokeOnPage]'s curve: where [element]'s curve is
/// drawn on the page on [frame], as points along it.
List<Offset>? curveOfElement(CanvasElement? element,
        [int? frame, CanvasDocument? doc, LiveMotion? live]) =>
    strokeOnPage(element, frame, doc, live)?.curve;

/// travelPathOf is what something following [element] travels along, in
/// document space: a path or line element's curve; or, in a drawing, the
/// outline of its [shape]th shape (from 1), or its first open line for 0
/// -- a diagram's arrow -- walked from its start. Null for anything else.
List<Offset>? travelPathOf(CanvasElement? element, int shape,
    [int? frame, CanvasDocument? doc, LiveMotion? live]) {
  if (curveOfElement(element, frame, doc, live) case var curve?) return curve;
  if (element is! VectorElement || element.shapes == null) return null;
  var drawn = vectorDrawn(element.shapes!);
  if (drawn.isEmpty) return null;
  var pick = shape >= 1
      ? (shape <= drawn.length ? drawn[shape - 1] : null)
      : drawn.where((d) => d.style.paths.any((r) => !r.closed)).firstOrNull ??
          drawn.first;
  if (pick == null) return null;
  var metric = pick.outline.computeMetrics().firstOrNull;
  if (metric == null || metric.length <= 0) return null;
  var bounds = frame == null
      ? Rect.fromLTWH(element.x, element.y, element.width, element.height)
      : element.boundsAt(frame);
  var place = element.placement(bounds, element.viewBox);
  var n = (metric.length / 3).ceil().clamp(8, 400);
  return [
    for (var i = 0; i <= n; i++)
      if (metric.getTangentForOffset(metric.length * i / n) case var t?)
        Offset(t.position.dx * place.sx + place.dx,
            t.position.dy * place.sy + place.dy),
  ];
}

/// curveUnderText is the line a text element is riding, in document space.
List<Offset>? curveUnderText(TextElement e, CanvasDocument? doc, int frame) =>
    _curveFor(e, doc, frame);

/// _curveFor is the line text [e] rides, as document-space points, or null
/// where its words are not set on a line (TextElement.wordsSetIn). Found by
/// id, so the text follows it; if deleted, the text uses its box. Where the
/// line is drawn on [frame], however it moves there, by what plays on the
/// timeline and not from slots, so the text's painter, selection box and
/// press, which have no slots to hand alike, agree.
List<Offset>? _curveFor(TextElement e, CanvasDocument? doc, int frame) {
  if (e.wordsSetIn(doc) != WordsSet.onLine) return null;
  return curveOfElement(doc!.elementById(e.curve!.elementId), frame, doc);
}

void _paintShape(ui.Canvas canvas, Rect bounds, ShapeElement e,
    [CanvasImageSource? images]) {
  var rect = shapeBox(e.shape, bounds);
  var path = shapeOutline(e, bounds);

  // Across the shape's own bounds, so a gradient runs the shape's length.
  var area = path.getBounds();
  // A fade of its own counts as a fill: the flat colour may have been turned
  // all the way down on the way to setting one. See PaintSpec.shows.
  var filled = PaintSpec(e.fill, gradient: e.fillFade);
  if (filled.shows) {
    canvas.drawPath(path, filled.into(Paint(), area));
  }
  // A picture or a pattern inside it, cut to the outline. See TextFill.
  if (e.painted.on) {
    paintThroughText(
        canvas, area, e.painted, images, () => canvas.drawPath(path, Paint()));
  }
  var stroked = PaintSpec(e.strokeColor, gradient: e.strokeFade);
  if (e.strokeWidth > 0 && stroked.shows) {
    canvas.drawPath(
        path,
        stroked.into(
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = e.strokeWidth
              ..strokeJoin = StrokeJoin.round,
            area));
  }

  // As typed: the layout puts the words in their case.
  if (e.text.isNotEmpty) {
    paintTextInBox(canvas, e.text, e.textSpec, labelRoom(e, rect));
  }
}

/// labelRoom is where a shape's label is set in [rect], the box its outline
/// is drawn in (shapeBox): its padding, or else its kind's own inset
/// (ShapeKind.labelInsetWith, labelDrop).
Rect labelRoom(ShapeElement e, Rect rect) {
  // A bubble's words go in its body: the box less whatever the tail took.
  var room =
      e.shape == ShapeKind.speechBubble ? bubbleBodyRect(rect, e.bubble) : rect;
  if (e.padded) return e.pad.inner(room);
  var box = room.deflate(room.shortestSide * e.labelInset);
  var drop = e.shape.labelDrop;
  return drop == 0 ? box : box.translate(0, rect.height * drop);
}

/// _paintStroked draws a line's or a path's stroke along its curve, in its
/// box: the canvas is already turned and slanted as it is (paintElement). A
/// guide path (PathElement.guide) is scaffolding: drawn only while
/// [editing], never in anything published.
void _paintStroked(ui.Canvas canvas, StrokedElement e, bool editing,
    [StrokeTrim trim = untrimmed]) {
  if (e is PathElement && e.guide && !editing) return;
  var curve = trimPath(e.curve, trim);
  // Trimmed to nothing: nothing drawn, its ends included.
  if (!identical(curve, e.curve) && curve.computeMetrics().isEmpty) return;
  paintStroke(canvas, curve, e.drawnStroke);
}
