import 'package:flutter_test/flutter_test.dart';

import 'support/background_panel_sweep.dart';

// canvas_background_sweep_panel_graphic_test.dart sweeps a background's panel
// in the graphic styles and the surfaces (see support/background_panel_sweep.dart).
void main() {
  for (var sweep in setUpBackgroundSweeps(
      (group) => backgroundSweepPart(group) == "graphic")) {
    testWidgets(sweep.title, semanticsEnabled: false, sweep.run);
  }
}
