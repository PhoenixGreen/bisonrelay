import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_parts.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_part_shift_test.dart is a part raised off the line
// (TextPart.shift): "2¹²⁷" as a small part raised, in any font, where the
// mono font's own superscripts broke. From the owner's crypto video report,
// 2026-12-09: "baseline shift on parts".

TextElement _power({double? shift}) =>
    TextElement(const ElementBase(id: "t", width: 300, height: 120),
        text: "2 127",
        textSpec: const TextSpec(
            fontSize: 48,
            color: Color(0xFFFFFFFF),
            verticalAlign: VerticalAlignSpec.middle),
        parts: [TextPart(from: 2, to: 2, scale: 0.5, shift: shift)]);

/// _tops is the highest inked row over the 2's columns and over 127's.
Future<(int, int)> _tops(TextElement e) async {
  var words = sweepPieces(
      _power(), const Rect.fromLTWH(0, 0, 300, 120), TextAnimationScope.word);
  var rec = ui.PictureRecorder();
  paintElement(ui.Canvas(rec), e, 0);
  var image = await rec.endRecording().toImage(300, 120);
  var bytes = (await image.toByteData())!;
  image.dispose();
  int top(int from, int to) {
    for (var y = 0; y < 120; y++) {
      for (var x = from; x < to; x++) {
        if (bytes.getUint8((y * 300 + x) * 4 + 3) > 128) return y;
      }
    }
    return 120;
  }

  return (
    top(words[0].left.ceil(), words[0].right.floor()),
    top(words[1].left.ceil(), words[1].right.floor())
  );
}

void main() {
  test("raised, the part's ink sits higher; the rest stays", () async {
    var (twoFlat, partFlat) = await _tops(_power());
    var (twoUp, partUp) = await _tops(_power(shift: 0.6));
    expect(twoUp, twoFlat, reason: "the 2 does not move");
    expect(partUp, lessThan(partFlat - 5), reason: "127 raised");
  });

  test("kept through a save, and none is on the line", () {
    const p = TextPart(from: 2, shift: 0.4);
    expect(TextPart.fromJson(p.toJson()).shift, 0.4);
    expect(const TextPart().toJson().containsKey("shift"), isFalse);
    expect(p.copyWith(clearShift: true).shift, isNull);
  });
}
