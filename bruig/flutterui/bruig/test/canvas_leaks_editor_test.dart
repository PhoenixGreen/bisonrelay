import 'support/leak_workloads.dart';

// canvas_leaks_editor_test.dart is the editor opened on every kind of
// element, used and shut, under Flutter's leak tracker: nothing it made may
// be left undisposed (see support/leak_workloads.dart). Run alone.
//
// The untracked first run needs only one element of each kind to make what
// lasts the app's life: anything it missed would be made in the tracked run
// and fail it, not pass unseen.
void main() {
  setUpLeakTests(
      warm: (tester) => editor(tester, onePerKind: true),
      tracked: "the editor opened, used and shut leaves nothing undisposed",
      workload: editor);
}
