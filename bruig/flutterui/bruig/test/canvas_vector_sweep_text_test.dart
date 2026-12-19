import 'package:flutter_test/flutter_test.dart';

import 'support/vector_sections_sweep.dart';

// canvas_vector_sweep_text_test.dart sweeps a drawing's panel with nothing in
// hand, with the text tool in hand with and without the text picked, and with
// the bones in each of their modes (see support/vector_sections_sweep.dart).
void main() {
  for (var sweep in setUpVectorSweeps((group) =>
      group == "nothing in hand" || group == "text" || group == "bones")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
