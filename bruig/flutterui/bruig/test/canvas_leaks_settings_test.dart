import 'support/leak_workloads.dart';

// canvas_leaks_settings_test.dart is every element's settings opened in
// turn, every section open, under Flutter's leak tracker: nothing they made
// may be left undisposed (see support/leak_workloads.dart). Run alone.
void main() {
  setUpLeakTests(
      warm: (tester) => settings(tester, layeredActions: false),
      tracked: "every element's settings opened in turn leave nothing",
      workload: settings);
}
