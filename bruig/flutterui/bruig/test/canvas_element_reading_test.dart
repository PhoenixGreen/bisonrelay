import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/element_reading.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/data_samples.dart';
import 'support/element_samples.dart';
import 'support/reading_sweeps.dart';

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

/// samplesFailingYet are samples a sweep still finds wrong, by the test's
/// name, each with what is wrong: skipped until it is put right.
const samplesFailingYet = <String, Map<String, String>>{
  "Table": _tableRowsKept,
  "Table, filled": _tableRowsKept,
  "Table, every part used": {
    "a field of the wrong type falls back, never throws":
        "a sort's levels are cast to a List (TableSort.fromJson, stage 1)",
    "a received file cannot make it huge":
        "a table's column widths, rules, sort levels and cell kinds are read "
            "at any length (stage 1)",
    "a received list of a million good entries is cut":
        "a table's rows, column widths, rules, hidden headings and sort "
            "levels are read at any number (stage 1)",
  },
  "Background, a 3D stage with every setting": {
    "a received file cannot make it huge":
        "a track's keyframes are read at any number (ElementTrack.fromJson)",
    "a received list of a million good entries is cut":
        "a track's keyframes are read at any number (ElementTrack.fromJson)",
  },
};

/// _failingYet are the tests here of what reading does not do yet, each
/// with what is wrong and when it is put right: skipped until then.
const _failingYet = <String, String>{
  "a table whose hidden heading is infinity still opens":
      "Infinity.toInt() throws in TableElement.fromJson (stage 1)",
  "a table whose sort's levels are not a list still opens":
      "TableSort.fromJson casts its levels to a List (stage 1)",
};

/// _opens is the test [name]: a new table, saved and then spoilt by
/// [spoil], is still read.
void _opens(String name, void Function(Map<String, dynamic> json) spoil) {
  test(name, () {
    var json = written(const TableElement(ElementBase(id: "t")));
    spoil(json);
    expect(elementFromJson(json), isA<TableElement>());
  }, skip: _failingYet[name]);
}

/// _tableRowsKept is what a table sample with only rows still fails.
const _tableRowsKept = {
  "a received list of a million good entries is cut":
      "a table's rows are read at any number (TableElement.fromJson, "
          "stage 1)",
};

void main() {
  // jsonDecode reads 1e999 as infinity, which no whole number is: a whole
  // document's numbers are made finite as it is decoded (finiteJson), but
  // an element preset's file or a script's element is read as it came.
  _opens("a table whose hidden heading is infinity still opens",
      (json) => json["hiddenHeaders"] = [double.infinity]);
  _opens("a table whose sort's levels are not a list still opens",
      (json) => json["sort"] = {"levels": 5});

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
        skipMillion: unboundedYet[element.kind]);
  }
}
