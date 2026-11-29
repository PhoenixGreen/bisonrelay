import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

// canvas_sprite_layers_test.dart is a cut-out character as one Sprite: a
// body, with a mouth layer the lip sync moves and eyes that blink by
// themselves, and frames that may be drawings instead of a sheet.

/// _mouth is a mouth layer: nine one-frame animations named for the shapes.
SpriteElement _mouth({Map<MouthShape, String> mouths = const {}}) => SpriteElement(
      const ElementBase(id: "mouth", name: "Mouth"),
      sheet: "m",
      sheetW: 90,
      sheetH: 10,
      columns: 9,
      actions: [
        for (var (i, m) in MouthShape.values.indexed) SpriteAction(m.name, frames: {SpriteFacing.front: [i]})
      ],
      action: "rest",
      mouths: mouths,
    );

SpriteElement _body() => SpriteElement(
      const ElementBase(id: "stakey", width: 100, height: 120),
      sheet: "b",
      sheetW: 40,
      sheetH: 10,
      columns: 4,
      actions: const [
        SpriteAction("idle", frames: {SpriteFacing.front: [0]}, blink: [1], blinkEvery: 2),
        SpriteAction("angry", frames: {SpriteFacing.front: [2, 3]}, fps: 4),
      ],
      action: "idle",
      cues: const [(frame: 48, action: "angry", facing: null)],
      layers: [_mouth()],
    );

void main() {
  test("layers, the mouth map and the lip sync are saved and read back", () {
    var e = _body()
        .withLayer(_mouth(mouths: {MouthShape.open: "open", MouthShape.closed: "closed"}))
        .withSpoken(const [(frame: 10, shape: MouthShape.open), (frame: 14, shape: MouthShape.closed)]);
    var back = elementFromJson(e.toJson()) as SpriteElement;
    expect(back.toJson(), e.toJson());
    expect(back.layers.single.mouths[MouthShape.open], "open");
    expect(back.layers.single.spoken.length, 2);
    expect(back.actions.first.blink, [1]);
    expect(back.assetIds, {"b", "m"}, reason: "a layer's sheet is kept by the library tidy");
  });

  test("a mouth shows its lip sync over its own animation, from the first key", () {
    var mouth = _mouth(mouths: {for (var m in MouthShape.values) m: m.name})
        .copyWith(spoken: const [(frame: 10, shape: MouthShape.wide), (frame: 20, shape: MouthShape.rest)]);
    int at(int f) => mouth.sheetFrameAt(f, 24)!.$1;
    expect(at(5), MouthShape.rest.index, reason: "its own animation before the first key");
    expect(at(10), MouthShape.wide.index);
    expect(at(19), MouthShape.wide.index);
    expect(at(25), MouthShape.rest.index);
    // A shape with no animation of its own closes the mouth, rest leaves it.
    var few = mouth.copyWith(mouths: {MouthShape.closed: "closed"});
    expect(few.sheetFrameAt(12, 24)!.$1, MouthShape.closed.index);
  });

  test("the mouth map is guessed from animation names: words, letters or sounds", () {
    expect(_mouth().mouthsGuessed.length, MouthShape.values.length);
    var lettered = SpriteElement(const ElementBase(id: "x"), actions: const [
      SpriteAction("A"),
      SpriteAction("C"),
      SpriteAction("X"),
      SpriteAction("walk"),
    ]);
    expect(lettered.mouthsGuessed, {MouthShape.closed: "A", MouthShape.open: "C", MouthShape.rest: "X"});
  });

  test("blinks come by themselves, at random, the same each time, apart for each sprite", () {
    var a = _body();
    var idle = a.actions.first;
    var blinks = [
      for (var f = 0; f < 24 * 30; f++)
        if (a.blinkingAt(f / 24, idle) != null) f
    ];
    expect(blinks, isNotEmpty);
    expect(blinks.length, lessThan(24 * 30 ~/ 10), reason: "a blink is short");
    // The same sprite blinks the same way every time it is drawn.
    expect([for (var f in blinks) a.blinkingAt(f / 24, idle)], everyElement(isNotNull));
    // Its frames show the blink, not the animation.
    expect(a.sheetFrameAt(blinks.first, 24)!.$1, 1);
    // Gaps differ: not a fixed beat.
    var starts = [for (var (i, f) in blinks.indexed) if (i == 0 || blinks[i - 1] != f - 1) f];
    var gaps = {for (var i = 1; i < starts.length; i++) starts[i] - starts[i - 1]};
    expect(gaps.length, greaterThan(1));
    // Another sprite blinks at other times.
    var b = SpriteElement(const ElementBase(id: "ninja"), actions: a.actions, action: "idle", sheet: "b");
    var other = [
      for (var f = 0; f < 24 * 30; f++)
        if (b.blinkingAt(f / 24, idle) != null) f
    ];
    expect(other, isNot(blinks));
  });

  test("frames that are drawings count as frames and are kept by the library", () {
    var e = SpriteElement(const ElementBase(id: "v"), vectorFrames: const ["a.svg", "b.svg"], sheetW: 600, sheetH: 720);
    expect(e.frameCount, 2);
    expect(e.hasFrames, isTrue);
    expect(e.hasSheet, isFalse);
    expect(e.frameRect(1).size, const Size(600, 720));
    expect(e.assetIds, {"a.svg", "b.svg"});
    var back = elementFromJson(e.toJson()) as SpriteElement;
    expect(back.vectorFrames, e.vectorFrames);
  });

  test("the controller lip-syncs a sprite's mouth layer from a voice's words, guessing its map", () async {
    final voice = AudioElement(const ElementBase(id: "v"),
        clip: const MediaClip(timed: true, at: 12, playlist: [MediaSource(assetId: "a1", length: 4)]));
    final doc = CanvasDocument(frames: 120, words: const [
      SpokenWord(text: "hello", frame: 20, end: 32, from: "voice:v"),
    ]).addElement(voice).addElement(_body());
    final c = CanvasController(doc);
    addTearDown(c.dispose);
    SpriteElement get() => c.document.elementById("stakey") as SpriteElement;
    final done = await c.lipSync(get(), voice);
    expect(done.problem, isNull);
    expect(done.mouths, greaterThan(2));
    var mouth = get().layers.single;
    expect(mouth.mouths.length, MouthShape.values.length, reason: "guessed from the names");
    expect(mouth.spoken.first.frame, lessThanOrEqualTo(20));
    expect(get().cues, _body().cues, reason: "the body's own cues are left alone");
    c.undo();
    expect(get().layers.single.spoken, isEmpty, reason: "one undo step");
    await c.lipSync(get(), voice);
    c.clearLipSync(get());
    expect(get().layers.single.spoken, isEmpty);
    // With nothing named for a mouth, it says what to do.
    var plain = SpriteElement(const ElementBase(id: "p"), actions: const [SpriteAction("walk")]);
    c.addElement(plain);
    expect((await c.lipSync(plain, voice)).problem, contains("Mouth"));
  });
}
