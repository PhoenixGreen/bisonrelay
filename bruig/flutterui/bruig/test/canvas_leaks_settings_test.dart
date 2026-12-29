import 'support/leak_workloads.dart';

// canvas_leaks_settings_test.dart is every element's settings opened in
// turn, every section open, under Flutter's leak tracker: nothing they made
// may be left undisposed (see support/leak_workloads.dart). Run alone.
//
// The untracked first run needs only one element of each kind to make what
// lasts the app's life: anything it missed would be made in the tracked run
// and fail it, not pass unseen.
void main() {
  setUpLeakTests(
      warm: (tester) =>
          settings(tester, layeredActions: false, onePerKind: true),
      tracked: "every element's settings opened in turn leave nothing",
      workload: settings);
}
