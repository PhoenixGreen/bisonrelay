import 'dart:isolate';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/parallax_scenery.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';
import 'package:bruig/plugin_system/canvas/render/camera_3d.dart';
import 'package:bruig/plugin_system/canvas/export/audio_export.dart'
    show estimateAudioBytes;
import 'package:bruig/plugin_system/canvas/render/motion_document.dart'
    show cameraMostZoom, cameraOf, sceneFraming;
import 'package:bruig/plugin_system/canvas/render/video_painter.dart';
import 'package:bruig/plugin_system/canvas/model/elements/video_element.dart';
import 'package:bruig/plugin_system/canvas/export/export_media.dart';
import 'package:bruig/components/feed/embed_options.dart';
import 'package:bruig/plugin_system/canvas/export/gif_encoder.dart';
import 'package:bruig/plugin_system/canvas/export/pdf_writer.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_estimate.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/generators.dart'
    show ProceduralDetail, atDetail;
import 'package:bruig/plugin_system/canvas/render/procedural_cache.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/picture_shaders.dart';
import 'package:bruig/plugin_system/canvas/render/scene_sequence.dart';
import 'package:flutter/foundation.dart';

// canvas_export.dart turns a document into bytes to send. It renders
// through scene_renderer.dart, as the stage does, so the export is what was
// on screen; compression goes through prepareEmbed, as a post's pictures do.

/// maxExportScale bounds how far past the document's own width an export may
/// go: a 4096-wide 16:9 frame at 4x is already 1.5GB of RGBA.
const double maxExportScale = 4;

/// CanvasExport is one finished file.
class CanvasExport {
  final Uint8List data;
  final String mime;
  final int width;
  final int height;

  const CanvasExport(this.data, this.mime,
      {required this.width, required this.height});
}

/// ExportBackdrop is a document's background, rasterised once for a whole
/// run of frames, since generating it is the costliest thing on a canvas
/// (about 0.1s a frame for Metal at 2048). Kept only where it stays still.
/// With scenes that share one, that one ([image]); with scenes each in a
/// world of their own (an act's background), one picture for each still
/// background, by scene ([forScene]): drawn afresh every frame instead,
/// Metal's surface was a new mesh of hundreds of thousands of points per
/// frame, and an export of the crypto video climbed past 30 GB (the owner,
/// 2026-12-10).
class ExportBackdrop {
  /// image is the one background every scene shares, or null where they
  /// differ (see [forScene]).
  final ui.Image? image;

  /// _byScene is each scene's still background, by scene index; a scene
  /// whose background moves has none, and is drawn as it goes.
  final Map<int, ui.Image> _byScene;

  /// _stills is every still Background element, made once at the export's
  /// pixels, or null where there is none: generating one is as costly on an
  /// element as behind the page.
  final ProceduralCache? _stills;

  ExportBackdrop._(this.image, [this._byScene = const {}, this._stills]);

  /// _mostKept caps the distinct backgrounds rasterised for one run: each is
  /// a full frame's pixels.
  static const int _mostKept = 16;

  /// forScene is scene [index]'s background, rasterised, or null.
  ui.Image? forScene(int index) => image ?? _byScene[index];

  /// prepare rasterises [document]'s background and its still Background
  /// elements at the export's pixel size (the design's would blur), or is
  /// null where there is nothing to keep.
  static Future<ExportBackdrop?> prepare(
    CanvasDocument document, {
    double scale = 1,
    CanvasImageSource? images,
  }) async {
    var backdrop = await _backdrop(document, scale, images);
    var stills = await _prepareStills(document, scale, images);
    if (stills == null) return backdrop;
    return ExportBackdrop._(
        backdrop?.image, backdrop?._byScene ?? const {}, stills);
  }

  /// _prepareStills makes every still Background element in [document], at the
  /// export's pixels grown by the most any camera zooms, as [_raster] does.
  static Future<ProceduralCache?> _prepareStills(
      CanvasDocument document, double scale, CanvasImageSource? images) async {
    var s = scale.clamp(0.05, maxExportScale) *
        _mostZoom(document) *
        document.size.exportScale;
    var stills = ProceduralCache.export(s, ProceduralDetail.export(s));
    for (var e in [
      for (var scene in document.allScenes) ...scene.elements,
      ...?document.master?.elements,
    ]) {
      if (e is! BackgroundElement || e.isStage || e.isParallax) continue;
      if (stills.held >= _mostKept) break;
      await stills.prepare(e.spec, ui.Size(e.base.width, e.base.height),
          images: images);
    }
    if (stills.held > 0) return stills;
    stills.dispose();
    return null;
  }

