import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';

import 'canvas_app.dart';
import 'canvas_panel_helpers.dart';
import 'canvas_sidebar_host.dart';
import 'kept_lists.dart';

// panel_keys_keep.dart is how the PANEL_KEYS tests keep or compare what one
// panel state shows (canvas_panel_keys_test.dart, and the picture's, the
// drawing's and the stroked elements' states in
// canvas_picture_panel_keys_test.dart, canvas_vector_panel_keys_test.dart
// and canvas_stroke_panel_keys_test.dart), shared so that all keep it the
// same way into the one folder.

/// panelKeysScreen is tall enough that nothing in a panel scrolls out of
/// the tree.
const panelKeysScreen = Size(300, 9000);

/// steadyIds is [keys] with the ids made fresh each run (newElementId's:
/// the element's own, a Layout's cells) said the same way every run: the
/// element's as `<id>`, the others numbered in the order they are met.
List<String> steadyIds(List<String> keys, String id) {
  var fresh =
      RegExp(r"(?<![A-Za-z0-9])e[0-9a-z]{1,4}_[0-9a-z]{1,4}(?![0-9a-z])");
  var named = <String, String>{id: "<id>"};
  return [
    for (var k in keys)
      k.replaceAllMapped(fresh, (m) {
        var seen = m[0]!;
        return named.putIfAbsent(seen, () => "<id${named.length}>");
      }),
  ];
}

/// settlePanel lets what was opened lay out, its chevrons turn and anything read
/// from disk arrive, without waiting on a panel that never stops moving.
Future<void> settlePanel(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// keepPanelKeys keeps or compares what the settings of [id] in [document] show,
/// once [then] has picked what it picks and [pressed] has pressed what it
/// presses in the panel built. [overflowsYet] is a panel known to overrun
/// as it is laid out, the overrun left out until it is put right.
Future<void> keepPanelKeys(
    WidgetTester tester, String name, CanvasDocument document, String id,
    {void Function(CanvasController c, String id)? then,
    void Function(WidgetTester tester)? pressed,
    bool overflowsYet = false}) async {
  SharedPreferences.setMockInitialValues({});
  setTestScreen(tester, panelKeysScreen);
  var c = CanvasController(document);
  addTearDown(c.dispose);
  c.selectOnly(id);
  then?.call(c, id);
  // Built and laid out at its width but not painted: what is kept is the
  // tree, and painting a picture's Actions draws the whole picture once for
  // each tile. canvas_panel_sweep_test.dart and the picture's sweeps
  // (support/image_sections_sweep.dart) paint these panels.
  await tester.pumpWidget(canvasApp(Offstage(child: designSidebar(c))));
  await settlePanel(tester);
  if (pressed != null) {
    pressed(tester);
    await settlePanel(tester);
  }
  if (overflowsYet) tester.takeException();
  var host = find.byType(CanvasSidebarHost, skipOffstage: false);
  await openEverything(tester, host, skipOffstage: false);
  if (overflowsYet) tester.takeException();

  var (shown, words) = shownUnder(tester, host);
  expect(shown, isNotEmpty, reason: name);
  var keys = steadyIds(shown, id);
  keepOrCompareLines("PANEL_KEYS", name, "keys", keys);
  keepOrCompareLines("PANEL_KEYS", name, "words", words);
}
