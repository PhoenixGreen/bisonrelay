import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_spring_ease_test.dart is a Spring key's own settings (SpringEase):
// stiffness, damping and mass, as a weight on a spring settling on the key.
// As made it swings as the plain Spring does, but from rest; a key with
// none keeps the plain one exactly. Item 8 of the owner's video report, 2026-12-09: "spring settings".

/// _peak is how far past the key it swings, at most.
double _peak(SpringEase s) {
  var most = 0.0;
  for (var i = 1; i < 400; i++) {
    var v = s.apply(i / 400);
    if (v > most) most = v;
  }
  return most - 1;
}

/// _first is how far through it first reaches the key.
double _first(SpringEase s) {
  for (var i = 1; i < 400; i++) {
    if (s.apply(i / 400) >= 1) return i / 400;
  }
  return 1;
}

void main() {
  test("starts and ends on its keys", () {
    for (var s in const [
      SpringEase(),
      SpringEase(stiffness: 1, damping: 0, mass: 10),
      SpringEase(damping: 20),
    ]) {
      expect(s.apply(0), 0);
      expect(s.apply(1), 1);
      expect(s.apply(0.999), closeTo(1, 0.05), reason: "no jump at the end");
    }
  });

  test("as made, it swings past as far as the plain Spring", () {
    var plain = 0.0;
    for (var i = 1; i < 400; i++) {
      var v = KeyframeEasing.spring.apply(i / 400) - 1;
      if (v > plain) plain = v;
    }
    expect(_peak(const SpringEase()), closeTo(plain, 0.05));
    // From rest, unlike the plain one's jump: slower off the mark.
    expect(const SpringEase().apply(0.02),
        lessThan(KeyframeEasing.spring.apply(0.02)));
  });

  test("stiffer is quicker, heavier slower, more damped swings less", () {
    const made = SpringEase();
    expect(_first(made.copyWith(stiffness: 40)), lessThan(_first(made)));
    expect(_first(made.copyWith(mass: 4)), greaterThan(_first(made)));
    expect(_peak(made.copyWith(damping: 4)), lessThan(_peak(made)));
    expect(_peak(made), greaterThan(0.2), reason: "it swings past");
  });

  test("damped enough, it creeps in without swinging past", () {
    const s = SpringEase(damping: 8); // a ratio over one
    expect(s.ratio, greaterThan(1));
    expect(_peak(s), lessThanOrEqualTo(1e-9));
  });

  test("a key eases by its own, and keeps it", () {
    const k = MotionKey(1, MotionNumber(5),
        ease: KeyframeEasing.spring, spring: SpringEase(stiffness: 30));
    expect(k.eased(0.3), const SpringEase(stiffness: 30).apply(0.3));
    var back = MotionKey.fromJson(k.toJson(), 0);
    expect(back, k);
    const plain = MotionKey(1, MotionNumber(5), ease: KeyframeEasing.spring);
    expect(plain.eased(0.3), KeyframeEasing.spring.apply(0.3));
    expect(plain.toJson().containsKey("spring"), isFalse);
    // Not a spring any more: its settings are not kept.
    expect(k.copyWith(ease: KeyframeEasing.linear).toJson()["spring"], isNull);
  });
}