  /// _mostZoom is the most any scene's camera zooms: it blows a backdrop
  /// up with the scene, so one is drawn larger by that (see SceneCamera) to
  /// stay sharp. Without scenes, a Camera element's, which takes over (see
  /// cameraMostZoom).
  static double _mostZoom(CanvasDocument document) {
    if (!document.hasScenes) return cameraMostZoom(document);
    var zoom = 1.0;
    for (var (i, scene) in document.allScenes.indexed) {
      if (scene.camera case var c?) {
        zoom = math.max(zoom, math.max(c.fromZoom, c.toZoom));
      }
      zoom = math.max(zoom, cameraMostZoom(document.goToScene(i)));
    }
    return zoom;
  }

  /// _backdrop rasterises [document]'s background, or is null where it
  /// moves.
  static Future<ExportBackdrop?> _backdrop(
      CanvasDocument document, double scale, CanvasImageSource? images) async {
    // The canvas whose background is drawn: a scene, never the master that
    // happened to be open when the document was saved.
    var drawn = document.hasScenes
        ? document.goToScene(0).copyWith(onMaster: false)
        : document;
    var background = drawn.drawnBackground;
    var zoom = _mostZoom(document);
    var shared = true;
    if (document.hasScenes) {
      var first = jsonEncode(background.toJson());
      for (var (i, scene) in document.allScenes.indexed) {
        if (scene.backgroundOff) return null;
        if (jsonEncode(document.backgroundOf(i).toJson()) != first) {
          shared = false;
        }
      }
    }
    if (shared) {
      if (!_still(background, drawn, document)) return null;
      var image = await _raster(drawn, document, scale, zoom, images);
      return ExportBackdrop._(image);
    }
    // Each scene's own: one picture per distinct still background.
    var made = <String, ui.Image>{};
    var byScene = <int, ui.Image>{};
    for (var i = 0; i < document.allScenes.length; i++) {
      var bg = document.backgroundOf(i);
      var scene =
          document.goToScene(i).copyWith(onMaster: false, background: bg);
      if (!_still(scene.drawnBackground, scene, document)) continue;
      var key = jsonEncode(bg.toJson());
      var image = made[key];
      if (image == null) {
        if (made.length >= _mostKept) continue;
        image = await _raster(scene, document, scale, zoom, images);
        made[key] = image;
      }
      byScene[i] = image;
    }
    if (made.isEmpty) return null;
    return ExportBackdrop._(null, byScene);
  }

  /// _still is whether [background], drawn on [drawn], is the same picture
  /// every frame of the run.
  static bool _still(
      CanvasBackground background, CanvasDocument drawn, CanvasDocument doc) {
    if (!background.isStage &&
        !background.isParallax &&
        background.spec.isMoving) {
      return false;
    }
    if (background.isParallax && background.parallaxOn(doc.size.rect).moves) {
      return false;
    }
    // A stage whose camera moves differs every frame too.
    if (background.isStage &&
        (background.stageOn(doc.size.rect).moves || cameraOf(drawn) != null)) {
      return false;
    }
    // A video on the timeline behind everything is a different picture every
    // frame, like a moving pattern.
    if (background.video?.clip.timed == true) return false;
    return true;
  }

