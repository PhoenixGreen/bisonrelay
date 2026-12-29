import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/table_presets.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/element_effects.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';

import 'support/kept_pictures.dart';
import 'support/table_samples.dart';

// canvas_table_pictures_test.dart keeps what a table draws, to the byte:
// every design in the gallery on a league in one data style, every way a
// cell can be drawn, cards, each grid, each turn half arrived, and the
// table with every part used (support/table_samples.dart). It is the proof
// that a change meant only to move or tidy the table painter draws exactly
// what it did before.
//
// To use it, set TABLE_PICTURES to a folder and run this file on the code
// as it is: each picture (<name>.rgba and .png) is written there. Run it
// again to see that every one is stable from run to run. Then make the
// change and run it after each step: a picture that differs fails, saying
// how many pixels changed and where, and leaves the new one beside the
// kept one as <name>.new.png. Without TABLE_PICTURES nothing is drawn.

/// _league is a league with a column for each thing a design looks for:
/// results, yes and no, steps of 0 to 4, changes, lists and points.
const _league = TableElement(ElementBase(id: "t", width: 480, height: 240),
    rows: [
      ["Club", "Form", "Live", "Cover", "Moved", "Trend", "Pts"],
      ["Arsenal", "W W D", "yes", "4", "+2", "3, 5, 8", "46"],
      ["Chelsea", "L W W", "no", "2", "-1", "4, 4, 6", "40"],
      ["Spurs", "D L L", "yes", "0", "0", "6, 5, 3", "29"],
      ["Villa", "W D W", "no", "3", "+1", "2, 6, 7", "31"],
    ],
    cellSpec: TextSpec(fontSize: 14, weight: 400, align: TextAlignSpec.left),
    headerSpec: TextSpec(fontSize: 14, weight: 700, align: TextAlignSpec.left));

/// _style is the one data style the designs are drawn in.
const _style = "Broadcast";

/// _values is one column holding a value for every way of drawing a cell,
/// and values none of them reads, so each kind is drawn over all of them.
const _values = [
  "Value",
  "3, 5, 8",
  "yes",
  "no",
  "2",
  "+3",
  "−1",
  "45%",
  "Same",
  "Same",
  "",
];

/// presetNames are every design in the gallery, each by a name of its own:
/// the kind's id and the design's place in it.
List<(String, TablePreset)> presetNames() => [
      for (var k in tableKinds)
        for (var (i, p) in k.presets.indexed) ("${k.id}-$i", p)
    ];

/// _kindTable is [_values] beside their row names, the column drawn as
/// [kind].
TableElement _kindTable(String kind) =>
    TableElement(const ElementBase(id: "t", width: 240, height: 360),
        rows: [
          for (var (i, v) in _values.indexed) [i == 0 ? "Row" : "Row $i", v]
        ],
        columnKinds: {if (kind.isNotEmpty) 1: kind},
        grid: TableGrid.all);

const _size = Size(480, 240);

/// _half is the pose of an arrival half way in.
const _half = Keyframe(frame: 0, values: {KeyframeChannel.reveal: 0.5});

Future<void> _keep(String name, void Function(ui.Canvas, Rect) paint,
    {Size size = _size}) async {
  var rec = ui.PictureRecorder();
  paint(ui.Canvas(rec), Offset.zero & size);
  var picture = rec.endRecording();
  var image = await picture.toImage(size.width.round(), size.height.round());
  picture.dispose();
  var (raw, png) = await imageBytes(image);
  keepOrCompare("TABLE_PICTURES", name,
      raw: raw, png: png, width: size.width.round());
}

Future<void> _keepTable(String name, TableElement e, {Size size = _size}) =>
    _keep(name, (c, r) => paintTable(c, r, e), size: size);

void main() {
  test("every design and every way of drawing a cell has a name of its own",
      () {
    var names = [for (var (n, _) in presetNames()) n];
    expect(names.toSet(), hasLength(names.length));
    expect(names,
        hasLength(tableKinds.fold<int>(0, (n, k) => n + k.presets.length)));
    var kinds = [for (var (k, _) in tableCellKinds) k];
    expect(kinds.toSet(), hasLength(kinds.length));
    expect(dataStyleNamed(_style), isNotNull);
  });
  // Only registered when keeping, so an ordinary run does not list a
  // hundred skipped tests beside the few skipped for a reason.
  if ((Platform.environment["TABLE_PICTURES"] ?? "").isEmpty) return;
  var styled = tableInStyle(_league, dataStyleNamed(_style)!);
  for (var (name, p) in presetNames()) {
    test("design $name",
        () => _keepTable("design-$name", presetTable(p, styled)));
  }
  for (var (kind, _) in tableCellKinds) {
    var name = kind.isEmpty ? "words" : kind;
    test(
        "cells as $name",
        () => _keepTable("kind-$name", _kindTable(kind),
            size: const Size(240, 360)));
  }
  test(
      "cards",
      () => _keepTable(
          "cards",
          styled.copyWith(
              cards: true, picked: 2, ribbon: "Most popular", zebra: true)));
  for (var g in TableGrid.values) {
    test("grid ${g.name}",
        () => _keepTable("grid-${g.name}", _league.copyWith(grid: g)));
  }
  for (var turn in TableTurn.values) {
    var e = styled.copyWith(
        turn: turn,
        animation:
            const ElementAnimation(preset: ElementAnimationPreset.fadeUp));
    // As the scene draws it: in turn, or whole where it comes together.
    test(
        "half arrived, ${turn.name}",
        () => _keep(
            "turn-${turn.name}",
            (c, r) => turn == TableTurn.together
                ? paintArriving(
                    c, r, e.animation, _half, () => paintTable(c, r, e))
                : paintTableInTurn(c, r, e, _half, null)));
  }
  test(
      "every part used",
      () => _keepTable(
          "full",
          fullTable(const TableElement(
              ElementBase(id: "t", width: 480, height: 240)))));
}
