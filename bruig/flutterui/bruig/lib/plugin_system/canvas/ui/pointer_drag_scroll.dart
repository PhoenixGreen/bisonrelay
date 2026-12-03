import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

// pointer_drag_scroll.dart lets a mouse held down -- which is what one finger
// and the pen are on a pen display -- scroll the lists under it, up and down
// or across, as a finger scrolls a phone's.
//
// Not by letting the scroll views take mouse drags (ScrollBehavior's
// dragDevices): Flutter starts a mouse's drag at one pixel, so a click that
// moved a pixel -- a pen's always does -- became a scroll, and the button
// pressed never heard it (the owner: the vector tools took two clicks). Here a
// drag starts only once the pointer has gone as far as a click may wobble
// ([_slop], a finger's touch slop), and anything under the pointer that
// drags of its own (a tile, a slider, a handle) still takes it first.

/// _slop is how far a mouse goes before its press is a scroll, not a click.
const double _slop = kTouchSlop;

/// PointerDragScroll scrolls the scroll view under a mouse drag in [child],
/// the nearest one that runs the way the drag goes.
class PointerDragScroll extends StatelessWidget {
  final Widget child;
  const PointerDragScroll({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    // Each run its own way, so a sideways drag in an up-and-down panel finds
    // the row it is on, and the other way finds the panel.
    void handle(DragGestureRecognizer r, Axis axis) {
      ScrollPosition? at;
      r
        ..onStart = (d) {
          at = _scrollUnder(context, d.globalPosition, axis);
        }
        ..onUpdate = (d) {
          var p = at;
          if (p == null) return;
          var by = axis == Axis.vertical ? d.delta.dy : d.delta.dx;
          // Reversed views (a list grown from the bottom) the other way.
          if (axisDirectionIsReversed(p.axisDirection)) by = -by;
          p.pointerScroll(-by);
        }
        ..onEnd = (d) {
          var p = at;
          at = null;
          if (p is! ScrollPositionWithSingleContext) return;
          var v = axis == Axis.vertical
              ? d.velocity.pixelsPerSecond.dy
              : d.velocity.pixelsPerSecond.dx;
          if (axisDirectionIsReversed(p.axisDirection)) v = -v;
          p.goBallistic(-v);
        }
        ..onCancel = () {
          at = null;
        };
    }

    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        _MouseDragDown: GestureRecognizerFactoryWithHandlers<_MouseDragDown>(
            _MouseDragDown.new, (r) => handle(r, Axis.vertical)),
        _MouseDragAcross:
            GestureRecognizerFactoryWithHandlers<_MouseDragAcross>(
                _MouseDragAcross.new, (r) => handle(r, Axis.horizontal)),
      },
      child: child,
    );
  }
}

/// _scrollUnder is the scroll position of the nearest scroll view under
/// [global] inside [context] that runs along [axis], or null.
ScrollPosition? _scrollUnder(BuildContext context, Offset global, Axis axis) {
  var mine = context.findRenderObject();
  var result = HitTestResult();
  WidgetsBinding.instance
      .hitTestInView(result, global, View.of(context).viewId);
  for (var entry in result.path) {
    var target = entry.target;
    if (identical(target, mine)) break;
    if (target is RenderViewportBase) {
      if (target.axis == axis && target.offset is ScrollPosition) {
        return target.offset as ScrollPosition;
      }
      continue;
    }
    // A SingleChildScrollView's viewport is private, but says the same.
    if (target is RenderAbstractViewport && target is RenderBox) {
      try {
        var t = target as dynamic;
        var offset = t.offset, direction = t.axisDirection;
        if (offset is ScrollPosition &&
            direction is AxisDirection &&
            axisDirectionToAxis(direction) == axis) {
          return offset;
        }
      } on NoSuchMethodError {
        continue;
      }
    }
  }
  return null;
}

/// _MouseDragDown and _MouseDragAcross are a mouse's drag one way, begun
/// only past [_slop].
class _MouseDragDown extends VerticalDragGestureRecognizer {
  _MouseDragDown() : super(supportedDevices: {PointerDeviceKind.mouse});

  @override
  bool hasSufficientGlobalDistanceToAccept(
          PointerDeviceKind kind, double? touchSlop) =>
      globalDistanceMoved.abs() > _slop;
}

class _MouseDragAcross extends HorizontalDragGestureRecognizer {
  _MouseDragAcross() : super(supportedDevices: {PointerDeviceKind.mouse});

  @override
  bool hasSufficientGlobalDistanceToAccept(
          PointerDeviceKind kind, double? touchSlop) =>
      globalDistanceMoved.abs() > _slop;
}
