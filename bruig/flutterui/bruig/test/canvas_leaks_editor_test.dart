import 'support/leak_workloads.dart';

// canvas_leaks_editor_test.dart is the editor opened on every kind of
// element, used and shut, under Flutter's leak tracker: nothing it made may
// be left undisposed (see support/leak_workloads.dart). Run alone.
void main() {
  setUpLeakTests(
      warm: editor,
      tracked: "the editor opened, used and shut leaves nothing undisposed",
      workload: editor);
}
