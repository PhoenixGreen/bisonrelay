import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/table_presets.dart';
import 'package:bruig/plugin_system/canvas/model/tabular_text.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';

import 'support/held_pictures.dart';
import 'support/table_samples.dart';

// canvas_table_cells_test.dart draws a table's cells and looks at the
// pixels: the rules that colour, box and space them, the chips round a
// word, the slots of a fixed pitch, pictures in cells, the header column
// and the outline, the room round the words, rows and columns arriving in
// turn, a rule that blacks words out, and the words a table is typed in
// as.

/// drawnPixels is [paint] on a [width] x [height] picture, as bytes.
Future<Uint8List> drawnPixels(void Function(ui.Canvas) paint,
    {int width = 400, int height = 200}) async {
  var recorder = ui.PictureRecorder();
  paint(ui.Canvas(recorder));
  var image = await recorder.endRecording().toImage(width, height);
  try {
    return (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!
        .buffer
        .asUint8List();
  } finally {
    image.dispose();
  }
}

/// tablePixels is [e] drawn on a [width] x [height] picture, as bytes.
Future<Uint8List> tablePixels(TableElement e,
        {int width = 400, int height = 200, CanvasImageSource? images}) =>
    drawnPixels(
        (c) => paintTable(
            c, Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), e,
            images: images),
        width: width,
        height: height);

/// count is how many pixels of [bytes] are [colour], to within a step.
int count(Uint8List bytes, Color colour) {
  int at(double v) => (v * 255).round();
  var n = 0;
  for (var i = 0; i < bytes.length; i += 4) {
    if ((bytes[i] - at(colour.r)).abs() <= 1 &&
        (bytes[i + 1] - at(colour.g)).abs() <= 1 &&
        (bytes[i + 2] - at(colour.b)).abs() <= 1 &&
        bytes[i + 3] == 255) {
      n++;
    }
  }
  return n;
}

// The room round the words is measured off the drawing: where the words
// sit is a question of pixels.

/// _rect is the box the padding tables are drawn in.
const Rect _rect = Rect.fromLTWH(0, 0, 400, 300);

/// _table is two rows under a header, white on black, padded [all] round
/// with [top] and [bottom] its own where given, its words set [down].
TableElement _table({
  double all = 10,
  double? top,
  double? bottom,
  VerticalAlignSpec down = VerticalAlignSpec.top,
}) =>
    TableElement(
      const ElementBase(id: "t", width: 400, height: 300),
      rows: const [
        ["Team", "Pts"],
        ["Hull City", "6"],
        ["Leeds United", "4"],
      ],
      cellPadding: all,
      padTop: top,
      padBottom: bottom,
      showOutline: false,
      grid: TableGrid.none,
      zebra: false,
      headerFill: const Color(0xFF000000),
      headerSpec: TextSpec(
          fontSize: 20, color: const Color(0xFFFFFFFF), verticalAlign: down),
      cellSpec: TextSpec(
          fontSize: 20, color: const Color(0xFFFFFFFF), verticalAlign: down),
    );

/// _inkTop is the first row of the picture with any writing on it.
Future<int> _inkTop(TableElement e) async {
  var bytes = await drawnPixels((c) {
    c.drawRect(_rect, Paint()..color = const Color(0xFF000000));
    paintTable(c, _rect, e);
  }, width: 400, height: 300);
  for (var y = 0; y < 300; y++) {
    for (var x = 0; x < 400; x++) {
      if (bytes[(y * 400 + x) * 4] > 150) return y;
    }
  }
  return -1;
}

/// _box is the box a table arriving in turn or redacted is drawn in.
const _box = Rect.fromLTWH(0, 0, 200, 200);

/// _drawn is [paint] on a 200 x 200 picture, as bytes.
Future<Uint8List> _drawn(void Function(ui.Canvas) paint) =>
    drawnPixels(paint, width: 200, height: 200);

int _alphaAt(Uint8List bytes, double x, double y) =>
    bytes[(y.round() * 200 + x.round()) * 4 + 3];

