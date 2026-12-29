import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/chart_story.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/camera_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/model/mix.dart';
import 'package:bruig/plugin_system/canvas/model/speech_spec.dart';
import 'package:bruig/plugin_system/canvas/render/camera_aim.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_chart_story_test.dart is a chart told by its narration: a step for
// each line, taken as the line is spoken, lighting the names it says; a
// camera aimed at what the narration names follows. And what chartShownAt
// costs a frame: what does not change between frames is worked out once.

SpeechTake take(String id, List<String> words, double from) =>
    SpeechTake(id, words.length * 0.5, [
      for (var (i, w) in words.indexed)
        (text: w, start: from + i * 0.5, end: from + i * 0.5 + 0.4)
    ]);

void main() {
  var lines = ["Liverpool lead the way", "Spurs climbed six places"];
  var a = take("a", lines[0].split(" "), 0),
      b = take("b", lines[1].split(" "), 0);
  // Joined: the second line's words two seconds after the first's start.
  var joined = SpeechTake("joined", 6, [
    ...a.words,
    for (var w in b.words) (text: w.text, start: w.start + 3, end: w.end + 3),
  ]);
  var spec = SpeechSpec(lines: [
    SpeechLine(lines[0], slots: [a], chosen: 0),
    SpeechLine(lines[1], slots: [b], chosen: 0),
  ], takes: [
    joined
  ], clip: "voice");
  var voice = AudioElement(const ElementBase(id: "voice"),
      clip: MediaClip(
          timed: true,
          at: 24,
          playlist: const [MediaSource(assetId: "joined", name: "Speech")],
          mix: ChannelMix(speech: spec)));
  var sheet = DataSheet(id: "s", cells: [
    ["Club", "Pts"],
    ["Liverpool", "88"],
    ["Arsenal", "79"],
    ["Spurs", "52"],
  ]);
  var chart = ChartElement(
      const ElementBase(id: "c", x: 100, y: 100, width: 1000, height: 500),
      type: ChartType.bar,
      sheet: SheetLink("s", sheet.used, labels: 0, series: const [1]),
      data:
          ChartData.parse("Club\tPts\nLiverpool\t88\nArsenal\t79\nSpurs\t52"));

  test("each line starts where its first word is spoken", () {
    var doc = CanvasDocument(elements: [voice], frameRate: 24);
    expect(narrationStarts(doc), [24, 24 + 72]);
    expect(narrationLines(doc), lines);
  });

  test("a step a line, lighting the names it says, as it is spoken", () {
    var told = storySteps(chart, lines);
    expect(told.steps, hasLength(2));
    expect(told.follow, ChartStepsFollow.speech);
    expect(told.steps[1].title, "Spurs climbed six places");
    expect([for (var h in told.steps[1].highlights) h.who], ["Spurs"]);
    var doc =
        CanvasDocument(elements: [voice, told], sheets: [sheet], frameRate: 24);
    expect(chartShownAt(told, doc, 30).title, lines[0]);
    expect(chartShownAt(told, doc, 24 + 80).title, lines[1]);
  });

  test("a camera aimed at what the narration names follows it", () {
    var told = storySteps(chart, lines);
    var doc =
        CanvasDocument(elements: [voice, told], sheets: [sheet], frameRate: 24);
    expect(aimChoices(told).map((c) => c.$1), contains("lit"));
    var first = chartAimRect(told, "lit", 30, doc)!;
    var second = chartAimRect(told, "lit", 24 + 80, doc)!;
    var spurs = chartAimRect(told, "item:Spurs", 24 + 80, doc)!;
    expect(second, spurs, reason: "the line said Spurs");
    expect(first.center.dx, lessThan(second.center.dx),
        reason: "Liverpool first, then over to Spurs");
    // Saved, the camera keeps its aim.
    var cam =
        const CameraElement(ElementBase(id: "cam"), aim: "c", aimAt: "lit");
    expect(CameraElement.fromJson(cam.props(), cam.base).aimAt, "lit");
  });

  group("a frame costs what changed since the last", () {
    // 50 weeks of 40 clubs: 2,000 rows.
    var rows = [
      ["Week", "Club", "Pts"],
      for (var w = 0; w < 50; w++)
        for (var c = 0; c < 40; c++)
          [
            "W${w.toString().padLeft(2, "0")}",
            "Club $c",
            "${(w * 7 + c) % 97}"
          ],
    ];
    var league = DataSheet(id: "s", cells: rows);
    var link = SheetLink("s", league.used, labels: 1, series: const [2]);
    var steps = [
      for (var i = 0; i < 20; i++)
        ChartStep(name: "Club $i", highlights: [ChartHighlight(who: "Club $i")])
    ];
    var said = [
      for (var i = 0; i < 3000; i++)
        SpokenWord(
            text: i % 150 == 0 ? "club" : "word$i,", frame: i, end: i + 1)
    ];

    CanvasScene scene(ChartElement e) =>
        CanvasScene(id: "a", frames: 4000, elements: [e]);

    // The fastest of three tries: a busy machine slows one try, not all.
    Duration frames(ChartElement e, CanvasDocument doc, int n) {
      chartShownAt(e, doc, 0);
      Duration? best;
      for (var t = 0; t < 3; t++) {
        var clock = Stopwatch()..start();
        for (var f = 0; f < n; f++) {
          chartShownAt(e, doc, 1000 + f);
        }
        if (best == null || clock.elapsed < best) best = clock.elapsed;
      }
      return best!;
    }

    test("steps following the words said: the words read once", () {
      var e = ChartElement(const ElementBase(id: "c"),
          sheet: link, steps: steps, follow: ChartStepsFollow.words);
      var doc =
          CanvasDocument(scenes: [scene(e)], words: said, sheets: [league]);
      // A frame read every word and the sheet again: 4 ms.
      expect(frames(e, doc, 100), lessThan(const Duration(milliseconds: 60)));
      expect(chartShownAt(e, doc, 1000).highlights.single.who, "Club 7",
          reason: "\"club\" said seven times by frame 1,000");
      var fewer = CanvasDocument(
          scenes: [scene(e)], words: said.take(300).toList(), sheets: [league]);
      expect(chartShownAt(e, fewer, 1000).highlights.single.who, "Club 2",
          reason: "another document's words are its own");
    });

    test("playing through its dates: the dates found once", () {
      var e = ChartElement(const ElementBase(id: "c"),
          sheet: link.copyWith(through: 0, sortBy: 2), play: 1);
      var doc = CanvasDocument(scenes: [scene(e)], sheets: [league]);
      // A frame looked for each row's date among those found: 2 ms.
      expect(frames(e, doc, 100), lessThan(const Duration(milliseconds: 60)));
      var changed = DataSheet(id: "s", cells: [
        for (var r in rows) [r[0], r[1], r == rows.first ? r[2] : "1"]
      ]);
      var later = CanvasDocument(scenes: [scene(e)], sheets: [changed]);
      expect(
          chartShownAt(e, later, 2000).data.series.single.values.toSet(), {1},
          reason: "a sheet changed is read again");
    });
  });
}
