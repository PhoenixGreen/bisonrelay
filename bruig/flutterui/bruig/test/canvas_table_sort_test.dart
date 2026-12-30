import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/element_preset.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/saved_preset.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';

// canvas_table_sort_test.dart is about a league table coming out in the right
// order, which is the case that needs every part of a view's sort: a column
// to order by, more columns to break the ties, and a first column of
// positions that must not travel with the rows it numbers. And about the
// tables saved with an order of their own, which open in the same order
// with it on their view of a sheet, and are placed from a preset so too.

/// _league is Pos, Team, Played, GD, For, Points.
const _league = [
  ["", "Team", "P", "GD", "F", "Pts"],
  ["1", "Arsenal", "2", "4", "4", "6"],
  ["2", "Hull City", "2", "4", "3", "6"],
  ["3", "Liverpool", "3", "2", "6", "5"],
  ["4", "Man City", "2", "4", "6", "6"],
  ["5", "Chelsea", "2", "4", "7", "6"],
];

/// _shown is the rows a table viewing [_league] through [link] shows.
List<List<String>> _shown(SheetLink link) {
  var doc = dataRefreshed(CanvasDocument(
    sheets: const [DataSheet(id: "s", name: "League", cells: _league)],
    elements: [TableElement(const ElementBase(id: "t"), sheet: link)],
  ));
  return (doc.elementById("t") as TableElement).rows;
}

const _points = SheetLink("s", CellRange(0, 0, 5, 5), sortBy: 5);
const _goalDifference = (column: 3, descending: true);
const _scored = (column: 4, descending: true);

List<String> _teams(List<List<String>> rows) =>
    [for (var r in rows.skip(1)) r[1]];

// The four shapes of table saved with an order of their own, with made-up
// clubs: six columns (one of them linked to a sheet) sorted by points, goal
// difference and a column past the table's last; twelve sorted by points,
// goal difference and goals for.

const _shortRows = [
  ["", "", "Team", "PLD", "GD", "PTS"],
  ["1", "img:badge-a", "Rovers", "5", "2", "9"],
  ["2", "img:badge-b", "United", "5", "6", "12"],
  ["3", "img:badge-c", "Athletic", "5", "-1", "9"],
  ["4", "img:badge-d", "Wanderers", "5", "2", "9"],
  ["5", "img:badge-e", "City", "5", "-4", "3"],
  ["6", "img:badge-f", "Albion", "5", "8", "15"],
];
const _shortSort = {
  "levels": [
    {"c": 5, "d": true},
    {"c": 4, "d": true},
    {"c": 7, "d": true},
  ]
};

/// _shortOrder is the order the table's own sort put [_shortRows] in.
const _shortOrder = [
  ["", "", "Team", "PLD", "GD", "PTS"],
  ["1", "img:badge-f", "Albion", "5", "8", "15"],
  ["2", "img:badge-b", "United", "5", "6", "12"],
  ["3", "img:badge-a", "Rovers", "5", "2", "9"],
  ["4", "img:badge-d", "Wanderers", "5", "2", "9"],
  ["5", "img:badge-c", "Athletic", "5", "-1", "9"],
  ["6", "img:badge-e", "City", "5", "-4", "3"],
];

