import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/motion_devices.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_link_device_test.dart is a Link (MotionDeviceKind.link): one
// element moved by how another moves -- one of its values driving one of
// this one's, scaled, and late if asked -- and two linked to each other
// not going round for ever. Item 12 of the owner's video report, 2026-12-09:
// "links (one value drives another)".

/// _leader moves 100 across over 4 s (24 frames a second), and turns 40°.
ShapeElement _leader({List<MotionDevice> devices = const []}) =>
    ShapeElement(ElementBase(
        id: "lead",
        width: 20,
        height: 20,
        motion: ElementMotion(clips: [
          const MotionClip(id: "go", kind: MotionKind.action, length: 4, keys: {
            MotionProp.x: [
              MotionKey(0, MotionNumber(0)),
              MotionKey(4, MotionNumber(100))
            ],
            MotionProp.turn: [
              MotionKey(0, MotionNumber(0)),
              MotionKey(4, MotionNumber(40))
            ],
          })
        ], placed: const [
          ClipPlacement(id: "p", clip: "go", length: 4)
        ], devices: devices)));

ShapeElement _linked(Map<String, double> values, {String target = "lead"}) =>
    ShapeElement(ElementBase(
        id: "f",
        x: 200,
        width: 20,
        height: 20,
        motion: ElementMotion(devices: [
          MotionDevice(MotionDeviceKind.link, target: target, values: values)
        ])));

CanvasDocument _doc(List<CanvasElement> elements) =>
    CanvasDocument(frames: 240, frameRate: 24, elements: elements);

void main() {
  test("moves as the other does, by as much", () {
    var d = _doc([_leader(), _linked(const {})]);
    var f = d.elementById("f")!;
    expect(poseWithMotion(f, 48, d).dx, closeTo(50, 1e-6),
        reason: "half way, 50 across");
    expect(poseWithMotion(f, 0, d).dx, 0);
  });

  test("one value drives another, scaled", () {
    // Its turn, 20° at 2 s, moves it up and down by half as many pixels.
    var d = _doc([
      _leader(),
      _linked(const {"from": 3, "to": 1, "amount": 0.5})
    ]);
    var f = d.elementById("f")!;
    expect(poseWithMotion(f, 48, d).dy, closeTo(10, 1e-6));
    expect(poseWithMotion(f, 48, d).dx, 0);
    // Backwards, its move turns it the other way.
    d = _doc([
      _leader(),
      _linked(const {"from": 0, "to": 3, "amount": -1})
    ]);
    expect(
        poseWithMotion(d.elementById("f")!, 48, d).rotate, closeTo(-50, 1e-6));
  });

  test("late by so long, it follows through", () {
    var d = _doc([
      _leader(),
      _linked(const {"delay": 1})
    ]);
    var f = d.elementById("f")!;
    expect(poseWithMotion(f, 48, d).dx, closeTo(25, 1e-6),
        reason: "where the other was a second ago");
  });

  test("nothing, or itself, moves it not at all", () {
    var d = _doc([_leader(), _linked(const {}, target: "gone")]);
    expect(poseWithMotion(d.elementById("f")!, 48, d).dx, 0);
    d = _doc([_leader(), _linked(const {}, target: "f")]);
    expect(poseWithMotion(d.elementById("f")!, 48, d).dx, 0);
  });

  test("two linked to each other give an answer, not a hang", () {
    var d = _doc([
      _leader(
          devices: const [MotionDevice(MotionDeviceKind.link, target: "f")]),
      _linked(const {}),
    ]);
    var lead = poseWithMotion(d.elementById("lead")!, 48, d);
    var f = poseWithMotion(d.elementById("f")!, 48, d);
    expect(lead.dx.isFinite, isTrue);
    expect(f.dx.isFinite, isTrue);
  });

  test("offered as a Follow device that takes a target", () {
    const link = MotionDevice(MotionDeviceKind.link);
    expect(link.takesTarget, isTrue);
    expect(motionFamily(MotionDeviceKind.link), "Follow");
    expect(MotionDeviceKind.link.params.map((p) => p.id),
        ["from", "to", "amount", "delay"]);
  });
}
