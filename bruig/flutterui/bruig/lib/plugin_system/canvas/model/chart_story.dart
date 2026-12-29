import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/chart_play.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';

// chart_story.dart is a chart told by its narration: a step per script line
// ("Spurs climbed six places" lights Spurs), each taken as its line is
// spoken, so the timing is the voice's, not keyframes. A camera aimed at
// "what the narration names" follows (camera_aim.dart). chartShownAt works
// out every way a chart steps or plays, so renderer and camera agree.

/// narrationStarts is the frame in [doc]'s scene where each narration line
/// starts: each line's first word in the first Speech clip's joined take.
/// Empty where there is none.
List<int> narrationStarts(CanvasDocument doc) {
  for (var a in doc.elements.whereType<AudioElement>()) {
    var spec = a.clip.mix.speech;
    if (spec == null || !a.clip.timed) continue;
    var asset = a.clip.playlist.firstOrNull?.assetId;
    var joined = spec.takes.where((t) => t.assetId == asset).lastOrNull;
    if (joined == null || joined.words.isEmpty) continue;
    var rate = doc.frameRate;
    var speed = a.clip.speed <= 0 ? 1.0 : a.clip.speed;
    var starts = <int>[];
    var w = 0;
    for (var line in spec.lines) {
      var take = line.take;
      if (take == null) continue;
      if (w >= joined.words.length) break;
      starts.add(a.clip.at + (joined.words[w].start / speed * rate).round());
      w += take.words.length;
    }
    return starts;
  }
  return const [];
}

/// wordStarts is the frame in [doc]'s scene where each of [e]'s steps
/// after the first starts: the first word said, after the step before's,
/// that the step's name or a name it lights begins with. A step whose word
/// is not said waits, and those after it.
List<int> wordStarts(CanvasDocument doc, ChartElement e) {
  String norm(String w) => w.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), "");
  String first(String name) => norm(name.trim().split(RegExp(r'\s+')).first);
  var start = doc.editingMaster ? 0 : doc.startOfScene(doc.at);
  var said = [
    for (var w in doc.words)
      if (w.frame - start >= 0 && w.frame - start <= doc.frames)
        (norm(w.text), w.frame - start)
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  var out = <int>[];
  var from = -1;
  for (var step in e.steps.skip(1)) {
    var keys = {
      for (var name in [step.name, for (var h in step.highlights) h.who])
        if (first(name) case var k when k.isNotEmpty) k
    };
    var at = said.where((w) => w.$2 > from && keys.contains(w.$1)).firstOrNull;
    if (at == null) break;
    out.add(at.$2);
    from = at.$2;
  }
  return out;
}

/// narrationLines is the first Speech clip's script, line by line, or
/// empty.
List<String> narrationLines(CanvasDocument doc) {
  for (var a in doc.elements.whereType<AudioElement>()) {
    var spec = a.clip.mix.speech;
    if (spec == null) continue;
    return [
      for (var l in spec.lines)
        if (l.text.trim().isNotEmpty) l.text.trim()
    ];
  }
  return const [];
}

/// storySteps gives [e] a step per line of [lines], titled with it and
/// lighting the chart names it says, the rest faded. Its steps then follow
/// the narration.
ChartElement storySteps(ChartElement e, List<String> lines) {
  if (lines.isEmpty) return e;
  var names = e.data.categories;
  bool says(String line, String name) =>
      RegExp("(^|[^A-Za-z0-9])${RegExp.escape(name)}(\$|[^A-Za-z0-9])",
              caseSensitive: false)
          .hasMatch(line);
  var steps = [
    for (var (i, line) in lines.indexed)
      ChartStep(
          name: "Line ${i + 1}",
          title: line,
          at: e.sheet?.at ?? "",
          // The chart's own notes stay with the first step, where it stood.
          notes: i == 0 ? e.notes : const [],
          highlights: [
            for (var n in names)
              if (n.trim().isNotEmpty && says(line, n))
                ChartHighlight(reach: ChartReach.one, who: n, fade: true),
          ]),
  ];
  // The chart's own title and lights are the first step's (see stepOf).
  return e
      .showingStep(steps.first)
      .copyWith(steps: steps, stepAt: 0, follow: ChartStepsFollow.speech);
}

/// chartShownAt is [e] on [frame] (and [between] a frame on): at its step,
/// by the timeline's marks, the scenes or the narration, or part-way through
/// its dates.
ChartElement chartShownAt(ChartElement e, CanvasDocument? doc, int frame,
    {double between = 0}) {
  var sheet = doc?.sheetById(e.sheet?.sheet ?? "");
  if (sheet == null || doc == null) return e;
  var rate = doc.frameRate;
  var at = frame + between;
  if (e.steps.length > 1 && e.follow == ChartStepsFollow.marks) {
    // A step from each mark on the timeline (a Stop waits for a click).
    var (k, since) = stepByMarks([
      for (var a in doc.actions)
        if (a.kind == TimelineActionKind.stop ||
            a.kind == TimelineActionKind.pause ||
            a.kind == TimelineActionKind.locator)
          a.frame
    ], e.steps.length, at, rate);
    return chartAtStep(e, sheet, k, since);
  }
  if (e.steps.length > 1 && e.follow == ChartStepsFollow.speech) {
    // A step as each line of the narration starts.
    var starts = _startsOf(doc).narration ??= narrationStarts(doc);
    if (starts.isEmpty) return chartAtStep(e, sheet, 0, double.infinity);
    var (k, since) = stepByMarks(starts, e.steps.length, at, rate);
    return chartAtStep(e, sheet, k, since);
  }
  if (e.steps.length > 1 && e.follow == ChartStepsFollow.words) {
    // A step as the voice says its name.
    var starts = _startsOf(doc).words[e.steps] ??= wordStarts(doc, e);
    var (k, since) = stepByMarks(starts, e.steps.length, at, rate);
    return chartAtStep(e, sheet, k, since);
  }
  if (e.steps.length > 1 && e.follow == ChartStepsFollow.scenes) {
    // A step per scene (or page) it is in, linked copies included.
    var chart = e;
    bool mine(CanvasElement x) =>
        x.id == chart.id ||
        (chart.base.cast.isNotEmpty && x.base.cast == chart.base.cast);
    var inScenes = [
      for (var (i, scene) in doc.allScenes.indexed)
        if ((i == doc.at ? doc.elements : scene.elements).any(mine)) i
    ];
    return chartAtStep(
        e, sheet, stepByScenes(inScenes, doc.at), double.infinity);
  }
  if (e.play > 0) {
    var since = (at - (arrivalEnd(e, rate) ?? 0)) / rate;
    return chartPlaying(e, sheet, since);
  }
  return e;
}

/// _starts is where each document's narration lines start, and each set of
/// steps following its words: found once, not on every frame, and gone
/// with the document. Words are kept by the chart's steps, which a chart
/// keeps through every change but to them.
final _starts = Expando<_Starts>();

class _Starts {
  List<int>? narration;
  final words = Map<List<ChartStep>, List<int>>.identity();
}

_Starts _startsOf(CanvasDocument doc) => _starts[doc] ??= _Starts();
