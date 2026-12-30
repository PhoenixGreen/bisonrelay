import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_studio.dart';

import 'canvas_app.dart';
import 'studio_sweep.dart';

// data_studio.dart opens the Data Studio over a test's controller the way
// the canvas screen does, and presses a keyed control of a data panel the
// way a person would, so a test says only which control and what it should
// change.

/// pumpDataStudio opens [c]'s Data Studio on [sheet] (its first sheet when
/// not named), for the element [view] where given, on a screen of [size] at
/// a text [scale], and lets it settle. [tab] is the top bar's pill to open
/// it on: "sheet", "table" or "charts".
Future<void> pumpDataStudio(WidgetTester tester, CanvasController c,
    {String? sheet,
    String? view,
    String? tab,
    Size size = const Size(1600, 1000),
    double scale = 1.25}) async {
  setTestTextScale(tester, scale);
  setTestScreen(tester, size);
  c.openDataStudio(sheet ?? c.document.sheets.first.id, view: view);
  await tester.pumpWidget(canvasApp(DataStudio(
      controller: c, sheetId: c.dataStudio.value!, onDone: c.closeDataStudio)));
  await tester.pumpAndSettle();
  if (tab != null) {
    await tester.tap(find.byKey(ValueKey("dataStudioTab-$tab")));
    await tester.pumpAndSettle();
  }
}

/// pressKey presses the control keyed [key] once, as a person would (see
/// pressStudioControl): a toggle toggled, a choice changed, a number
/// stepped, a button pressed; one the kits do not know, tapped. It fails
/// where the control is not there.
Future<void> pressKey(WidgetTester tester, String key) async {
  var found = find.byKey(ValueKey(key));
  expect(found, findsOneWidget, reason: key);
  if (!await pressStudioControl(tester, found.evaluate().single)) {
    await tester.ensureVisible(found);
    await tester.pumpAndSettle();
    await tester.tap(found);
  }
  await tester.pumpAndSettle();
}

/// pickFrom opens the dropdown keyed [key] and picks the item [label], as a
/// person would.
Future<void> pickFrom(WidgetTester tester, String key, String label) async {
  var found = find.byKey(ValueKey(key));
  await tester.ensureVisible(found);
  await tester.pumpAndSettle();
  await tester.tap(found);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}
