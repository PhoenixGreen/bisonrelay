import 'package:flutter/painting.dart';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';

// table_samples.dart is a table as it is after use: every setting a table
// saves away from what a new one has, every list filled, so a sweep over
// the samples, a panel, a kept picture and a round trip meet all of it.

/// _rows are a league with a heading across, a column for every way a
/// cell can be drawn and a column of pictures, one of them not there.
const _rows = [
  ["Club", "Group", "Form", "TV", "Cover", "Moved", "Pts", "Badge"],
  ["EUROPE", "", "", "", "", "", "", ""],
  ["Arsenal", "A", "3, 4, 7", "yes", "4", "+2", "46", "img:badge-arsenal"],
  ["Chelsea", "A", "2, 5, 1", "no", "1", "-1", "40", ""],
  ["Spurs", "B", "6, 5, 3", "yes", "2", "0", "29", "img:badge-spurs"],
  ["Villa", "B", "1, 2, 3", "x", "3", "+5", "31", "Villa"],
];

/// _rules are every way a rule reaches (a column by heading, by number and
/// by range; rows one, a block, after and before; each way of matching
/// words; rows followed by what they say; a number condition) and,
/// between them, every field of a cell's look away from its default. One
/// is switched off.
const _rules = [
  TableRule(
      column: "Pts",
      rows: ">1",
      name: "Points",
      look: TableCellStyle(
          background: Color(0xFF203A60),
          textColor: Color(0xFFFFD54F),
          fontScale: 1.2,
          weight: 800,
          letterSpacing: 0.5,
          letterWidth: 14,
          align: TextAlignSpec.right,
          verticalAlign: VerticalAlignSpec.bottom,
          borderColor: Color(0xFF90CAF9),
          borderWidth: 2,
          sides: [true, false, true, false],
          radius: 3,
          inset: 2,
          hug: false,
          textPad: 4,
          minWidth: 20,
          minHeight: 18,
          nudgeX: 1,
          nudgeY: -1)),
  TableRule(
      match: "Chelsea",
      how: TableMatch.word,
      look: TableCellStyle(background: Color(0xFF1565C0), radius: 6)),
  TableRule(
      column: "TV",
      rows: "2:6",
      match: "es",
      how: TableMatch.anywhere,
      look: TableCellStyle(borderColor: Color(0xFFEF5350), borderWidth: 1)),
  TableRule(
      column: "2",
      match: "A",
      look: TableCellStyle(background: Color(0x5543A047))),
  TableRule(
      keys: ["Arsenal", "Villa"],
      keyColumn: "Club",
      name: "Followed",
      look: TableCellStyle(background: Color(0x33F2B33D), hug: false)),
  TableRule(
      column: "Pts",
      rows: "<6",
      when: TableWhen("Pts", CompareOp.atLeast, 40),
      look: TableCellStyle(weight: 900)),
  TableRule(
      column: "Cover",
      rows: "5",
      look: TableCellStyle(redact: true, textColor: Color(0xFFB0BEC5))),
  TableRule(
      column: "3:4",
      rows: "3",
      off: true,
      name: "Switched off",
      when: TableWhen("Moved", CompareOp.under, 0),
      look: TableCellStyle(background: Color(0xFFE53935))),
  TableRule(
      rows: "1",
      name: "A rule under the header",
      fromDesign: true,
      look: TableCellStyle(
          borderColor: Color(0x55B0BEC5),
          borderWidth: 1,
          sides: [false, false, true, false])),
];

/// fullTable is [table] with every field a table saves away from what a
/// new one has: a league drawn as cards with every kind of drawn column,
/// rules of every kind (one a design's), a hidden heading, padding of its
/// own on each side, fades, a turn and an arrival.
///
/// Its header row stays on: it is written whether on or off, and the
/// hidden heading and the rules about row 1 mean something only with it.
/// Its sheet is left unset (the table in data_samples.dart views one with
/// every link field), and sheetLooks are made from the sheet, not saved.
TableElement fullTable(TableElement table) => table.copyWith(
      rows: _rows,
      headerColumn: true,
      showOutline: false,
      cellSpec: const TextSpec(
          fontSize: 13,
          weight: 500,
          align: TextAlignSpec.center,
          color: Color(0xFFE0E6EE)),
      headerSpec: const TextSpec(
          fontSize: 15,
          weight: 800,
          align: TextAlignSpec.left,
          textCase: TextCase.upper,
          color: Color(0xFFFFFFFF)),
      headerFill: const Color(0xFF0D47A1),
      cellFill: const Color(0xFF14181E),
      headerFade: const GradientSpec(to: Color(0xFF1976D2), angle: 90),
      cellFade: const GradientSpec(to: Color(0xFF263238), radial: true),
      zebra: false,
      zebraFill: const Color(0x14FFFFFF),
      grid: TableGrid.all,
      gridWidth: 2,
      gridColor: const Color(0x55B0BEC5),
      cellPadding: 7,
      padTop: 3,
      padRight: 9,
      padBottom: 4,
      padLeft: 11,
      cornerRadius: 12,
      pictureScale: 0.6,
      columnWidths: const [2, 1, 2, 1, 1, 1, 1, 1.5],
      headerHeightRatio: 1.4,
      rules: _rules,
      hiddenHeaders: const [7],
      animation: const ElementAnimation(
          preset: ElementAnimationPreset.fadeUp,
          exit: ElementAnimationPreset.slideLeft),
      turn: TableTurn.rows,
      dataStyle: "Broadcast",
      columnKinds: const {
        1: TableCellKind.merge,
        2: TableCellKind.spark,
        3: TableCellKind.ticks,
        4: TableCellKind.harvey,
        5: TableCellKind.change,
        6: TableCellKind.heat
      },
      groupRows: true,
      cards: true,
      picked: 3,
      ribbon: "Best value",
    );
