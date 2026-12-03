import 'package:flutter/widgets.dart';

import 'package:bruig/plugin_system/canvas/ui/stage/stage_transform.dart';

/// StageScroll is the stage's two scroll views, which scroll a page bigger
/// than its window, and the view they show kept in step with
/// CanvasController.pan. The stage owns one and disposes it.
class StageScroll {
  /// down scrolls the page up and down.
  final ScrollController down = _Following();

  /// across scrolls the page from side to side.
  final ScrollController across = _Following();

  bool _syncing = false;

  /// syncing is set while the scroll views are moved to follow the view, so
  /// a listener on them does not take the move for a scroll by hand.
  bool get syncing => _syncing;

  /// scrolled is how far the page is scrolled, across and down; zero for a
  /// view not yet laid out.
  Offset get scrolled => Offset(
      across.hasClients ? across.offset : 0, down.hasClients ? down.offset : 0);

  /// correctTo puts the scroll views at [to] in the frame being laid out,
  /// before they are: without telling anyone, as a layout may. Left to a
  /// jump after the frame, a zoom or a turn drew one frame at the new size
  /// and the old scroll, and the page flickered as it went (the owner). A scroll
  /// view made in this frame starts there too.
  void correctTo(Offset to) {
    (across as _Following).next = to.dx;
    (down as _Following).next = to.dy;
    for (var (c, at) in [(across, to.dx), (down, to.dy)]) {
      if (!c.hasClients) continue;
      var p = c.position;
      if (p.hasPixels && (p.pixels - at).abs() > 0.5) p.correctPixels(at);
    }
  }

  /// jumpTo scrolls to [to] at once, as near as each view's range allows,
  /// leaving a view alone that is within half a pixel of it already.
  void jumpTo(Offset to) {
    _syncing = true;
    if (across.hasClients && (across.offset - to.dx).abs() > 0.5) {
      across.jumpTo(to.dx.clamp(0.0, across.position.maxScrollExtent));
    }
    if (down.hasClients && (down.offset - to.dy).abs() > 0.5) {
      down.jumpTo(to.dy.clamp(0.0, down.position.maxScrollExtent));
    }
    _syncing = false;
  }

  /// panOf is the view as CanvasController.pan holds it, the page laid out
  /// as [view] says and scrolled as it is now.
  Offset panOf(StageTransform view) => view.panAt(scrolled);

  /// moveTo scrolls as near the view at [pan] as the page can be scrolled
  /// in [view], and gives back the pan that scroll makes.
  Offset moveTo(StageTransform view, Offset pan) {
    var to = view.scrollFor(pan);
    jumpTo(to);
    return view.panScrolledTo(to);
  }

  /// dispose lets go of the scroll controllers.
  void dispose() {
    down.dispose();
    across.dispose();
  }
}

/// _Following is a scroll controller whose views start where the view has
/// it ([next]), not at the top.
class _Following extends ScrollController {
  double next = 0;

  @override
  double get initialScrollOffset => next;
}
