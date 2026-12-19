import 'package:flutter_test/flutter_test.dart';

import 'support/vector_sections_sweep.dart';

// canvas_vector_sweep_points_test.dart sweeps a drawing's panel with points
// picked under each tool that works on them (see
// support/vector_sections_sweep.dart).
void main() {
  for (var sweep in setUpVectorSweeps((group) => group == "points picked")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
