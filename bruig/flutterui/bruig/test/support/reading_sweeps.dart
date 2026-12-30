import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// reading_sweeps.dart is the tests every saved thing is put through, read
// back from a file: as it was written, and from a file written to break it
// (canvas_element_reading_test.dart for elements,
// canvas_data_reading_test.dart for a canvas's sheets).
//
// A canvas can come from anyone (ARCHITECTURE.md, "Saved form"): reading
// never refuses a document, so a mistyped field falls back rather than
// throwing, and what a received file asks for is bounded. One element that
// throws loses the whole canvas.

/// hostileTypes are values of the wrong type for almost any field.
const hostileTypes = <Object>[
  5,
  -1e12,
  1e12,
  "x",
  true,
  <Object>[],
  <String, Object>{}
];

/// keysRead are the keys [file]'s code reads from a map, as json["key"].
Set<String> keysRead(String file) => {
      for (var m in RegExp(r'\b\w+\["(\w+)"\]')
          .allMatches(File(file).readAsStringSync()))
        m.group(1)!,
    };

/// maps are every map in [json], up to [depth] levels down and the first
/// [breadth] of each list, as the map itself: what a hostile file can put a
/// field into.
List<Map<String, dynamic>> maps(Object? json,
    {int depth = 3, int breadth = 4}) {
  var out = <Map<String, dynamic>>[];
  void walk(Object? v, int d) {
    if (d > depth) return;
    if (v is Map<String, dynamic>) {
      out.add(v);
      for (var c in v.values) {
        walk(c, d + 1);
      }
    } else if (v is List) {
      for (var c in v.take(breadth)) {
        walk(c, d);
      }
    }
  }

  walk(json, 0);
  return out;
}

/// Resaved is a saved form read back and saved again.
typedef Resaved = Map<String, dynamic> Function(Map<String, dynamic> json);

/// OwnKeys are the keys a reader reads from map [i] of [root]'s maps (see
/// [maps]), as well as those written there.
typedef OwnKeys = Set<String> Function(
    int i, Map<String, dynamic> map, Map<String, dynamic> root);

/// sweeps are the four tests of what a received file can do to sample
/// [name], whose saved form [written] makes afresh and [resave] reads.
/// Beside the keys written, [own] are the keys of a map given values of the
/// wrong type and [ownHuge] those given huge ones; [top] is whether the top
/// map is tried at all, and [breadth] how many entries of each list are.
/// [mostKept] is how many of a million entries a list may keep (300,000
/// where not given). [failing] names the tests still failing, and
/// [skipMillion] why the last is not run, if it is not. Without [sizes],
/// the last two (a received file's sizes) are left to another sample.
void sweeps(
    String name, Map<String, dynamic> Function() written, Resaved resave,
    {required OwnKeys own,
    required OwnKeys ownHuge,
    Map<String, String> failing = const {},
    bool top = true,
    int breadth = 4,
    int Function(String key, Object? entry)? mostKept,
    String? skipMillion,
    bool sizes = true}) {
  String? failingYet(String test) => failing[test];
  // The places a received file's values are put: every map, or every map
  // but the top one where that is another reader's.
  List<Map<String, dynamic>> places(Map<String, dynamic> root) =>
      maps(root, breadth: breadth).skip(top ? 0 : 1).toList();
  group(name, () {
    test("reads back as it was written", () {
      var json = written();
      expect(jsonEncode(resave(json)), jsonEncode(written()));
    }, skip: failingYet("reads back as it was written"));

    test("a field of the wrong type falls back, never throws", () {
      var root = written();
      var failures = <String>[];
      for (var (i, map) in places(root).indexed) {
        for (var key in {...map.keys, ...own(i, map, root)}) {
          var had = map.containsKey(key);
          var was = map[key];
          for (var bad in hostileTypes) {
            map[key] = bad;
            try {
              resave(root);
            } catch (e) {
              failures.add("$key = ${jsonEncode(bad)}: "
                  "${e.toString().split("\n").first}");
            }
          }
          had ? map[key] = was : map.remove(key);
        }
      }
      expect(failures.toSet().toList(), isEmpty);
    }, skip: failingYet("a field of the wrong type falls back, never throws"));

    if (!sizes) return;
    test("a received file cannot make it huge", () {
      var root = written();
      var long = "x" * 2000000;
      var many = List<String>.filled(400000, "abcd");
      // A list of maps as well: a reader that keeps only the entries that
      // are maps lets a list of strings through for nothing.
      var manyMaps = List<Map<String, dynamic>>.filled(400000, {});
      var failures = <String>[];
      for (var (i, map) in places(root).indexed) {
        for (var key in {...map.keys, ...ownHuge(i, map, root)}) {
          var had = map.containsKey(key);
          var was = map[key];
          for (var big in <Object>[long, many, manyMaps]) {
            map[key] = big;
            try {
              var size = jsonEncode(resave(root)).length;
              if (size > 1200000) {
                failures.add(
                    "$key: ${big is String ? "a long string" : "a long list"} kept ($size characters)");
              }
            } catch (e) {
              failures.add("$key: threw ${e.toString().split("\n").first}");
            }
          }
          had ? map[key] = was : map.remove(key);
        }
      }
      expect(failures.toSet().toList(), isEmpty);
    }, skip: failingYet("a received file cannot make it huge"));

    // A word no enum has is dropped by any reader, so a list of an enum's
    // names (a counter's buttons) is only tried by a list of real ones.
    // Each list the sample writes is given its own first entry a million
    // times over: read back, it must keep no more than a reader's own
    // limit of them (maxListLength, or twice that for a flat list of
    // points, two numbers each), never all.
    test("a received list of a million good entries is cut", () {
      var root = written();
      const million = 1000000;
      var failures = <String>[];
      int sizeOf() => jsonEncode(resave(root)).length;
      var before = sizeOf();
      for (var map in places(root)) {
        for (var key in map.keys.toList()) {
          var was = map[key];
          if (was is! List || was.isEmpty) continue;
          var entry = was.first;
          map[key] = List<Object?>.filled(million, entry);
          try {
            var grew = sizeOf() - before;
            var kept = grew / (jsonEncode(entry).length + 1);
            if (kept > (mostKept?.call(key, entry) ?? million * 0.3)) {
              failures.add("$key: about ${kept.round()} of a million "
                  "${jsonEncode(entry)} kept");
            }
          } catch (e) {
            failures.add("$key: threw ${e.toString().split("\n").first}");
          }
          map[key] = was;
        }
      }
      expect(failures.toSet().toList(), isEmpty);
    },
        skip: skipMillion ??
            failingYet("a received list of a million good entries is cut"));
  });
}
