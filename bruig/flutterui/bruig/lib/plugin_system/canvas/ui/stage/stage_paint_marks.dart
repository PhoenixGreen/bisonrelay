import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/ui/stage/stage_paint_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_painter_inputs.dart';

// stage_paint_marks.dart is the marking brush on a picture as the stage
// draws it: what a held stroke would do, and the stroke being drawn.
// Drawn from the marking brush's values, in stage pixels: [scale] pixels to a
// document unit, the document's top-left at [origin].

/// paintMarkBrush draws what a held stroke would do, then the stroke
/// being drawn over it.
void paintMarkBrush(
    Canvas canvas, StageMarkBrush marks, double scale, Offset origin) {
  // What a held stroke would do, drawn from the brush's own output so
  // preview and result cannot drift apart (see strokePreview).
  if (marks.preview case var preview?) {
    var to = preview.dst;
    var paint = Paint()..filterQuality = FilterQuality.medium;
    if (preview.place.leavesAlone) {
      canvas.drawImageRect(
          preview.image,
          preview.src,
          Rect.fromLTRB(
            to.left * scale + origin.dx,
            to.top * scale + origin.dy,
            to.right * scale + origin.dx,
            to.bottom * scale + origin.dy,
          ),
          paint);
    } else {
      // Laid on the page as the picture is drawn: turned, slanted, sized
      // or moved with it.
      saveInDocument(canvas, scale, origin);
      preview.place.applyTo(canvas);
      canvas.drawImageRect(preview.image, preview.src, to, paint);
      canvas.restore();
    }
  }

  // The stroke being drawn, inside the page clip, or it runs over the
  // sidebar when zoomed. A thick round-capped line, not a stamp per point,
  // reads the same as the dabbed brush at any speed.
  var liveStroke = marks.stroke.value;
  if (liveStroke.length > 1 && marks.radius > 0) {
    canvas.drawPath(
        lineOnScreen(liveStroke, scale, origin),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = marks.radius * 2 * scale
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color =
              marks.keeps ? const Color(0x6633DD88) : const Color(0x66FF5544));
  }
}
