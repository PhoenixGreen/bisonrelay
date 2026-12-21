import 'package:bruig/models/snackbar.dart';
import 'support/canvas_app.dart';
import 'package:bruig/plugin_system/canvas/media/speech.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/animation_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_cards.dart'
    show StudioDrop;
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_editing.dart';
import 'package:bruig/plugin_system/canvas/model/chart_play.dart';
import 'package:bruig/plugin_system/canvas/model/chart_story.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';


// canvas_spoken_words_test.dart is a voice-over heard as words: cues named
// by what is said at them, and an element put on the word it belongs to.
//
// whisper itself is the reader's program and is not run here. What is
// checked is everything either side of it: reading what it writes, keeping
// the words, naming cues and tying elements to them. Then a word's cue
// following its word when the voice is heard again, one clip pinned to a
// word, and a chart's steps following the words said.

/// _said is "First we need the hardware", one word every 10 frames from
/// frame 100, then "it costs $300" from frame 200.
List<SpokenWord> _said() => [
      for (var (i, t) in ["First,", "we", "need", "the", "hardware."].indexed)
        SpokenWord(text: t, frame: 100 + i * 10, end: 108 + i * 10),
      for (var (i, t) in ["It", "costs", "\$300."].indexed)
        SpokenWord(text: t, frame: 200 + i * 10, end: 208 + i * 10),
    ];

ShapeElement _arriving(String id, int from) => ShapeElement(ElementBase(
    id: id,
    track: ElementTrack([
      Keyframe(frame: from, values: const {KeyframeChannel.reveal: 0}),
      Keyframe(frame: from + 10, values: const {KeyframeChannel.reveal: 1}),
    ])));

CanvasDocument _doc() => CanvasDocument(
    scenes: [
      CanvasScene(id: "a", frames: 300, elements: [_arriving("price", 10)]),
    ],
    words: _said());

void main() {
  setUpAll(() => CanvasSection.openAll = true);
  tearDownAll(() => CanvasSection.openAll = false);

  test("whisper's words are read, commas and all", () {
    var words = parseHeardWords('start,end,text\n'
        '0,100,""\n'
        '100,310," We\'ve"\n'
        '38480,39100," 8,640"\n'
        '39100,39400," ""quoted"""\n');
    expect([for (var w in words) w.text], ["We've", "8,640", "\"quoted\""],
        reason: "a breath is no word, and a number keeps its comma");
    expect(words[1].start, 38.48);
    expect(words[1].end, 39.1);
  });

  test("a cue is named by what is said from it to the next", () {
    var said = _said();
    expect(saidBetween(said, 100, 200), "First, we need the hardware.");
    expect(saidBetween(said, 200, 1000), "It costs \$300.");
    expect(saidBetween(said, 100, 200, most: 14), "First, we need…");
    expect(saidBetween(said, 0, 90), "", reason: "nothing said there");
    // A cue found at a pause lands just after the voice starts again; the
    // word it lands a moment late for is still its first.
    expect(saidBetween(said, 205, 1000, lead: 8), "It costs \$300.");
    expect(saidBetween(said, 106, 205, lead: 8), "First, we need the hardware.",
        reason: "and the next line's first word is not this one's last");
  });

  test("the words are kept with the document", () {
    var back = CanvasDocument.fromJson(_doc().toJson());
    expect([for (var w in back.words) w.text],
        [for (var w in _said()) w.text]);
    expect(back.words.last.frame, 220);
    expect(const CanvasDocument().toJson().containsKey("words"), isFalse);
  });

  test("an element put on a word arrives as it is said", () {
    var c = CanvasController(_doc());
    addTearDown(c.dispose);
    var price = c.wordsMatching("300").single;
    c.cueOnWord("price", price);
    var cue = c.cues.single;
    expect(cue.name, "\$300.");
    expect(cue.frame, 220);
    var e = c.document.allScenes.single.elements.single;
    expect(e.base.cue, cue.id);
    expect(e.base.track!.keys.first.frame, 220);

    // A second element on the same word shares the cue rather than making
    // another on top of it.
    c.cueOnWord("price", price);
    expect(c.cues.length, 1);
  });

  test("a word is found whatever its case and punctuation", () {
    var c = CanvasController(_doc());
    addTearDown(c.dispose);
    expect([for (var w in c.wordsMatching("HARDWARE")) w.frame], [140]);
    expect(c.wordsMatching(""), isEmpty);
    expect(c.wordInContext(c.wordsMatching("need").single),
        "we need the");
  });

  testWidgets("its arrival's Timing puts it on a word said",
      semanticsEnabled: false, (tester) async {
    CanvasElement price = withOwnSpan(
        ShapeElement(const ElementBase(id: "price")),
        MotionKind.arrive,
        10,
        20,
        24);
    var c = CanvasController(CanvasDocument(
        frameRate: 24,
        scenes: [
          CanvasScene(id: "a", frames: 300, elements: [price])
        ],
        words: _said()));
    addTearDown(c.dispose);
    var own = ownClipOf(price, MotionKind.arrive)!;
    c.selectOnly("price");
    c.pickMotion("price", own.$1.id, placement: own.$2.id);
    setTestScreen(tester, const Size(3000, 420));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeNotifier>(
            create: (c) => ThemeNotifier(doLoad: false)),
        ChangeNotifierProvider<SnackBarModel>(create: (c) => SnackBarModel()),
      ],
      child: MaterialApp(
          // At the larger text the author runs: the find box and its list fit.
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!),
          home: Scaffold(
              body: ListenableBuilder(
                  listenable: c,
                  builder: (context, _) =>
                      AnimationPanel(controller: c, height: 400)))),
    ));
    await tester.pumpAndSettle();

    var drop = find.byKey(const ValueKey("animOnWord"));
    expect(drop, findsOneWidget, reason: "offered with no cues at all");
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey("animWordFind")),
            matching: find.byType(TextField)),
        "300");
    await tester.pump();
    var words = tester.widget<StudioDrop<int>>(drop);
    expect(words.options.skip(1).map((o) => o.$2).single,
        startsWith("costs \$300."),
        reason: "found among every word, said with the one before it");
    words.onChanged(words.options.last.$1);
    await tester.pumpAndSettle();

    expect(c.cues.single.name, "\$300.");
    expect(c.wordQuery, isEmpty, reason: "the search is cleared after");
    var moved = c.document.allScenes.single.elements.single;
    expect(ownSpan(moved, MotionKind.arrive, 24)!.$1, 220);
    c.undo();
    expect(c.cues, isEmpty, reason: "the cue and the move are one step");
    expect(tester.takeException(), isNull);
  });
  _cuesFollowTheVoice();
  _clipsOnWords();
  _chartStepsOnWords();
}

