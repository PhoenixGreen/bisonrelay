// make_world_shapes.dart writes lib/plugin_system/canvas/model/world_shapes.dart,
// the country outlines the tile map's drawn way uses, from two npm packages:
//
//   world-atlas 2.0.2, its countries-110m.json (ISC licence, drawn from
//   Natural Earth, which is public domain): the outlines and the names;
//   i18n-iso-countries 7.11.0, its codes.json (MIT licence): each
//   country's two- and three-letter codes by its numeric one.
//
// Both licences are copied into the file it writes, as they require. To
// remake the file, unpack the two packages (npm pack world-atlas@2.0.2
// i18n-iso-countries@7.11.0, then tar xzf each) and run, from
// bruig/flutterui/bruig:
//
//   dart run tools/world_shapes/make_world_shapes.dart \
//       <world-atlas folder> <i18n-iso-countries folder> \
//       > lib/plugin_system/canvas/model/world_shapes.dart
//
// It uses only the Dart SDK. For another country list, or finer outlines
// (countries-50m.json), change the paths below; world_map.dart reads any
// number of lines.

import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln("usage: make_world_shapes.dart "
        "<world-atlas folder> <i18n-iso-countries folder>");
    exit(64);
  }
  var atlas = args[0], iso = args[1];
  var topo = jsonDecode(File("$atlas/countries-110m.json").readAsStringSync())
      as Map<String, dynamic>;
  var codes = {
    for (var c
        in jsonDecode(File("$iso/codes.json").readAsStringSync()) as List)
      (c as List)[2] as String: c,
  };
  var out = StringBuffer()
    ..write(_header)
    ..write(_licence("world-atlas", "$atlas/LICENSE"))
    ..writeln("//")
    ..write(_licence("i18n-iso-countries", "$iso/LICENSE"))
    ..writeln()
    ..writeln("// ignore_for_file: lines_longer_than_80_chars")
    ..writeln("const String worldShapesData = '''");
  var arcs = _arcs(topo);
  var objects = topo["objects"] as Map<String, dynamic>;
  var countries = objects["countries"] as Map<String, dynamic>;
  for (var g in countries["geometries"] as List) {
    g as Map<String, dynamic>;
    var shapes =
        (g["type"] == "MultiPolygon" ? g["arcs"] : [g["arcs"]]) as List;
    var rings = [
      for (var shape in shapes)
        if (_steps(_ring(arcs, (shape as List).first as List)) case var steps
            when steps.length >= 3)
          steps.join(" "),
    ];
    // Kosovo, N. Cyprus and Somaliland have no ISO code: found by name.
    var code = codes[g["id"]] ?? const ["", ""];
    var name = (g["properties"] as Map<String, dynamic>)["name"];
    out.writeln("${code[0]}|${code[1]}|$name|${rings.join(";")}");
  }
  out.writeln("''';");
  stdout.write(out);
}

const _header = """
// world_shapes.dart is the world's countries as outlines, for the tile
// map's drawn way.
// GENERATED from world-atlas 2.0.2 countries-110m (ISC, (c) 2013-2019
// Michael Bostock; drawn from Natural Earth, public domain) and the codes
// of i18n-iso-countries 7.11.0 (MIT, (c) 2016 widdix GmbH). Each line: the
// two- and three-letter codes, the name, and the outer rings as tenths of a
// degree, each step from the last ("lon,lat"), rings split by ";".

//
""";

/// _licence is the package's licence file as comment lines, under a line
/// naming it.
String _licence(String package, String path) {
  var out = StringBuffer("// $package licence:\n");
  for (var line in File(path).readAsStringSync().trimRight().split("\n")) {
    out.writeln(line.isEmpty ? "//" : "// $line");
  }
  return out.toString();
}

/// _arcs is the TopoJSON's arcs as points in degrees: each arc is stored as
/// steps of whole units from the last point, scaled and moved by its
/// transform.
List<List<(double, double)>> _arcs(Map<String, dynamic> topo) {
  var transform = topo["transform"] as Map<String, dynamic>;
  var scale = transform["scale"] as List, move = transform["translate"] as List;
  return [
    for (var arc in topo["arcs"] as List)
      () {
        var x = 0, y = 0;
        return [
          for (var step in arc as List)
            (
              ((x += (step as List)[0] as int) * (scale[0] as num) +
                      (move[0] as num))
                  .toDouble(),
              ((y += step[1] as int) * (scale[1] as num) + (move[1] as num))
                  .toDouble(),
            ),
        ];
      }(),
  ];
}

/// _ring is one ring of a shape: its arcs joined end to end, an arc's index
/// written as ~i where it runs backwards, each arc's first point (its last
/// one's last) left out.
List<(double, double)> _ring(List<List<(double, double)>> arcs, List ids) {
  var out = <(double, double)>[];
  for (var id in ids) {
    var i = id as int;
    var points = i >= 0 ? arcs[i] : arcs[~i].reversed.toList();
    out.addAll(out.isEmpty ? points : points.skip(1));
  }
  return out;
}

/// _steps is [ring] in tenths of a degree, rounded half up: its first point
/// as it is, then each step from the last, a step of nothing left out. A
/// ring that rounds to fewer than three points is no shape, and is left out
/// by its caller.
List<String> _steps(List<(double, double)> ring) {
  int tenths(double v) => (v * 10 + 0.5).floor();
  var steps = <String>[];
  int? lastX, lastY;
  for (var (lon, lat) in ring) {
    var x = tenths(lon), y = tenths(lat);
    if (lastX == null || lastY == null) {
      steps.add("$x,$y");
    } else if (x != lastX || y != lastY) {
      steps.add("${x - lastX},${y - lastY}");
    } else {
      continue;
    }
    lastX = x;
    lastY = y;
  }
  return steps;
}
