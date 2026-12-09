import 'package:bruig/components/app_notifications.dart';
import 'package:bruig/models/notifications.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

// app_notifications_test.dart is the side menu's notifications: the list
// when there is room for it, the warning alone where there is not -- as
// the menu opens it is "extended" from its first frame while still a few
// pixels wide, and a ListTile narrower than its arrow throws (the owner's log,
// 2026-12-09: "Leading widget consumes the entire tile width").

Future<void> _pump(WidgetTester tester, double width) async {
  var ntfns = AppNotifications()
    ..addNtfn(AppNtfn(AppNtfnType.error, msg: "a test"));
  await tester.pumpWidget(ChangeNotifierProvider<ThemeNotifier>(
    create: (c) => ThemeNotifier(doLoad: false),
    child: MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
              width: width,
              child: Material(
                  type: MaterialType.transparency,
                  child: NotificationsDrawerHeader(ntfns))),
        ),
      ),
    ),
  ));
}

void main() {
  testWidgets("a menu still opening, a few pixels wide: the warning alone",
      (tester) async {
    await _pump(tester, 6.3);
    expect(tester.takeException(), isNull);
    expect(find.byType(ListTile), findsNothing);
    expect(find.byIcon(Icons.warning_amber_outlined), findsOneWidget);
  });

  testWidgets("with room, the list", (tester) async {
    await _pump(tester, 300);
    expect(tester.takeException(), isNull);
    expect(find.byType(ListTile), findsOneWidget);
  });
}
