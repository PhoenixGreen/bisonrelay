import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/chart_play.dart';
import 'package:bruig/plugin_system/canvas/model/chart_story.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_chart_words_test.dart is a chart's steps following the words said
// (ChartStepsFollow.words): each step comes as the recorded voice says its
// name, or a name it lights, in order -- one chart lighting "Dilithium",
// "Falcon" and "SPHINCS" in turn where the crypto video needed three
// copies (the owner's report, 2026-12-09: "chart steps that follow words").

void main() {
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
