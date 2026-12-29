import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/image_removal.dart';
import 'package:bruig/plugin_system/canvas/render/image_silhouette.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';

// held_pictures.dart is a picture store for painter tests, and a picture to
// put in it.

/// HeldPictures is a CanvasImageSource holding one already-decoded picture,
/// which is what a renderer test needs and what the real store cannot be: the
/// store reads a file and decodes it asynchronously, and answers null until it
/// has, so a frame rendered through it would have no picture in it.
class HeldPictures implements CanvasImageSource {
  @override
  bool get loading => false;

  final ui.Image image;

  /// vector is what resolveVector hands back, for the tests about drawings
  /// that stay drawings. Null for the rest, which is what a bitmap asset is.
  final CanvasVector? vector;

  HeldPictures(this.image, {this.vector});

  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) => image;

  @override
  CanvasVector? resolveVector(String assetId) => vector;

  @override
  ImageSilhouette? resolveOutline(String assetId, BackgroundRemoval removal) =>
      null;
}

/// softBlob is a dark disc with a soft alpha ramp round it, which is what a
/// cut-out actually looks like: a background taken out of a photograph leaves
/// a rim of half-transparent pixels, and that rim is where an outline drawn in
/// two overlapping pieces gives itself away.
Future<ui.Image> softBlob(int size) {
  var pixels = Uint8List(size * size * 4);
  var centre = size / 2;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      var away = math
          .sqrt(math.pow(x - centre, 2).toDouble() + math.pow(y - centre, 2));
      var alpha = ((size * 0.25 - away) / 4).clamp(0.0, 1.0);
      var i = (y * size + x) * 4;
      pixels[i] = (40 * alpha).round();
      pixels[i + 3] = (255 * alpha).round();
    }
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, size, size, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}
