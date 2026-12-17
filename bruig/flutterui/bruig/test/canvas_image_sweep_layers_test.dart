import 'package:flutter_test/flutter_test.dart';

import 'support/image_sections_sweep.dart';

// canvas_image_sweep_layers_test.dart sweeps a picture's panel with a colour
// fill, a texture and a paint layer picked in turn: each one's own section,
// its Mask, Blend and Effects, under every tool (see
// support/image_sections_sweep.dart).
void main() {
  for (var sweep in setUpImageSweeps(
      (kind) => const ["fill", "texture", "paint"].contains(kind))) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
