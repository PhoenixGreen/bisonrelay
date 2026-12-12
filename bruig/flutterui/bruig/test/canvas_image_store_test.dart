import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/render/image_store.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';

// canvas_image_store_test.dart is what the picture store keeps between
// frames besides the pictures themselves -- drawings, and where a picture's
// ink is -- and that it keeps no more than a page could show.

ui.Image _dot(int shade) {
  var r = ui.PictureRecorder();
  ui.Canvas(r).drawRect(const Rect.fromLTWH(0, 0, 2, 2),
      Paint()..color = Color.fromARGB(255, shade % 256, 0, 0));
  return r.endRecording().toImageSync(2, 2);
}

Future<void> _settled(CanvasImageStore store) async {
  for (var i = 0; i < 500 && store.loading; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  test("where pictures' ink is, is kept for the pictures drawn lately",
      () async {
    var store = CanvasImageStore();
    addTearDown(store.dispose);
    const many = 600;
    for (var i = 0; i < many; i++) {
      store.putForTest("picture$i", _dot(i));
      expect(
          store.resolveOutline("picture$i", const BackgroundRemoval()), isNull,
          reason: "read from the pixels, not at once");
      await _settled(store);
    }
    expect(
        store.resolveOutline("picture${many - 1}", const BackgroundRemoval()),
        isNotNull,
        reason: "the latest kept");
    expect(store.resolveOutline("picture0", const BackgroundRemoval()), isNull,
        reason: "the first let go of, and read again when asked for");
  });

  group("drawings", () {
    late Directory root;
    setUp(() {
      root = Directory.systemTemp.createTempSync("canvas_image_store");
      CanvasStorage.rootOverride = root.path;
    });
    tearDown(() {
      CanvasStorage.rootOverride = null;
      root.deleteSync(recursive: true);
    });

    test("a drawing is kept as a drawing, the least lately drawn let go of",
        () async {
      var store = CanvasImageStore();
      addTearDown(store.dispose);
      var ids = <String>[];
      for (var i = 0; i < 300; i++) {
        ids.add((await CanvasMedia.saveVector(
            '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">'
                    '<rect width="$i" height="10"/></svg>'
                .codeUnits))!);
      }
      CanvasVector? first;
      for (var id in ids) {
        store.resolveVector(id);
        await _settled(store);
        first ??= store.resolveVector(id);
      }
      expect(first, isNotNull);
      expect(store.resolveVector(ids.last), isNotNull, reason: "kept");
      expect(first!.picture.debugDisposed, isTrue,
          reason: "the first let go of as hundreds more were drawn");
      store.release();
      expect(store.resolveVector(ids.last), isNull,
          reason: "nothing kept for a page left");
    });
  });
}
