import 'package:flutter_test/flutter_test.dart';

import 'support/background_panel_sweep.dart';

// canvas_background_sweep_panel_scenery_test.dart sweeps a background's panel
// showing scenery: its layers, scenes, camera and each layer, on a Background element and
// on the canvas's own background (see support/background_panel_sweep.dart).
void main() {
  for (var sweep in setUpBackgroundSweeps(
      (group) => backgroundSweepPart(group) == "scenery")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