void main() {
  group("a table", () {
    TableElement table({
      bool headerColumn = false,
      TextSpec? cell,
      List<List<String>>? rows,
    }) =>
        TableElement(
          const ElementBase(id: "t", width: 400, height: 200),
          rows: rows ??
              const [
                ["Team", "Points"],
                ["Hull City", "6"],
                ["Leeds United", "4"],
              ],
          headerColumn: headerColumn,
          cellSpec:
              cell ?? const TextSpec(fontSize: 14, align: TextAlignSpec.left),
        );

    test("the header column is drawn, not merely typed", () async {
      // The switch changed the type in column one and nothing else, so on a
      // table whose header type and cell type had been made to match it did
      // nothing anybody could see. The header row has had a fill all along.
      var plain = table();
      var withColumn = table(headerColumn: true);
      expect(await tablePixels(plain),
          isNot(orderedEquals(await tablePixels(withColumn))));

      // Even when the two types are identical, it still draws.
      var same = plain.copyWith(headerSpec: plain.cellSpec);
      expect(
          await tablePixels(same),
          isNot(orderedEquals(
              await tablePixels(same.copyWith(headerColumn: true)))));
    });

    test("the cell type's vertical alignment is used", () async {
      // It was forced to the middle in the painter, so the setting did
      // nothing -- and a table of one-line cells does want the middle, which
      // is why it is the default rather than an override.
      var middle = table(
          cell: const TextSpec(
              fontSize: 14, verticalAlign: VerticalAlignSpec.middle));
      var top = table(
          cell: const TextSpec(
              fontSize: 14, verticalAlign: VerticalAlignSpec.top));
      expect(await tablePixels(middle),
          isNot(orderedEquals(await tablePixels(top))));
    });

    test("the case is applied wherever words are drawn", () async {
      // It was applied by the callers -- five of them, each remembering to
      // write spec.textCase.apply(text) -- so every painter written
      // afterwards forgot, and Case did nothing on a table or a chart.
      // The test font draws a letter with a tail apart from its capital,
      // and every other letter the same, so the team has one.
      const rows = [
        ["Team", "Points"],
        ["Ipswich Town", "6"],
      ];
      var plain = table(rows: rows, cell: const TextSpec(fontSize: 14));
      var upper = table(
          rows: rows,
          cell: const TextSpec(fontSize: 14, textCase: TextCase.upper));
      expect(await tablePixels(plain),
          isNot(orderedEquals(await tablePixels(upper))));
    });

    test("a rule finds its column by name and its cells by their text", () {
      // A heading, because that is what somebody looking at the table can
      // see; the number is there for a table with no header row.
      var e = table(rows: const [
        ["Team", "Form"],
        ["Hull City", "W"],
        ["Leeds", "D"],
      ]).copyWith(rules: const [
        TableRule(
            column: "Form",
            match: "W",
            look: TableCellStyle(background: Color(0xFF2E7D32))),
      ]);

      expect(e.lookAt(1, 1).style?.background, const Color(0xFF2E7D32));
      expect(e.lookAt(2, 1).style, isNull, reason: "D is not W");
      expect(e.lookAt(1, 0).style, isNull, reason: "and Team is not Form");
      expect(e.lookAt(0, 1).style, isNull,
          reason: "nor is the heading, which says Form rather than W");
    });

    test("the whole cell, not a cell containing it", () {
      // "W" inside "Won" is not what anybody typing W means.
      var strict = TableElement(const ElementBase(id: "t"), rows: const [
        ["Form"],
        ["Won"],
      ], rules: const [
        TableRule(
            column: "Form",
            match: "W",
            look: TableCellStyle(background: Color(0xFF2E7D32))),
      ]);
      expect(strict.lookAt(1, 0).style, isNull);

      var loose = strict.copyWith(
          rules: [strict.rules.single.copyWith(how: TableMatch.anywhere)]);
      expect(loose.lookAt(1, 0).style, isNotNull);
    });

    test("a column, a row or a word on its own each mean something", () {
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Team", "Points"],
        ["Hull", "6"],
        ["Leeds", "4"],
      ]);

      // A column on its own restyles the column, header included.
      var bigger = e.copyWith(rules: const [
        TableRule(column: "Points", look: TableCellStyle(fontScale: 1.3)),
      ]);
      expect(bigger.lookAt(1, 1).style?.fontScale, 1.3);
      expect(bigger.lookAt(1, 0).style, isNull);

      // A row on its own is a highlighted row, and is drawn as one band
      // rather than cell by cell -- as is a column, not a box round each of
      // its cells.
      var highlighted = e.copyWith(rules: const [
        TableRule(rows: "2", look: TableCellStyle(borderWidth: 3)),
      ]);
      expect(highlighted.rules.single.banded, isTrue);
      expect(highlighted.lookAt(1, 0).style?.borderWidth, 3);
      expect(highlighted.lookAt(2, 0).style, isNull);

      expect(const TableRule(rows: "2", column: "Points").banded, isTrue,
          reason: "a row and a column together is the cell where they cross");
      expect(const TableRule(column: "Points", match: "6").banded, isFalse,
          reason: "but a word is a chip round the word, not a band");
    });

    test("a row can be one, a block, or everything under the header", () {
      // The three things people actually want, in the space a number took.
      const one = TableRule(rows: "2");
      expect([0, 1, 2].map(one.matchesRow), [false, true, false]);

      const block = TableRule(rows: "2:4");
      expect([0, 1, 2, 3, 4].map(block.matchesRow),
          [false, true, true, true, false]);

      const after = TableRule(rows: ">1");
      expect([0, 1, 2].map(after.matchesRow), [false, true, true],
          reason: "everything under the header");

      const before = TableRule(rows: "<3");
      expect([0, 1, 2].map(before.matchesRow), [true, true, false]);

      const any = TableRule();
      expect([0, 5, 40].map(any.matchesRow), [true, true, true]);

      // An unreadable range matches nothing rather than everything, for the
      // same reason an unknown column does.
      const rubbish = TableRule(rows: "two");
      expect([0, 1, 2].map(rubbish.matchesRow), [false, false, false]);
    });

    test("a column is one band, the same as a row", () async {
      // Per cell, a column border came out as a border round each of its
      // cells: a stack of boxes rather than a column with a line round it.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Name", "Value"],
          ["First", "120"],
          ["Second", "185"],
        ],
      );

      Future<int> borderRows(TableRule rule) async {
        var pixels = await tablePixels(e.copyWith(rules: [rule]),
            width: 400, height: 200);
        // How many separate horizontal runs of red there are down a strip in
        // the middle of the column, clear of its own left and right edges:
        // one band has two, a box per cell has six.
        var rows = <int>[];
        for (var y = 0; y < 200; y++) {
          for (var x = 90; x < 110; x++) {
            var i = (y * 400 + x) * 4;
            if (pixels[i] > 180 && pixels[i + 1] < 80 && pixels[i + 2] < 80) {
              rows.add(y);
              break;
            }
          }
        }
        var runs = 0;
        for (var i = 0; i < rows.length; i++) {
          if (i == 0 || rows[i] != rows[i - 1] + 1) runs++;
        }
        return runs;
      }

      const red =
          TableCellStyle(borderColor: Color(0xFFFF0000), borderWidth: 2);
      expect(await borderRows(const TableRule(column: "Name", look: red)), 2,
          reason: "a top and a bottom, once");
    });

    test("a chip is drawn round the word, not round the cell", () async {
      // The thing anybody asks for by naming a word is a green box behind the
      // W, not a green cell with a W in it.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Form"],
          ["W"],
        ],
        cellSpec: const TextSpec(fontSize: 16, align: TextAlignSpec.center),
      );

      Future<int> greenPixels(bool hug) async {
        var pixels = await tablePixels(
            e.copyWith(rules: [
              TableRule(
                  column: "Form",
                  match: "W",
                  look: TableCellStyle(
                      background: const Color(0xFF00FF00), hug: hug)),
            ]),
            width: 400,
            height: 200);
        var n = 0;
        for (var i = 0; i < 400 * 200; i++) {
          if (pixels[i * 4 + 1] > 200 && pixels[i * 4] < 80) n++;
        }
        return n;
      }

      expect(await greenPixels(true), greaterThan(0));
      expect(await greenPixels(true), lessThan(await greenPixels(false) ~/ 2),
          reason: "a chip is far smaller than a filled cell");

      // And bigger than the letters it is drawn round, which is the whole
      // point: a box the size of the word is a box the word sits on top of.
      // The test font draws every glyph as a solid block, so this is the one
      // thing that cannot be checked by counting visible green.
      const chip = TableCellStyle(background: Color(0xFF00FF00));
      expect(chip.hug, isTrue);
      expect(chip.inset, greaterThan(0),
          reason: "padding round the word, not an inset into it");
    });

    test("a rule can align one column without touching the rest", () async {
      // A column of numbers wants to be right-aligned and the column of names
      // beside it does not, and one alignment for the whole table cannot say
      // that.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Name", "Value"],
          ["First", "120"],
        ],
        cellSpec: const TextSpec(fontSize: 14, align: TextAlignSpec.left),
      );

      const right = TableRule(
          column: "Value", look: TableCellStyle(align: TextAlignSpec.right));
      expect(right.look.changesType, isTrue);
      expect(e.copyWith(rules: const [right]).lookAt(1, 1).style?.align,
          TextAlignSpec.right);
      expect(e.copyWith(rules: const [right]).lookAt(1, 0).style, isNull);

      Future<Uint8List> drawn(List<TableRule> rules) async {
        return tablePixels(e.copyWith(rules: rules), width: 400, height: 200);
      }

      expect(await drawn(const []),
          isNot(orderedEquals(await drawn(const [right]))));
    });

    test("a rule can hold its words off the edge", () async {
      // What alignment needs to be usable: pushed to the right, the words sit
      // against the edge of the cell, and the table's own padding is one
      // number for every cell in it.
      const red = ui.Color(0xFFFF0000);
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 100),
        rows: const [
          ["Points"],
          ["6"],
        ],
        cellSpec: const TextSpec(fontSize: 18, color: red),
        headerSpec: const TextSpec(fontSize: 18),
      );

      Future<int> rightmostRed(double space) async {
        var pixels = await tablePixels(
            e.copyWith(rules: [
              TableRule(
                  column: "Points",
                  rows: "2",
                  look: TableCellStyle(
                      align: TextAlignSpec.right, textPad: space)),
            ]),
            width: 400,
            height: 100);
        var out = 0;
        for (var i = 0; i < 400 * 100; i++) {
          if (pixels[i * 4] > 180 && pixels[i * 4 + 1] < 80) {
            out = math.max(out, i % 400);
          }
        }
        return out;
      }

      var tight = await rightmostRed(0);
      var spaced = await rightmostRed(30);
      expect(tight, greaterThan(0), reason: "the number is drawn");
      expect(spaced, lessThan(tight - 20),
          reason: "and pushed thirty back off the edge");
    });

    test("a look left alone is not written at all", () {
      // "As the cell" is the common case and should cost a saved document
      // nothing. What is set reads back as it was: the table with every
      // part used, in canvas_element_reading_test.dart.
      expect(const TableCellStyle().toJson(), isEmpty);
    });

    test("a whole word is found on its own and nowhere else", () {
      const rule = TableRule(match: "W", how: TableMatch.word);

      expect(rule.runsIn("--- W").firstOrNull, (4, 5),
          reason: "the W and not the dashes");
      expect(rule.runsIn("W").firstOrNull, (0, 1));
      expect(rule.runsIn("W D W").firstOrNull, (0, 1),
          reason: "the first of them");
      expect(rule.runsIn("Won").firstOrNull, isNull,
          reason: "not a word on its own");
      expect(rule.runsIn("Draw").firstOrNull, isNull);
      expect(rule.runsIn("-W-").firstOrNull, (1, 2),
          reason: "punctuation ends a word as surely as a space does");

      // The other two are unchanged by it.
      expect(const TableRule(match: "W").runsIn("--- W").firstOrNull, isNull);
      expect(
          const TableRule(match: "W", how: TableMatch.anywhere)
              .runsIn("Won")
              .firstOrNull,
          (0, 1));
    });

    test("the chip goes round the word, not round the line it is in", () async {
      // "--- W" wants a box round the W. The word's own glyph boxes rather
      // than a guess from the character count, since a W and a full stop are
      // not the same width.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["Form"],
          ["--- W"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.left),
      );

      Future<Rect> greenBox(TableRule rule) async {
        var pixels = await tablePixels(e.copyWith(rules: [rule]),
            width: 400, height: 120);

        var minX = 400, maxX = 0, minY = 120, maxY = 0;
        for (var y = 0; y < 120; y++) {
          for (var x = 0; x < 400; x++) {
            var i = (y * 400 + x) * 4;
            if (pixels[i + 1] > 200 && pixels[i] < 80) {
              minX = math.min(minX, x);
              maxX = math.max(maxX, x);
              minY = math.min(minY, y);
              maxY = math.max(maxY, y);
            }
          }
        }
        return minX > maxX
            ? Rect.zero
            : Rect.fromLTRB(minX.toDouble(), minY.toDouble(), maxX.toDouble(),
                maxY.toDouble());
      }

      const green = TableCellStyle(background: Color(0xFF00FF00));
      var word = await greenBox(const TableRule(
          column: "Form", match: "W", how: TableMatch.word, look: green));
      // A rule with no word to look for hugs the whole of the cell's text,
      // which is what the word chip has to be smaller than.
      var wholeLine =
          await greenBox(const TableRule(column: "Form", look: green));

      expect(word, isNot(Rect.zero));
      expect(word.width, lessThan(wholeLine.width),
          reason: "one letter's worth, not five");
      expect(word.left, greaterThan(wholeLine.left),
          reason: "and at the end of the line, where the W is");
    });

    test("two Ws in one cell get two chips", () async {
      // The reported case: a form guide reading "- - W | W" was chipping the
      // first W and leaving the second bare.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["Form"],
          ["- - W | W"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.left),
        rules: const [
          TableRule(
              column: "Form",
              match: "W",
              how: TableMatch.word,
              look: TableCellStyle(background: Color(0xFF00FF00), inset: 1)),
        ],
      );

      var pixels = await tablePixels(e, width: 400, height: 120);

      // How many separate columns of green there are: one chip is one run of
      // them, two chips are two. Projected down the whole picture rather than
      // read off one line, or the white letters sitting on the chip would
      // break a single chip into several.
      var runs = 0;
      var wasGreen = false;
      for (var x = 0; x < 400; x++) {
        var green = false;
        for (var y = 0; y < 120 && !green; y++) {
          var i = (y * 400 + x) * 4;
          green = pixels[i + 1] > 200 && pixels[i] < 80;
        }
        if (green && !wasGreen) runs++;
        wasGreen = green;
      }
      expect(runs, 2);
    });

    test("a rule saved with no way of matching matches the whole cell", () {
      expect(TableRule.fromJson({"match": "W", "style": const {}}).how,
          TableMatch.cell);
    });

    test("a border can be drawn on some sides and not others", () async {
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Name"],
          ["First"],
        ],
      );

      Future<Uint8List> drawn(List<bool> sides) async {
        return tablePixels(
            e.copyWith(rules: [
              TableRule(
                  column: "Name",
                  look: TableCellStyle(
                      borderColor: const Color(0xFFFF0000),
                      borderWidth: 3,
                      sides: sides)),
            ]),
            width: 400,
            height: 200);
      }

      int reds(Uint8List p) {
        var n = 0;
        for (var i = 0; i < 400 * 200; i++) {
          if (p[i * 4] > 180 && p[i * 4 + 1] < 80) n++;
        }
        return n;
      }

      var all = reds(await drawn(const [true, true, true, true]));
      var topAndBottom = reds(await drawn(const [true, false, true, false]));
      expect(topAndBottom, greaterThan(0));
      expect(topAndBottom, lessThan(all));
    });

    test("later rules win, field by field", () {
      // A list of exceptions: the one written last is the one thought of
      // last. Field by field, because a rule is an exception rather than a
      // complete description.
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Points"],
        ["6"],
      ], rules: const [
        TableRule(column: "Points", look: TableCellStyle(fontScale: 1.4)),
        TableRule(
            column: "Points",
            look: TableCellStyle(background: Color(0xFF2E7D32))),
      ]);

      var style = e.lookAt(1, 0).style!;
      expect(style.background, const Color(0xFF2E7D32));
      expect(style.fontScale, 1.4, reason: "kept from the first rule");
    });

    // Every look field away from its default, in the full table's rules
    // (support/table_samples.dart): a field a rule cannot lay over another
    // look, or that does not grow with the table, fails here.
    test("a rule about the whole cell lays every field of its look", () {
      var t = fullTable(const TableElement(ElementBase(id: "t")));
      for (var rule in t.rules.where((r) => r.match.isEmpty)) {
        expect(t.lookAmong(1, 0, [rule]).style!.toJson(), rule.look.toJson(),
            reason: rule.name);
      }
    });

    test("scaled, every length a table and its rules draw grows with it", () {
      var t = fullTable(const TableElement(ElementBase(id: "t")));
      var twice = t.scaledBy(2) as TableElement;
      var (was, now) = (t.props(), twice.props());
      // Its colours, its shares, its header's height against a row's and
      // its picked card are not lengths.
      const notLengths = {
        "headerFill", "cellFill", "zebraFill", "gridColor", //
        "picScale", "headerRatio", "picked",
      };
      for (var MapEntry(:key, :value) in was.entries) {
        if (value is num && !notLengths.contains(key)) {
          expect(now[key], value * 2, reason: key);
        }
      }
      expect(twice.cellSpec.fontSize, t.cellSpec.fontSize * 2);
      expect(twice.headerSpec.fontSize, t.headerSpec.fontSize * 2);
      // A look's colours, its size (which multiplies the type) and its
      // weight are no lengths.
      const notLookLengths = {"bg", "fg", "bc", "scale", "weight"};
      for (var (i, rule) in t.rules.indexed) {
        var (look, scaled) = (rule.look.toJson(), twice.rules[i].look.toJson());
        for (var MapEntry(:key, :value) in look.entries) {
          if (value is num && !notLookLengths.contains(key)) {
            expect(scaled[key], value * 2, reason: "${rule.name} $key");
          }
        }
      }
    });

    test("an unknown column matches nothing rather than everything", () {
      // The failure that would otherwise be silent and total: a typo in the
      // column name painting the whole table green.
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Team", "Points"],
        ["Hull", "6"],
      ], rules: const [
        TableRule(column: "Pionts", look: TableCellStyle(fontScale: 2)),
      ]);
      expect(e.lookAt(1, 0).style, isNull);
      expect(e.lookAt(1, 1).style, isNull);
    });

    test("a column takes a range as well as a name", () {
      // The same little language the rows take, so a rule can cover a block
      // of columns without naming each of them -- and a table with no header
      // row can still be picked apart.
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["A", "B", "C", "D"],
        ["1", "2", "3", "4"],
      ]);

      bool covers(String column, int col) =>
          e
              .copyWith(rules: [
                TableRule(
                    column: column, look: const TableCellStyle(fontScale: 2))
              ])
              .lookAt(1, col)
              .style !=
          null;

      expect([0, 1, 2, 3].map((c) => covers("2:3", c)),
          [false, true, true, false]);
      expect(
          [0, 1, 2, 3].map((c) => covers(">2", c)), [false, false, true, true]);
      expect([0, 1, 2, 3].map((c) => covers("<2", c)),
          [true, false, false, false]);
      expect(
          [0, 1, 2, 3].map((c) => covers("C", c)), [false, false, true, false],
          reason: "a heading still wins, since that is what is visible");
      expect([0, 1, 2, 3].map((c) => covers("", c)), [true, true, true, true]);
      expect([0, 1, 2, 3].map((c) => covers("Ponits", c)),
          [false, false, false, false],
          reason: "and a name nothing answers to matches nothing");
    });

    test("a band spans every column it names", () async {
      // A rule about columns two to four is one band three columns wide
      // rather than three bands.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 100),
        rows: const [
          ["A", "B", "C", "D"],
          ["1", "2", "3", "4"],
        ],
        columnWidths: const [0.25, 0.25, 0.25, 0.25],
        rules: const [
          TableRule(
              column: "2:3",
              look: TableCellStyle(background: Color(0xFF00FF00), inset: 0)),
        ],
      );

      var pixels = await tablePixels(e, width: 400, height: 100);

      var minX = 400, maxX = 0;
      for (var x = 0; x < 400; x++) {
        var i = (50 * 400 + x) * 4;
        if (pixels[i + 1] > 200 && pixels[i] < 80) {
          minX = math.min(minX, x);
          maxX = math.max(maxX, x);
        }
      }
      expect(minX, closeTo(100, 2), reason: "the start of the second column");
      expect(maxX, closeTo(299, 2), reason: "the end of the third");
    });

    test("every occurrence gets a chip, not just the first", () {
      // A form guide reading "- - W | W" has two of them, and a rule that
      // stopped at the first was a rule that highlighted half the answer.
      const word = TableRule(match: "W", how: TableMatch.word);
      expect(word.runsIn("- - W | W"), [(4, 5), (8, 9)]);
      expect(word.runsIn("W W W").length, 3);
      expect(word.runsIn("Won W"), [(4, 5)],
          reason: "and still only the ones that are words");

      const anywhere = TableRule(match: "w", how: TableMatch.anywhere);
      expect(anywhere.runsIn("Won W").length, 2);

      const whole = TableRule(match: "W");
      expect(whole.runsIn("W W"), isEmpty,
          reason: "the whole cell is one thing or it is nothing");
    });

    test("rules change the picture, and none are written for none", () async {
      var plain = table();
      var ruled = plain.copyWith(rules: const [
        TableRule(
            column: "Points",
            match: "6",
            look: TableCellStyle(
                background: Color(0xFF2E7D32), radius: 6, inset: 4)),
      ]);
      expect(await tablePixels(plain),
          isNot(orderedEquals(await tablePixels(ruled))));
      expect(plain.toJson().containsKey("rules"), isFalse,
          reason: "and cost a table with none of them nothing");
    });

    test("a cell can hold a picture instead of words", () async {
      // Kept in the cell's own text rather than in a map of positions beside
      // the grid: a map has to be renumbered every time a row is inserted,
      // and one missed renumbering puts a badge against the wrong team.
      expect(
          TableElement.pictureIn("img:abcdef1234567890"), "abcdef1234567890");
      expect(TableElement.pictureIn("Hull City"), isNull);
      expect(TableElement.pictureIn("img:"), isNull,
          reason: "the prefix on its own names nothing");

      var picture = await softBlob(40);
      addTearDown(picture.dispose);
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Team", "Badge"],
          ["Hull City", "img:abcdef1234567890"],
        ],
      );

      Future<Uint8List> drawn({bool withStore = true}) async {
        return tablePixels(e,
            images: withStore ? HeldPictures(picture) : null,
            width: 400,
            height: 200);
      }

      expect(await drawn(), isNot(orderedEquals(await drawn(withStore: false))),
          reason: "the picture is drawn when there is a store to get it from");

      // And the cell's own text is never drawn as words, store or no store:
      // "img:abcdef1234567890" across a badge column would be worse than a
      // blank one.
      var asWords = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Team", "Badge"],
          ["Hull City", "abcdef1234567890"],
        ],
      );
      var words = await tablePixels(asWords, width: 400, height: 200);
      expect(await drawn(withStore: false), isNot(orderedEquals(words)));
    });

    test("a vector cell is drawn from its drawing, not from a bitmap",
        () async {
      // Kept as a drawing wherever it can be: a badge is forty pixels in a
      // table and four hundred in a poster export, and a bitmap has to pick
      // one of those in advance. Twenty-two of them is the difference between
      // a squad and twenty-two half-megabyte images.
      var recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 40, 40),
          ui.Paint()..color = const ui.Color(0xFFFF0000));
      var drawing = recorder.endRecording();
      addTearDown(drawing.dispose);

      var bitmap = await softBlob(40);
      addTearDown(bitmap.dispose);

      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Team", "Badge"],
          ["Hull City", "img:abcdef1234567890"],
        ],
      );

      Future<int> reds(CanvasImageSource images) async {
        var pixels =
            await tablePixels(e, width: 400, height: 200, images: images);
        var n = 0;
        for (var i = 0; i < 400 * 200; i++) {
          if (pixels[i * 4] > 200 && pixels[i * 4 + 1] < 60) n++;
        }
        return n;
      }

      // The drawing is red and the bitmap is not, so counting red says which
      // of the two was used.
      expect(
          await reds(HeldPictures(bitmap,
              vector: CanvasVector(drawing, const Size(40, 40)))),
          greaterThan(0));
      expect(await reds(HeldPictures(bitmap)), 0,
          reason: "and a bitmap asset still goes through resolve");
    });

    test("a picture that has not arrived is marked, not left blank", () async {
      // A cell that names a picture and shows nothing is indistinguishable
      // from a cell that was never told about one -- which makes a fault
      // impossible to tell from a typo.
      var named = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["Team", "Badge"],
          ["Hull City", "img:abcdef1234567890"],
        ],
      );
      var empty = named.copyWith(rows: const [
        ["Team", "Badge"],
        ["Hull City", ""],
      ]);

      Future<Uint8List> drawn(TableElement e) async {
        // No store at all, which is what a picture still loading looks like.
        return tablePixels(e, width: 400, height: 120);
      }

      expect(await drawn(named), isNot(orderedEquals(await drawn(empty))));
    });

    test("a picture can be given room round the outside", () async {
      // A badge that touches the rules either side of it reads as a mistake,
      // and the cell padding cannot be used for it -- that is the words'
      // margin as well.
      var picture = await softBlob(40);
      addTearDown(picture.dispose);
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["Badge"],
          ["img:abcdef1234567890"],
        ],
      );

      Future<int> painted(double scale) async {
        var pixels = await tablePixels(e.copyWith(pictureScale: scale),
            images: HeldPictures(picture), width: 400, height: 120);
        var n = 0;
        for (var i = 0; i < 400 * 120; i++) {
          if (pixels[i * 4 + 3] > 40) n++;
        }
        return n;
      }

      expect(await painted(0.5), lessThan(await painted(1)));
      expect(await painted(1), greaterThan(0));

      // And it costs a table that has not asked for it nothing.
      expect(e.toJson().containsKey("picScale"), isFalse);
    });

    test("every rule draws its own chips in its own colours", () async {
      // The reported fault: a form guide has a rule for W, one for D and one
      // for L, and only one of them drew anything -- a row reading "D L W"
      // showed one letter marked and two bare, all in the last rule's colour.
      var e = TableElement(
        const ElementBase(id: "t", width: 500, height: 100),
        rows: const [
          ["Form"],
          ["W D L"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.left),
        rules: const [
          TableRule(
              column: "Form",
              match: "W",
              how: TableMatch.word,
              look: TableCellStyle(
                  background: Color(0xFF00FF00), inset: 2, radius: 0)),
          TableRule(
              column: "Form",
              match: "D",
              how: TableMatch.word,
              look: TableCellStyle(
                  background: Color(0xFF0000FF), inset: 2, radius: 0)),
          TableRule(
              column: "Form",
              match: "L",
              how: TableMatch.word,
              look: TableCellStyle(
                  background: Color(0xFFFF0000), inset: 2, radius: 0)),
        ],
      );

      var pixels = await tablePixels(e, width: 500, height: 100);

      var seen = <String>{};
      for (var i = 0; i < 500 * 100; i++) {
        var r = pixels[i * 4], g = pixels[i * 4 + 1], b = pixels[i * 4 + 2];
        if (r > 200 && g < 60 && b < 60) seen.add("red");
        if (g > 200 && r < 60 && b < 60) seen.add("green");
        if (b > 200 && r < 60 && g < 60) seen.add("blue");
      }
      expect(seen, {"red", "green", "blue"},
          reason: "three rules, three colours, three boxes");
    });

    test("a rule's radius is its own, not the last rule's", () async {
      // It came from whichever rule was merged last, so a rule set to square
      // corners drew rounded ones because another rule matching the same cell
      // had a radius.
      var e = TableElement(
        const ElementBase(id: "t", width: 200, height: 80),
        rows: const [
          ["Form"],
          ["W"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.center),
      );

      Future<int> corners(double radius) async {
        var recorder = ui.PictureRecorder();
        paintTable(
            ui.Canvas(recorder),
            const Rect.fromLTWH(0, 0, 200, 80),
            e.copyWith(rules: [
              // A column-wide rule with a radius of its own, merged first.
              const TableRule(
                  column: "Form",
                  look: TableCellStyle(fontScale: 1, radius: 20)),
              TableRule(
                  column: "Form",
                  match: "W",
                  look: TableCellStyle(
                      background: const Color(0xFF00FF00),
                      minWidth: 60,
                      minHeight: 40,
                      radius: radius)),
            ]));
        var image = await recorder.endRecording().toImage(200, 80);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();

        // The width of the chip's topmost green line. Square corners make it
        // the full width; rounded ones make it narrower.
        var top = 0;
        for (var y = 0; y < 80 && top == 0; y++) {
          var n = 0;
          for (var x = 0; x < 200; x++) {
            var i = (y * 200 + x) * 4;
            if (pixels[i + 1] > 200 && pixels[i] < 80) n++;
          }
          if (n > 0) top = n;
        }
        return top;
      }

      expect(await corners(0), greaterThan(await corners(20)));
    });

    test("the outline is its own switch", () async {
      // "Rules between the rows" and "a line round the whole thing" are two
      // decisions anybody might want either of, and folding them into one
      // list means an entry for every combination.
      var e = TableElement(
        const ElementBase(id: "t", width: 300, height: 100),
        rows: const [
          ["Team"],
          ["Hull"],
        ],
        grid: TableGrid.horizontal,
        gridColor: const Color(0xFFFF0000),
        gridWidth: 2,
      );

      Future<int> redRows(bool outline) async {
        var pixels = await tablePixels(e.copyWith(showOutline: outline),
            width: 300, height: 100);
        var n = 0;
        for (var y = 0; y < 100; y++) {
          for (var x = 0; x < 300; x++) {
            var i = (y * 300 + x) * 4;
            if (pixels[i] > 180 && pixels[i + 1] < 80) {
              n++;
              break;
            }
          }
        }
        return n;
      }

      expect(await redRows(false), lessThan(await redRows(true)));
      expect(await redRows(false), greaterThan(0),
          reason: "the rule between the rows is still there");
      expect(e.toJson().containsKey("noOutline"), isFalse,
          reason: "and a table that keeps its outline says nothing");
    });

    test("a fixed pitch puts every letter in the same-sized slot", () async {
      // A W is wider than an L, so however carefully the spacing is set the
      // boxes round a row of letters come out at different places -- lining
      // them up by eye is a job that cannot be finished.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 80),
        rows: const [
          ["Form"],
          ["WLD"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.left),
        rules: const [
          TableRule(
              column: "Form",
              look: TableCellStyle(letterWidth: 30, letterSpacing: 10)),
          // Anywhere, since the letters are written without spaces between
          // them -- a fixed pitch is what puts the space there.
          TableRule(
              column: "Form",
              match: "W",
              how: TableMatch.anywhere,
              look: TableCellStyle(
                  background: Color(0xFF00FF00), inset: 0, radius: 0)),
          TableRule(
              column: "Form",
              match: "L",
              how: TableMatch.anywhere,
              look: TableCellStyle(
                  background: Color(0xFFFF0000), inset: 0, radius: 0)),
        ],
      );

      var pixels = await tablePixels(e, width: 400, height: 80);

      (int, int) extentOf(bool red) {
        var min = 400, max = 0;
        for (var y = 40; y < 80; y++) {
          for (var x = 0; x < 400; x++) {
            var i = (y * 400 + x) * 4;
            var hit = red
                ? pixels[i] > 180 && pixels[i + 1] < 80
                : pixels[i + 1] > 180 && pixels[i] < 80;
            if (hit) {
              if (x < min) min = x;
              if (x > max) max = x;
            }
          }
        }
        return (min, max);
      }

      var (wFrom, wTo) = extentOf(false);
      var (lFrom, lTo) = extentOf(true);

      expect(wTo - wFrom, closeTo(lTo - lFrom, 2),
          reason: "the same width, though a W is wider than an L");
      expect(lFrom - wFrom, closeTo(40, 2),
          reason: "and one pitch apart -- thirty wide, ten between");
    });

    test("a slot is as tall as its letters, not as tall as its row", () async {
      // One number was setting the width and the height at once, so every
      // chip came out a full-height bar and there was no way to ask for a
      // square one. Min height is what makes a slot taller than its letters.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Form"],
          ["W"],
        ],
        cellSpec: const TextSpec(fontSize: 16, align: TextAlignSpec.left),
        rules: const [
          TableRule(column: "Form", look: TableCellStyle(letterWidth: 30)),
          TableRule(
              column: "Form",
              match: "W",
              how: TableMatch.anywhere,
              look: TableCellStyle(
                  background: Color(0xFF00FF00), inset: 0, radius: 0)),
        ],
      );

      Future<int> chipHeight(TableElement of) async {
        var pixels = await tablePixels(of, width: 400, height: 200);
        var min = 200, max = 0;
        for (var y = 0; y < 200; y++) {
          for (var x = 0; x < 400; x++) {
            var i = (y * 400 + x) * 4;
            if (pixels[i + 1] > 200 && pixels[i] < 80) {
              if (y < min) min = y;
              if (y > max) max = y;
            }
          }
        }
        return min > max ? 0 : max - min + 1;
      }

      // The row is roughly ninety tall; the letters are sixteen.
      var natural = await chipHeight(e);
      expect(natural, greaterThan(0));
      expect(natural, lessThan(50), reason: "not the whole row");

      var taller = await chipHeight(e.copyWith(rules: [
        e.rules.first,
        e.rules.last.copyWith(look: e.rules.last.look.copyWith(minHeight: 60)),
      ]));
      expect(taller, greaterThan(natural));
    });

    test("a nudge moves the letter and leaves its box alone", () async {
      // The arithmetic is symmetric -- the box's middle and the slot's middle
      // agree -- so what is off is the letter inside the room the font gives
      // it. Moving the box instead would take it out of the row of boxes it
      // was put there to join.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["W"],
        ],
        headerRow: false,
        cellSpec: const TextSpec(
            fontSize: 20, align: TextAlignSpec.left, color: Color(0xFFFFFFFF)),
        rules: const [
          TableRule(
              column: "1",
              look: TableCellStyle(letterWidth: 30, letterSpacing: 8)),
          TableRule(
              column: "1",
              match: "W",
              how: TableMatch.anywhere,
              look: TableCellStyle(
                  background: Color(0xFF00FF00),
                  inset: 6,
                  radius: 0,
                  minHeight: 30)),
        ],
      );

      Future<(double, double)> centres(TableElement of) async {
        var pixels = await tablePixels(of, width: 400, height: 120);

        var boxMin = 400, boxMax = 0, inkMin = 400, inkMax = 0;
        for (var i = 0; i < 400 * 120; i++) {
          // Opaque only: the table's own rules are drawn in a white at a
          // fifth of an alpha, and a test looking for "white" finds those
          // first and measures the whole width of the table.
          if (pixels[i * 4 + 3] < 200) continue;
          var r = pixels[i * 4], g = pixels[i * 4 + 1], b = pixels[i * 4 + 2];
          var x = i % 400;
          if (g > 180 && r < 90 && b < 90) {
            if (x < boxMin) boxMin = x;
            if (x > boxMax) boxMax = x;
          }
          if (r > 200 && g > 200 && b > 200) {
            if (x < inkMin) inkMin = x;
            if (x > inkMax) inkMax = x;
          }
        }
        return ((boxMin + boxMax) / 2, (inkMin + inkMax) / 2);
      }

      var (box, ink) = await centres(e);
      // The slot starts at the cell padding and is thirty wide, so its middle
      // is twenty-five.
      expect(box, closeTo(25, 1));
      expect(ink, closeTo(25, 1),
          reason: "and in the test font, whose glyphs fill their advance "
              "exactly, the letter is already centred");

      var (nudgedBox, nudgedInk) = await centres(e.copyWith(rules: [
        e.rules.first,
        e.rules.last.copyWith(look: e.rules.last.look.copyWith(nudgeX: 6)),
      ]));
      expect(nudgedInk, closeTo(ink + 6, 1));
      expect(nudgedBox, closeTo(box, 1), reason: "the box has not moved");
    });

    test("a rule about a word sizes that word and nothing else", () {
      // Setting a size on the dashes resized the letters beside them, which
      // is the pitch's mistake wearing different clothes: a rule that names a
      // word describes that word.
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Form"],
        ["-W"],
      ]);

      var sized = e.copyWith(rules: const [
        TableRule(
            column: "Form",
            match: "-",
            how: TableMatch.anywhere,
            look: TableCellStyle(fontScale: 1.4, weight: 700)),
      ]);

      // Not on the cell.
      expect(sized.lookAt(1, 0).style?.fontScale, 1);
      expect(sized.lookAt(1, 0).style?.weight, 0);

      // On the dash, and not on the W beside it.
      expect(sized.lookAt(1, 0).typeAt(0)?.fontScale, 1.4);
      expect(sized.lookAt(1, 0).typeAt(0)?.weight, 700);
      expect(sized.lookAt(1, 0).typeAt(1), isNull);

      // A rule about the column still sizes the whole cell, which is what a
      // rule about a column is for.
      var column = e.copyWith(rules: const [
        TableRule(column: "Form", look: TableCellStyle(fontScale: 1.4)),
      ]);
      expect(column.lookAt(1, 0).style?.fontScale, 1.4);
      expect(column.lookAt(1, 0).typeAt(0), isNull);
    });

    test("a cell of two sizes is drawn as one line", () async {
      // Painted piece by piece it would have to be positioned by adding up
      // widths, and a line laid out that way is a line that will not centre.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["Form"],
          ["-W"],
        ],
        cellSpec: const TextSpec(
            fontSize: 16,
            align: TextAlignSpec.center,
            color: Color(0xFFFFFFFF)),
      );

      Future<Uint8List> drawn(List<TableRule> rules) async {
        return tablePixels(e.copyWith(rules: rules), width: 400, height: 120);
      }

      var plain = await drawn(const []);
      var mixed = await drawn(const [
        TableRule(
            column: "Form",
            match: "-",
            how: TableMatch.anywhere,
            look: TableCellStyle(fontScale: 2)),
      ]);
      expect(plain, isNot(orderedEquals(mixed)));
    });

    test("a rule about one letter cannot respace the rest", () {
      // Setting a width on the D silently respaced the Ls and Ws beside it:
      // the pitch is how the whole cell is laid out, and one letter's rule
      // has no business deciding it for the others.
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Form"],
        ["LLD"],
      ]);

      var fromLetter = e.copyWith(rules: const [
        TableRule(
            column: "Form",
            match: "D",
            how: TableMatch.anywhere,
            look: TableCellStyle(letterWidth: 20, letterSpacing: 5)),
      ]);
      expect(fromLetter.lookAt(1, 0).style?.letterWidth, 0);
      expect(fromLetter.lookAt(1, 0).style?.letterSpacing, 0);

      var fromColumn = e.copyWith(rules: const [
        TableRule(
            column: "Form",
            look: TableCellStyle(letterWidth: 20, letterSpacing: 5)),
      ]);
      expect(fromColumn.lookAt(1, 0).style?.letterWidth, 20);
      expect(fromColumn.lookAt(1, 0).style?.letterSpacing, 5);

      // And a letter rule alongside a column rule leaves the column's alone.
      var both = e.copyWith(rules: [
        fromColumn.rules.single,
        fromLetter.rules.single,
      ]);
      expect(both.lookAt(1, 0).style?.letterWidth, 20);
    });

    test("a rule can push a cell's letters apart", () async {
      // What keeps a row of boxes from touching. On the rule because the cell
      // type's own spacing is one number for the whole table -- widening the
      // form column there would widen the team names with it.
      var e = TableElement(
        const ElementBase(id: "t", width: 500, height: 100),
        rows: const [
          ["Form", "Team"],
          ["W D L", "Hull City"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.left),
      );

      const spread =
          TableRule(column: "Form", look: TableCellStyle(letterSpacing: 14));
      expect(spread.look.changesType, isTrue);
      expect(
          e.copyWith(rules: const [spread]).lookAt(1, 0).style?.letterSpacing,
          14);
      expect(e.copyWith(rules: const [spread]).lookAt(1, 1).style, isNull,
          reason: "and the team beside it is untouched");

      Future<Uint8List> drawn(List<TableRule> rules) async {
        return tablePixels(e.copyWith(rules: rules), width: 500, height: 100);
      }

      expect(await drawn(const []),
          isNot(orderedEquals(await drawn(const [spread]))));
    });

    test("a minimum stops a row of chips being three sizes", () async {
      // A W is wider than an L, so hugging the letters exactly gave a form
      // guide three different boxes. The test font's letters are all one
      // width, so two letters stand for the wider one.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 160),
        rows: const [
          ["Form"],
          ["W"],
          ["LL"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.center),
      );

      Future<List<int>> widths(double minWidth) async {
        var recorder = ui.PictureRecorder();
        paintTable(
            ui.Canvas(recorder),
            const Rect.fromLTWH(0, 0, 400, 160),
            // One rule per letter, so each is a chip round its own word --
            // a rule with no word to look for is a band down the column and
            // has no letters to hug.
            e.copyWith(rules: [
              for (var letter in ["W", "LL"])
                TableRule(
                    column: "Form",
                    match: letter,
                    look: TableCellStyle(
                        background: const Color(0xFF00FF00),
                        minWidth: minWidth)),
            ]));
        var image = await recorder.endRecording().toImage(400, 160);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();

        // How far the chip reaches, not how much green there is: the letter
        // sits on top of the chip and a wide letter hides more of it, so
        // counting green would say a W's chip is the smaller of the two.
        return [
          for (var (from, to) in [(55, 105), (105, 160)])
            () {
              var min = 400, max = 0;
              for (var y = from; y < to; y++) {
                for (var x = 0; x < 400; x++) {
                  var i = (y * 400 + x) * 4;
                  if (pixels[i + 1] > 200 && pixels[i] < 80) {
                    if (x < min) min = x;
                    if (x > max) max = x;
                  }
                }
              }
              return min > max ? 0 : max - min + 1;
            }()
        ];
      }

      var hugging = await widths(0);
      expect(hugging.first, isNot(hugging.last),
          reason: "left to themselves the two are different widths");

      // Past the widest of them, so both are clamped up to it rather than
      // one of them being left at its own width -- it is a minimum, not a
      // size.
      var even = await widths(80);
      // Within a pixel or two: the corners are rounded, so how much of the
      // last column of each chip is green depends on where the rows fall.
      expect(even.first, closeTo(even.last, 3));
      expect(even.first, greaterThan(hugging.first));
    });

    test("a cell may hold a comma, and survives the round trip", () {
      // Without quoting there is no way to write one at all, and "Brighton &
      // Hove Albion, 2nd" is an ordinary thing to want in a cell.
      var rows = [
        ["Team", "Note"],
        ["Hull City", "Won 3, drew 0"],
        ["Leeds", 'Said "up"'],
      ];
      var text = joinTable(rows);
      expect(text.contains('"Won 3, drew 0"'), isTrue);
      expect(splitTable(text), rows);
    });

    test("a table is written with commas, not tabs", () {
      // A tab in a text field is a wide invisible gap that cannot be typed
      // without leaving the field, so a table written with tabs could be read
      // and not edited -- and editing is the one thing that box is for.
      var text = joinTable(const [
        ["Team", "Points"],
        ["Hull City", "6"],
      ]);
      expect(text.contains("\t"), isFalse);
      expect(text, "Team,Points\nHull City,6");
    });

    test("a pasted spreadsheet still arrives on tabs", () {
      // Tabs first, because a spreadsheet paste always uses them and a cell
      // may well contain a comma.
      expect(splitTable("Team\tNote\nHull, City\t6"), [
        ["Team", "Note"],
        ["Hull, City", "6"],
      ]);
    });

    // A row in turn is that row drawn, not the whole table clipped to it:
    // halfway in, an arrival row by row draws about one table's worth.
    test("an arrival row by row costs about one drawing of the table", () {
      var e = TableElement(const ElementBase(id: "t", width: 400, height: 260),
          rows: [
            for (var r = 0; r < 100; r++)
              [for (var c = 0; c < 8; c++) "${r * 8 + c}"]
          ],
          turn: TableTurn.rows,
          animation:
              const ElementAnimation(preset: ElementAnimationPreset.fadeIn));
      const box = Rect.fromLTWH(0, 0, 400, 260);
      Duration once(void Function(ui.Canvas) draw) {
        var clock = Stopwatch()..start();
        var rec = ui.PictureRecorder();
        draw(ui.Canvas(rec));
        rec.endRecording().dispose();
        return clock.elapsed;
      }

      void drawPlain(ui.Canvas c) => paintTable(c, box, e);
      void drawInTurn(ui.Canvas c) => paintTableInTurn(
          c,
          box,
          e,
          const Keyframe(frame: 0, values: {KeyframeChannel.reveal: 0.5}),
          null);
      // Timed rather than counted (a drawing drops what its clip hides, so
      // what it holds says nothing of the work), the fastest of three each
      // way, as the suite runs on a loaded machine.
      once(drawPlain);
      var plain = [once(drawPlain), once(drawPlain), once(drawPlain)]
          .reduce((a, b) => a < b ? a : b);
      var inTurn = once(drawInTurn);
      for (var i = 1; i < 3 && inTurn >= plain * 3; i++) {
        var again = once(drawInTurn);
        if (again < inTurn) inTurn = again;
      }
      expect(inTurn, lessThan(plain * 3));
    });

    // Below two pixels no letter can be made out, and a sheet's thousand
    // rows in a small box were each written every frame regardless.
    test("a row under two pixels tall has nothing written in it", () async {
      var e = TableElement(const ElementBase(id: "t", width: 400, height: 260),
          rows: [
            for (var r = 0; r < 150; r++) ["Row $r", "$r"]
          ],
          headerRow: false,
          zebra: false,
          grid: TableGrid.none,
          showOutline: false,
          cellSpec: const TextSpec(fontSize: 14, color: Color(0xFF000000)));
      var px = await tablePixels(e, height: 260);
      expect(
          [for (var i = 3; i < px.length; i += 4) px[i]].every((a) => a == 0),
          isTrue);
    });

    // A table draws at most maxDrawnCells: the rows past them keep their
    // room, undrawn, so a sheet of a million cells draws in a frame.
    test("rows past the cells a table draws are left undrawn", () async {
      var e = TableElement(const ElementBase(id: "t", width: 400, height: 4000),
          rows: [
            for (var r = 0; r < 2000; r++) ["", "", "", ""]
          ],
          headerRow: false,
          zebraFill: const Color(0xFFFF0000),
          grid: TableGrid.none,
          showOutline: false);
      expect(tableRowsDrawn(e), maxDrawnCells ~/ 4);
      var px = await tablePixels(e, height: 4000);
      // Every second row striped, each about two pixels tall.
      var heights = tableRowHeights(e, const Rect.fromLTWH(0, 0, 400, 4000));
      int alphaInRow(int r) {
        var y = heights.take(r).fold(0.0, (a, b) => a + b) + heights[r] / 2;
        return px[(y.floor() * 400 + 200) * 4 + 3];
      }

      expect(alphaInRow(1249), 255, reason: "the last row drawn");
      expect(alphaInRow(1251), 0, reason: "a row past them");
    });

    // A real minus is what a typed "−1" holds, and what a sheet's numbers
    // are written with: it is a fall, not a rise of one.
    test("a fall written with a real minus is drawn as a fall", () async {
      const rise = Color(0xFF2EA44F), fall = Color(0xFFE5534B);
      var e = const TableElement(ElementBase(id: "t", width: 400, height: 200),
          rows: [
            ["Club", "Moved"],
            ["Spurs", "−1"],
          ],
          columnKinds: {
            1: TableCellKind.change
          });
      var drawn = await tablePixels(e);
      expect(count(drawn, fall), greaterThan(0));
      expect(count(drawn, rise), 0);
    });

    // A bold names column measured in the plain type is too narrow, and
    // the fit then shrinks every word in the table to make it fit.
    test("a header column is measured in the header's type", () {
      var e = const TableElement(ElementBase(id: "t", width: 600, height: 200),
          headerRow: false,
          headerColumn: true,
          rows: [
            ["Wolverhampton", "6", "4"],
            ["Leeds", "4", "2"],
          ],
          cellSpec: TextSpec(fontSize: 12),
          headerSpec: TextSpec(fontSize: 12));
      const box = Rect.fromLTWH(0, 0, 600, 200);
      var plain = tableColumnWidths(e, box).first;
      var large = tableColumnWidths(
              e.copyWith(headerSpec: const TextSpec(fontSize: 30)), box)
          .first;
      expect(large, greaterThan(plain));
    });
  });

  group("a design's lines and a merged cell's stripes", () {
    // The academic table: no lines at all but the one under the header.
    test("Three rules draws a rule under the header", () async {
      var plain = tableKinds.firstWhere((k) => k.id == "plain");
      var three = plain.presets.firstWhere((p) => p.name == "Three rules");
      var e = presetTable(
          three,
          const TableElement(ElementBase(id: "t", width: 400, height: 210),
              rows: [
                ["Club", "Pts"],
                ["Hull City", "6"],
                ["Leeds", "4"],
              ],
              gridColor: Color(0xFFFF0000)));
      var heights = tableRowHeights(e, const Rect.fromLTWH(0, 0, 400, 210));
      var under = heights.first.round();
      var drawn = await tablePixels(e, width: 400, height: 210);
      // The rule's row, between the cells' padding: nothing else is there.
      var lit = 0;
      for (var x = 0; x < 400; x++) {
        var i = (under * 400 + x) * 4;
        if (drawn[i + 3] > 0) lit++;
      }
      expect(lit, greaterThan(200));
      // Between the rows below it, nothing.
      var between = (heights[0] + heights[1]).round();
      var stray = 0;
      for (var x = 0; x < 400; x++) {
        if (drawn[(between * 400 + x) * 4 + 3] > 0) stray++;
      }
      expect(stray, 0);
    });

    // A merged cell is one cell: the stripes of the rows it spans are not
    // drawn through it, as the grid is not.
    test("stripes do not show through a merged cell", () async {
      const stripe = Color(0xFFFF0000);
      var e = const TableElement(ElementBase(id: "t", width: 400, height: 200),
          rows: [
            ["Date", "Match"],
            ["Sat", "A v B"],
            ["Sat", "C v D"],
            ["Sat", "E v F"],
          ],
          columnKinds: {0: TableCellKind.merge},
          columnWidths: [1, 1],
          zebraFill: stripe,
          cornerRadius: 0);
      var heights = tableRowHeights(e, const Rect.fromLTWH(0, 0, 400, 200));
      // The second row below the header is striped; its merged cell's far
      // corner holds no words.
      var y = (heights[0] + heights[1] + 3).round();
      var drawn = await tablePixels(e);
      var i = (y * 400 + 190) * 4;
      expect([drawn[i], drawn[i + 1], drawn[i + 2], drawn[i + 3]],
          isNot([255, 0, 0, 255]));
      // The stripe itself is drawn, in the column beside it.
      var j = (y * 400 + 390) * 4;
      expect([drawn[j], drawn[j + 1], drawn[j + 2], drawn[j + 3]],
          [255, 0, 0, 255]);
    });
  });

  group("the padding", () {
    test("holds the words off the rule above them", () async {
      // Words set to the top of their cells, where the padding above them is
      // the only thing between the writing and the rule. It was nothing at
      // all, at any setting.
      var tight = await _inkTop(_table(all: 2));
      var roomy = await _inkTop(_table(all: 30));
      expect(tight, greaterThanOrEqualTo(0),
          reason: "there is writing to find");
      expect(roomy, closeTo(tight + 28, 2),
          reason: "as much more as was asked");
    });

    test("and a side can be asked for on its own", () async {
      var even = await _inkTop(_table(all: 4));
      var below = await _inkTop(_table(all: 4, top: 40));
      expect(below, closeTo(even + 36, 2));
    });

    test("even where the words are centred in the cell", () async {
      // Centred, even padding moves nothing: the middle of a box inset by the
      // same amount above and below is the same middle. A side on its own
      // still moves them, by half of what it adds.
      var even = await _inkTop(_table(all: 4, down: VerticalAlignSpec.middle));
      var below = await _inkTop(
          _table(all: 4, top: 40, down: VerticalAlignSpec.middle));
      expect(below, closeTo(even + 18, 2));
    });

    test("a side that is not set takes the single figure", () {
      const e = TableElement(ElementBase(id: "t"), cellPadding: 7);
      expect(e.topPad, 7);
      expect(e.rightPad, 7);
      expect(e.bottomPad, 7);
      expect(e.leftPad, 7);
      expect(e.evenPadding, isTrue, reason: "one field, not four");
    });

    test("and goes on taking it when that figure changes", () {
      // The point of holding a side as nothing rather than as a copy: a table
      // set up with even padding stays even.
      const e = TableElement(ElementBase(id: "t"), cellPadding: 7);
      expect(e.copyWith(cellPadding: 20).topPad, 20);
    });

    test("until it is given one of its own, and forgotten when it is not", () {
      const e = TableElement(ElementBase(id: "t"), cellPadding: 7);
      var sided = e.copyWith(padTop: 30);
      expect(sided.topPad, 30);
      expect(sided.leftPad, 7);
      expect(sided.evenPadding, isFalse);
      expect(sided.copyWith(evenPadding: true).topPad, 7,
          reason: "switched off, the four are dropped rather than kept unseen");
    });

    test("and a saved file carries the sides only where they were asked for",
        () {
      const even = TableElement(ElementBase(id: "t"), cellPadding: 7);
      expect(even.props().containsKey("padTop"), isFalse);

      var sided = even.copyWith(padTop: 30, padLeft: 4).props();
      expect(sided.keys.where((k) => k.startsWith("pad")).toSet(),
          {"pad", "padTop", "padLeft"},
          reason: "the two nobody set still follow");
    });
  });

  group("the columns", () {
    test("start sized by what is in them", () {
      const e = TableElement(ElementBase(id: "t"));
      expect(e.evenColumns, isTrue,
          reason: "an empty list of widths is the table sizing itself");
    });
  });

  group("rows and columns in turn", () {
    test("a cascade: the first starts at once, the last ends at the end", () {
      expect(TableTurn.revealOf(0, 0, 4), 0);
      expect(TableTurn.revealOf(0.3, 0, 4), closeTo(0.75, 1e-9));
      expect(TableTurn.revealOf(0.3, 1, 4), closeTo(0.25, 1e-9));
      expect(TableTurn.revealOf(0.3, 3, 4), 0);
      expect(TableTurn.revealOf(1, 3, 4), 1);
      // One piece is the whole arrival.
      expect(TableTurn.revealOf(0.4, 0, 1), closeTo(0.4, 1e-9));
    });

    test("nothing written when together", () {
      expect(
          const TableElement(ElementBase(id: "t")).props().containsKey("turn"),
          isFalse);
    });

    for (var turn in [TableTurn.rows, TableTurn.columns]) {
      test("${turn.label}: the first in, the last not yet", () async {
        var e = TableElement(
          const ElementBase(id: "t", width: 200, height: 200),
          rows: const [
            ["A", "B", "C", "D"],
            ["1", "2", "3", "4"],
            ["5", "6", "7", "8"],
            ["9", "10", "11", "12"],
          ],
          cellFill: const Color(0xFFFFFFFF),
          zebra: false,
          grid: TableGrid.none,
          cornerRadius: 0,
          animation:
              const ElementAnimation(preset: ElementAnimationPreset.fadeIn),
          turn: turn,
        );
        var bytes = await _drawn((c) => paintTableInTurn(
            c,
            _box,
            e,
            const Keyframe(frame: 0, values: {KeyframeChannel.reveal: 0.3}),
            null));
        // Four rows or columns, 50 across: the first, the last.
        Offset at(int piece) => turn == TableTurn.rows
            ? Offset(100, piece * 50 + 25)
            : Offset(piece * 50 + 25, 100);
        expect(_alphaAt(bytes, at(0).dx, at(0).dy), greaterThan(0),
            reason: "the first is three quarters in");
        expect(_alphaAt(bytes, at(3).dx, at(3).dy), 0,
            reason: "the last has not started");
      });
    }
  });

  group("redact", () {
    test("a word rule cannot black out a cell", () {
      const style = TableCellStyle(redact: true);

      var rows = const [
        ["Name"],
        ["Satoshi"],
      ];
      var whole = TableElement(const ElementBase(id: "t"),
          rows: rows, rules: const [TableRule(rows: "2", look: style)]);
      expect(whole.lookAt(1, 0).style?.redact, isTrue);
      var word = TableElement(const ElementBase(id: "t"), rows: rows, rules: [
        const TableRule(match: "Satoshi", how: TableMatch.word, look: style),
      ]);
      expect(word.lookAt(1, 0).style?.redact, isFalse);
    });

    test("drawn as a solid bar the words' own width", () async {
      TableElement table(bool redact) => TableElement(
            const ElementBase(id: "t", width: 200, height: 200),
            rows: const [
              ["A B"],
            ],
            headerRow: false,
            zebra: false,
            grid: TableGrid.none,
            cellPadding: 10,
            cellSpec: const TextSpec(
                fontSize: 24,
                color: Color(0xFFFFFFFF),
                align: TextAlignSpec.left),
            rules: [
              TableRule(look: TableCellStyle(redact: redact)),
            ],
          );
      // The test font draws every letter as a solid box, a space as
      // nothing: the space between A and B is where a bar shows.
      var words = await _drawn((c) => paintTable(c, _box, table(false)));
      var bars = await _drawn((c) => paintTable(c, _box, table(true)));
      // The line the words are on, and along it: the end of A, the start
      // of B, the end of B.
      var y = [
        for (var y = 0; y < 200; y++)
          if (_alphaAt(words, 30, y.toDouble()) == 255) y
      ];
      expect(y, isNotEmpty);
      var line = (y.first + y.last) / 2;
      var inked = [
        for (var x = 0; x < 200; x++)
          if (_alphaAt(words, x.toDouble(), line) == 255) x
      ];
      var gapAt = [
        for (var x = inked.first; x < inked.last; x++)
          if (!inked.contains(x)) x
      ];
      expect(gapAt, isNotEmpty, reason: "a space between the two words");
      var gap = (gapAt.first + gapAt.last) / 2;
      expect(_alphaAt(bars, gap, line), 255, reason: "the bar runs over it");
      // As long as the words, not the cell.
      expect(_alphaAt(bars, inked.last + 6.0, line), 0);
    });
  });

  test("a table's words all made smaller to fit, never cut or broken", () {
    var rows = _tsv("Rank\tPlayer\tGoals\n1\tHaaland\t27\n2\tSalah\t24\n"
        "3\tIsak\t21\n4\tPalmer\t19");
    var roomy = TableElement(
        const ElementBase(id: "t", width: 900, height: 600),
        rows: rows);
    expect(tableTextFit(roomy, const Rect.fromLTWH(0, 0, 900, 600)), 1);
    var cramped = TableElement(
        const ElementBase(id: "u", width: 200, height: 80),
        rows: rows);
    var k = tableTextFit(cramped, const Rect.fromLTWH(0, 0, 200, 80));
    expect(k, lessThan(1), reason: "five rows in 80: smaller words");
    expect(k, greaterThanOrEqualTo(0.25));
    var rec = ui.PictureRecorder();
    paintTable(ui.Canvas(rec), const Rect.fromLTWH(0, 0, 200, 80), cramped);
    rec.endRecording().dispose();
  });

  test("a table's padding shrinks with its words when they must fit", () {
    var rows = _tsv("Pos\tClub\tP\tW\tD\tL\n1\tArsenal\t20\t14\t4\t2\n"
        "2\tLiverpool\t20\t13\t5\t2");
    var t = TableElement(const ElementBase(id: "t", width: 260, height: 90),
        rows: rows, cellPadding: 16);
    var k = tableTextFit(t, const Rect.fromLTWH(0, 0, 260, 90));
    // Padding of 16 a side in columns as narrow as "L": counted, so not the
    // floor of a quarter.
    expect(k, greaterThan(0.3));
    expect(k, lessThan(1));
  });

  test("a plain table's numbers on the right; the lit row has figures", () {
    var t = TableElement(const ElementBase(id: "t"),
        rows: _tsv("Measure\t2024\t2025\nIncome\t\t\nMatchday\t98\t110"));
    var plain = tableKinds.firstWhere((k) => k.id == "plain");
    var lit = presetTable(
        plain.presets.firstWhere((p) => p.name == "One row lit"), t);
    var right = [
      for (var r in lit.rules)
        if (r.look.align == TextAlignSpec.right) r.column
    ];
    expect(right, ["2024", "2025"]);
    expect([for (var r in lit.rules) ...r.keys], ["Matchday"],
        reason: "not the heading Income");
  });
}

/// _tsv is rows typed as tab-separated lines.
List<List<String>> _tsv(String tsv) =>
    [for (var l in tsv.trim().split("\n")) l.split("\t")];
