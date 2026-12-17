import 'package:flutter_test/flutter_test.dart';

import 'support/image_sections_sweep.dart';

// canvas_image_sweep_picture_test.dart sweeps a picture's panel with a
// picture layer picked, its picture cropped: the quick strip, Position,
// Mask, Retouch, Colour and Effects, under every tool (see
// support/image_sections_sweep.dart).
void main() {
  for (var sweep in setUpImageSweeps((kind) => kind == "picture")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