// A word's cue following its word when the voice is heard again
// (wordCueMoves): a line re-recorded, each cue made on a word goes to the
// same word in the new take -- the second "key" to the second "key" -- and
// what is tied to it with it (moveCue).

SpokenWord _w(String text, int frame) =>
    SpokenWord(text: text, frame: frame, end: frame + 8, from: "voice:v");

void _cuesFollowTheVoice() {
  var was = [
    _w("The", 10),
    _w("key", 20),
    _w("is", 30),
    _w("broken.", 40),
    _w("Key", 60),
  ];
  // Said slower: everything later, "broken" with no stop.
  var now = [
    _w("The", 12),
    _w("key", 26),
    _w("is", 40),
    _w("broken", 52),
    _w("key", 80),
  ];

  test("each word's cue to its word, the same time over", () {
    var moves = wordCueMoves(const [
      TimelineCue(id: "a", name: "key", frame: 20),
      TimelineCue(id: "b", name: "Key", frame: 60),
      TimelineCue(id: "c", name: "broken", frame: 40),
    ], was, now);
    expect(moves, {"a": 26, "b": 80, "c": 52});
  });

  test("a cue on no word, or a word no longer said, stays", () {
    var moves = wordCueMoves(
        const [
          TimelineCue(id: "free", frame: 15),
          TimelineCue(id: "gone", name: "is", frame: 30),
        ],
        was,
        [
          for (var w in now)
            if (w.text != "is") w
        ]);
    expect(moves, isEmpty);
  });

  test("said fewer times now, to the nearest saying", () {
    var moves = wordCueMoves(
        const [
          TimelineCue(id: "b", frame: 60),
        ],
        was,
        [
          _w("key", 26),
        ]);
    expect(moves, {"b": 26});
  });
}


// One clip on its own word: a placement's start or end pinned to a cue (the
// run's named moments, words among them), as "On a word" ties a whole
// element. So an exit or an emphasis sits on the word that names it, and
// goes where the cue is dragged.

/// _pinnedDoc is two scenes of 100 frames at 10 a second; the second has a box
/// with one clip, placed at 2 s, pinned (when [pinned]) to cue "w", said
/// at run frame 160 -- 6 s into the second scene.
CanvasDocument _pinnedDoc({bool pinned = true, int cueAt = 160}) {
  var motion = ElementMotion.none
      .withClip(const MotionClip(id: "c", length: 1))
      .withPlacement(ClipPlacement(
          id: "p",
          clip: "c",
          start: 2,
          startPin: pinned
              ? ClipPin(PinKind.marker, target: cueMarkerKey("w"))
              : null));
  return CanvasDocument(
    frameRate: 10,
    scenes: [
      const CanvasScene(id: "one", frames: 100),
      CanvasScene(
          id: "two",
          frames: 100,
          elements: [ShapeElement(ElementBase(id: "box", motion: motion))]),
    ],
    cues: [TimelineCue(id: "w", name: "word", frame: cueAt)],
  ).goToScene(1);
}