const _longHead = [
  "", "", "Team", "Played", "Won", "Drawn", "Lost", "For", "Against", "GD", //
  "Points", "Form"
];
const _longRows = [
  _longHead,
  [
    "1",
    "img:badge-a",
    "Rovers",
    "3",
    "1",
    "2",
    "0",
    "5",
    "3",
    "2",
    "5",
    "W D D"
  ],
  [
    "2",
    "img:badge-b",
    "United",
    "3",
    "3",
    "0",
    "0",
    "7",
    "2",
    "5",
    "9",
    "W W W"
  ],
  [
    "3",
    "img:badge-c",
    "Athletic",
    "3",
    "1",
    "2",
    "0",
    "6",
    "4",
    "2",
    "5",
    "D W D"
  ],
  [
    "4",
    "img:badge-d",
    "Wanderers",
    "3",
    "0",
    "1",
    "2",
    "0",
    "5",
    "-5",
    "1",
    "L L D"
  ],
  ["5", "img:badge-e", "City", "3", "3", "0", "0", "6", "1", "5", "9", "W W W"],
  [
    "6",
    "img:badge-f",
    "Albion",
    "3",
    "1",
    "2",
    "0",
    "6",
    "4",
    "2",
    "5",
    "D D W"
  ],
  [
    "6",
    "img:badge-g",
    "Town",
    "3",
    "0",
    "1",
    "2",
    "0",
    "5",
    "-5",
    "1",
    "L D L"
  ],
  [
    "8",
    "img:badge-h",
    "Borough",
    "3",
    "1",
    "0",
    "2",
    "4",
    "8",
    "-4",
    "3",
    "L W L"
  ],
];
const _longSort = {
  "levels": [
    {"c": 10, "d": true},
    {"c": 9, "d": true},
    {"c": 7, "d": true},
  ]
};

/// _longOrder is the order the table's own sort put [_longRows] in: its
/// places, tied ones too, kept where they were.
const _longOrder = [
  _longHead,
  [
    "1",
    "img:badge-b",
    "United",
    "3",
    "3",
    "0",
    "0",
    "7",
    "2",
    "5",
    "9",
    "W W W"
  ],
  ["2", "img:badge-e", "City", "3", "3", "0", "0", "6", "1", "5", "9", "W W W"],
  [
    "3",
    "img:badge-c",
    "Athletic",
    "3",
    "1",
    "2",
    "0",
    "6",
    "4",
    "2",
    "5",
    "D W D"
  ],
  [
    "4",
    "img:badge-f",
    "Albion",
    "3",
    "1",
    "2",
    "0",
    "6",
    "4",
    "2",
    "5",
    "D D W"
  ],
  [
    "5",
    "img:badge-a",
    "Rovers",
    "3",
    "1",
    "2",
    "0",
    "5",
    "3",
    "2",
    "5",
    "W D D"
  ],
  [
    "6",
    "img:badge-h",
    "Borough",
    "3",
    "1",
    "0",
    "2",
    "4",
    "8",
    "-4",
    "3",
    "L W L"
  ],
  [
    "6",
    "img:badge-d",
    "Wanderers",
    "3",
    "0",
    "1",
    "2",
    "0",
    "5",
    "-5",
    "1",
    "L L D"
  ],
  [
    "8",
    "img:badge-g",
    "Town",
    "3",
    "0",
    "1",
    "2",
    "0",
    "5",
    "-5",
    "1",
    "L D L"
  ],
];

Map<String, dynamic> _savedTable(List<List<String>> rows, Object sort,
        {Map<String, dynamic>? sheet}) =>
    {
      "kind": "table",
      "id": "t",
      "rows": rows,
      "headerRow": true,
      "sort": sort,
      if (sheet != null) "sheet": sheet,
    };

/// _opened is the table of saved canvas [json] as it opens, read back
/// from the opened canvas saved again.
TableElement _opened(Map<String, dynamic> json) {
  var doc = CanvasDocument.fromJson(jsonDecode(jsonEncode(json)));
  var t = doc.everyElement().firstWhere((e) => e.id == "t") as TableElement;
  expect(t.toJson().containsKey("sort"), isFalse,
      reason: "the table's own order is not written back");
  var again = CanvasDocument.fromJson(doc.toJson())
      .everyElement()
      .firstWhere((e) => e.id == "t");
  expect((again as TableElement).rows, t.rows,
      reason: "saved again, it opens the same");
  return t;
}

