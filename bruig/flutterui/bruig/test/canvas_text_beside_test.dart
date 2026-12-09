import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_item.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/text_items.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_text_beside_test.dart is a piece held beside a text's own words
// (TextBeside): an icon before a label, a kicker above a title, placed off
// the words wherever they fall in the box -- no worked-out negative gaps.
// From the owner's crypto video report, 2026-12-09: "a beside-the-body anchor".

const _bounds = Rect.fromLTWH(0, 0, 400, 200);

TextElement _card(List<TextItem> items) =>
    TextElement(const ElementBase(id: "t", width: 400, height: 200),
        text: "Broken",
        textSpec: const TextSpec(
            fontSize: 40,
            align: TextAlignSpec.center,
            verticalAlign: VerticalAlignSpec.middle),
        items: items);

TextItem _piece(String id, TextBeside beside, {double gap = 8}) => TextItem(
    id: id,
    text: "K",
    spec: const TextSpec(fontSize: 20),
    beside: beside,
    gap: gap);

Rect _words(TextElement e) =>
    sweepPieces(e, _bounds, TextAnimationScope.line).single;

void main() {
  test("before the words: its right edge a gap from their left", () {
    var e = _card([_piece("a", TextBeside.before)]);
    var words = _words(e);
    var piece = textItemRects(e, _bounds).single;
    expect(piece.right, closeTo(words.left - 8, 0.5));
    expect(piece.center.dy, closeTo(words.center.dy, 1));
  });

  test("after, above and below, and a second on one side further out", () {
    var e = _card([
      _piece("a", TextBeside.after),
      _piece("b", TextBeside.above, gap: 4),
      _piece("c", TextBeside.below),
      _piece("d", TextBeside.after),
    ]);
    var words = _words(e);
    var r = textItemRects(e, _bounds);
    expect(r[0].left, closeTo(words.right + 8, 0.5));
    expect(r[1].bottom, closeTo(words.top - 4, 0.5));
    expect(r[1].left, closeTo(words.left, 0.5), reason: "lined up with them");
    expect(r[2].top, closeTo(words.bottom + 8, 0.5));
    expect(r[3].left, closeTo(r[0].right + 8, 0.5), reason: "the next out");
  });

  test("above or below, lined up as its slot says", () {
    TextItem over(TextSlot slot) => TextItem(
        id: "o",
        text: "K",
        spec: const TextSpec(fontSize: 20),
        beside: TextBeside.above,
        slot: slot);
    var e = _card([over(TextSlot.topCentre)]);
    var words = _words(e);
    expect(textItemRects(e, _bounds).single.center.dx,
        closeTo(words.center.dx, 0.5));
    e = _card([over(TextSlot.topRight)]);
    expect(textItemRects(e, _bounds).single.right, closeTo(words.right, 0.5));
  });

  test("a piece in a slot stays in its slot; and kept through a save", () {
    var e = _card([
      const TextItem(id: "s", text: "Top", slot: TextSlot.topLeft),
      _piece("a", TextBeside.before),
    ]);
    var r = textItemRects(e, _bounds);
    expect(r[0].topLeft, const Offset(8, 8), reason: "inside the padding");
    var back = TextItem.fromJson(_piece("a", TextBeside.above).toJson());
    expect(back.beside, TextBeside.above);
    expect(const TextItem(id: "x").toJson().containsKey("beside"), isFalse);
  });
}
