import 'package:flutter_test/flutter_test.dart';

import 'support/vector_sections_sweep.dart';

// canvas_vector_sweep_shapes_test.dart sweeps a drawing's panel with a
// shape picked, a connector picked, two shapes picked to join, and the
// brushes and the eraser in hand (see support/vector_sections_sweep.dart).
void main() {
  for (var sweep in setUpVectorSweeps((group) => group == "a shape picked")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
