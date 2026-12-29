import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart'
    show keptMadeForTest;
import 'package:bruig/plugin_system/canvas/render/paint_util.dart'
    show layoutsMade;
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';

// canvas_table_cost_test.dart holds a table's frames after the first to
// drawing alone: its layout, which rules reach which cells, its merged
// runs, heat ranges and cards are kept with it, and its cells' paragraphs
// stay in the text layout cache. Counted where the code lets a test see
// the work (paragraphs laid out, answers worked out); timed, the fastest
// of three, where it does not, each budget three times what a frame takes
// now and far below what it took when all of it was worked out again.

/// _rows is a header of [cols] columns over [n] rows of numbers, in a box
/// [height] tall.
TableElement _rows(int n, int cols, {double height = 1600}) =>
    TableElement(ElementBase(id: "t", width: 900, height: height), rows: [
      [for (var c = 0; c < cols; c++) "Head $c"],
      for (var r = 0; r < n; r++)
        [for (var c = 0; c < cols; c++) "${r * 7 + c} v"],
    ]);

const _half = Keyframe(frame: 0, values: {KeyframeChannel.reveal: 0.5});

/// _draw draws [e] once in a box its own size, as the scene does: in turn
/// where it arrives so.
void _draw(TableElement e) {
  var rec = ui.PictureRecorder();
  var box = Rect.fromLTWH(0, 0, e.width, e.height);
  if (e.turn == TableTurn.together) {
    paintTable(ui.Canvas(rec), box, e);
  } else {
    paintTableInTurn(ui.Canvas(rec), box, e, _half, null);
  }
  rec.endRecording().dispose();
}

/// _again is the fastest of three draws of [e] after its first.
Duration _again(TableElement e) {
  _draw(e);
  Duration once() {
    var clock = Stopwatch()..start();
    _draw(e);
    return clock.elapsed;
  }

  return [once(), once(), once()].reduce((a, b) => a < b ? a : b);
}

void main() {
  // Each a table read in order every frame: past the cache's 512
  // paragraphs, every cell missed every frame (549 and 1,809 a frame).
  test("a table drawn again lays out no paragraph and works nothing out", () {
    var tables = {
      "60 rows of 9": _rows(60, 9),
      "200 rows of 9": _rows(200, 9, height: 4000),
      "cards": _rows(200, 6, height: 3000)
          .copyWith(cards: true, picked: 2, ribbon: "Most"),
      "drawn kinds and headings": _rows(200, 9).copyWith(columnKinds: {
        1: TableCellKind.heat,
        2: TableCellKind.merge,
        3: TableCellKind.spark
      }, groupRows: true),
      "rules": _rows(60, 9).copyWith(rules: [
        for (var i = 0; i < 100; i++)
          TableRule(
              column: "Head ${i % 9}",
              match: "$i v",
              look: const TableCellStyle(background: Color(0xFF2E7D32))),
      ]),
      for (var turn in [TableTurn.rows, TableTurn.columns])
        "arriving by ${turn.name}": _rows(60, 9).copyWith(
            turn: turn,
            animation:
                const ElementAnimation(preset: ElementAnimationPreset.fadeIn)),
    };
    var again = <String>[];
    for (var MapEntry(key: name, value: e) in tables.entries) {
      _draw(e);
      var laid = layoutsMade, made = keptMadeForTest;
      _draw(e);
      if (layoutsMade != laid || keptMadeForTest != made) again.add(name);
    }
    expect(again, isEmpty);
  });

  // Each was worked out again every frame, every cell asked of every rule
  // or written, however thin its row: 1.9 s, 150 ms and 620 ms a frame.
  for (var (name, e, budget) in [
    ("10,000 rows", _rows(10000, 8, height: 260), 50),
    (
      "1,000 rules",
      _rows(60, 9).copyWith(rules: [
        for (var i = 0; i < 1000; i++)
          TableRule(
              column: "Head ${i % 9}",
              match: "$i v",
              look: const TableCellStyle(background: Color(0xFF2E7D32))),
      ]),
      30
    ),
    (
      "2,000 rows of drawn kinds and headings",
      _rows(2000, 9).copyWith(columnKinds: {
        1: TableCellKind.heat,
        2: TableCellKind.merge,
        3: TableCellKind.spark
      }, groupRows: true),
      60
    ),
  ]) {
    test("$name drawn again in ${budget}ms", () {
      expect(_again(e), lessThan(Duration(milliseconds: budget)));
    });
  }
}
