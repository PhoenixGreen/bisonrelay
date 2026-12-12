import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/imaging/background_removal.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:flutter/foundation.dart';

// picture_removal.dart takes the background out of a decoded picture, and
// works out the removal brush's preview and cling on one: each a picture
// read back as bytes at the working size, the work done on another isolate
// (imaging/background_removal.dart), and the answer made a picture again.
// The UI isolate only waits, so the app goes on while a large picture is
// worked on.

/// removeBackground is [image] with [removal]'s background taken out, at
/// the working size; null where it cannot be read.
Future<ui.Image?> removeBackground(
    ui.Image image, BackgroundRemoval removal) async {
  if (!removal.active) return null;

  // At the working size, as the preview (see [workingSize]); brush measures
  // are fractions of the picture, so a stroke lands the same at any size.
  var working = await _atWorkingSize(image);
  var data = await working.toByteData(format: ui.ImageByteFormat.rawRgba);
  var width = working.width, height = working.height;
  if (!identical(working, image)) working.dispose();
  if (data == null) return null;

  var pixels = await compute(removeBackgroundOf,
      RemovalJob(data.buffer.asUint8List(), width, height, removal));

  // decodeImageFromPixels rather than a PNG round trip, which on a large
  // photograph is most of a second for no change.
  var completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, width, height, ui.PixelFormat.rgba8888, completer.complete);
  return completer.future;
}

/// _workingPixels remembers a picture's shrunk-down bytes: getting them is a
/// GPU readback, and the preview asks on every adjustment. Keyed by
/// identity, so a reloaded picture's old bytes go with the old object.
final Map<ui.Image, _Working> _workingPixels = {};

void clearWorkingPixels() => _workingPixels.clear();

class _Working {
  final Uint8List pixels;
  final int width;
  final int height;
  const _Working(this.pixels, this.width, this.height);
}

/// _workingCopy is [source] at the working size, as raw premultiplied bytes.
Future<_Working?> _workingCopy(ui.Image source) async {
  var cached = _workingPixels[source];
  if (cached != null) return cached;

  var working = await _atWorkingSize(source);
  var data = await working.toByteData(format: ui.ImageByteFormat.rawRgba);
  var made = _Working(data?.buffer.asUint8List() ?? Uint8List(0), working.width,
      working.height);
  if (!identical(working, source)) working.dispose();
  if (data == null) return null;

  // One picture at a time: only the one being edited is asked for.
  _workingPixels.clear();
  _workingPixels[source] = made;
  return made;
}

/// _atWorkingSize is [source] shrunk to the working size, or itself if small.
/// A new picture when shrunk, which the caller disposes once it is read.
Future<ui.Image> _atWorkingSize(ui.Image source) async {
  var scale = scaleForWork(source.width, source.height);
  if (scale >= 1) return source;

  var width = math.max(1, (source.width * scale).round());
  var height = math.max(1, (source.height * scale).round());
  var recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    source,
    ui.Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  var picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}

/// snapForStroke is how far [stroke] should cling on [source] (suggestSnap).
Future<double?> snapForStroke(ui.Image source, RemovalStroke stroke) async {
  var working = await _workingCopy(source);
  if (working == null) return null;
  return compute(
      snapOf, StrokeJob(working.pixels, working.width, working.height, stroke));
}

/// strokePreview is a picture of what [stroke] would do on [source], before
/// it applies (see strokePreviewOf): at the working size, sized to the
/// whole picture to draw through its placement.
Future<ui.Image?> strokePreview(ui.Image source, RemovalStroke stroke) async {
  // From the cached working copy: a preview is rebuilt on every adjustment.
  var working = await _workingCopy(source);
  if (working == null) return null;
  var width = working.width, height = working.height;

  var out = await compute(
      strokePreviewOf, StrokeJob(working.pixels, width, height, stroke));

  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      out, width, height, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}
