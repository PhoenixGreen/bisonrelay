import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:flutter/painting.dart';

// label_placer.dart is one rule for keeping a chart's words apart, shared
// by every kind, so names do not crowd, overlap or break mid-word. A label
// asks for a few places in order of preference; it gets the first inside
// the chart and clear of every label already placed (and of anything kept
// clear), else none: dropped, or for the caller to shrink.

/// LabelPlacer hands out room for labels, first come first served.
class LabelPlacer {
  /// _bounds is where labels may go: the chart's own box.
  final Rect _bounds;

  /// _gap is the room kept between two labels.
  final double _gap;

  /// _taken is what is placed or kept clear, filed by the squares of a
  /// grid over the box each overlaps, so a label is held only to its
  /// neighbours: a chart of thousands of marks has thousands kept clear.
  final List<List<Rect>> _taken = List.generate(_side * _side, (_) => <Rect>[]);

  LabelPlacer(this._bounds,
      {double gap = 2, Iterable<Rect> keepClear = const []})
      : _gap = gap {
    keepClear.forEach(_take);
  }

  static const _side = 16;

  /// _cells is the grid squares [r] overlaps, across then down; every one
  /// for a rect without finite sides.
  Iterable<int> _cells(Rect r) sync* {
    int at(double v, double from, double size) => !size.isFinite || size <= 0
        ? 0
        : ((v - from) / size * _side).clamp(0.0, _side - 1.0).floor();
    var whole = !(r.left.isFinite &&
        r.right.isFinite &&
        r.top.isFinite &&
        r.bottom.isFinite);
    var b = _bounds;
    var x0 = whole ? 0 : at(r.left, b.left, b.width),
        x1 = whole ? _side - 1 : at(r.right, b.left, b.width),
        y0 = whole ? 0 : at(r.top, b.top, b.height),
        y1 = whole ? _side - 1 : at(r.bottom, b.top, b.height);
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        yield y * _side + x;
      }
    }
  }

  void _take(Rect r) {
    for (var c in _cells(r)) {
      _taken[c].add(r);
    }
  }

  /// _fits is whether [r] is inside the chart and clear of every label.
  bool _fits(Rect r) {
    if (r.left < _bounds.left - 0.5 ||
        r.right > _bounds.right + 0.5 ||
        r.top < _bounds.top - 0.5 ||
        r.bottom > _bounds.bottom + 0.5) {
      return false;
    }
    var padded = r.inflate(_gap / 2);
    return !_cells(padded).any((c) => _taken[c].any((t) => t.overlaps(padded)));
  }

  /// place is the first of [candidates] that fits, taken; null if none does.
  Rect? place(Iterable<Rect> candidates) {
    for (var r in candidates) {
      if (_fits(r)) {
        _take(r);
        return r;
      }
    }
    return null;
  }

  /// around is the places for a label of [size] beside a point [at] of radius
  /// [r], in the usual order: above, right, below, left, then the four corners.
  static List<Rect> around(Offset at, Size size, double r) {
    var w = size.width, h = size.height, d = r + 3;
    return [
      Rect.fromLTWH(at.dx - w / 2, at.dy - d - h, w, h),
      Rect.fromLTWH(at.dx + d, at.dy - h / 2, w, h),
      Rect.fromLTWH(at.dx - w / 2, at.dy + d, w, h),
      Rect.fromLTWH(at.dx - d - w, at.dy - h / 2, w, h),
      Rect.fromLTWH(at.dx + d * 0.7, at.dy - d * 0.7 - h, w, h),
      Rect.fromLTWH(at.dx - d * 0.7 - w, at.dy - d * 0.7 - h, w, h),
      Rect.fromLTWH(at.dx + d * 0.7, at.dy + d * 0.7, w, h),
      Rect.fromLTWH(at.dx - d * 0.7 - w, at.dy + d * 0.7, w, h),
    ];
  }
}

/// labelSize is how big [text] is written in [spec] on one line.
Size labelSize(String text, TextSpec spec) {
  var p = layoutText(text, spec, maxWidth: double.infinity);
  return Size(p.width, p.height);
}

/// AxisNames is how a row of names under (or beside) slots is written when
/// they don't all fit: smaller, down to [_minScale], and then only every
/// [every]th of them, so none is cut to a few letters.
class AxisNames {
  final double scale;
  final int every;
  const AxisNames(this.scale, this.every);

  bool shows(int i, int n) =>
      every <= 1 || i % every == 0 || (i == n - 1 && (n - 1) % every == 0);

  /// of is how [names] fit slots [slot] wide in [spec]: full size if the
  /// widest fits, else down to [_minScale], else every second, third... name.
  /// _minScale is the smallest a name is written before some are left out.
  static const _minScale = 0.75;

  static AxisNames of(List<String> names, TextSpec spec, double slot) {
    if (names.isEmpty || slot <= 0) return const AxisNames(1, 1);
    var widest = 0.0;
    for (var n in names) {
      widest = math.max(widest, labelSize(n, spec).width);
    }
    // A little room either side, so neighbours don't touch.
    var need = widest + spec.fontSize * 0.6;
    if (need <= slot) return const AxisNames(1, 1);
    var scale = slot / need;
    if (scale >= _minScale) return AxisNames(scale, 1);
    var every = (need * _minScale / slot).ceil();
    // Shown every [every] slots, a name has that much room.
    return AxisNames(_minScale, math.max(2, every));
  }
}
