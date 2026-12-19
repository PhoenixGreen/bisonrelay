import 'package:flutter_test/flutter_test.dart';

import 'support/vector_sections_sweep.dart';

// canvas_vector_sweep_tools_test.dart sweeps a drawing's panel with the
// shapes tool and the pencil in hand (see
// support/vector_sections_sweep.dart).
void main() {
  for (var sweep
      in setUpVectorSweeps((group) => group == "shapes and the pencil")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
