import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/render/edge_cleaning.dart';
import 'package:bruig/plugin_system/canvas/render/image_store.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_edge_cleaning_test.dart is the picture store handing back a picture
// with its edge colours cleaned, as a mask asks -- worked out off the main
// thread, so not at once, and kept once it is.

Future<ui.Image> _picture() {
  // Pale on the left, green on the right: a subject cut from a pitch.
  var pixels = Uint8List(40 * 20 * 4);
  for (var y = 0; y < 20; y++) {
    for (var x = 0; x < 40; x++) {
      var i = (y * 40 + x) * 4;
      var a = ((25 - x) / 10).clamp(0.0, 1.0);
      pixels[i] = (240 * a + 20 * (1 - a)).round();
      pixels[i + 1] = (220 * a + 160 * (1 - a)).round();
      pixels[i + 2] = (180 * a + 30 * (1 - a)).round();
      pixels[i + 3] = 255;
    }
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, 40, 20, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// _cleaning is [assetId] with a soft mask asking for its edge cleaned,
/// the fade's ends at [from] and [to] across.
PictureLook _cleaning(String assetId,
        {double from = 0.625, double to = 0.375}) =>
    PictureLook(
        assetId: assetId,
        mask: ImageMask(marks: [
          MaskMark(
              kind: MaskMarkKind.fade,
              points: [Offset(from, 0.5), Offset(to, 0.5)])
        ], refine: const MaskRefine(decontaminate: 1)));

void main() {
  test("a cleaned picture comes later, is kept, and is cleaner", () async {
    var store = CanvasImageStore();
    addTearDown(store.dispose);
    var picture = await _picture();
    store.putForTest("cleancleanclean1", picture);
    var look = PictureLook(
        assetId: "cleancleanclean1",
        mask: const ImageMask(marks: [
          MaskMark(
              kind: MaskMarkKind.fade,
              points: [Offset(0.375, 0.5), Offset(0.625, 0.5)])
        ], invert: true, refine: MaskRefine(decontaminate: 1)));
    // Inverted, the fade keeps the left: hidden on the right, as the green.
    look = look.copyWith(
        mask: look.mask.copyWith(invert: false, marks: [
      const MaskMark(
          kind: MaskMarkKind.fade,
          points: [Offset(0.625, 0.5), Offset(0.375, 0.5)])
    ]));
    expect(store.cleaned(look, picture), isNull, reason: "not at once");
    expect(store.loading, isTrue, reason: "an export waits for it");
    for (var i = 0; i < 100 && store.cleaned(look, picture) == null; i++) {
      await Future.delayed(const Duration(milliseconds: 20));
    }
    var cleaned = store.cleaned(look, picture);
    expect(cleaned, isNotNull);
    expect(store.loading, isFalse);

    Future<List<int>> at(ui.Image image, int x) async {
      var raw =
          (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
      var i = (10 * image.width + x) * 4;
      return [raw.getUint8(i), raw.getUint8(i + 1), raw.getUint8(i + 2)];
    }

    // Two thirds across the soft edge, where it is mostly hidden: the red
    // that was dragged down by the pitch is the subject's again.
    var before = await at(picture, 22), after = await at(cleaned!, 22);
    expect(after[0], greaterThan(before[0] + 30));
    // Well inside the subject, nothing moves.
    expect(await at(cleaned, 2), await at(picture, 2));
  });

  test("a page left lets go of the cleaned pictures", () async {
    var store = CanvasImageStore();
    addTearDown(store.dispose);
    var picture = await _picture();
    addTearDown(picture.dispose);
    store.putForTest("cleancleanclean1", picture.clone());
    var look = _cleaning("cleancleanclean1");
    store.cleaned(look, picture);
    for (var i = 0; i < 100 && store.cleaned(look, picture) == null; i++) {
      await Future.delayed(const Duration(milliseconds: 20));
    }
    expect(store.cleaned(look, picture), isNotNull, reason: "made");
    store.release();
    expect(store.cleaned(look, picture), isNull,
        reason: "nothing kept from the page left");
  });

  test("one picture alone is cleaned while it plays", () async {
    var cleaner = EdgeCleaner(subjectOf: (_) => null, onReady: () {});
    addTearDown(cleaner.dispose);
    var picture = await _picture();
    addTearDown(picture.dispose);
    var one = _cleaning("alone");
    for (var i = 0; i < 90 && cleaner.cleaned(one, picture) == null; i++) {
      await Future.delayed(const Duration(milliseconds: 16));
    }
    expect(cleaner.cleaned(one, picture), isNotNull);
  });

  test(
      "two pictures of one file with different masks are both cleaned while "
      "they play", () async {
    var cleaner = EdgeCleaner(subjectOf: (_) => null, onReady: () {});
    addTearDown(cleaner.dispose);
    var picture = await _picture();
    addTearDown(picture.dispose);
    var one = _cleaning("shared");
    var other = _cleaning("shared", from: 0.7, to: 0.3);
    // Painted every sixteenth of a second for a second and a half.
    for (var i = 0; i < 90; i++) {
      cleaner.cleaned(one, picture, owner: "one");
      cleaner.cleaned(other, picture, owner: "other");
      await Future.delayed(const Duration(milliseconds: 16));
    }
    expect(cleaner.cleaned(one, picture, owner: "one"), isNotNull);
    expect(cleaner.cleaned(other, picture, owner: "other"), isNotNull);
  });

  test(
      "the cleanings kept to draw while newer ones are made are few, the "
      "least recently drawn let go of", () async {
    var cleaner = EdgeCleaner(subjectOf: (_) => null, onReady: () {});
    addTearDown(cleaner.dispose);
    var picture = await _picture();
    addTearDown(picture.dispose);
    // Twenty pictures of one file, each with its own mask.
    var looks = [
      for (var i = 0; i < 20; i++)
        _cleaning("many", from: 0.6 + i / 100, to: 0.3)
    ];
    Future<ui.Image?> made(int i) async {
      for (var k = 0; k < 100; k++) {
        var image = cleaner.cleaned(looks[i], picture, owner: "$i");
        if (image != null) return image;
        await Future.delayed(const Duration(milliseconds: 20));
      }
      return null;
    }

    var first = await made(0);
    expect(first, isNotNull);
    for (var i = 1; i < looks.length; i++) {
      expect(await made(i), isNotNull);
    }
    expect(first!.debugDisposed, isTrue,
        reason: "neither among the last made nor drawn lately");
  });
}