void main() {
  group("a view sorted by up to three columns", () {
    test("ties fall through to the next column, and then the one after", () {
      // Four teams on six points, all on a goal difference of four, so the
      // whole order is decided by goals scored -- which is exactly the case a
      // single sort column gets wrong and leaves in typing order.
      expect(
          _teams(_shown(_points.copyWith(thenBy: [_goalDifference, _scored]))),
          [
            "Chelsea", // 6 pts, GD 4, 7 for
            "Man City", // 6, 4, 6
            "Arsenal", // 6, 4, 4
            "Hull City", // 6, 4, 3
            "Liverpool", // 5
          ]);
    });

    test("a level that decides nothing leaves the one before it alone", () {
      // Played is 2 for every team on six points, so it can decide nothing.
      expect(
          _teams(_shown(_points.copyWith(thenBy: [
            _goalDifference,
            (column: 2, descending: true),
          ]))),
          _teams(_shown(_points.copyWith(thenBy: [_goalDifference]))));
    });

    test("the position column stays reading 1, 2, 3, or moves when let", () {
      var levels = _points.copyWith(thenBy: [_goalDifference, _scored]);
      var kept = _shown(levels.copyWith(numbering: true));
      expect([for (var r in kept.skip(1)) r[0]], ["1", "2", "3", "4", "5"]);
      expect(kept[1][1], "Chelsea",
          reason: "the row moved even though its number did not");
      // Chelsea was fifth and keeps its 5 -- which is what somebody sorting
      // a table whose first column is data rather than a position wants.
      expect(_shown(levels)[1][0], "5");
    });

    test("its levels are saved after the first, at most two, read back", () {
      var link = _points.copyWith(
          descending: false,
          thenBy: [_goalDifference, (column: 4, descending: false)]);
      var json = link.toJson();
      expect(json["sortBy"], 5);
      expect(json["ascending"], isTrue);
      expect(json["thenBy"], [
        {"c": 3},
        {"c": 4, "ascending": true},
      ]);
      expect(SheetLink.fromJson(jsonDecode(jsonEncode(json))), link);
      // A received file: too many levels, and levels naming no column.
      var read = SheetLink.fromJson({
        ...json,
        "thenBy": [
          {"c": 1e999},
          {"c": 2},
          {"c": 3},
          {"c": 4},
        ],
      })!;
      expect(read.thenBy, [(column: 2, descending: true)]);
      expect(_points.copyWith(sortBy: null, thenBy: [_scored]).toJson(),
          isNot(contains("thenBy")),
          reason: "nothing to break the ties of");
    });

    test("a column taken out of its range takes its level with it", () {
      var link = _points.copyWith(thenBy: [_goalDifference, _scored]);
      // The goal difference column taken out: the columns after move left.
      var moved = link.mapColumns(const CellRange(0, 0, 5, 4),
          (c) => c == 3 ? null : (c > 3 ? c - 1 : c));
      expect(moved.sortBy, 4);
      expect(moved.thenBy, [(column: 3, descending: true)]);
    });
  });

  group("a table's own order moves onto its view as the file opens", () {
    test("six columns, linked to a sheet, in a scene", () {
      var t = _opened({
        "scenes": [
          {
            "id": "a",
            "elements": [
              _savedTable(_shortRows, _shortSort,
                  sheet: {"id": "league", "range": "A1:F7"}),
            ],
          },
        ],
        "sheets": [
          {"id": "league", "name": "League", "cells": _shortRows},
        ],
      });
      expect(t.rows, _shortOrder);
      // The column past the table's last sorted nothing, and is left out.
      expect((t.sheet!.sortBy, t.sheet!.descending), (5, true));
      expect(t.sheet!.thenBy, [(column: 4, descending: true)]);
      expect(t.sheet!.numbering, isTrue);
    });

    test("six columns, unlinked, given a sheet", () {
      var t = _opened({
        "elements": [_savedTable(_shortRows, _shortSort)],
      });
      expect(t.rows, _shortOrder);
      expect(t.sheet!.thenBy, [(column: 4, descending: true)]);
    });

    test("twelve columns, unlinked, given a sheet", () {
      var t = _opened({
        "elements": [_savedTable(_longRows, _longSort)],
      });
      expect(t.rows, _longOrder);
      expect(t.sheet!.sortBy, 10);
      expect(t.sheet!.thenBy,
          [(column: 9, descending: true), (column: 7, descending: true)]);
      expect(t.sheet!.numbering, isTrue);
    });

    test("twelve columns, unlinked, in a later scene", () {
      var t = _opened({
        "scenes": [
          {"id": "a", "elements": []},
          {"id": "b", "elements": []},
          {
            "id": "c",
            "elements": [_savedTable(_longRows, _longSort)],
          },
        ],
      });
      expect(t.rows, _longOrder);
    });

    test("a view that sorts already keeps its own order", () {
      var t = _opened({
        "elements": [
          _savedTable(_shortRows, _shortSort,
              sheet: {"id": "league", "range": "A1:F7", "sortBy": 3}),
        ],
        "sheets": [
          {"id": "league", "name": "League", "cells": _shortRows},
        ],
      });
      expect(t.sheet!.sortBy, 3);
      expect(t.sheet!.thenBy, isEmpty);
    });

    test("levels not set are left out; the first column can move", () {
      var t = _opened({
        "elements": [
          _savedTable(_shortRows, {
            "levels": [
              {"c": -1, "d": true},
              {"c": 4, "d": false},
            ],
            "pin": false,
          }),
        ],
      });
      expect((t.sheet!.sortBy, t.sheet!.descending, t.sheet!.numbering),
          (4, false, false));
      expect(t.cell(1, 2), "City", reason: "the lowest goal difference");
    });
  });

  group("a table placed from a preset keeps the order it kept of its own", () {
    /// placed is the one table on a canvas after [place] puts a preset's
    /// on it, as the presets panel does.
    TableElement placed(void Function(CanvasController c) place) {
      TestWidgetsFlutterBinding.ensureInitialized();
      var controller = CanvasController(const CanvasDocument());
      addTearDown(controller.dispose);
      place(controller);
      return controller.document
          .everyElement()
          .whereType<TableElement>()
          .single;
    }

    test("an element preset, unlinked", () {
      var t = placed((c) => c.addElement(ElementPreset(
              id: "league",
              name: "League",
              kind: ElementKind.table,
              element: _savedTable(_longRows, _longSort))
          .build()));
      expect(t.rows, _longOrder);
      expect(t.sheet!.sortBy, 10);
      expect(t.sheet!.thenBy,
          [(column: 9, descending: true), (column: 7, descending: true)]);
      expect(t.sheet!.numbering, isTrue);
      expect(t.toJson().containsKey("sort"), isFalse);
    });

    test("a scene preset, linked to a sheet it does not bring", () {
      var t = placed((c) => c.addScenes(SavedPreset(
            id: "scene",
            name: "Scene",
            kind: SavedPresetKind.scene,
            made: DateTime(2000),
            data: {
              "id": "a",
              "elements": [
                _savedTable(_shortRows, _shortSort,
                    sheet: {"id": "league", "range": "A1:F7"}),
              ],
            },
          ).buildScenes()));
      expect(t.rows, _shortOrder);
      expect((t.sheet!.sortBy, t.sheet!.descending), (5, true));
      expect(t.sheet!.thenBy, [(column: 4, descending: true)]);
      expect(t.sheet!.numbering, isTrue);
    });

    test("a view's own order, saved with it, stays on it", () {
      var t = placed((c) => c.addElement(ElementPreset(
              id: "league",
              name: "League",
              kind: ElementKind.table,
              element: {
                ..._savedTable(_shortRows, const {}),
                "sort": null,
                "sheet": {
                  "id": "league",
                  "range": "A1:F7",
                  "sortBy": 4,
                  "ascending": true,
                },
              }).build()));
      expect((t.sheet!.sortBy, t.sheet!.descending), (4, false));
      expect(t.cell(1, 2), "City", reason: "the lowest goal difference");
    });
  });
}
