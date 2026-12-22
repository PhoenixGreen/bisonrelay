import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_item.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_parts.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/model/text_fields.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart'
    show motionTimesOf;
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:flutter/painting.dart';

// text_items.dart lays out a text element's extra pieces. The painter and
// the stage both ask it, so a click hits exactly what was drawn (as with
// chartLegendRects).

/// textBodyWords stands for the element's own words where a piece's id is
/// asked for: the words an open editor shows itself, which the painter
/// leaves out (see paintCanvasDocument's skipTextItem).
const textBodyWords = "\u0000body";

/// textWithFields is [e] with the fields in its words and pieces filled from
/// the page [doc] shows (text_fields.dart), or [e] itself with none.
TextElement textWithFields(TextElement e, CanvasDocument doc) {
  var any = hasFields(e.text) || e.items.any((i) => hasFields(i.text));
  if (!any) return e;
  var f = doc.pageFields;
  return e.copyWith(
    text: fillFields(e.text, f),
    items: [
      for (var i in e.items)
        hasFields(i.text) ? i.copyWith(text: fillFields(i.text, f)) : i,
    ],
  );
}

/// textItemRects is where each of [e]'s items is drawn on a page of [doc], in
/// the element's own coordinates and order. Items in one slot stack in the
/// order added: down from the top for a top slot, up from the bottom for a
/// bottom one, and about the middle for a middle one. Where they are not
/// drawn (TextElement.showsPiecesIn), where they would be in the box.
List<Rect> textItemRects(TextElement e, Rect bounds, {CanvasDocument? doc}) =>
    _blockRects(e, bounds, doc).skip(1).toList();

/// textBodyRect is where the element's own words go on a page of [doc] when
/// they are held in a slot, or null when they fill the box as usual. See
/// TextElement.bodySlotIn.
Rect? textBodyRect(TextElement e, Rect bounds, {CanvasDocument? doc}) {
  if (!bodyIsBlock(e, doc: doc)) return null;
  var rect = _blockRects(e, bounds, doc).first;
  return rect.isEmpty ? null : rect;
}

/// bodyIsBlock is whether the element's own words are one of the blocks in a
/// slot on a page of [doc] rather than the paragraph filling the box: see
/// TextElement.bodySlotIn.
bool bodyIsBlock(TextElement e, {CanvasDocument? doc}) =>
    e.bodySlotIn(doc) != null;

/// _blockRects is every block this element draws: the element's own words
/// first, whether or not they are in a slot, and then the pieces.
List<Rect> _blockRects(TextElement e, Rect bounds, CanvasDocument? doc) {
  var body = e.bodySlotIn(doc);
  if (e.items.isEmpty && body == null) {
    return [Rect.zero, for (var _ in e.items) Rect.zero];
  }
  var inner = e.box.inner(bounds);
  if (inner.width <= 0 || inner.height <= 0) {
    return [Rect.zero, for (var _ in e.items) Rect.zero];
  }

  // The blocks, by the slot each is in. Index 0 is the element's own words.
  // A piece held beside the words is in no slot: placed after, off them.
  TextSlot? slotOf(int i) => i == 0
      ? body
      : e.items[i - 1].beside == TextBeside.box
          ? e.items[i - 1].slot
          : null;
  Size sizeOf(int i) => i == 0
      ? _sizeOfText(e.text, drawnTextSpec(e, bounds, doc: doc), inner.width,
          parts: e.drawnParts)
      : _sizeOf(e.items[i - 1], inner.width);
  double gapOf(int i) => i == 0 ? 0 : e.items[i - 1].gap;
  // Sideways, away from the edge the slot holds this piece to.
  double sideOf(int i) => i == 0 ? 0 : e.items[i - 1].side;
  double downOf(int i) => i == 0 ? 0 : e.items[i - 1].down;

  var out = List<Rect>.filled(e.items.length + 1, Rect.zero);
  for (var slot in TextSlot.values) {
    var mine = [
      for (var i = 0; i < out.length; i++)
        if (slotOf(i) == slot) i,
    ];
    if (mine.isEmpty) continue;

    var sizes = [for (var i in mine) sizeOf(i)];

    // The stack's height: every piece and the room before each. The first
    // piece's room, from the edge the slot holds the stack to, is applied
    // to the stack rather than inside it, so it works at the bottom of the
    // box too. See TextItem.gap.
    var lead = gapOf(mine.first);
    var total = sizes.first.height;
    for (var (n, i) in mine.indexed) {
      if (n == 0) continue;
      total += sizes[n].height + gapOf(i);
    }
    var top = switch (slot.down) {
      VerticalAlignSpec.top => inner.top + lead,
      VerticalAlignSpec.middle => inner.center.dy - total / 2 + lead,
      VerticalAlignSpec.bottom => inner.bottom - total - lead,
    };

    for (var (n, i) in mine.indexed) {
      var size = sizes[n];
      if (n > 0) top += gapOf(i);
      var side = sideOf(i);
      var left = switch (slot.across) {
        TextAlignSpec.left => inner.left + side,
        TextAlignSpec.center => inner.center.dx - size.width / 2 + side,
        TextAlignSpec.right => inner.right - size.width - side,
        // Justified words fill their line, so there is no edge to hold to:
        // it reads as left.
        TextAlignSpec.justify => inner.left + side,
      };
      // Moved on its own (TextItem.down), the stack keeping its place.
      out[i] = Rect.fromLTWH(left, top + downOf(i), size.width, size.height);
      top += size.height;
    }
  }
  if (e.items.any((i) => i.beside != TextBeside.box)) {
    _besideWords(e, bounds, doc, inner, out, body != null, sizeOf);
  }
  return out;
}