  /// _raster draws [drawn]'s backdrop at the export's pixels, grown by
  /// [zoom] for a camera's push.
  static Future<ui.Image> _raster(CanvasDocument drawn, CanvasDocument doc,
      double scale, double zoom, CanvasImageSource? images) async {
    var asked = scale.clamp(0.05, maxExportScale) * zoom;
    var s = asked * doc.size.exportScale;
    var width = math.max(1, (doc.size.exportSize.width * asked).round());
    var height = math.max(1, (doc.size.exportSize.height * asked).round());

    // The lit surfaces worked out at these pixels, not the editor's.
    void draw(ui.Canvas canvas) => atDetail(ProceduralDetail.export(s), () {
          canvas.scale(s);
          paintDocumentBackdrop(canvas, drawn, images: images);
        });

    await drawWhenLoaded(images, draw);
    var recorder = ui.PictureRecorder();
    draw(ui.Canvas(recorder));
    var picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  void dispose() {
    image?.dispose();
    for (var i in _byScene.values.toSet()) {
      i.dispose();
    }
    _stills?.dispose();
  }
}

/// loadExportShaders loads the looks' shaders before anything is drawn:
/// without them adjustment layers do nothing and Wear, Texture, Sharpen
/// and Heal are left off. Every export path must call it.
Future<void> loadExportShaders() async {
  for (var shader in pictureShaders) {
    await shader.load();
  }
}

/// renderFrame draws one frame at [scale] times the published size (see
/// CanvasSize.exportScale). The caller must dispose the image.
Future<ui.Image> renderFrame(
  CanvasDocument document, {
  int frame = 0,
  double scale = 1,
  CanvasImageSource? images,

  /// backdrop is the background rasterised once for the run (see
  /// ExportBackdrop). Null draws it the slow way, right for a single still.
  ExportBackdrop? backdrop,

  /// videoShow is the frame each timeline video shows on this frame (see
  /// ExportMedia). Null shows every video as its poster.
  VideoShow Function(VideoElement)? videoShow,
}) async {
  await loadExportShaders();
  // Only the caller's multiplier is clamped: clamping exportScale would
  // draw a small scene into an image of the file's declared size.
  var asked = scale.clamp(0.05, maxExportScale);
  var s = asked * document.size.exportScale;
  var width = math.max(1, (document.size.exportSize.width * asked).round());
  var height = math.max(1, (document.size.exportSize.height * asked).round());

  void drawNow(ui.Canvas canvas) {
    canvas.scale(s);
    // A document of scenes publishes as the sequence it plays, drawn by the
    // preview's own paintSequenceFrame.
    if (document.hasScenes) {
      paintSequenceFrame(canvas, document, frame,
          images: images,
          videoShow: videoShow,
          backdrop: backdrop?.image,
          backdropOf: backdrop?.forScene,
          backgrounds: backdrop?._stills,
          exporting: true);
    } else {
      paintCanvasDocument(canvas, document,
          frame: frame,
          // A document of one scene moves its camera too: its Camera, or
          // its slow move (see sceneFraming); on a 3D stage the stage's
          // camera (see camera_3d).
          camera: sceneFraming(document, frame),
          stageCamera: cameraDirecting(document),
          images: images,
          backdrop: backdrop?.image,
          backgrounds: backdrop?._stills,
          videoShow: videoShow,
          exporting: true);
    }
  }

  // The lit surfaces at the export's own pixels (see ProceduralDetail).
  void draw(ui.Canvas canvas) =>
      atDetail(ProceduralDetail.export(s), () => drawNow(canvas));

  // Its pictures read, not their placeholders: see drawWhenLoaded.
  await drawWhenLoaded(images, draw);
  var recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));

  var picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}

/// renderPng is one frame as a PNG.
Future<CanvasExport?> renderPng(
  CanvasDocument document, {
  int frame = 0,
  double scale = 1,
  CanvasImageSource? images,
}) async {
  ui.Image? image;
  try {
    image =
        await renderFrame(document, frame: frame, scale: scale, images: images);
    var data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return null;
    return CanvasExport(data.buffer.asUint8List(), "image/png",
        width: image.width, height: image.height);
  } catch (exception) {
    debugPrint("Unable to render the canvas: $exception");
    return null;
  } finally {
    image?.dispose();
  }
}

/// renderImage is one frame as a PNG or a JPEG, compressed with the same
/// [options] every attached picture goes through.
Future<CanvasExport?> renderImage(
  CanvasDocument document, {
  int frame = 0,
  double scale = 1,
  CanvasImageSource? images,
  EmbedOptions options = const EmbedOptions(),
}) async {
  var png =
      await renderPng(document, frame: frame, scale: scale, images: images);
  if (png == null) return null;
  if (!options.changesAnything && options.format != EmbedFormat.jpeg) {
    return png;
  }

  var prepared = await prepareEmbed(png.data, png.mime, options);
  return CanvasExport(prepared.data, prepared.mime,
      width: prepared.width ?? png.width,
      height: prepared.height ?? png.height);
}

