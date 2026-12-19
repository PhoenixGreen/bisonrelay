import 'dart:io';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/storage/font_files.dart';
import 'package:bruig/plugin_system/canvas/model/font_outlines.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_font_outlines_test.dart is the font reader checked against Flutter's
// own drawing of the same letters from the same file: what it reads has to
// be what the font draws, letter by letter.

const size = 220.0;
const box = 320;

/// faces are the fonts checked -- one of each kind of outline -- and where
/// to find them; a system face that is not on this machine is skipped.
final faces = <(String, String, int)>[
  ("Inter (CFF)", "assets/fonts/Inter-Regular.otf", 0),
  ("Inter Bold (CFF)", "assets/fonts/Inter-Bold.otf", 0),
  ("RobotoMono (TrueType)", "assets/fonts/RobotoMono-VariableFont_wght.ttf", 0),
  ("PT Serif (TrueType)", "assets/fonts/PTSerif-Regular.ttf", 0),
  ("Bebas Neue (TrueType)", "assets/fonts/BebasNeue-Regular.ttf", 0),
  ("Oswald Bold (TrueType)", "assets/fonts/Oswald-Bold.ttf", 0),
  ("Bangers (TrueType)", "assets/fonts/Bangers-Regular.ttf", 0),
  ("Arial", "/System/Library/Fonts/Supplemental/Arial.ttf", 0),
  ("Georgia", "/System/Library/Fonts/Supplemental/Georgia.ttf", 0),
  ("Helvetica (collection)", "/System/Library/Fonts/Helvetica.ttc", 0),
];

Future<Uint8List> pixels(void Function(Canvas) paint) async {
  var rec = ui.PictureRecorder();
  var canvas = Canvas(rec);
  paint(canvas);
  var img = await rec.endRecording().toImage(box, box);
  return (await img.toByteData())!.buffer.asUint8List();
}

/// overlap is how much of what either drew both drew, at the best of the
/// shifts of up to two pixels either way, and that shift: text is put on
/// the pixel grid as it is drawn, an outline is not.
(double, int, int) overlap(Uint8List a, Uint8List b) {
  var best = (0.0, 0, 0);
  for (var sy = -2; sy <= 2; sy++) {
    for (var sx = -2; sx <= 2; sx++) {
      var both = 0, either = 0;
      for (var y = 2; y < box - 2; y++) {
        for (var x = 2; x < box - 2; x++) {
          var p = a[(y * box + x) * 4 + 3] > 127;
          var q = b[((y + sy) * box + x + sx) * 4 + 3] > 127;
          if (p || q) either++;
          if (p && q) both++;
        }
      }
      var o = either == 0 ? 1.0 : both / either;
      if (o > best.$1) best = (o, sx, sy);
    }
  }
  return best;
}

