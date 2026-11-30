import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';

// sprite_frames.dart turns drawings into a sprite's frames: what each one's
// name says it is (an animation, a way it faces, a blink), the animations
// that makes, and the drawing's shapes moved into the frame they share.

/// FrameName is what a drawing's name says: the animation it is in, the
/// way it faces, and whether it is that animation's blink.
typedef FrameName = ({String action, SpriteFacing facing, bool blink});

const _facingWords = {
  "front": SpriteFacing.front,
  "back": SpriteFacing.back,
  // A side view is drawn facing right; facing left, it is mirrored.
  "side": SpriteFacing.right,
  "right": SpriteFacing.right,
  "left": SpriteFacing.left,
};

/// frameNameOf is what drawing name [name] says. A leading "00-" and a
/// trailing number are left out (walk-1, walk 2 are walk); a word for a way
/// of facing anywhere in it is that (walk-side-1 faces right, a lone "back"
/// is idle facing back); a trailing "blink" makes it the blink.
FrameName frameNameOf(String name) {
  var base = name.trim().replaceFirst(RegExp(r"^\d+[-_ ]*"), "");
  var blink = base.toLowerCase().endsWith("blink");
  if (blink) base = base.substring(0, base.length - 5);
  var facing = SpriteFacing.front;
  var words = <String>[];
  for (var w in base.split(RegExp(r"[-_ ]+"))) {
    if (w.isEmpty) continue;
    var f = _facingWords[w.toLowerCase()];
    if (f != null) {
      facing = f;
    } else {
      words.add(w);
    }
  }
  var action = words.join("-").replaceFirst(RegExp(r"[-_ ]*\d+$"), "").replaceFirst(RegExp(r"[-_ ]+$"), "");
  return (action: action.isEmpty ? "idle" : action, facing: facing, blink: blink);
}

/// withFramesNamed is [actions] with frames [first] onwards, named by
/// [names] in turn, added: to the animation of the same name where there is
/// one, else a new one, in the order its first frame comes. Several facings
/// turn on [directions] (see the result's second).
(List<SpriteAction>, bool) withFramesNamed(List<SpriteAction> actions, List<String> names, int first) {
  var out = [...actions];
  var faced = <SpriteFacing>{};
  for (var (i, raw) in names.indexed) {
    var n = frameNameOf(raw);
    var k = out.indexWhere((a) => a.name.toLowerCase() == n.action.toLowerCase());
    var a = k < 0 ? SpriteAction(n.action, frames: const {}, fps: 8, blinkEvery: 3.5) : out[k];
    if (n.blink) {
      a = a.copyWith(blink: [...a.blink, first + i]);
    } else {
      faced.add(n.facing);
      a = a.withFrames(n.facing, [...?a.frames[n.facing], first + i]);
    }
    if (k < 0) {
      out.add(a);
    } else {
      out[k] = a;
    }
  }
  // A blink with no frames of its own: the blink of the first animation.
  var lone = [for (var a in out) if (a.frames.values.every((l) => l.isEmpty)) a];
  for (var a in lone) {
    out.remove(a);
    if (out.isNotEmpty && a.blink.isNotEmpty) out[0] = out[0].copyWith(blink: [...out[0].blink, ...a.blink]);
  }
  return (out, faced.length > 1);
}

/// shapesBounds is round [shapes]' points and handles, out by half their
/// lines; null for none.
Rect? shapesBounds(List<VectorShape> shapes) {
  Rect? r;
  for (var s in shapes) {
    if (s.hidden) continue;
    var pad = (s.stroke != null && s.strokeWidth > 0) ? s.strokeWidth / 2 : 0.0;
    for (var p in s.paths) {
      for (var n in p.nodes) {
        for (var o in [n.point, if (n.hasIn) n.inHandle, if (n.hasOut) n.outHandle]) {
          var dot = Rect.fromCenter(center: o, width: pad * 2, height: pad * 2);
          r = r == null ? dot : r.expandToInclude(dot);
        }
      }
    }
  }
  return r;
}

/// shapesMoved is [shapes] scaled by [kx] across and [ky] down, then moved
/// by [by]: their points, handles and lines.
List<VectorShape> shapesMoved(List<VectorShape> shapes, double kx, double ky, Offset by) {
  var k = (kx.abs() + ky.abs()) / 2;
  return [
    for (var s in shapes)
      s.copyWith(
        strokeWidth: s.strokeWidth * k,
        paths: [
          for (var p in s.paths)
            p.copyWith(nodes: [
              for (var n in p.nodes)
                n.copyWith(
                    x: n.x * kx + by.dx,
                    y: n.y * ky + by.dy,
                    inX: n.inX * kx,
                    inY: n.inY * ky,
                    outX: n.outX * kx,
                    outY: n.outY * ky),
            ]),
        ],
      ),
  ];
}

/// onCanvas is how [v]'s drawing, in its view box's units, sits in its box
/// on the canvas: the scale across and down, and the shift after it.
(double, double, Offset) onCanvas(VectorElement v) {
  var vb = v.viewBox;
  if (vb.width <= 0 || vb.height <= 0) return (1, 1, Offset(v.x, v.y));
  var sx = v.width / vb.width, sy = v.height / vb.height;
  var (kx, ky) = switch (v.fit) {
    VectorFit.stretch => (sx, sy),
    VectorFit.cover => (math.max(sx, sy), math.max(sx, sy)),
    VectorFit.contain => (math.min(sx, sy), math.min(sx, sy)),
  };
  var dx = v.x + (v.width - vb.width * kx) / 2 - vb.left * kx;
  var dy = v.y + (v.height - vb.height * ky) / 2 - vb.top * ky;
  return (kx, ky, Offset(dx, dy));
}
