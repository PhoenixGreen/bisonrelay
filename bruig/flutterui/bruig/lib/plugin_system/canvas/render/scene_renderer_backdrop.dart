part of 'scene_renderer.dart';

// The page's own background -- its pattern, or the 3D stage or scenery in
// the pattern's place, with the picture, the drawing and the video over it
// -- and the Background element drawn the same way. Part of
// scene_renderer.dart.

void _paintDocumentBackground(
    ui.Canvas canvas,
    Rect rect,
    CanvasDocument doc,
    double time,
    CanvasImageSource? images,
    ProceduralCache? backgrounds,
    double frameRate,
    [ui.Image? backdrop,
    VideoShow Function(VideoElement)? videoShow,
    StageCameraOf stageCamera = ownCamera]) {
  // A backdrop handed in is the background rasterised once (ExportBackdrop).
  if (backdrop != null) return _paintRasterised(canvas, rect, backdrop);
  // The master's own when the shared canvas is on and has one.
  var bg = doc.drawnBackground;
  var picture = bg.shownPicture;
  var decoded = picture == null
      ? null
      : images?.resolve(picture.assetId, picture.removal);
  // A decoded picture covering the page uncut hides it: skip generating.
  var covered = decoded != null &&
      picture!.fit == ImageFit.cover &&
      !picture.removal.active &&
      picture.frame == null &&
      picture.box.padding == 0;
  // The stage or scenery in the pattern's place; whatever stands on a stage
  // is drawn in front.
  var drawn = _paintStageOrScenery(canvas, rect, bg.backdrop,
      () => bg.stageOn(rect), () => bg.parallaxOn(rect), time, frameRate,
      images: images,
      loopFrames: parallaxLoopFrames(doc),
      stageCamera: stageCamera);
  if (!drawn && !covered) {
    _paintKeptPattern(
        canvas, rect, bg.spec, time, frameRate, images, backgrounds);
  }
  _paintCarried(canvas, rect, bg,
      images: images, pictureReady: decoded != null, videoShow: videoShow);
}

/// _paintRasterised draws [backdrop], the background rasterised once, over
/// [rect]: unfiltered at one pixel to one, matching the slow road; scaled
/// under a scene's camera, and filtered like any scaled picture.
void _paintRasterised(ui.Canvas canvas, Rect rect, ui.Image backdrop) {
  var m = canvas.getTransform();
  var across = rect.width * math.sqrt(m[0] * m[0] + m[1] * m[1]);
  var exact = (across - backdrop.width).abs() < 0.5;
  canvas.drawImageRect(
      backdrop,
      Rect.fromLTWH(
          0, 0, backdrop.width.toDouble(), backdrop.height.toDouble()),
      rect,
      Paint()
        ..filterQuality = exact ? FilterQuality.none : FilterQuality.medium);
}

/// _paintCarried draws what [bg] carries over its pattern: the picture
/// (once [pictureReady]), the drawing and the video, each an element
/// stretched to the page whatever box it was saved with.
void _paintCarried(ui.Canvas canvas, Rect rect, CanvasBackground bg,
    {CanvasImageSource? images,
    required bool pictureReady,
    VideoShow Function(VideoElement)? videoShow}) {
  T onPage<T extends CanvasElement>(T e) => e.rebase(ElementBase(
      id: e.id,
      x: rect.left,
      y: rect.top,
      width: rect.width,
      height: rect.height)) as T;

  if (bg.shownPicture case var picture? when pictureReady) {
    _paintImage(canvas, rect, onPage(picture), images);
  }
  if (bg.drawing case var drawing? when drawing.hasDrawing) {
    paintVector(canvas, rect, onPage(drawing), images);
  }
  if (bg.video case var video? when !video.clip.isEmpty) {
    var page = onPage(video);
    _paintVideo(canvas, rect, page,
        videoShow?.call(page) ?? VideoShow.idle(page), images,
        placeholder: false);
  }
}

/// _paintStageOrScenery draws a background showing a stage (seen through
/// [stageCamera]) or scenery ([kind]) on the frame [time] falls on, and says
/// whether it did: false for a pattern, which its caller draws.
bool _paintStageOrScenery(
    ui.Canvas canvas,
    Rect rect,
    BackdropKind kind,
    Carried<StageSet> Function() stage,
    Carried<ParallaxScenery> Function() scenery,
    double time,
    double frameRate,
    {CanvasImageSource? images,
    int? loopFrames,
    StageCameraOf stageCamera = ownCamera}) {
  if (kind == BackdropKind.flat) return false;
  var frame = (time * frameRate).round();
  if (kind == BackdropKind.stage) {
    paintStage(canvas, rect, stage(), frame,
        images: images, camera: stageCamera);
  } else {
    var s = scenery();
    paintParallax(canvas, rect, s.value, frame,
        track: s.track,
        frameRate: frameRate,
        images: images,
        loopFrames: loopFrames);
  }
  return true;
}

/// _paintKeptPattern draws [spec] from the picture kept of it where there is
/// one, else paints it. An [element]'s differs from the page's in two ways:
/// it is never shown another pattern's picture of the same size while its
/// own is made (two panels the same size would flash each other's), and
/// while a gesture drafts (a panel resized) its latest picture is stretched
/// rather than one made at every size it passes through. The page is never
/// resized by a gesture, and has no other the same size to mistake.
void _paintKeptPattern(
    ui.Canvas canvas,
    Rect rect,
    ProceduralSpec spec,
    double time,
    double frameRate,
    CanvasImageSource? images,
    ProceduralCache? backgrounds,
    {bool element = false}) {
  var drafting = element && RasterCache.drafting;
  var ready = backgrounds?.imageFor(spec, rect.size,
          images: images, make: !drafting, standIn: !element, on: canvas) ??
      (drafting ? backgrounds?.latestFor(spec) : null);
  if (ready != null) {
    canvas.drawImageRect(
        ready,
        Rect.fromLTWH(0, 0, ready.width.toDouble(), ready.height.toDouble()),
        rect,
        Paint()..filterQuality = FilterQuality.low);
    return;
  }
  // The rate as well as the time: a movement that runs once is counted in
  // frames. See ProceduralSpec.passFrames.
  paintProcedural(canvas, rect, spec,
      time: time, frameRate: frameRate, images: images);
}

/// paintDocumentBackdrop draws a document's background alone, for an export
/// to rasterise once and draw on every frame. See ExportBackdrop.
void paintDocumentBackdrop(ui.Canvas canvas, CanvasDocument doc,
        {CanvasImageSource? images}) =>
    _paintDocumentBackground(
        canvas, doc.size.rect, doc, 0, images, null, doc.frameRate.toDouble());

void _paintBackgroundElement(
    ui.Canvas canvas,
    Rect bounds,
    BackgroundElement e,
    double time,
    double frameRate,
    CanvasImageSource? images,
    ProceduralCache? backgrounds,
    {int? loopFrames,
    StageCameraOf stageCamera = ownCamera}) {
  if (e.cornerRadius > 0) {
    canvas.save();
    canvas.clipRRect(
        RRect.fromRectAndRadius(bounds, Radius.circular(e.cornerRadius)));
  }
  var drawn = _paintStageOrScenery(canvas, bounds, e.backdrop, () => e.staged,
      () => e.parallaxed, time, frameRate,
      images: images, loopFrames: loopFrames, stageCamera: stageCamera);
  if (!drawn) {
    _paintKeptPattern(
        canvas, bounds, e.spec, time, frameRate, images, backgrounds,
        element: true);
  }
  if (e.cornerRadius > 0) canvas.restore();
}
