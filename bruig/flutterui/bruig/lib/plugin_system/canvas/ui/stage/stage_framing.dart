part of 'canvas_stage.dart';

// A picture reframed inside its frame: where the whole picture is drawn
// while it is moved in its box, and the drag that moves it. "Framing" here is
// the picture in its frame, not the camera's view of the scene. Part of
// CanvasStageState: its fields, lifecycle and build are in canvas_stage.dart.

extension StagePictureFraming on CanvasStageState {
  /// _framingPlacement is where the picture is drawn in [on], the element's
  /// box as the painter lays it out on the frame shown, from what draws it.
  ImagePlacement? _framingPlacement(
      ImageElement e, ui.Image image, ElementOnPage on) {
    var inner = _framingRect(e, on);
    if (inner.width <= 0 || inner.height <= 0) return null;
    return placeImage(
        Size(image.width.toDouble(), image.height.toDouble()), inner, e.fit,
        crop: e.crop, framing: e.framing);
  }

  /// _framingRect is where the reframed picture is drawn in the element's
  /// box [on]: its frame, or, layered, its own place in the frame, which is
  /// less than the whole once the frame grows round a layer or stroke.
  Rect _framingRect(ImageElement e, ElementOnPage on) {
    var inner = e.box.inner(on.box);
    if (!e.layered) return inner;
    var base =
        e.stack.firstWhere((l) => l.isBase, orElse: () => ImageLayer.base);
    return layerRect(inner, base.place);
  }

  /// _framingView is the whole reframed picture, placed where its visible
  /// part is in the element's box, and the place the painter lays that box
  /// on the page by, for the painter.
  StageFraming? _framingView() {
    if (_framedPicture() case (var e, var image)) {
      var on = _hit.placed(e);
      var placement = _framingPlacement(e, image, on);
      if (placement == null || placement.src.width <= 0) return null;

      var base =
          e.stack.firstWhere((l) => l.isBase, orElse: () => ImageLayer.base);
      return (
        image: image,
        src: placement.whole,
        dst: placement.wholeDst,
        frame: _framingRect(e, on),
        place: on.place,
        flipX: base.flipX,
        flipY: base.flipY,
      );
    }
    return null;
  }

  /// _applyFraming moves the picture inside its frame by the pointer's travel
  /// since the press. Travel is measured in the element's box, where the
  /// painter draws the picture before laying the box on the page, and
  /// framing in fractions of the slack, so it converts through the placement
  /// and follows the pointer at any zoom and however the picture is turned,
  /// slanted, sized or moved on this frame. Dragging right moves the picture
  /// right.
  void _applyFraming(Offset doc) {
    if (_framedPicture() case (var e, var image)) {
      var on = _hit.placed(e);
      var placement = _framingPlacement(e, image, on);
      if (placement == null || on.place.flattens) return;
      // Box units per picture pixel.
      var perPixel = placement.src.width <= 0
          ? 0.0
          : placement.dst.width / placement.src.width;
      if (perPixel <= 0) return;
      var slack = placement.slack;

      // Into the box, and the picture's mirror undone, so the picture moves
      // with the pointer. Turned and slanted only, as it rests, the travel
      // alone is turned back: an upright picture at rest moves by exactly
      // the pointer's travel.
      var place = on.place;
      var travel = place.turnsAndSlantsOnly
          ? place.frame.invert(doc - _dragStart)
          : place.unplace(doc) - place.unplace(_dragStart);
      var base =
          e.stack.firstWhere((l) => l.isBase, orElse: () => ImageLayer.base);
      travel = Offset(base.flipX ? -travel.dx : travel.dx,
          base.flipY ? -travel.dy : travel.dy);

      controller.replaceElement(
          e.copyWith(
              framing: e.framing.copyWith(
            x: slack.dx <= 0
                ? _framingStart.x
                : _framingStart.x - travel.dx / perPixel / slack.dx,
            y: slack.dy <= 0
                ? _framingStart.y
                : _framingStart.y - travel.dy / perPixel / slack.dy,
          )),
          transient: true);
    }
  }
}
