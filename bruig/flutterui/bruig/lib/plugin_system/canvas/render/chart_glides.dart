import 'package:flutter/scheduler.dart';

import 'package:bruig/plugin_system/canvas/model/chart_play.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';

// chart_glides.dart is how the editor eases a chart to new numbers: a
// refresh or an edit glides the bars and lines from where they were rather
// than jumping. It is how one open canvas draws a moment, not part of the
// design, so the controller owns it and hands it to the renderer, and an
// export, never given one, draws the numbers themselves.

/// ChartGlides are one canvas's charts easing from the numbers they were
/// drawn with to those after a change: by id, what each was drawn as and
/// when its glide began (null until first drawn).
class ChartGlides {
  /// _ask is called after each frame drawn part-way through a glide, so
  /// whoever draws charts draws the next. Frames, not a timer: a glide never
  /// outlives what draws it, and runs on a test's clock.
  final VoidCallback _ask;

  ChartGlides(this._ask);

  final _glides = <String, (ChartShown, Duration?)>{};

  static const _time = Duration(milliseconds: 650);

  bool _asking = false;

  bool get isEmpty => _glides.isEmpty;

  /// gliding is whether chart [id] is easing to new numbers.
  bool gliding(String id) => _glides.containsKey(id);

  /// start eases chart [id] from [from] (what it was drawn as, part way
  /// through any glide) to whatever it is next drawn with.
  void start(String id, ChartShown from) => _glides[id] = (from, null);

  /// keepOnly lets go of the glides of charts not in [ids]: one taken out
  /// part-way is not drawn again to finish its glide.
  void keepOnly(Set<String> ids) =>
      _glides.removeWhere((id, _) => !ids.contains(id));

  void clear() => _glides.clear();

  /// glided is [now] as chart [id] is drawn in this frame: part-way from
  /// what it was if it is gliding, else [now] itself. A finished glide is
  /// let go of; one under way asks for the next frame.
  ChartShown glided(String id, ChartShown now) {
    var g = _glides[id];
    if (g == null) return now;
    var at = _frameNow();
    if (at == null) {
      _glides.remove(id);
      return now;
    }
    var from = g.$2;
    if (from == null) {
      from = at;
      _glides[id] = (g.$1, at);
    }
    var t = (at - from).inMicroseconds / _time.inMicroseconds;
    if (t >= 1 || t < 0) {
      _glides.remove(id);
      return now;
    }
    if (!_asking) {
      _asking = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _asking = false;
        _ask();
      });
    }
    return chartBlend(g.$1, now, easeBetween(t));
  }

  /// _frameNow is the time of the frame being drawn, or null where there is
  /// no scheduler (a plain test, an export in another isolate).
  static Duration? _frameNow() {
    try {
      return SchedulerBinding.instance.currentSystemFrameTimeStamp;
    } catch (_) {
      return null;
    }
  }
}
