import 'package:flutter_test/flutter_test.dart';

import 'support/image_sections_sweep.dart';

// canvas_image_sweep_adjustments_test.dart sweeps a picture's panel with an
// adjustment layer of each kind picked in turn: its own settings, and on
// Curves its Mask and Blend under every mask tool (see
// support/image_sections_sweep.dart).
void main() {
  for (var sweep
      in setUpImageSweeps((kind) => kind.startsWith("adjustment: "))) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
