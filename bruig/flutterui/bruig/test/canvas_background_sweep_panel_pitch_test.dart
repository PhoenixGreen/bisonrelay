import 'package:flutter_test/flutter_test.dart';

import 'support/background_panel_sweep.dart';

// canvas_background_sweep_panel_pitch_test.dart sweeps a background's panel
// in the sports pitch (see support/background_panel_sweep.dart).
void main() {
  for (var sweep in setUpBackgroundSweeps(
      (group) => backgroundSweepPart(group) == "pitch")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
