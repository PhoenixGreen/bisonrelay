import 'package:flutter_test/flutter_test.dart';

import 'support/image_sections_sweep.dart';

// canvas_image_sweep_base_test.dart sweeps a picture's panel with its base
// picked: the quick strip, Position, Mask, Retouch, Colour and Effects of
// the base, and the whole picture's layer list, Actions and Frame, under
// every tool (see support/image_sections_sweep.dart).
void main() {
  for (var sweep in setUpImageSweeps((kind) => kind == "base")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
