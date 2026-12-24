import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/canvas_app.dart';

// canvas_number_field_test.dart is the number field's caption, dragged
// sideways to change the number. Every change it makes must be followed by
// a commit: the settings open an undo step on the first change, and only
// the commit closes it.

void main() {
  /// field is a number field at 10, counting its changes and commits.
  Future<({List<double> changes, List<int> commits})> field(
      WidgetTester tester) async {
    var changes = <double>[];
    var commits = <int>[];
    await tester.pumpWidget(canvasApp(Center(
        child: CanvasNumberField(
            label: "Size",
            value: 10,
            min: 0,
            max: 100,
            onChanged: changes.add,
            onCommit: () => commits.add(changes.length)))));
    await tester.pumpAndSettle();
    return (changes: changes, commits: commits);
  }

  testWidgets("a drag along the caption changes the number, then commits",
      (tester) async {
    var seen = await field(tester);
    var drag = await tester.startGesture(tester.getCenter(find.text("Size")),
        kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(30, 0));
    expect(seen.changes, isNotEmpty);
    expect(seen.changes.last, greaterThan(10));
    expect(seen.commits, isEmpty, reason: "not until it is let go");
    await drag.up();
    expect(seen.commits, [seen.changes.length]);
  });

  testWidgets("a drag that is cancelled commits too", (tester) async {
    // A pointer can be taken away mid-drag (the window loses it, another
    // gesture claims it). What it had changed is changed all the same.
    var seen = await field(tester);
    var drag = await tester.startGesture(tester.getCenter(find.text("Size")),
        kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(30, 0));
    expect(seen.changes, isNotEmpty);
    await drag.cancel();
    expect(seen.commits, [seen.changes.length]);
  });

  testWidgets("the number held and dragged runs, though its owner rebuilds",
      (tester) async {
    // Held still, then dragged, the digits scrub the number while the panel
    // round it rebuilds on every change and commit: the hold drops the
    // focus, the focus calls onCommit, and a rebuild then that took the
    // field's state away would end the drag.
    var value = 0.3;
    await tester.pumpWidget(canvasApp(Center(
        child: StatefulBuilder(
            builder: (context, setState) => CanvasNumberField(
                label: "Density",
                value: value,
                min: 0,
                max: 1,
                decimals: 2,
                onChanged: (v) => setState(() => value = v),
                onCommit: () => setState(() {}))))));
    await tester.pumpAndSettle();
    var press =
        await tester.startGesture(tester.getCenter(find.byType(TextField)));
    await tester.pump(const Duration(milliseconds: 500));
    await press.moveBy(const Offset(20, 0));
    await tester.pump();
    await press.up();
    await tester.pumpAndSettle();
    // Two decimals, so twenty pixels is two tenths.
    expect(value, closeTo(0.5, 1e-9));
  });

  testWidgets("a number typed in is held to the field's range, then commits",
      (tester) async {
    var seen = await field(tester);
    await tester.enterText(find.byType(TextField), "250");
    expect(seen.changes.last, 100);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(seen.commits, isNotEmpty);
  });
}