/// renderPdf is the document as pages: one per scene, or [frame] alone for
/// a document without scenes. [scale] is the print resolution ([paper]
/// decides the sheet); at 1 a canvas prints at about 96dpi, soft on paper.
Future<CanvasExport?> renderPdf(
  CanvasDocument document, {
  int frame = 0,
  double scale = 1,
  CanvasImageSource? images,
  PdfPaper paper = PdfPaper.canvas,
  PdfOrientation orientation = PdfOrientation.auto,
}) async {
  try {
    // Rendered and converted one at a time, so only one ui.Image is alive at
    // once; the raw pixels of every page are still held until writePdf.
    var starts = document.hasScenes
        ? [
            for (var i = 0; i < document.allScenes.length; i++)
              document.startOfScene(i),
          ]
        : [frame];

    var pictures = <PdfPicture>[];
    for (var at in starts) {
      ui.Image? image;
      try {
        image = await renderFrame(document,
            frame: at, scale: scale, images: images);
        // Straight rather than premultiplied: a PDF keeps colour and alpha as
        // separate images, and un-premultiplying loses precision.
        var raw =
            await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        if (raw == null) return null;
        pictures.add(PdfPicture(raw.buffer.asUint8List(),
            width: image.width, height: image.height));
      } finally {
        image?.dispose();
      }
    }
    if (pictures.isEmpty) return null;

    var page = pageFor(paper, document.size.size, orientation: orientation);
    var bytes = writePdf(pictures, page: page);
    return CanvasExport(bytes, "application/pdf",
        width: page.width.round(), height: page.height.round());
  } catch (exception) {
    debugPrint("Unable to write the canvas as a PDF: $exception");
    return null;
  }
}

/// GifProgress reports how far an animation export has got, so a long one
/// shows something moving rather than appearing hung.
typedef GifProgress = void Function(int done, int total);

/// renderGif draws and encodes every frame: one ui.Image alive at a
/// time, every frame's raw RGBA held until encodeGif runs.
Future<CanvasExport?> renderGif(
  CanvasDocument document, {
  double scale = 1,
  CanvasImageSource? images,
  bool dither = true,
  int maxColors = gifMaxColors,
  int loop = 0,
  GifProgress? onProgress,
}) async {
  var frames = <GifFrame>[];
  // GIF delays are in hundredths of a second. Rounded once here so 12fps is
  // a steady 8/100 rather than alternating 8 and 9, which stutters.
  var delayMs = (1000 / document.frameRate).round().clamp(10, 65535);

  ExportBackdrop? backdrop;
  // The videos on the timeline, frame by frame; a GIF carries no sound.
  var media = ExportMedia.of(document, scale: scale);
  try {
    backdrop =
        await ExportBackdrop.prepare(document, scale: scale, images: images);
    for (var i = 0; i < document.playFrames; i++) {
      ui.Image? image;
      try {
        image = await renderFrame(document,
            frame: i,
            scale: scale,
            images: images,
            backdrop: backdrop,
            videoShow: await media?.at(i));
        var raw =
            await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        if (raw == null) return null;
        frames.add(GifFrame(
          rgba: raw.buffer.asUint8List(),
          width: image.width,
          height: image.height,
          delayMs: delayMs,
        ));
      } finally {
        image?.dispose();
      }
      onProgress?.call(i + 1, document.playFrames);
      // Yield so the window stays responsive and progress can be drawn.
      await Future<void>.delayed(Duration.zero);
    }

    if (frames.isEmpty) return null;
    // Off the editor's isolate: a long animation is seconds of work.
    var bytes = await Isolate.run(() =>
        encodeGif(frames, loop: loop, dither: dither, maxColors: maxColors));
    return CanvasExport(bytes, "image/gif",
        width: frames.first.width, height: frames.first.height);
  } catch (exception) {
    debugPrint("Unable to render the canvas animation: $exception");
    return null;
  } finally {
    backdrop?.dispose();
    media?.dispose();
  }
}