void _clipsOnWords() {
  test("a clip pinned to a word starts as it is said, on its scene's clock",
      () {
    expect(motionTimesOf(_pinnedDoc()).span("p")!.start, closeTo(6, 1e-9));
    expect(motionTimesOf(_pinnedDoc(pinned: false)).span("p")!.start, 2,
        reason: "unpinned, where it is put");
  });

  test("the cue dragged, the clip goes with it", () {
    var doc = _pinnedDoc();
    expect(motionTimesOf(doc).span("p")!.start, closeTo(6, 1e-9));
    var moved = doc
        .copyWith(cues: [const TimelineCue(id: "w", name: "word", frame: 130)]);
    expect(motionTimesOf(moved).span("p")!.start, closeTo(3, 1e-9));
  });

  test("the words in a scene are offered, on its own clock", () {
    var doc = _pinnedDoc().copyWith(cues: const [
      TimelineCue(id: "early", frame: 40),
      TimelineCue(id: "w", frame: 160),
    ]);
    expect([for (var (c, f) in cuesInScene(doc)) (c.id, f)], [("w", 60)],
        reason: "a cue in the first scene is not this one's");
  });

  test("pinned on a word: to its cue, or a new one named by it", () {
    var c = CanvasController(_pinnedDoc(pinned: false));
    addTearDown(c.dispose);
    // On the cue already there.
    c.pinOnWord(
        "box", "p", const SpokenWord(text: "word", frame: 160, end: 168));
    expect(c.cues, hasLength(1));
    var p = c.document.elementById("box")!.base.motion.placement("p")!;
    expect(p.startPin, ClipPin(PinKind.marker, target: cueMarkerKey("w")));
    expect(c.spanOf("p")!.start, closeTo(6, 1e-9));

    // A word with no cue gets one; its end pinned there.
    c.pinOnWord(
        "box", "p", const SpokenWord(text: "later.", frame: 185, end: 192),
        end: true);
    expect(c.cues, hasLength(2));
    expect(c.cues.last.name, "later.");
    expect(c.spanOf("p")!.end, closeTo(8.5, 1e-9));
  });
}


// A chart's steps following the words said (ChartStepsFollow.words): each
// step comes as the recorded voice says its name, or a name it lights, in
// order -- one chart lighting "Dilithium", "Falcon" and "SPHINCS" in turn
// rather than three copies of it.

void _chartStepsOnWords() {
  var sheet = DataSheet(id: "s", cells: [
    ["Scheme", "Size"],
    ["Dilithium", "2420"],
    ["Falcon", "666"],
    ["SPHINCS+", "7856"],
  ]);
  ChartStep lights(String name, {String title = ""}) => ChartStep(
      name: title.isEmpty ? name : title,
      highlights: [ChartHighlight(reach: ChartReach.one, who: name)]);
  var chart = ChartElement(const ElementBase(id: "c", width: 600, height: 300),
      type: ChartType.bar,
      sheet: SheetLink("s", sheet.used, labels: 0, series: const [1]),
      data: ChartData.parse(
          "Scheme\tSize\nDilithium\t2420\nFalcon\t666\nSPHINCS+\t7856"),
      steps: [
        const ChartStep(name: "All"),
        lights("Dilithium"),
        lights("Falcon", title: "Step 3"),
        lights("SPHINCS+"),
      ],
      follow: ChartStepsFollow.words.name);
  // Said at frames 20, 50 and 90 ("falcon," with its comma); "Dilithium"
  // said early too, before anything is shown, which counts.
  const words = [
    SpokenWord(text: "Dilithium", frame: 20, end: 30),
    SpokenWord(text: "then", frame: 40, end: 45),
    SpokenWord(text: "falcon,", frame: 50, end: 60),
    SpokenWord(text: "and", frame: 70, end: 75),
    SpokenWord(text: "SPHINCS+", frame: 90, end: 100),
  ];
  CanvasDocument doc({List<SpokenWord> said = words}) => CanvasDocument(
      elements: [chart],
      sheets: [sheet],
      frameRate: 24,
      frames: 240,
      words: said);

  test("each step after the first on its word, in order", () {
    expect(wordStarts(doc(), chart), [20, 50, 90]);
  });

  test("by its name, or the name it lights", () {
    // Step 3 is named "Step 3" but lights Falcon: found by what it lights.
    expect(wordStarts(doc(), chart)[1], 50);
  });

  test("a word not said holds that step and those after", () {
    var said = [
      for (var w in words)
        if (w.text != "falcon,") w
    ];
    expect(wordStarts(doc(said: said), chart), [20]);
  });

  test("the chart lights what was said last", () {
    List<String> lit(int frame) =>
        [for (var h in chartShownAt(chart, doc(), frame).highlights) h.who];
    expect(lit(10), isEmpty, reason: "the first step, before any word");
    expect(lit(80), ["Falcon"], reason: "its change over by then");
    expect(lit(200), ["SPHINCS+"]);
  });
}

