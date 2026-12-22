import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/imaging/ink_rows.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

// image_silhouette.dart is where a picture's ink is, so text can wrap round
// a cut-out: a profile, not a path (per row band, where ink starts and
// ends), which is all a line of text asks and one pass over the pixels.

/// ImageSilhouette is the leftmost and rightmost ink on each of [_rows] bands
/// of a picture, as fractions of its width.
class ImageSilhouette {
  /// left and right are 0..1 across; an empty row has left greater than right.
  final Float32List left;
  final Float32List right;
  final int _rows;

  const ImageSilhouette(this.left, this.right, this._rows);

  /// spanIn is the ink between two heights, in the picture's drawing
  /// coordinates. [dst] is where the picture is drawn and [src] the part of
  /// it shown (after crop and fit), so only on-screen rows count.
  (double, double)? spanIn(
      Rect dst, Rect src, Size image, double top, double bottom) {
    if (dst.width <= 0 || dst.height <= 0 || image.height <= 0) return null;
    if (bottom <= dst.top || top >= dst.bottom) return null;

    // The band, in the picture's own rows.
    var from = ((top - dst.top) / dst.height).clamp(0.0, 1.0);
    var to = ((bottom - dst.top) / dst.height).clamp(0.0, 1.0);
    var y0 = (src.top + src.height * from) / image.height;
    var y1 = (src.top + src.height * to) / image.height;

    var first = (y0 * _rows).floor().clamp(0, _rows - 1);
    var last = (y1 * _rows).ceil().clamp(1, _rows) - 1;

    var leftMost = 2.0;
    var rightMost = -1.0;
    for (var row = first; row <= last; row++) {
      if (left[row] > right[row]) continue;
      leftMost = math.min(leftMost, left[row]);
      rightMost = math.max(rightMost, right[row]);
    }
    if (rightMost < leftMost) return null;

    // Back out to the canvas, through the part of the picture being shown.
    double across(double at) {
      var x = at * image.width;
      if (src.width <= 0) return dst.left;
      return dst.left + (x - src.left) / src.width * dst.width;
    }

    var a = across(leftMost).clamp(dst.left, dst.right);
    var b = across(rightMost).clamp(dst.left, dst.right);
    if (b <= a) return null;
    return (a, b);
  }
}

/// silhouetteOf reads a decoded picture's alpha into [rows] bands, each
/// keeping the leftmost and rightmost non-transparent pixel, on another
/// isolate (ink_rows.dart).
Future<ImageSilhouette?> silhouetteOf(ui.Image image, {int rows = 128}) async {
  var data = await image.toByteData();
  if (data == null) return null;

  var width = image.width;
  var height = image.height;
  if (width <= 0 || height <= 0) return null;

  var (left, right) = await compute(
      inkRowsOf, InkJob(data.buffer.asUint8List(), width, height, rows));
  return ImageSilhouette(left, right, rows);
}
