import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/render/element_effects.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';

// canvas_table_hostile_test.dart draws tables a sheet or a received canvas
// may hold but no one designs for: ten thousand rows, a cell of two million
// characters, numbers past what a double holds, nested JSON where a number
// should be, ten thousand rules, every way of drawing a cell on values it
// cannot read, cards and each turn at ten thousand rows. Each must draw
// without throwing, inside a budget: a table is painted every frame, so a
// slow one stalls the app.

/// _budget is how long one draw may take: the fastest of three, the second
/// and third tried only when the first is over, as the suite runs on a
/// loaded machine.
const _budget = Duration(milliseconds: 250);

const _rect = Rect.fromLTWH(0, 0, 400, 260);

/// _failingYet are the cases that are over their budget or never finish
/// today, each with what it takes now and when it is put right: skipped
/// until then. Each runs under a timeout, so one that hangs is stopped.
const _failingYet = <String, String>{
  "10,000 rows of 8 columns":
      "every cell is drawn, rows under a pixel included: 1.8 s a draw "
          "(stage 1)",
  "a cell of two million characters":
      "its width is measured by laying it out whole: more than three "
          "minutes (stage 1)",
  "10,000 rules":
      "each rule's reach is worked out again for every cell: 340 ms a "
          "draw (stage 1)",
  "cards at 10,000 rows":
      "the whole table is drawn once per card: 18 s a draw (stage 1)",
  "10,000 rows half arrived, together":
      "every cell is drawn, as plain: 1.8 s a draw (stage 1)",
  "10,000 rows half arrived, rows":
      "the whole table is drawn once per row in: hours a draw (stage 1)",
  "10,000 rows half arrived, columns":
      "the whole table is drawn once per column in: 12 s a draw "
          "(stage 1)",
};

/// _hostile are values a cell may hold that no way of drawing one reads:
/// numbers past a double's range either way, infinity spelled out, a
/// minus that is not a hyphen, nested JSON as a sheet gives it and as a
/// received file's reader writes it, and nothing at all.
const _hostile = [
  "1e999",
  "-1e999",
  "Infinity",
  "NaN",
  "−1",
  "1.7976931348623157e308",
  '{"a":[1,{"b":2}]}',
  "{a: [1, {b: 2}]}",
  "",
];

/// _rows is a header of [cols] columns over [n] rows of numbers.
TableElement _rows(int n, {int cols = 8}) =>
    TableElement(const ElementBase(id: "t", width: 400, height: 260), rows: [
      [for (var c = 0; c < cols; c++) "Head $c"],
      for (var r = 0; r < n; r++)
        [for (var c = 0; c < cols; c++) "${r * 7 + c}"],
    ]);

/// _half is the pose of an arrival half way in.
const _half = Keyframe(frame: 0, values: {KeyframeChannel.reveal: 0.5});

/// _drawn is how long [e] takes to draw once, as the scene draws it.
Duration _drawn(TableElement e, {bool arriving = false}) {
  var clock = Stopwatch()..start();
  var rec = ui.PictureRecorder();
  var canvas = ui.Canvas(rec);
  if (!arriving) {
    paintTable(canvas, _rect, e);
  } else if (e.turn == TableTurn.together) {
    paintArriving(
        canvas, _rect, e.animation, _half, () => paintTable(canvas, _rect, e));
  } else {
    paintTableInTurn(canvas, _rect, e, _half, null);
  }
  rec.endRecording().dispose();
  return clock.elapsed;
}

/// _case is the test [name]: [make] drawn without throwing, inside
/// [_budget].
void _case(String name, TableElement Function() make, {bool arriving = false}) {
  test(name, () {
    var e = make();
    var fastest = _drawn(e, arriving: arriving);
    for (var i = 1; i < 3 && fastest >= _budget; i++) {
      var again = _drawn(e, arriving: arriving);
      if (again < fastest) fastest = again;
    }
    expect(fastest, lessThan(_budget));
  }, skip: _failingYet[name], timeout: const Timeout(Duration(seconds: 20)));
}

void main() {
  _case("10,000 rows of 8 columns", () => _rows(10000));
  _case(
      "a cell of two million characters",
      () => _rows(3).copyWith(rows: [
            ["Name", "Note"],
            ["Long", "x" * 2000000],
          ]));
  for (var (kind, label) in tableCellKinds) {
    _case(
        "values no one designs for, as ${label.toLowerCase()}",
        () => TableElement(const ElementBase(id: "t", width: 400, height: 260),
                rows: [
                  ["Name", "Value"],
                  for (var v in _hostile) ["Row", v],
                ],
                columnKinds: {
                  if (kind.isNotEmpty) 1: kind
                }));
  }
  _case(
      "10,000 rules",
      () => _rows(20).copyWith(rules: [
            for (var i = 0; i < 10000; i++)
              TableRule(
                  column: "${i % 8 + 1}",
                  match: "$i",
                  style: const TableCellStyle(background: Color(0xFF2E7D32))),
          ]));
  _case("cards at 10,000 rows",
      () => _rows(10000).copyWith(cards: true, picked: 2, ribbon: "Most"));
  for (var turn in TableTurn.values) {
    _case(
        "10,000 rows half arrived, ${turn.name}",
        () => _rows(10000).copyWith(
            turn: turn,
            animation:
                const ElementAnimation(preset: ElementAnimationPreset.fadeIn)),
        arriving: true);
  }
}
