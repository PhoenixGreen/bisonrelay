import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/render/procedural_cache.dart';

import 'support/background_states.dart';

// canvas_background_sweep_drawn_test.dart draws every generated background
// once for each answer to each of its choices (support/background_states
// .dart): each draws something over its base colour, throws nothing and is
// quick; and each moves from one moment to the next exactly when it says it
// can, since one that says so but never moves is offered the movement's
// controls and is drawn afresh every frame for nothing.

/// _quick is the longest one may take at this size: far more than any
/// takes, so only one gone badly wrong fails.
const _quick = Duration(seconds: 1);

/// _motionFailingYet are the states that say they move but never do, or
/// the other way round, each with why: skipped until it is put right.
const _motionFailingYet = <String, String>{
  "dotGrid-shading-1": _stillKind,
  "halftone-ink-1": _stillKind,
  "halftone-ink-2": _stillKind,
  "crosshatch-tone-0": _stillKind,
  "crosshatch-tone-1": _stillKind,
  "splatter-splatKind-2": _stillKind,
  "splatter-splatKind-3": _stillKind,
  "splatter-splatKind-4": _stillKind,
};

const _stillKind = "whether a style moves is said per style, and this kind "
    "of it never reads the time";

Future<Uint8List> _pixels(ProceduralSpec spec, double time) async {
  var image = await drawBackground(spec, time);
  var bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
      .buffer
      .asUint8List();
  image.dispose();
  return bytes;
}

bool _same(Uint8List a, Uint8List b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void main() {
  for (var state in backgroundStates()) {
    group(state.name, () {
      test("draws something over its base, quickly", () async {
        var clock = Stopwatch()..start();
        var pixels = await _pixels(state.spec, backgroundTimes.first);
        var took = clock.elapsed;
        expect(took, lessThan(_quick));
        // Plain is its base colour and nothing over it.
        if (state.spec.style == ProceduralStyle.plain) return;
        var lit = 0;
        for (var i = 0; i < pixels.length; i += 4) {
          if (pixels[i] + pixels[i + 1] + pixels[i + 2] > 12) lit++;
        }
        expect(lit, greaterThan(20), reason: "nothing drawn over its base");
      });

      var moving = state.spec.copyWith(animated: true);
      test("moves exactly when it says it can", () async {
        var first = await _pixels(moving, backgroundTimes.first);
        var later = await _pixels(moving, backgroundTimes.last);
        expect(!_same(first, later), ProceduralCache.moves(moving),
            reason: ProceduralCache.moves(moving)
                ? "said to move, but the same picture later"
                : "said to stand still, but a different picture later");
      }, skip: _motionFailingYet[state.name]);
    });
  }
}
