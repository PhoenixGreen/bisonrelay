import 'dart:typed_data';

// ink_rows.dart is where a picture's ink is along each band of its rows:
// the leftmost and rightmost pixel that is not see-through, which is all a
// line of text wrapping round the picture asks (ImageSilhouette). A pass
// over every row of the picture, so it runs on another isolate.

/// InkJob is a picture's [pixels], RGBA, [width] by [height], to be read
/// in [rows] bands.
class InkJob {
  final Uint8List pixels;
  final int width;
  final int height;
  final int rows;
  const InkJob(this.pixels, this.width, this.height, this.rows);
}

/// inkRowsOf is, for each of [job]'s bands, the leftmost and rightmost ink
/// as fractions of the width; an empty band has left greater than right.
/// For compute.
(Float32List, Float32List) inkRowsOf(InkJob job) {
  var width = job.width, height = job.height, rows = job.rows;
  var bytes = job.pixels;
  var left = Float32List(rows)..fillRange(0, rows, 2);
  var right = Float32List(rows)..fillRange(0, rows, -1);

  for (var y = 0; y < height; y++) {
    var row = (y * rows ~/ height).clamp(0, rows - 1);
    var at = y * width * 4;
    // From each end inwards, stopping at the first ink.
    var from = -1;
    for (var x = 0; x < width; x++) {
      if (bytes[at + x * 4 + 3] > 8) {
        from = x;
        break;
      }
    }
    if (from < 0) continue;
    var to = from;
    for (var x = width - 1; x > from; x--) {
      if (bytes[at + x * 4 + 3] > 8) {
        to = x;
        break;
      }
    }

    var a = from / width;
    var b = (to + 1) / width;
    if (a < left[row]) left[row] = a;
    if (b > right[row]) right[row] = b;
  }
  return (left, right);
}
