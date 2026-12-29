import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/render/element_effects.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';

// canvas_table_hostile_test.dart draws tables a sheet or a received canvas
// may hold but no one designs for: a cell of two million characters,
// numbers past what a double holds, nested JSON where a number should be,
// ten thousand rules, every way of drawing a cell on values it cannot read,
// cards and each turn at ten thousand rows. Each must draw without
// throwing, inside a budget: a table is painted every frame, so a slow one
// stalls the app. Ten thousand rows drawn plain are held to a tighter
// budget in canvas_table_cost_test, and the panel of a table too big to
// draw whole is here.

/// _budget is how long one draw may take: the fastest of three, the second
/// and third tried only when the first is over, as the suite runs on a
/// loaded machine.
const _budget = Duration(milliseconds: 250);

const _rect = Rect.fromLTWH(0, 0, 400, 260);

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
  }, timeout: const Timeout(Duration(seconds: 20)));
}

void main() {
  // Past maxDrawnCells, rows are left undrawn (canvas_table_cells_test):
  // the panel says so, or the empty foot of the table looks like a fault.
  testWidgets("a table too big to draw whole says in its panel how much is",
      semanticsEnabled: false, (tester) async {
    var controller = CanvasController(
        const CanvasDocument().addElement(_rows(1000, cols: 8)));
    addTearDown(controller.dispose);
    controller.selectOnly("t");
    await pumpCanvasApp(tester, settingsSidebar(controller),
        size: const Size(1400, 900));
    var note = find.byKey(const ValueKey("tableRowsDrawn"));
    expect(note, findsOneWidget);
    expect(
        find.descendant(
            of: note, matching: find.textContaining("625 of 1001 rows")),
        findsOneWidget);
  });

  _case(
      "a cell of two million characters",
      () => _rows(3).copyWith(rows: [
            ["Name", "Note"],
            ["Long", "x" * 2000000],
          ]));
  for (var kind in TableCellKind.values) {
    _case(
        "values no one designs for, as ${kind.label.toLowerCase()}",
        () => TableElement(const ElementBase(id: "t", width: 400, height: 260),
                rows: [
                  ["Name", "Value"],
                  for (var v in _hostile) ["Row", v],
                ],
                columnKinds: {
                  if (kind != TableCellKind.words) 1: kind
                }));
  }
  _case(
      "10,000 rules",
      () => _rows(20).copyWith(rules: [
            for (var i = 0; i < 10000; i++)
              TableRule(
                  column: "${i % 8 + 1}",
                  match: "$i",
                  look: const TableCellStyle(background: Color(0xFF2E7D32))),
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
