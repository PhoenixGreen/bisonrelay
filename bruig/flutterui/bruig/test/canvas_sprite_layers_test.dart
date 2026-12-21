import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Size;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/model/speech_spec.dart';
import 'package:bruig/plugin_system/canvas/model/sprite_frames.dart';
import 'package:bruig/plugin_system/canvas/model/stock_mouths.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/model/vector_svg.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/sprite_painter.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/storage/element_preset_store.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/sprite_frame_bar.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart' show VectorTool;
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_tool_hint.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/cast_panel.dart' show keepCharacter, savedCharacters, keptNamed;

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';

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

  test("walked to a mark: keys at both ends, the walk and the stop cued, one undo", () {
    var body = _body().copyWith(
        actions: const [SpriteAction("idle"), SpriteAction("walk"), SpriteAction("angry")], cues: const []);
    final c = CanvasController(CanvasDocument(frames: 240).addElement(body));
    addTearDown(c.dispose);
    SpriteElement get() => c.document.elementById("stakey") as SpriteElement;
    expect(c.arriveWalk("stakey", walk: "walk", then: "idle"), contains("Start"));
    c.frame = 10;
    c.startWalk("stakey");
    // Dragged 300 to the right, no keys yet: its resting place moves.
    c.replaceElement(get().withBase(x: get().x + 300));
    expect(c.arriveWalk("stakey", walk: "walk", then: "idle", speed: 300), isNull);
    var e = get();
    var rate = c.document.frameRate;
    expect(e.track!.keys.map((k) => k.frame), [10, 10 + rate], reason: "300 at 300 a second: a second");
    expect(e.track!.at(10).dx, -300, reason: "it sets off from where it was");
    expect(e.track!.at(10 + rate).dx, 0);
    expect(e.cues.map((c) => (c.frame, c.action)), [(10, "walk"), (10 + rate, "idle")]);
    expect(e.faceTravel, isTrue);
    expect(c.walkStartOf("stakey"), isNull, reason: "the walk is finished");
    c.undo();
    expect(get().cues, isEmpty);
    // Arriving at a later playhead takes that as the arrival.
    c.frame = 0;
    c.startWalk("stakey");
    c.frame = 60;
    c.replaceElement(get().withBase(x: get().x - 100));
    c.arriveWalk("stakey", walk: "walk", then: "angry");
    expect(get().cues.last, (frame: 60, action: "angry", facing: null));
  });

  testWidgets("the panel: layers added and shown, a mouth's shapes, lip sync and walk there", semanticsEnabled: false, (tester) async {
    SharedPreferences.setMockInitialValues({});
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);
    var body = _body().copyWith(layers: const []);
    var c = CanvasController(CanvasDocument(frames: 96).addElement(body));
    addTearDown(c.dispose);
    c.selectOnly("stakey");
    setTestScreen(tester, const Size(900, 5000));
    await tester.pumpWidget(canvasApp(SizedBox(width: 420, child: designSidebar(c))));
    await tester.pumpAndSettle();
    SpriteElement get() => c.document.elementById("stakey") as SpriteElement;
    expect(find.byKey(const ValueKey("spritePart-stakey")), findsOneWidget, reason: "the body's chip in the header");
    expect(find.byKey(const ValueKey("spriteWalkGroup")), findsOneWidget);
    expect(find.byKey(const ValueKey("spriteLip-stakey")), findsOneWidget, reason: "lip sync offered on a sprite");
    // A layer added is shown in the panel, named Mouth, and edited there.
    await tester.ensureVisible(find.byKey(const ValueKey("spriteLayerAdd")));
    await tester.tap(find.byKey(const ValueKey("spriteLayerAdd")));
    await tester.pumpAndSettle();
    // The "+" asks which kind of part: a mouth, eyes, or any other.
    expect(find.byKey(const ValueKey("spriteLayerAdd-eyes")), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey("spriteLayerAdd-mouth")));
    await tester.pumpAndSettle();
    expect(get().layers.single.name, "Mouth");
    expect(c.spriteLayerShown("stakey"), get().layers.single.id);
    expect(find.byKey(const ValueKey("spriteWalkGroup")), findsNothing, reason: "a layer moves with its sprite");
    // Given the mouth's sheet, its animations and its shapes are its own.
    c.replaceElement(get().withLayer(_mouth().rebase(get().layers.single.base) as SpriteElement));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("spriteMouthGuess")), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey("spriteMouthGuess")));
    await tester.tap(find.byKey(const ValueKey("spriteMouthGuess")));
    await tester.pumpAndSettle();
    expect(get().layers.single.mouths.length, MouthShape.values.length);
    expect(get().mouths, isEmpty, reason: "the body is not the mouth");
    // A shape given a frame: its tile, then the frame's.
    await tester.ensureVisible(find.byKey(const ValueKey("spriteMouthTile-wide")));
    await tester.tap(find.byKey(const ValueKey("spriteMouthTile-wide")));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey("spriteFrameTile-2")));
    await tester.tap(find.byKey(const ValueKey("spriteFrameTile-2")));
    await tester.pumpAndSettle();
    expect(get().layers.single.mouths[MouthShape.wide], "wide");
    expect(get().layers.single.actionNamed("wide")!.framesFor(SpriteFacing.front).$1, [2]);
    expect(c.spriteShapeChoosing("mouth"), isNull, reason: "chosen once");
    // Back to the body.
    await tester.ensureVisible(find.byKey(const ValueKey("spritePart-stakey")));
    await tester.tap(find.byKey(const ValueKey("spritePart-stakey")));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("spriteWalkGroup")), findsOneWidget);
  });

  for (var scale in [1.0, 1.5]) {
    testWidgets("every new control fits 300 wide at text x$scale", semanticsEnabled: false, (tester) async {
      SharedPreferences.setMockInitialValues({});
      CanvasSection.openAll = true;
      addTearDown(() => CanvasSection.openAll = false);
      var e = _body().withLayer(_mouth(mouths: {MouthShape.open: "open"}).copyWith(spoken: const [(frame: 2, shape: MouthShape.open)]));
      var c = CanvasController(CanvasDocument(frames: 96).addElement(e));
      addTearDown(c.dispose);
      c.selectOnly("stakey");
      c.startWalk("stakey");
      setTestScreen(tester, const Size(900, 6000));
      Future<void> show() async {
        await tester.pumpWidget(canvasApp(MediaQuery(
            data: MediaQueryData(size: const Size(900, 6000), textScaler: TextScaler.linear(scale)),
            child: SizedBox(width: 300, child: designSidebar(c)))));
        await tester.pumpAndSettle();
      }

      await show();
      expect(find.byKey(const ValueKey("spriteWalkArrive")), findsOneWidget);
      // The voice's card as wide as the panel's settings, not squeezed.
      expect(tester.getSize(find.byKey(const ValueKey("spriteVoiceSection"))).width, greaterThan(240));
      c.showSpriteLayer("stakey", "mouth");
      await show();
      expect(find.byKey(const ValueKey("spriteMouthTile-tongue")), findsOneWidget);
      expect(find.byKey(const ValueKey("spritePlaceX")), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group("drawn frames", () {
    late Directory root;
    setUp(() {
      root = Directory.systemTemp.createTempSync("sprite_drawn");
      CanvasStorage.rootOverride = root.path;
      CanvasLibrary.resetForTest();
    });
    tearDown(() {
      CanvasStorage.rootOverride = null;
      root.deleteSync(recursive: true);
    });

    String drawing(String colour) => '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 60 72">'
        '<path d="M10,10 L50,10 C55,30 55,40 50,62 L10,62 Z" fill="$colour" stroke="#000000" '
        'stroke-width="3" stroke-linecap="round"/></svg>';

    test("written back as SVG, it reads in as it was", () {
      var read = importSvg(drawing("#ff8800"))!;
      var back = importSvg(vectorSvg(read.viewBox, read.shapes))!;
      expect(back.viewBox, read.viewBox);
      expect(back.shapes.length, 1);
      var (a, b) = (read.shapes.single, back.shapes.single);
      expect(b.fill, a.fill);
      expect((b.stroke, b.strokeWidth, b.cap), (a.stroke, a.strokeWidth, a.cap));
      expect(b.paths.single.closed, isTrue);
      expect([for (var n in b.paths.single.nodes) n.point], [for (var n in a.paths.single.nodes) n.point]);
      expect([for (var n in b.paths.single.nodes) n.outHandle], [for (var n in a.paths.single.nodes) n.outHandle]);
      var hidden = VectorShape(paths: a.paths, fill: a.fill, hidden: true);
      expect(vectorSvg(read.viewBox, [hidden]), isNot(contains("<path")), reason: "a hidden shape is left out");
    });

    test("a frame copied or taken out: the animations follow", () {
      var s = SpriteElement(const ElementBase(id: "s"),
          vectorFrames: const ["a", "b", "c"],
          sheetW: 60,
          sheetH: 72,
          actions: const [
            SpriteAction("idle", frames: {SpriteFacing.front: [0, 2]}, blink: [1]),
          ]);
      var copied = spriteWithFrameCopied(s, 0);
      expect(copied.vectorFrames, ["a", "a", "b", "c"]);
      expect(copied.actions.single.frames[SpriteFacing.front], [0, 3]);
      expect(copied.actions.single.blink, [2]);
      var removed = spriteWithFrameRemoved(s, 0);
      expect(removed.vectorFrames, ["b", "c"]);
      expect(removed.actions.single.frames[SpriteFacing.front], [1]);
      expect(removed.actions.single.blink, [0]);
      expect(spriteWithFrameRemoved(removed.copyWith(vectorFrames: const ["b"]), 0).vectorFrames, ["b"],
          reason: "the last drawing stays");
    });

    test("names: numbers and blinks", () {
      var got = drawingNames(["01-idle.svg", "02-idle-blink.svg", "walk-1.svg", "walk_2.svg", "scrollBlink.svg", "blink.svg"]);
      expect(got.map((n) => (n.action, n.blink)), [
        ("idle", false),
        ("idle", true),
        ("walk", false),
        ("walk", false),
        ("scroll", true),
        ("idle", true),
      ]);
    });

    test("made to talk from a folder: animations by name, a mouth by shape", () async {
      var dir = Directory("${root.path}/stakey")..createSync();
      Directory("${dir.path}/body").createSync();
      Directory("${dir.path}/mouth").createSync();
      for (var (name, colour) in [("idle", "#ff0000"), ("idle-blink", "#ff0001"), ("walk-1", "#00ff00"), ("walk-2", "#00ff01")]) {
        File("${dir.path}/body/$name.svg").writeAsStringSync(drawing(colour));
      }
      for (var shape in ["rest", "open", "closed", "wide"]) {
        File("${dir.path}/mouth/$shape.svg").writeAsStringSync(drawing("#000000"));
      }
      var (made, said) = await spriteFromFolder(const SpriteElement(ElementBase(id: "stakey")), dir.path);
      expect(made, isNotNull, reason: said);
      expect(made!.vectorFrames.length, 4);
      expect((made.sheetW, made.sheetH), (60, 72));
      expect(made.action, "idle");
      expect(made.actionNamed("idle")!.frames[SpriteFacing.front], [0]);
      expect(made.actionNamed("idle")!.blink, [1]);
      expect(made.actionNamed("walk")!.frames[SpriteFacing.front], [2, 3]);
      var mouth = made.layers.single;
      expect(mouth.isMouth, isTrue);
      expect(mouth.action, "rest");
      expect(mouth.mouths[MouthShape.open], "open");
      expect(mouth.mouths[MouthShape.wide], "wide");
      expect(said, contains("4 drawings"));
      expect((await spriteFromFolder(made, root.path)).$1, isNull, reason: "no drawings there");
    });


    test("onion skin: the frames either side, by its animation", () {
      var s = SpriteElement(const ElementBase(id: "s"),
          vectorFrames: const ["a", "b", "c", "d", "e"],
          sheetW: 10,
          sheetH: 10,
          action: "walk",
          actions: const [
            SpriteAction("idle", frames: {SpriteFacing.front: [0]}),
            SpriteAction("walk", frames: {SpriteFacing.front: [4, 2, 3]}),
            SpriteAction("wave", frames: {SpriteFacing.front: [1, 2]}, loop: false),
          ]);
      expect(onionFrames(s, 2), (4, 3), reason: "in walk, the one picked");
      expect(onionFrames(s, 4), (3, 2), reason: "walk loops round");
      expect(onionFrames(s, 1), (null, 2), reason: "wave does not");
      expect(onionFrames(s, 0), (null, 1), reason: "a lone frame: the ones numbered either side");
    });

    test("onion skin drawn: before red, after blue, its own frame a faint grey ghost", () async {
      ui.Picture bar(double left) {
        var r = ui.PictureRecorder();
        Canvas(r).drawRect(Rect.fromLTWH(left, 0, 10, 10), Paint()..color = const Color(0xFF000000));
        return r.endRecording();
      }

      var images = _Drawings({for (var (i, id) in ["a", "b", "c"].indexed) id: CanvasVector(bar(i * 10.0), const Size(30, 10))});
      var s = SpriteElement(const ElementBase(id: "s"),
          vectorFrames: const ["a", "b", "c"],
          sheetW: 30,
          sheetH: 10,
          actions: const [SpriteAction("idle", frames: {SpriteFacing.front: [0, 1, 2]}, loop: false)],
          action: "idle");
      Future<List<Color>> drawn({required bool editing}) async {
        var r = ui.PictureRecorder();
        paintSprite(Canvas(r), const Rect.fromLTWH(0, 0, 30, 10), s, 0, images: images, editing: editing);
        var img = await r.endRecording().toImage(30, 10);
        var data = (await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
        Color at(int x) => Color.fromARGB(
            data.getUint8(x * 4 + 3), data.getUint8(x * 4), data.getUint8(x * 4 + 1), data.getUint8(x * 4 + 2));
        return [at(5), at(15), at(25)];
      }

      spriteOnionOf = (e) => (part: "s", before: 0, after: 2, own: 1);
      addTearDown(() => spriteOnionOf = null);
      var [left, middle, right] = await drawn(editing: true);
      expect(left.a, closeTo(0.6, 0.02));
      expect(left.r, closeTo(onionBefore.r, 0.02));
      expect(left.b, closeTo(onionBefore.b, 0.02));
      expect(middle.a, closeTo(0x55 / 255, 0.02), reason: "the frame being drawn only a faint ghost");
      expect(middle.r, closeTo(onionGhost.r, 0.02));
      expect(right.a, closeTo(0.6, 0.02));
      expect(right.b, closeTo(onionAfter.b, 0.02));
      var played = await drawn(editing: false);
      expect(played[0], const Color(0xFF000000), reason: "an export draws it as it is");
    });


    VectorElement box(String id, String name, Rect at, {Color fill = const Color(0xFF00AA00)}) => VectorElement(
        ElementBase(id: id, name: name, x: at.left, y: at.top, width: at.width, height: at.height),
        viewBox: Rect.fromLTWH(0, 0, at.width / 2, at.height / 2),
        shapes: [
          VectorShape(fill: fill, paths: [
            VectorPath([
              const VectorNode(0, 0),
              VectorNode(at.width / 2, 0),
              VectorNode(at.width / 2, at.height / 2),
              VectorNode(0, at.height / 2)
            ], closed: true)
          ])
        ]);

    test("a frame moved to another place: every animation keeps its drawings", () {
      var s = const SpriteElement(ElementBase(id: "s"),
          vectorFrames: ["a", "b", "c", "d"],
          sheetW: 10,
          sheetH: 10,
          actions: [
            SpriteAction("idle", frames: {SpriteFacing.front: [0, 1]}, blink: [2]),
            SpriteAction("walk", frames: {SpriteFacing.front: [3]}),
          ]);
      // Frame 2 ("b", a copy of the first, say) moved to the end.
      var moved = spriteWithFrameMoved(s, 1, 3);
      expect(moved.vectorFrames, ["a", "c", "d", "b"]);
      List<String> drawingsOf(SpriteElement e, String name) =>
          [for (var i in e.actionNamed(name)!.frames[SpriteFacing.front]!) e.vectorFrames[i]];
      expect(drawingsOf(moved, "idle"), ["a", "b"]);
      expect(drawingsOf(moved, "walk"), ["d"]);
      expect(moved.vectorFrames[moved.actionNamed("idle")!.blink.single], "c");
      expect(spriteWithFrameMoved(s, 0, 0), same(s));
      expect(spriteWithFrameMoved(s, 0, 9), same(s), reason: "nowhere to go");
    });

    test("names: facings, animations, blinks", () {
      expect([for (var n in ["Front", "Back", "Side", "Walk 1", "walk-side-2", "Idle blink", "03-Wave"]) frameNameOf(n)], [
        (action: "idle", facing: SpriteFacing.front, blink: false),
        (action: "idle", facing: SpriteFacing.back, blink: false),
        (action: "idle", facing: SpriteFacing.right, blink: false),
        (action: "Walk", facing: SpriteFacing.front, blink: false),
        (action: "walk", facing: SpriteFacing.right, blink: false),
        (action: "Idle", facing: SpriteFacing.front, blink: true),
        (action: "Wave", facing: SpriteFacing.front, blink: false),
      ]);
      var (actions, faces) = withFramesNamed(const [], ["Front", "Back", "Side", "Idle blink", "Walk 1", "Walk 2"], 0);
      expect(faces, isTrue);
      expect(actions.map((a) => a.name), ["idle", "Walk"]);
      expect(actions.first.frames, {SpriteFacing.front: [0], SpriteFacing.back: [1], SpriteFacing.right: [2]});
      expect(actions.first.blink, [3]);
      expect(actions.last.frames[SpriteFacing.front], [4, 5]);
    });

    test("drawings on the canvas made a sprite's frames: sized against each other, one undo", () async {
      var c = CanvasController(CanvasDocument(frames: 24, elements: [
        const SpriteElement(ElementBase(id: "s", name: "Stakey", x: 0, y: 0, width: 50, height: 50)),
        box("f", "Front", const Rect.fromLTWH(100, 100, 100, 200)),
        box("b", "Back", const Rect.fromLTWH(300, 100, 100, 200)),
        box("d", "Side", const Rect.fromLTWH(500, 150, 60, 150)),
      ]));
      addTearDown(c.dispose);
      expect(await c.framesFromDrawings("s", "s", ["f", "b", "d"]), isNull);
      var e = c.document.elementById("s") as SpriteElement;
      expect(e.vectorFrames.length, 3);
      expect((e.sheetW, e.sheetH), (100, 200), reason: "the biggest drawing's size");
      expect(e.directions, isTrue);
      expect(e.actionNamed("idle")!.frames,
          {SpriteFacing.front: [0], SpriteFacing.back: [1], SpriteFacing.right: [2]});
      expect((e.x, e.y, e.width, e.height), (100, 100, 100, 200), reason: "where the first drawing was, as big");
      expect(c.document.elementById("f"), isNull, reason: "the drawings taken off the canvas");
      // The side, smaller, stands on the frame's bottom in its middle.
      var side = importSvg(utf8.decode((await CanvasMedia.load(MediaKind.vector, e.vectorFrames[2]))!))!;
      expect(shapesBounds(side.shapes), const Rect.fromLTWH(20, 50, 60, 150));
      c.undo();
      expect(c.document.elementById("f"), isNotNull, reason: "one undo step");
      expect((c.document.elementById("s") as SpriteElement).hasFrames, isFalse);
    });

    test("a mouth drawn over the sprite: placed where it was drawn, its shapes found by name", () async {
      var body = const SpriteElement(ElementBase(id: "s", x: 0, y: 0, width: 200, height: 400),
          vectorFrames: ["x"], sheetW: 200, sheetH: 400, actions: [SpriteAction("idle", frames: {SpriteFacing.front: [0]})],
          layers: [SpriteElement(ElementBase(id: "m", name: "Mouth"))]);
      var c = CanvasController(CanvasDocument(frames: 24, elements: [
        body,
        box("r", "Rest", const Rect.fromLTWH(80, 150, 40, 10)),
        box("o", "Open", const Rect.fromLTWH(85, 140, 30, 30)),
        box("w", "Wide", const Rect.fromLTWH(70, 140, 60, 30)),
      ]));
      addTearDown(c.dispose);
      expect(await c.framesFromDrawings("s", "m", ["r", "o", "w"], takeOff: false), isNull);
      var m = (c.document.elementById("s") as SpriteElement).layerById("m")!;
      expect(m.vectorFrames.length, 3);
      expect(m.mouths[MouthShape.open], "Open");
      expect(m.mouths[MouthShape.wide], "Wide");
      expect(m.place!.left, closeTo(0.35, 1e-9));
      expect(m.place!.width, closeTo(0.3, 1e-9), reason: "60 of the sprite's 200 across");
      expect(c.document.elementById("r"), isNotNull, reason: "left on the canvas when asked");
      expect(placedIn(m, const Rect.fromLTWH(0, 0, 200, 400)).left, closeTo(70, 1e-9));
      expect(placedIn(m, const Rect.fromLTWH(0, 0, 200, 400), mirrored: true).left, closeTo(70, 1e-9),
          reason: "in the middle, turned or not");
      var back = elementFromJson((c.document.elementById("s") as SpriteElement).toJson()) as SpriteElement;
      expect(back.layerById("m")!.place, m.place);
    });


    test("a mouth placed for the side apart, and not drawn from behind", () async {
      ui.Picture dot() {
        var r = ui.PictureRecorder();
        Canvas(r).drawRect(const Rect.fromLTWH(0, 0, 10, 10), Paint()..color = const Color(0xFF000000));
        return r.endRecording();
      }

      var images = _Drawings({"m": CanvasVector(dot(), const Size(10, 10))});
      var mouth = const SpriteElement(ElementBase(id: "mo", name: "Mouth"),
          vectorFrames: ["m"], sheetW: 10, sheetH: 10,
          actions: [SpriteAction("rest", frames: {SpriteFacing.front: [0]})], action: "rest",
          mouths: {MouthShape.rest: "rest"},
          place: Rect.fromLTWH(0.4, 0.4, 0.2, 0.2), placeSide: Rect.fromLTWH(0.7, 0.4, 0.2, 0.2));
      expect(placedIn(mouth, const Rect.fromLTWH(0, 0, 100, 100), facing: SpriteFacing.right).left, 70);
      expect(placedIn(mouth, const Rect.fromLTWH(0, 0, 100, 100), facing: SpriteFacing.left, mirrored: true).left, closeTo(10, 1e-9),
          reason: "facing left, the side place mirrored");
      expect((elementFromJson(mouth.toJson()) as SpriteElement).placeSide, mouth.placeSide);
      Future<bool> inked(SpriteFacing facing, int x) async {
        var body = SpriteElement(const ElementBase(id: "b"),
            vectorFrames: const ["none"], sheetW: 10, sheetH: 10, directions: true, facing: facing,
            actions: const [SpriteAction("idle", frames: {SpriteFacing.front: [0]})], action: "idle", layers: [mouth]);
        var r = ui.PictureRecorder();
        paintSprite(Canvas(r), const Rect.fromLTWH(0, 0, 100, 100), body, 0, images: images, editing: true);
        var img = await r.endRecording().toImage(100, 100);
        var data = (await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
        return data.getUint8((50 * 100 + x) * 4 + 3) > 0;
      }

      expect(await inked(SpriteFacing.front, 50), isTrue);
      expect(await inked(SpriteFacing.right, 80), isTrue, reason: "on the side of the face");
      expect(await inked(SpriteFacing.right, 50), isFalse);
      expect(await inked(SpriteFacing.back, 50), isFalse, reason: "no mouth seen from behind");
    });

    test("the stock mouths: nine drawings that read, a Mouth on the face with every shape", () async {
      for (var svg in stockMouths.values) {
        expect(importSvg(svg)?.shapes, isNotEmpty);
      }
      var c = CanvasController(CanvasDocument(frames: 24, elements: [
        const SpriteElement(ElementBase(id: "s", width: 200, height: 400), vectorFrames: ["x"], sheetW: 200, sheetH: 400),
      ]));
      addTearDown(c.dispose);
      expect(await c.addStockMouths("s"), isNull);
      var e = c.document.elementById("s") as SpriteElement;
      var m = e.mouthLayer!;
      expect(m.vectorFrames.length, 18, reason: "each shape from the front and from the side");
      expect(m.actionNamed("wide")!.frames[SpriteFacing.right], [9 + MouthShape.wide.index]);
      expect(m.mouths.length, MouthShape.values.length);
      expect(m.action, "rest");
      expect(m.place!.width, closeTo(0.24, 1e-9));
      expect(c.spriteLayerShown("s"), m.id, reason: "shown in the panel to edit");
      // Again, on the same layer: its frames replaced, its place kept.
      c.replaceElement(e.withLayer(m.copyWith(place: const Rect.fromLTWH(0.1, 0.1, 0.2, 0.1))));
      await c.addStockMouths("s", partId: m.id);
      var again = (c.document.elementById("s") as SpriteElement).layers;
      expect(again.length, 1);
      expect(again.single.place, const Rect.fromLTWH(0.1, 0.1, 0.2, 0.1));
    });

    test("kept for other canvases: once by name, with the voice its channel speaks with", () async {
      ElementPresetStore.instance.forget();
      addTearDown(ElementPresetStore.instance.forget);
      var e = _body().copyWith(voice: const SpeechSpec(voice: "old"));
      var c = CanvasController(CanvasDocument(frames: 24, elements: [
        e,
        AudioElement(const ElementBase(id: "v", visible: false),
            clip: const MediaClip(timed: true, channel: "snd-stakey", playlist: [MediaSource(assetId: "a", length: 1)])),
      ]));
      addTearDown(c.dispose);
      c.setSpeech("snd-stakey", const SpeechSpec(voice: "aiden", voiceName: "Aiden"));
      await keepCharacter(c, e);
      await keepCharacter(c, e);
      expect(savedCharacters().length, 1, reason: "kept again, updated");
      var kept = elementFromJson({...keptNamed(e.name)!.element, "id": "k"}) as SpriteElement;
      expect(kept.voice?.voice, "aiden", reason: "the voice as its Speech device has it");
    });


    test("a mouth's frame opened on the canvas: moved, sized, turned and saved as its place; or cancelled", () async {
      var art = await CanvasMedia.saveVector(utf8.encode(drawing("#ff0000")));
      var mouth = SpriteElement(const ElementBase(id: "mo", name: "Mouth"),
          vectorFrames: [art!], sheetW: 60, sheetH: 72,
          actions: const [SpriteAction("rest", frames: {SpriteFacing.front: [0]})], action: "rest",
          place: const Rect.fromLTWH(0.4, 0.4, 0.2, 0.2));
      var body = SpriteElement(const ElementBase(id: "s", x: 0, y: 0, width: 200, height: 200),
          vectorFrames: [art], sheetW: 60, sheetH: 72,
          actions: const [SpriteAction("idle", frames: {SpriteFacing.front: [0]})], action: "idle", layers: [mouth]);
      var c = CanvasController(CanvasDocument(frames: 24, elements: [body]));
      addTearDown(c.dispose);
      expect(await c.editSpriteFrame("s", "mo", 0), isNull);
      var f = c.spriteFrameEditing!;
      expect(c.document.elementById("s")!.locked, isTrue, reason: "held still while its frame is open");
      expect(c.selection, {f.vector}, reason: "a layer's frame picked, to move with its handles");
      expect(c.vectorEditing, isNull);
      var v = c.document.elementById(f.vector) as VectorElement;
      expect(v.x + v.width / 2, closeTo(100, 1e-6), reason: "where it is drawn, on the face");
      // Moved right, made bigger and turned.
      c.replaceElement(v.rebase(v.base.copyWith(x: v.x + 20, width: v.width * 2, height: v.height * 2, rotation: 15)));
      await c.finishSpriteFrameEdit();
      var after = c.document.elementById("s") as SpriteElement;
      var placed = after.layerById("mo")!;
      expect(c.document.elementById(f.vector), isNull);
      expect(after.locked, isFalse);
      expect(after.opacity, 1);
      expect(placed.place!.left, closeTo((v.x + 20) / 200, 1e-6));
      expect(placed.place!.width, closeTo(v.width * 2 / 200, 1e-6));
      expect(placed.turn, closeTo(15, 1e-9));
      expect(c.selection, {"s"});
      // Opened again and cancelled: as it was.
      await c.editSpriteFrame("s", "mo", 0);
      var g = c.spriteFrameEditing!;
      var w = c.document.elementById(g.vector) as VectorElement;
      c.replaceElement(w.rebase(w.base.copyWith(x: 0)));
      c.cancelSpriteFrameEdit();
      var kept = c.document.elementById("s") as SpriteElement;
      expect(kept.layerById("mo")!.place, placed.place);
      expect(kept.layerById("mo")!.vectorFrames, placed.vectorFrames);
      expect(kept.locked, isFalse);
      expect(c.document.elementById(g.vector), isNull);
      expect(c.spriteFrameEditing, isNull);
    });


    test("a sprite drawn from nothing: a blank frame on the canvas, saved as its first; nothing drawn, nothing kept", () async {
      var c = CanvasController(CanvasDocument(frames: 24, elements: [
        const SpriteElement(ElementBase(id: "s", name: "Stakey", x: 10, y: 20, width: 300, height: 400),
            layers: [SpriteElement(ElementBase(id: "mo", name: "Mouth"))]),
      ]));
      addTearDown(c.dispose);
      VectorShape square(double size) => VectorShape(fill: const Color(0xFF00AA00), paths: [
            VectorPath([const VectorNode(0, 0), VectorNode(size, 0), VectorNode(size, size), VectorNode(0, size)],
                closed: true)
          ]);
      // Nothing drawn: let go.
      expect(await c.drawNewSpriteFrame("s", "s"), isNull);
      await c.finishSpriteFrameEdit();
      expect((c.document.elementById("s") as SpriteElement).hasFrames, isFalse);
      expect(c.document.elements.whereType<VectorElement>(), isEmpty);
      // Drawn: its first frame, as big as the sprite, with idle to play it.
      await c.drawNewSpriteFrame("s", "s");
      var f = c.spriteFrameEditing!;
      expect(f.fresh, isTrue);
      expect(c.vectorEditing, f.vector, reason: "open to draw on");
      var v = c.document.elementById(f.vector) as VectorElement;
      expect((v.x, v.y, v.width, v.height), (10, 20, 300, 400));
      // Drawn past the sprite's box on both sides: kept whole, the sprite
      // made as big as the drawing, where it was drawn.
      c.replaceElement(v.copyWith(shapes: [
        VectorShape(fill: const Color(0xFF00AA00), paths: const [
          VectorPath([VectorNode(-100, -40), VectorNode(400, -40), VectorNode(400, 460), VectorNode(-100, 460)],
              closed: true)
        ])
      ]));
      await c.finishSpriteFrameEdit();
      var e = c.document.elementById("s") as SpriteElement;
      expect(e.vectorFrames.length, 1);
      var drawn = 500 * 1.06;
      expect(e.sheetW, closeTo(drawn, 1));
      expect(e.width, closeTo(drawn, 1e-6));
      expect(e.x, closeTo(10 - 100 - 15, 1e-6), reason: "where the drawing started");
      var saved = importSvg(utf8.decode((await CanvasMedia.load(MediaKind.vector, e.vectorFrames.first))!))!;
      expect(shapesBounds(saved.shapes)!.left, closeTo(15, 1e-6), reason: "the whole drawing kept");
      expect(e.actionNamed("idle")!.frames[SpriteFacing.front], [0]);
      expect(c.spriteFramePicked("s"), 0);
      expect(e.locked, isFalse);
      // The next: added after it, the first shown in red under it.
      await c.drawNewSpriteFrame("s", "s");
      expect(spriteOnionOf?.call(c.document.elementById("s") as SpriteElement), (part: "s", before: 0, after: null, own: null));
      var next = c.document.elementById(c.spriteFrameEditing!.vector) as VectorElement;
      c.replaceElement(next.copyWith(shapes: [square(50)]));
      await c.finishSpriteFrameEdit();
      expect((c.document.elementById("s") as SpriteElement).vectorFrames.length, 2);
      // A mouth drawn from nothing: on the face, kept there.
      await c.drawNewSpriteFrame("s", "mo");
      var m = c.document.elementById(c.spriteFrameEditing!.vector) as VectorElement;
      expect(m.width, lessThan((c.document.elementById("s") as SpriteElement).width * 0.3),
          reason: "mouth-sized, on the face");
      c.replaceElement(m.copyWith(shapes: [square(40)]));
      await c.finishSpriteFrameEdit();
      var mouth = (c.document.elementById("s") as SpriteElement).layerById("mo")!;
      expect(mouth.vectorFrames.length, 1);
      expect((mouth.sheetW, mouth.sheetH), (120, 80));
      expect(mouth.place!.width, closeTo(0.24, 1e-6));
    });

    test("a frame edited in the Vector editor is kept as a new drawing", () async {
      var first = await CanvasMedia.saveVector(utf8.encode(drawing("#ff0000")));
      var second = await CanvasMedia.saveVector(utf8.encode(drawing("#00ff00")));
      var s = SpriteElement(const ElementBase(id: "s", x: 100, y: 50, width: 60, height: 72, opacity: 0.8),
          vectorFrames: [first!, second!],
          sheetW: 60,
          sheetH: 72,
          actions: const [SpriteAction("idle", frames: {SpriteFacing.front: [0, 1]})]);
      var c = CanvasController(CanvasDocument(frames: 24).addElement(s));
      addTearDown(c.dispose);
      expect(await c.editSpriteFrame("s", "s", 1), isNull);
      var v = c.document.elementById(c.vectorEditing!) as VectorElement;
      expect(v.shapes!.single.fill, const Color(0xFF00FF00), reason: "the frame's own drawing");
      expect((v.x, v.y, v.width, v.height), (100, 50, 60, 72), reason: "over the sprite");
      expect(c.document.elementById("s")!.opacity, closeTo(0.48, 1e-9), reason: "the sprite seen faintly beneath");
      expect(spriteOnionOf?.call(c.document.elementById("s") as SpriteElement), (part: "s", before: 0, after: null, own: 1),
          reason: "its frames either side shown under the drawing");
      // Recoloured, then finished by leaving the editor.
      c.replaceElement(v.copyWith(shapes: [v.shapes!.single.copyWith(fill: const Color(0xFF0000FF))]));
      c.editVector(null);
      await c.finishSpriteFrameEdit();
      var after = c.document.elementById("s") as SpriteElement;
      expect(c.document.elementById(v.id), isNull, reason: "the drawing taken off the canvas");
      expect(after.opacity, 0.8);
      expect(spriteOnionOf?.call(after), isNull, reason: "no onion skin once finished");
      expect(after.vectorFrames.first, first);
      expect(after.vectorFrames[1], isNot(second));
      var saved = await CanvasMedia.load(MediaKind.vector, after.vectorFrames[1]);
      expect(importSvg(utf8.decode(saved!))!.shapes.single.fill, const Color(0xFF0000FF));
    });

    // Closing Bison Relay while drawing a frame must not leave the drawing as
    // a loose vector element beside a faded, locked sprite: the drawing is
    // marked with its frame, and a canvas opens with it still open.
    test("a frame open when the canvas closed is open again when it opens", () async {
      var c = CanvasController(CanvasDocument(frames: 24, elements: [
        const SpriteElement(ElementBase(id: "s", name: "Bodie", x: 10, y: 20, width: 300, height: 400)),
      ]));
      addTearDown(c.dispose);
      await c.drawNewSpriteFrame("s", "s");
      var f = c.spriteFrameEditing!;
      var v = c.document.elementById(f.vector) as VectorElement;
      c.replaceElement(v.copyWith(shapes: [
        VectorShape(fill: const Color(0xFF00AA00), paths: const [
          VectorPath([VectorNode(0, 0), VectorNode(100, 0), VectorNode(100, 100), VectorNode(0, 100)], closed: true)
        ])
      ]));
      CanvasDocument reopened() =>
          CanvasDocument.fromJson(jsonDecode(jsonEncode(c.document.toJson())) as Map<String, dynamic>);
      var saved = reopened();
      expect((saved.elementById("s") as SpriteElement).locked, isTrue, reason: "saved held still");

      var d = CanvasController(const CanvasDocument());
      addTearDown(d.dispose);
      d.load(saved);
      var g = d.spriteFrameEditing;
      expect(g, isNotNull, reason: "the frame still open");
      expect((g!.sprite, g.part, g.frame, g.vector, g.fresh, g.opacity, g.locked),
          ("s", "s", 0, f.vector, true, 1.0, false));
      expect(d.vectorEditing, f.vector, reason: "open to draw on, as it was");
      var kept = d.document.elementById(f.vector) as VectorElement;
      expect((kept.width, kept.height), (v.width, v.height), reason: "the frame's box, not fitted round the drawing");
      await d.finishSpriteFrameEdit();
      var e = d.document.elementById("s") as SpriteElement;
      expect(e.vectorFrames.length, 1, reason: "saved into the sprite");
      expect((e.opacity, e.locked), (1.0, false));
      expect(d.document.elements.whereType<VectorElement>(), isEmpty);

      // Its sprite gone: an ordinary drawing, unmarked.
      var orphan = saved.removeElement("s");
      var o = CanvasController(const CanvasDocument());
      addTearDown(o.dispose);
      o.load(orphan);
      expect(o.spriteFrameEditing, isNull);
      expect(o.document.elementById(f.vector)!.base.frameOf, isEmpty);
      c.cancelSpriteFrameEdit();
    });

    // Drawing a frame opens one bar on one line over the canvas: the frame,
    // the tools and their settings, Cancel, Save -- not one bar for the
    // frame, one for the pen and a third for the drawing's tools.
    testWidgets("a frame being drawn has one bar on one line, saying the tool", semanticsEnabled: false, (tester) async {
      var c = CanvasController(CanvasDocument(elements: [
        const SpriteElement(ElementBase(id: "s", name: "Bodie", width: 300, height: 400)),
      ]));
      addTearDown(c.dispose);
      await tester.runAsync(() => c.drawNewSpriteFrame("s", "s"));
      c.vectorTool = VectorTool.pen;
      for (var scale in [1.0, 1.3]) {
        await tester.pumpWidget(canvasApp(
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: SizedBox(
                  width: 760,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    SpriteFrameEditBar(controller: c),
                    VectorToolHint(controller: c),
                  ])),
            )));
        await tester.pump();
        expect(find.byKey(const ValueKey("vectorToolHint")), findsNothing, reason: "the frame's bar says it");
        var bar = tester.getSize(find.byKey(const ValueKey("spriteFrameEditBar")));
        expect(bar.height, lessThan(48 * scale), reason: "one line at text x$scale");
        // The drawing's tools in the frame's own bar: one bar, not two.
        expect(
            find.descendant(
                of: find.byKey(const ValueKey("spriteFrameEditBar")),
                matching: find.byKey(const ValueKey("vectorQuickTool-pen"))),
            findsOneWidget);
        expect(find.byKey(const ValueKey("spriteFrameEditSave")), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.byKey(const ValueKey("vectorQuickTool-select")));
      await tester.pump();
      expect(c.vectorTool, VectorTool.select);
      c.cancelSpriteFrameEdit();
    });
  });
}

/// _Drawings hands the painter ready drawings by id.
class _Drawings extends CanvasImageSource {
  final Map<String, CanvasVector> drawings;
  _Drawings(this.drawings);

  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) => null;

  @override
  CanvasVector? resolveVector(String assetId) => drawings[assetId];
}
