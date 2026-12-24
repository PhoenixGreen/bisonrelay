import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/background_states.dart';
import 'support/kept_pictures.dart';

// canvas_background_pictures_test.dart keeps what every generated
// background draws, to the byte: each style once for each answer to each of
// its choices (support/background_states.dart), small, at a fixed moment,
// and a style that moves at a second moment too; and a Background element's
// 3D stage on each floor, in each light and without its wall from two
// shots, and its scenery of each kind and a pattern layer zoomed in, at
// both moments. It is the proof that a
// change meant only to move or tidy the generators draws exactly what it
// did before.
//
// To use it, set BACKGROUND_PICTURES to a folder and run this file on the
// code as it is: each state's picture (<state>.rgba and .png) is written
// there. Run it again to see that every one is stable from run to run.
// Then make the change and run it after each step: a state whose picture
// differs fails, saying how many pixels changed and where, and leaves the
// new picture beside the kept one as <state>.new.png. Without
// BACKGROUND_PICTURES nothing is drawn: that each draws, and draws
// something, is canvas_background_sweep_drawn_test.dart's.

void main() {
  var states = backgroundStates();
  var backdrops = backdropStates();
  test("every state has a name of its own", () {
    var names = [for (var s in states) s.name, for (var s in backdrops) s.name];
    expect(names.toSet().length, names.length);
  });
  // Only registered when keeping, so an ordinary run does not list hundreds
  // of skipped tests beside the few skipped for a reason.
  if ((Platform.environment["BACKGROUND_PICTURES"] ?? "").isEmpty) return;
  for (var state in states) {
    var times = state.spec.moves ? backgroundTimes : backgroundTimes.take(1);
    for (var t in times) {
      test("${state.name} at ${t}s", () async {
        var (raw, png) = await imageBytes(await drawBackground(state.spec, t));
        keepOrCompare("BACKGROUND_PICTURES", "${state.name}-$t",
            raw: raw, png: png, width: backgroundSize.width.round());
      });
    }
  }
  var pictures = BackdropPictures();
  setUpAll(pictures.make);
  tearDownAll(pictures.dispose);
  for (var state in backdrops) {
    for (var t in state.times) {
      test("${state.name} at ${t}s", () async {
        var (raw, png) =
            await imageBytes(await drawBackdrop(state, t, images: pictures));
        keepOrCompare("BACKGROUND_PICTURES", "${state.name}-$t",
            raw: raw,
            png: png,
            width: (backgroundSize.width * state.zoom).round());
      });
    }
  }
}
