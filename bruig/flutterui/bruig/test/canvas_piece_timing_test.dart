import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_item.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_piece_timing_test.dart is a piece of a text with its own time in
// and out (TextItem.arrives, TextItem.leaves): at a moment, or on a word's
// cue it follows when the cue moves, half a second coming in or going. A
// kicker on its own word; a piece leaving before the rest. From the owner's
// crypto video report, 2026-12-09: "pieces with their own clips".

const _red = Color(0xFFFF0000);

TextElement _card({PieceTiming? arrives, PieceTiming? leaves}) =>
    TextElement(const ElementBase(id: "t", width: 300, height: 120),
        text: "Body",
        textSpec: const TextSpec(fontSize: 30, color: Color(0xFFFFFFFF)),
        items: [
          TextItem(
              id: "k",
              text: "KICK",
              slot: TextSlot.bottomRight,
              spec: const TextSpec(fontSize: 24, color: _red),
              arrives: arrives,
              leaves: leaves)
        ]);

CanvasDocument _doc(TextElement e, {int cueAt = 72}) => CanvasDocument(
    frameRate: 24,
    frames: 240,
    elements: [e],
    cues: [TimelineCue(id: "w", name: "kick", frame: cueAt)]);

/// _red is how many plainly red pixels there are at [frame].
Future<int> _reds(TextElement e, int frame, {CanvasDocument? doc}) async {
  var rec = ui.PictureRecorder();
  paintElement(ui.Canvas(rec), e, frame,
      frameRate: 24, document: doc ?? _doc(e));
  var image = await rec.endRecording().toImage(300, 120);
  var bytes = (await image.toByteData())!;
  image.dispose();
  var n = 0;
  for (var i = 0; i < bytes.lengthInBytes; i += 4) {
    if (bytes.getUint8(i) > 200 &&
        bytes.getUint8(i + 1) < 60 &&
        bytes.getUint8(i + 3) > 200) {
      n++;
    }
  }
  return n;
}

void main() {
  test("with no time of its own, there with its text", () async {
    expect(await _reds(_card(), 0), greaterThan(50));
  });

  test("at a moment: not before, in over half a second, gone after", () async {
    var e = _card(
        arrives: const PieceTiming(seconds: 2),
        leaves: const PieceTiming(seconds: 4));
    expect(await _reds(e, 24), 0, reason: "before 2 s");
    expect(await _reds(e, 72 + 18), greaterThan(50), reason: "in by 2.75 s");
    expect(await _reds(e, 96 + 18), 0, reason: "gone by 4.75 s");
  });

  test("on a word's cue, and moved with it", () async {
    var e = _card(arrives: PieceTiming(on: cueMarkerKey("w"), seconds: 9));
    expect(await _reds(e, 60), 0, reason: "the cue is at 3 s");
    expect(await _reds(e, 72 + 18), greaterThan(50));
    var later = _doc(e, cueAt: 120);
    expect(await _reds(e, 72 + 18, doc: later), 0, reason: "now at 5 s");
  });

  test("kept through a save", () {
    var e = _card(
        arrives: const PieceTiming(on: "cue:w", seconds: 1),
        leaves: const PieceTiming(seconds: 3));
    var back = TextItem.fromJson(e.items.single.toJson());
    expect(back.arrives, e.items.single.arrives);
    expect(back.leaves, e.items.single.leaves);
    expect(const TextItem(id: "x").toJson().containsKey("in"), isFalse);
  });
}