/// _besideWords places [e]'s pieces held beside its words (TextBeside) off
/// the words' own drawn edges, each the next out from the one before on its
/// side: [out] holds the words' block first when [inSlot].
void _besideWords(TextElement e, Rect bounds, CanvasDocument? doc, Rect inner,
    List<Rect> out, bool inSlot, Size Function(int) sizeOf) {
  Rect words;
  if (inSlot) {
    words = out[0];
  } else {
    var spec = drawnTextSpec(e, bounds, doc: doc);
    var laid = layOutWords(e.displayText, spec,
        parts: e.drawnParts,
        maxWidth: math.max(1, inner.width),
        fillWidth: true);
    var lines = laid.lines.where((l) => l.width > 0).toList();
    if (e.text.isEmpty || lines.isEmpty) {
      words = Rect.fromCenter(center: inner.center, width: 0, height: 0);
    } else {
      var at = textOffsetIn(inner, laid.painter, spec);
      var left = lines.map((l) => l.left).reduce(math.min);
      var right = lines.map((l) => l.left + l.width).reduce(math.max);
      var top = lines.first.baseline - lines.first.ascent;
      var bottom = lines.last.baseline + lines.last.descent;
      words = Rect.fromLTRB(
          at.dx + left, at.dy + top, at.dx + right, at.dy + bottom);
    }
  }
  // How far out each side has reached so far.
  var reach = {
    TextBeside.before: words.left,
    TextBeside.after: words.right,
    TextBeside.above: words.top,
    TextBeside.below: words.bottom,
  };
  for (var (n, item) in e.items.indexed) {
    if (item.beside == TextBeside.box) continue;
    var size = sizeOf(n + 1);
    var gap = item.gap;
    var r = reach[item.beside]!;
    // Above or below, lined up with the words as its slot says: their
    // left, their middle or their right.
    var across = switch (item.slot.across) {
      TextAlignSpec.center => words.center.dx - size.width / 2,
      TextAlignSpec.right => words.right - size.width,
      _ => words.left,
    };
    var (left, top) = switch (item.beside) {
      TextBeside.before => (
          r - gap - size.width,
          words.center.dy - size.height / 2
        ),
      TextBeside.after => (r + gap, words.center.dy - size.height / 2),
      TextBeside.above => (across, r - gap - size.height),
      _ => (across, r + gap),
    };
    reach[item.beside] = switch (item.beside) {
      TextBeside.before => left,
      TextBeside.after => left + size.width,
      TextBeside.above => top,
      _ => top + size.height,
    };
    out[n + 1] = Rect.fromLTWH(
        left + item.side, top + item.down, size.width, size.height);
  }
}

/// _sizeOfText is how tall and wide a run of words comes out at a width,
/// with the [parts] it is drawn with.
Size _sizeOfText(String text, TextSpec spec, double maxWidth,
    {required List<TextPart> parts}) {
  if (text.isEmpty) return Size.zero;
  var words =
      layOutWords(text, spec, parts: parts, maxWidth: math.max(1, maxWidth));
  return Size(math.min(words.width, maxWidth), words.height);
}

/// _sizeOf is how much room one piece takes, given the width it has: a
/// picture is a square of its own size; words are as tall as they come out.
Size _sizeOf(TextItem item, double maxWidth) {
  // The room the background takes is the piece's too: the words are drawn
  // inside it, padding and all.
  var pad = item.box.pad;
  var inside = math.max(1.0, maxWidth - pad.left - pad.right);

  var icon = item.icon;
  if (icon != null) {
    if (!icon.on) return Size.zero;
    var side = math.min(icon.size, inside);
    return Size(side + pad.left + pad.right, icon.size + pad.top + pad.bottom);
  }
  // A piece's words have no parts of their own.
  var words = _sizeOfText(item.text, item.spec, inside, parts: const []);
  if (words.isEmpty) return Size.zero;
  return Size(
      words.width + pad.left + pad.right, words.height + pad.top + pad.bottom);
}

