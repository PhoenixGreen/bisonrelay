import 'package:flutter_test/flutter_test.dart';

import 'support/background_panel_sweep.dart';

// canvas_background_sweep_panel_rings_test.dart sweeps a background's panel
// in Rings, with its icons and three layers, in Starfield and in the
// organic styles (see support/background_panel_sweep.dart).
void main() {
  for (var sweep in setUpBackgroundSweeps(
      (group) => backgroundSweepPart(group) == "rings")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
