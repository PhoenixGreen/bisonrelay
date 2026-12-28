import 'dart:convert';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';

import 'support/data_samples.dart';
import 'support/reading_sweeps.dart';

// canvas_data_reading_test.dart is a canvas's data read back from a file:
// its sheets with every field (formats, rules, a source, sheets made from
// others) and the views and bound shapes made from them as it opens, as
// written and from a file written to break them.

/// samplesFailingYet are the sweeps still finding something wrong, by the
/// test's name, each with what is wrong: skipped until it is put right.
const samplesFailingYet = <String, String>{
  "a field of the wrong type falls back, never throws":
      "a cell format's decimals are read at any number (CellFormat.fromJson), "
          "and a made sheet's kind that is not a word throws "
          "(ReshapeKind.fromName): stage 1",
  "a received file cannot make it huge":
      "sheet, link and made-from ids are not read as ids, a money format's "
          "sign and a made sheet's words are not cut, a source's columns "
          "are not counted, and a made sheet's kind that is not a word "
          "throws: stage 1",
  "a received list of a million good entries is cut":
      "a link's series, a sheet's rules, a source's columns and a made "
          "sheet's keep and values are read at any number: stage 1",
};

void main() {
  // A canvas's sheets are read with the document, which makes its views and
  // bound shapes from them as it opens: each sheet's own keys, its source's
  // and how it is made, as well as every key written.
  var data = fullDataDocument();
  var sheetKeys = keysRead("lib/plugin_system/canvas/model/data_sheet.dart");
  var sourceKeys = keysRead("lib/plugin_system/canvas/model/data_source.dart");
  var madeKeys = keysRead("lib/plugin_system/canvas/model/sheet_reshape.dart");
  Set<String> dataOwn(
      int i, Map<String, dynamic> map, Map<String, dynamic> root) {
    var sheets = [...(root["sheets"] as List)];
    if (sheets.any((s) => identical(s, map))) return sheetKeys;
    if (sheets.any((s) => identical(s["source"], map))) return sourceKeys;
    if (sheets.any((s) => identical(s["made"], map))) return madeKeys;
    return const {};
  }

  sweeps(
      "Data, a canvas's sheets with every field",
      () => jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>,
      (json) => CanvasDocument.fromJson(json).toJson(),
      own: dataOwn,
      ownHuge: dataOwn,
      // The document's own fields are its reader's; a sheet's rows are
      // held to the cells a sheet can have rather than to a count of rows.
      top: false,
      // Every sheet, each made a different way.
      breadth: 8,
      mostKept: (key, entry) => key == "cells" && entry is List
          ? DataSheet.maxCells ~/ entry.length
          : 300000,
      failing: samplesFailingYet);
}