/// LayerPainter draws one layer of a text -- [draw], its letters or its
/// picture, in [box] -- with the looks laid on that layer alone (see
/// MotionDevice.layer): [layer] is MotionDevice.bodyLayer for the text's own
/// words, or a piece's id. The box behind them is not the layer's: a look on
/// all of the text covers that.
typedef LayerPainter = void Function(
    ui.Canvas canvas, Rect box, String layer, void Function(ui.Canvas on) draw);

/// _pieceArrival is how long, in seconds, a piece with its own timing takes
/// to come in or go.
const double _pieceArrival = 0.5;

/// _pieceTimeOf is when [t] falls in [doc]'s scene, in seconds: on its
/// marker (a word's cue) where there is one, else at its own time.
double _pieceTimeOf(PieceTiming t, CanvasDocument? doc) {
  if (t.on.isNotEmpty && doc != null) {
    if (motionTimesOf(doc).markers[t.on] case var at?) return at;
  }
  return t.seconds;
}

/// paintTextItems draws the pieces after the element's own paragraph, in
/// the same box. They arrive with the element, since a card is one thing
/// arriving.
void paintTextItems(
  ui.Canvas canvas,
  Rect bounds,
  TextElement e, {
  CanvasDocument? doc,
  TextAnimation? animation,
  double reveal = 1,
  CanvasImageSource? images,

  /// onLayer draws each piece with its own looks; none, without.
  LayerPainter? onLayer,

  /// skip is the piece with an editor open over it, whose words are being
  /// drawn by a real text field instead; its box is still drawn. See
  /// CanvasTextEditor.
  String? skip,

  /// seconds is the time in the scene, for pieces with their own timing
  /// (TextItem.arrives, TextItem.leaves); null draws them as their text is.
  double? seconds,
}) {
  if (!e.showsPiecesIn(doc)) return;
  var rects = textItemRects(e, bounds, doc: doc);
  for (var (i, item) in e.items.indexed) {
    var rect = rects[i];
    if (rect.isEmpty || item.hidden) continue;

    // Its own share of the arrival, where the pieces come in turn: none of
    // it, box and all, before its turn.
    var mine = animation == null
        ? reveal
        : animation.pieceReveal(reveal, i + 1, e.items.length + 1);
    // Or its own time: half a second coming in from then, and as long
    // fading out from when it leaves.
    var own = seconds != null && item.arrives != null;
    if (own) {
      mine = ((seconds - _pieceTimeOf(item.arrives!, doc)) / _pieceArrival)
          .clamp(0.0, 1.0);
      if (mine <= 0) continue;
    }
    var gone = seconds == null || item.leaves == null
        ? 0.0
        : ((seconds - _pieceTimeOf(item.leaves!, doc)) / _pieceArrival)
            .clamp(0.0, 1.0);
    if (gone >= 1) continue;
    if (!own &&
        animation != null &&
        animation.on &&
        animation.piecesInTurn &&
        mine <= 0) {
      continue;
    }

    // Not yet arrived, nothing of it; arriving, its box and picture fade in
    // with its share of the arrival (its words come by the arrival itself).
    // A box and a picture have no letters to bring in, and stood there
    // whole from the arrival's first frame.
    if (!own && animation != null && animation.on && mine <= 0) continue;
    var arriving = (own || (animation != null && animation.on)) && mine < 1;
    var fading = arriving || gone > 0;
    var alpha = (arriving ? mine : 1.0) * (1 - gone);
    void faded(ui.Canvas on, void Function() draw) {
      if (!fading) return draw();
      on.saveLayer(null, Paint()..color = Color.fromRGBO(255, 255, 255, alpha));
      draw();
      on.restore();
    }

    faded(canvas, () => paintBox(canvas, rect, item.box, images));
    var inner = item.box.inner(rect);
    if (inner.width <= 0 || inner.height <= 0) continue;
    // Its words are in the editor's field: the box stays, under them.
    if (item.id == skip) continue;

    var icon = item.icon;
    if (icon == null && item.text.isEmpty) continue;
    void drawn(ui.Canvas canvas) {
      if (icon != null) {
        // Its box, tint, outline and underline: see paintTextIcon.
        faded(canvas,
            () => paintTextIcon(canvas, inner, icon, images, item.spec));
        return;
      }
      // The slot decides how the words sit, not the item's alignment: a
      // piece held to the right-hand edge is set ragged-left in a rectangle
      // only as wide as it is.
      paintWordsInBox(
        canvas,
        item.text,
        item.spec.copyWith(
          align: item.slot.across,
          verticalAlign: VerticalAlignSpec.top,
        ),
        inner,
        parts: const [],
        animation: animation,
        reveal: mine,
        images: images,
      );
    }

    if (onLayer == null) {
      drawn(canvas);
    } else {
      onLayer(canvas, inner, item.id, drawn);
    }
  }
}
