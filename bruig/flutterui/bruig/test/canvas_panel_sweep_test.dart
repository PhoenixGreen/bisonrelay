import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'support/panel_sweep.dart';

// canvas_panel_sweep_test.dart is every element's settings, opened all the
// way, in a narrow sidebar and a wide one, at the text size the app starts
// with and at a larger one (see bisonrelay_text_scale_overflow): nothing
// overruns, nothing throws. They are swept in a Design sidebar holding only
// them; the rest of that sidebar, the Chains and a picture's layers are
// canvas_panel_sweep_chain_test.dart's.

void main() {
  setUpPanelSweep();

  for (var (name, e) in sweptElements()) {
    testWidgets("$name's settings, narrow to wide, both text sizes",
        semanticsEnabled: false, (tester) async {
      await pumpSwept(tester, e, (c) => settingsSidebar(c),
          size: const Size(300, 9000));
      await sweepSizes(tester, sizes: const [Size(300, 9000), Size(420, 9000)]);
    });
  }
}
