import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/element_reading.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';

import 'support/data_samples.dart';
import 'support/element_samples.dart';
import 'support/reading_sweeps.dart';
import 'support/table_samples.dart';

// canvas_element_reading_test.dart is every kind of element read back from
// a file: as it was written, and from a file written to break it.
//
// A canvas can come from anyone (ARCHITECTURE.md, "Saved form"): reading
// never refuses a document, so a mistyped field falls back rather than
// throwing, and what a received file asks for is bounded. One element that
// throws loses the whole canvas.

/// classFile is the file under model/ that declares [className].
final Map<String, String> classFile = () {
  var out = <String, String>{};
  for (var f in Directory("lib/plugin_system/canvas/model")
      .listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith(".dart")) continue;
    for (var m in RegExp(r"^class (\w+)", multiLine: true)
        .allMatches(f.readAsStringSync())) {
      out[m.group(1)!] = f.path;
    }
  }
  return out;
}();

Map<String, dynamic> written(CanvasElement e) =>
    jsonDecode(jsonEncode(e.toJson())) as Map<String, dynamic>;

/// unboundedYet are the kinds whose readers still keep what a received file
/// sends at a key their defaults never write, or a list of good entries at
/// any length, and what they keep: these are held only to the keys their
/// samples write and to lists of no good entry, until they are bounded.
const unboundedYet = {
  ElementKind.audio: "a sound's controls",
  ElementKind.video: "a video's controls",
  ElementKind.code: "a Code element's files",
  ElementKind.codeTask: "a Code task's checks",
};

/// hugeOnlyIn are the kinds whose own keys are tried huge only on the one
/// sample that sets them all: every other sample of the kind writes the
/// same keys at the top, and each try of a long list costs a second.
const hugeOnlyIn = {
  ElementKind.chart: "Chart, every part used",
  ElementKind.table: "Table, every part used",
};

/// sortsTriedAsFirstAdded are the kinds whose sorts write the keys the
/// kind does as first added, each sort differing only in which it is: a
/// received file's sizes are tried on the kind as first added and on its
/// full sample, not again on each sort.
const sortsTriedAsFirstAdded = {ElementKind.chart};

/// samplesFailingYet are samples a sweep still finds wrong, by the test's
/// name, each with what is wrong: skipped until it is put right.
const samplesFailingYet = <String, Map<String, String>>{
  "Background, a 3D stage with every setting": {
    "a received file cannot make it huge":
        "a track's keyframes are read at any number (ElementTrack.fromJson)",
    "a received list of a million good entries is cut":
        "a track's keyframes are read at any number (ElementTrack.fromJson)",
  },
};

/// _tableRowsKept is how many of a million rows like [entry] a table keeps:
/// as many as a sheet holds cells for, as it views one.
int _tableRowsKept(String key, Object? entry) =>
    key == "rows" && entry is List && entry.isNotEmpty
        ? DataSheet.maxCells ~/ entry.length
        : 300000;

