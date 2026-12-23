import 'package:flutter_test/flutter_test.dart';

import 'support/background_panel_sweep.dart';

// canvas_background_sweep_panel_light_test.dart sweeps a background's panel
// in the gradient and light styles but Rings and Starfield (see
// support/background_panel_sweep.dart).
void main() {
  for (var sweep in setUpBackgroundSweeps(
      (group) => backgroundSweepPart(group) == "light")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