/// _failingYet are the tests here that fail on the app as it is, each with
/// the reason, skipped until what they ask of the app is true.
const _failingYet = <String, String>{
  "a font that failed to load is tried again on the next load":
      "a failed read stays as the load under way, so every later load "
          "gives the same failure",
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const again = "a font that failed to load is tried again on the next load";
  test(again, skip: _failingYet[again], () async {
    addTearDown(FontFiles.forgetForTest);
    FontFiles.forgetForTest();
    var tries = 0;
    FontFiles.findForTest = (family, weight, italic) async {
      if (++tries == 1) throw const FileSystemException("unreadable");
      return null;
    };
    await expectLater(FontFiles.instance.load("Inter", 400, false),
        throwsA(isA<FileSystemException>()));
    expect(await FontFiles.instance.load("Inter", 400, false), isNull);
    expect(tries, 2);
  });

  // The condensed faces bundled for headlines (the owner, 2026-11-11): offered,
  // and a drawing's text set from the weight asked for.
  test("Bebas Neue and Oswald are offered, and found at their weights",
      () async {
    expect(canvasFonts, containsAll(["Bebas Neue", "Oswald"]));
    double widthOfA(FontFace f) => f.advance(f.glyphFor(0x41)) / f.unitsPerEm;
    FontFace file(String name) =>
        FontFace.parse(File("assets/fonts/$name").readAsBytesSync())!;
    for (var (weight, name) in [
      (400, "Oswald-Regular.ttf"),
      (500, "Oswald-Medium.ttf"),
      (600, "Oswald-SemiBold.ttf"),
      (700, "Oswald-Bold.ttf"),
      (900, "Oswald-Bold.ttf"),
    ]) {
      var pick = await FontFiles.instance.load("Oswald", weight, false);
      expect(widthOfA(pick!.face), widthOfA(file(name)), reason: "$weight");
      expect(pick.lean, isFalse);
    }
    var bebas = await FontFiles.instance.load("Bebas Neue", 700, true);
    expect(widthOfA(bebas!.face), widthOfA(file("BebasNeue-Regular.ttf")));
    expect(bebas.lean, isTrue, reason: "no italic: leant over");
  });

  // Comic lettering (the owner, 2026-11-16): offered, and its one face, which
  // leans already, never leant further.
  test("Bangers is offered, and its face never leant again", () async {
    expect(canvasFonts, contains("Bangers"));
    for (var italic in [false, true]) {
      var pick = await FontFiles.instance.load("Bangers", 400, italic);
      expect(pick!.face.unitsPerEm, greaterThan(0));
      expect(pick.lean, isFalse, reason: "italic $italic");
    }
  });

  // The serif for a magazine page: offered, and each of its four files
  // found, so a bold italic is never a bold leant over.
  test("PT Serif is offered, and found in its four styles", () async {
    expect(canvasFonts, contains("PTSerif"));
    double widthOfA(FontFace f) => f.advance(f.glyphFor(0x41)) / f.unitsPerEm;
    FontFace file(String name) =>
        FontFace.parse(File("assets/fonts/$name").readAsBytesSync())!;
    for (var (weight, italic, name) in [
      (400, false, "PTSerif-Regular.ttf"),
      (400, true, "PTSerif-Italic.ttf"),
      (700, false, "PTSerif-Bold.ttf"),
      (700, true, "PTSerif-BoldItalic.ttf"),
    ]) {
      var pick = await FontFiles.instance.load("PTSerif", weight, italic);
      expect(widthOfA(pick!.face), widthOfA(file(name)),
          reason: "$weight $italic");
      expect(pick.lean, isFalse, reason: "$weight $italic");
    }
  });

  for (var (name, path, index) in faces) {
    test("$name: every letter is the shape the font draws", () async {
      var file = File(path);
      if (!file.existsSync()) {
        markTestSkipped("$path is not on this machine");
        return;
      }
      var bytes = file.readAsBytesSync();
      var face = FontFace.parse(bytes, index: index);
      expect(face, isNotNull);
      var family = "check_${name.hashCode}";
      await (FontLoader(family)
            ..addFont(Future.value(ByteData.sublistView(bytes))))
          .load();

      var worst = 1.0;
      var worstChar = "";
      for (var ch in "AaBgQRS&%8@?jkwxyz".split("")) {
        var painter = TextPainter(
            text: TextSpan(
                text: ch,
                style: TextStyle(
                    fontFamily: family, fontSize: size, color: Colors.black)),
            textDirection: TextDirection.ltr)
          ..layout();
        var baseline =
            painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
        var theirs =
            await pixels((c) => painter.paint(c, const Offset(20, 20)));

        var glyph = face!.glyphFor(ch.codeUnitAt(0));
        expect(glyph, isNot(0), reason: "$name has $ch");
        var k = size / face.unitsPerEm;
        var path = Path();
        for (var contour in face.outline(glyph)) {
          Offset at(Offset p) =>
              Offset(20 + p.dx * k, 20 + baseline - p.dy * k);
          var s = at(contour.start);
          path.moveTo(s.dx, s.dy);
          for (var seg in contour.segments) {
            var to = at(seg.to);
            if (seg.line) {
              path.lineTo(to.dx, to.dy);
            } else {
              var c1 = at(seg.c1), c2 = at(seg.c2);
              path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, to.dx, to.dy);
            }
          }
          path.close();
        }
        var mine = await pixels(
            (c) => c.drawPath(path, Paint()..color = Colors.black));
        var (o, sx, sy) = overlap(theirs, mine);
        expect(sx.abs() <= 1 && sy.abs() <= 1, isTrue,
            reason: "$name $ch: within a pixel of where the font draws it");
        if (o < worst) {
          worst = o;
          worstChar = ch;
        }
        // The advance: where Flutter puts the next letter.
        expect(face.advance(glyph) * k, closeTo(painter.width, 1.5),
            reason: "$name $ch advance");
      }
      expect(worst, greaterThan(0.92), reason: "$name, worst at '$worstChar'");
    });
  }
}
