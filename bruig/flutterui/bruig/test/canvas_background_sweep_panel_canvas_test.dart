import 'package:flutter_test/flutter_test.dart';

import 'support/background_panel_sweep.dart';

// canvas_background_sweep_panel_canvas_test.dart sweeps the canvas's own
// background's panel, opened in every style (see
// support/background_panel_sweep.dart).
void main() {
  for (var sweep in setUpBackgroundSweeps(
      (group) => backgroundSweepPart(group) == "canvas")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
