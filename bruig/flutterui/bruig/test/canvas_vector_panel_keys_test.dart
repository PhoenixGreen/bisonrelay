import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/panel_keys_keep.dart';
import 'support/vector_sections_sweep.dart';

// canvas_vector_panel_keys_test.dart is what the full drawing's settings show
// in each state its sweep opens (vectorPanelStates,
// support/vector_sections_sweep.dart), kept and compared in the PANEL_KEYS
// folder as canvas_panel_keys_test.dart keeps every other kind's: a file of
// its own so neither runs long.

void main() {
  // Each state from a panel as a new run has it, so that what the one
  // before opened does not show in the next, whichever runs alone.
  setUp(() {
    forgetPanelsForTest();
    forgetSectionsForTest();
    CanvasSection.openAll = true;
  });
  tearDownAll(() => CanvasSection.openAll = false);

  for (var state in vectorPanelStates()) {
    testWidgets("${state.name}: what its settings show",
        semanticsEnabled: false, (tester) async {
      await keepPanelKeys(tester, state.name, state.document, state.id,
          then: (c, id) => state.take(c),
          overflowsYet: state.failingYet != null);
    });
  }
}