void main() {
  // jsonDecode reads 1e999 as infinity, which no whole number is: a whole
  // document's numbers are made finite as it is decoded (finiteJson), but
  // an element preset's file or a script's element is read as it came.
  test("a table whose hidden heading is infinity still opens", () {
    var json = written(const TableElement(ElementBase(id: "t")));
    json["hiddenHeaders"] = [double.infinity];
    expect(elementFromJson(json), isA<TableElement>());
  });

  // A received table is held to what can be drawn: lengths to what a page
  // holds, its header's height above none, names as names, and a cell as
  // a sheet's cell is read, a list or object in one as empty.
  test(
      "a received table's lengths, names and cells are held to what can be "
      "drawn", () {
    var long = "x" * 100000;
    var big = <String, Object>{
      for (var k in ["ls", "lw", "bw", "r", "pad", "minw", "minh", "nx"])
        k: 1e9,
      "inset": -1e9,
      "ny": -1e9,
      "weight": 1e9,
    };
    var t = elementFromJson({
      "kind": "table",
      "id": "t",
      "rows": [
        [
          "a",
          {"b": 1},
          [2],
          3,
          true
        ]
      ],
      "pad": 1e9,
      "padTop": -5,
      "gridWidth": 1e9,
      "cr": 1e9,
      "headerRatio": -2,
      "cols": [-1, 1e9],
      "style": long,
      "ribbon": long,
      "picked": 1e12,
      "rules": [
        {
          for (var k in ["col", "rows", "match", "name", "keyCol"]) k: long,
          "keys": [long],
          "when": {"col": long, "op": ">=", "v": double.infinity},
          "style": big,
        }
      ],
    }) as TableElement;
    expect(t.rows.single, ["a", "", "", "3", "true"]);
    expect([t.cellPadding, t.gridWidth, t.cornerRadius],
        everyElement(maxDesignLength));
    expect(t.topPad, 0);
    expect(t.headerHeightRatio, greaterThan(0));
    expect(t.columnWidths, [0, maxDesignLength]);
    expect([t.dataStyle.length, t.ribbon.length], everyElement(maxLabelLength));
    expect(t.picked, isNull, reason: "past the last column there is none");
    var rule = t.rules.single;
    expect([
      for (var s in [rule.column, rule.rows, rule.match, rule.name]) s.length,
      rule.keyColumn.length,
      rule.keys.single.length,
      rule.when!.column.length,
    ], everyElement(maxLabelLength));
    expect(rule.when!.value, 0);
    var look = rule.look;
    expect([
      look.letterSpacing,
      look.letterWidth,
      look.borderWidth,
      look.radius,
      look.textPad,
      look.minWidth,
      look.minHeight,
      look.nudgeX,
    ], everyElement(maxDesignLength));
    expect([look.inset, look.nudgeY], everyElement(-maxDesignLength));
    expect(look.weight, 1000);
  });

  // A field a table, a rule or a look reads but never writes, or one its
  // full sample leaves at a new table's, goes untried by every sweep.
  test("the full table writes every key a table, its rules and looks read", () {
    Set<String> readBy(void Function(Map<String, dynamic> json) read) {
      var reads = _Reads();
      read(reads);
      return reads.read;
    }

    const base = ElementBase(id: "t");
    var plain = const TableElement(base).props();
    var full =
        jsonDecode(jsonEncode(fullTable(const TableElement(base)).props()))
            as Map<String, dynamic>;
    // Its view of a sheet is the data samples' (data_samples.dart).
    expect(readBy((j) => TableElement.fromJson(j, base)).difference({"sheet"}),
        everyElement(isIn(full.keys)));
    for (var k in plain.keys.where((k) => k != "headerRow")) {
      expect(jsonEncode(full[k]), isNot(jsonEncode(plain[k])), reason: k);
    }
    var rules = [for (var r in full["rules"] as List) r as Map];
    expect(readBy(TableRule.fromJson),
        everyElement(isIn({for (var r in rules) ...r.keys})));
    expect(readBy(TableCellStyle.fromJson),
        everyElement(isIn({for (var r in rules) ...(r["style"] as Map).keys})));
  });

  // No build put a stage or scenery on the page by itself, but a file may
  // still name one: it opens as a placeholder, as a kind from a newer build
  // does, keeping its place and name.
  test("a stage or scenery saved alone opens as a placeholder shape", () {
    for (var kind in ["stage", "parallax"]) {
      var read = elementFromJson({
        "kind": kind,
        "id": "old-$kind",
        "name": "Old $kind",
        "x": 10.0,
        "y": 20.0,
        "w": 300.0,
        "h": 200.0,
        "camera": {"yaw": 20.0, "x": 40.0},
        "layers": <Object>[],
      });
      expect(read, isA<ShapeElement>(), reason: kind);
      expect(read.kind, ElementKind.shape);
      expect(read.id, "old-$kind");
      expect(read.name, "Old $kind");
      expect(read.bounds, const Rect.fromLTWH(10, 20, 300, 200));
    }
  });

  var labels = {for (var k in ElementKind.values) k.label};
  var sorts = {
    for (var (name, e) in elementSamples())
      if (!labels.contains(name) && sortsTriedAsFirstAdded.contains(e.kind))
        name
  };
  for (var (name, element) in [
    ...elementSamples(),
    ...filledSamples(),
    ...dataSamples()
  ]) {
    // The keys its own class reads, at the top, as well as every key
    // written anywhere in it: a field the defaults leave out can still
    // arrive in a received file.
    var own = keysRead(classFile[element.runtimeType.toString()]!);
    var unbounded = unboundedYet.containsKey(element.kind) ||
        (hugeOnlyIn[element.kind] ?? name) != name;
    sweeps(
        name, () => written(element), (json) => elementFromJson(json).toJson(),
        own: (i, _, __) => i == 0 ? own : const {},
        ownHuge: (i, _, __) => i == 0 && !unbounded ? own : const {},
        failing: samplesFailingYet[name] ?? const {},
        mostKept: element is TableElement ? _tableRowsKept : null,
        skipMillion: unboundedYet[element.kind],
        sizes: !sorts.contains(name));
  }
}

/// _Reads is a saved object holding nothing that notes each key read of
/// it.
class _Reads extends MapBase<String, dynamic> {
  final read = <String>{};

  @override
  Object? operator [](Object? key) {
    read.add("$key");
    return null;
  }

  @override
  void operator []=(String key, Object? value) {}

  @override
  void clear() {}

  @override
  Iterable<String> get keys => const [];

  @override
  Object? remove(Object? key) => null;
}
