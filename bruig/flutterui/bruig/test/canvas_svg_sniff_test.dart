// looksLikeSvg must judge a file by its signature first: a PNG carrying
// C2PA content credentials (AI image tools, Adobe) holds an SVG icon, "<svg"
// and all, in its first kilobytes, and was filed as a drawing (7 Dec 2026).
import 'dart:convert';

import 'package:bruig/plugin_system/canvas/storage/canvas_assets.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> withSvgInside(List<int> signature) => [
      ...signature,
      ...List.filled(40, 0),
      ...utf8.encode('c2pa.icon image/svg+xml <svg width="716" height="716">'),
    ];

void main() {
  test("raster files with an embedded SVG are not drawings", () {
    var png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    var jpeg = [0xFF, 0xD8, 0xFF, 0xE0];
    var webp = [...utf8.encode("RIFF"), 0, 0, 0, 0, ...utf8.encode("WEBP")];
    for (var sig in [
      png,
      jpeg,
      utf8.encode("GIF89a"),
      webp,
      utf8.encode("BM")
    ]) {
      expect(looksLikeSvg(withSvgInside(sig)), isFalse, reason: "$sig");
    }
  });

  test("real drawings are still drawings", () {
    expect(
        looksLikeSvg(utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"/>')),
        isTrue);
    expect(
        looksLikeSvg(utf8.encode('<?xml version="1.0"?>\n<!-- licence -->\n'
            '<svg viewBox="0 0 1 1"></svg>')),
        isTrue);
    expect(looksLikeSvg(utf8.encode("just text")), isFalse);
  });
}