/// estimateBytes is what publishing this canvas would cost, in the file it
/// would be published as. An estimate, labelled so on screen: rendering the
/// real thing on every edit would make the editor unusable.
int estimateBytes(CanvasDocument document, CanvasEstimate spec,
    {double scale = 1}) {
  if (spec.format == EstimateAs.audio) {
    return estimateAudioBytes(document, document.audio.export);
  }
  if (spec.format.moving) {
    var frames = spec.format == EstimateAs.video
        ? _oldAnimationBytes(document, scale: scale)
        : estimateAnimationBytes(document, scale: scale);
    // Measured on the presets, an MP4 lands at about a fifth of the
    // undifferenced GIF estimate (see _oldAnimationBytes).
    return spec.format == EstimateAs.video
        ? math.max(4096, (frames * 0.2 * _quality(spec.quality)).round())
        : frames;
  }

  var png = estimateStillBytes(document, scale: scale);
  return switch (spec.format) {
    EstimateAs.png => png,
    // WebP is about a quarter smaller than JPEG at the same quality.
    EstimateAs.jpeg =>
      math.max(2048, (png * 0.55 * _quality(spec.quality)).round()),
    EstimateAs.webp =>
      math.max(2048, (png * 0.42 * _quality(spec.quality)).round()),
    _ => png,
  };
}

/// _quality is how much of the full-quality size a setting keeps: a curve,
/// one at 100, a third at 85, a tenth at 40.
double _quality(int quality) {
  var q = quality.clamp(1, 100) / 100;
  return 0.06 + 0.94 * math.pow(q, 4.5).toDouble();
}

/// estimateStillBytes is a fast, rough guess at this document's PNG size:
/// enough to tell one that fits in a message from one that does not.
int estimateStillBytes(CanvasDocument document, {double scale = 1}) {
  // The export size: a 720p design published at 4K is a 4K file.
  var pixels = document.size.exportSize.width *
      document.size.exportSize.height *
      scale *
      scale;

  // Bytes per pixel after PNG compression, by how much is going on; the
  // bands come from measuring the presets.
  var complexity = 0.06;
  for (var e in document.elements) {
    complexity += switch (e.kind) {
      ElementKind.image => 0.35,
      ElementKind.background => 0.30,
      ElementKind.chart || ElementKind.table => 0.05,
      _ => 0.015,
    };
  }
  if (document.background.isImage) {
    complexity += 0.35;
  } else {
    complexity += _backgroundWeight(document.background.spec.style);
  }

  return (pixels * complexity.clamp(0.02, 1.2)).round() + 1024;
}

/// _backgroundWeight is how badly a generated background compresses: flat
/// areas pack to almost nothing, a new colour every few pixels barely.
double _backgroundWeight(ProceduralStyle style) => switch (style) {
      ProceduralStyle.plain => 0.0,
      ProceduralStyle.lineGrid ||
      ProceduralStyle.hexGrid ||
      ProceduralStyle.pitch ||
      ProceduralStyle.rings =>
        0.08,
      // Ink on a flat ground.
      ProceduralStyle.splatter || ProceduralStyle.flames => 0.10,
      ProceduralStyle.speedLines => 0.12,
      // A dot or a stroke every few pixels, everywhere.
      ProceduralStyle.halftone || ProceduralStyle.crosshatch => 0.34,
      ProceduralStyle.gradientMesh ||
      ProceduralStyle.dotGrid ||
      ProceduralStyle.contours =>
        0.18,
      ProceduralStyle.bokeh ||
      ProceduralStyle.flowWaves ||
      ProceduralStyle.starfield ||
      ProceduralStyle.circuit ||
      ProceduralStyle.blockchain =>
        0.30,
      ProceduralStyle.rain => 0.45,
      // Noise in every pixel, by design.
      ProceduralStyle.metal || ProceduralStyle.surface => 0.55,
    };

/// estimateAnimationBytes is the same guess for a GIF. Later frames cost
/// only the rectangle that changed (see encodeGif); 0.12 guesses how much
/// of a frame moves, on the high side of what the presets measure.
int estimateAnimationBytes(CanvasDocument document, {double scale = 1}) {
  var first = estimateStillBytes(document, scale: scale) * 0.7;
  return (first + first * 0.12 * (document.playFrames - 1)).round();
}

/// _oldAnimationBytes is a GIF's weight without frame differencing, kept
/// because the video estimate is measured as a fraction of it.
int _oldAnimationBytes(CanvasDocument document, {double scale = 1}) {
  var first = estimateStillBytes(document, scale: scale) * 0.7;
  return (first + first * 0.35 * (document.playFrames - 1)).round();
}

/// formatBytes prints a size the way the rest of the app does.
String formatBytes(int bytes) {
  if (bytes < 1024) return "$bytes B";
  if (bytes < 1024 * 1024) return "${(bytes / 1024).toStringAsFixed(1)} KiB";
  return "${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB";
}
