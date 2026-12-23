import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/procedural_choices.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/noise.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/procedural_kit.dart';
import 'package:flutter/painting.dart';

// blockchain.dart draws the Blockchain style, one way per [BlockchainMode]:
// a chain, a network, a ledger, a Merkle tree, a block field, and a globe.
//
// A pure function of frame, spec and time. Everything is hashed from its
// number (chain place, cell, row), so a block keeps its hash as it scrolls
// and a frame is the same on every machine. Main is the structure; Accent is
// what is happening (newest block, a confirmation, a transaction).

void paintBlockchain(
    ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  switch (spec.choiceOf(BlockchainMode.values, "mode")) {
    case BlockchainMode.network:
      _network(canvas, rect, spec, t);
    case BlockchainMode.ledger:
      _ledger(canvas, rect, spec, t);
    case BlockchainMode.merkleTree:
      _merkle(canvas, rect, spec, t);
    case BlockchainMode.blockField:
      _field(canvas, rect, spec, t);
    case BlockchainMode.globe:
      _globe(canvas, rect, spec, t);
    case BlockchainMode.chain:
      _chain(canvas, rect, spec, t);
  }
}

double _frac(double v) => v - v.floorToDouble();

/// _mixed is a hash that keeps nearby inputs apart in every argument. The
/// shared [hash] adds its inputs first, so columns a fixed seed apart would
/// pick the same rows.
double _mixed(int a, int b, int c) {
  var h = a * 0x9E3779B1;
  h = (h ^ (h >> 15)) + b * 0x85EBCA77;
  h = (h ^ (h >> 13)) * 0x2C1B3C6D;
  h = (h ^ (h >> 12)) + c * 0xC2B2AE3D;
  h = (h ^ (h >> 15)) * 0x297A2D39;
  h ^= h >> 15;
  return (h & 0x7FFFFFFF) / 0x7FFFFFFF;
}

/// _hex is [n] hex digits that belong to the thing numbered [a], [b].
String _hex(int seed, int a, int b, int n) {
  const digits = "0123456789abcdef";
  var out = StringBuffer();
  for (var i = 0; i < n; i++) {
    out.write(digits[(hash(seed + i * 31, a, b) * 16).floor().clamp(0, 15)]);
  }
  return out.toString();
}

String _withCommas(int n) {
  var s = n.abs().toString();
  var out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(",");
    out.write(s[i]);
  }
  return out.toString();
}

/// _text draws [s] monospaced, its left edge (or middle, with [centred]) at
/// [at] and its middle on the line. Laid out once (laidOutText): a
/// scrolling ledger is the same few hundred lines drawn a little higher
/// every frame.
double _text(ui.Canvas canvas, String s, Offset at, double size, Color color,
    {bool centred = false}) {
  if (size < 3 || color.a <= 0.01) return 0;
  var p = laidOutText(s,
      size: size,
      color: color,
      family: "RobotoMono",
      alphaSteps: 20,
      sizeSteps: 10,
      maxLines: 1);
  p.paint(canvas,
      Offset(centred ? at.dx - p.width / 2 : at.dx, at.dy - p.height / 2));
  return p.width;
}

// --------------------------------------------------------------------------
// Blocks and the links between them
// --------------------------------------------------------------------------

/// _BlockLook is how one block is drawn: shape, colours, depth.
class _BlockLook {
  final BlockShape shape;
  final double depth;
  final Color line;
  final Color fill;
  final double stroke;

  /// base is the colour a solid block is shaded from (the background), or
  /// null for a translucent outline.
  final Color? base;
  const _BlockLook(this.shape, this.depth, this.line, this.fill, this.stroke,
      {this.base});
}

void _block(ui.Canvas canvas, Rect face, _BlockLook look) {
  var stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = look.stroke
    ..strokeJoin = StrokeJoin.round
    ..color = look.line;
  var fill = Paint()..color = look.fill;
  var base = look.base;
  if (base != null) return _solidBlock(canvas, face, look, base, stroke);
  switch (look.shape) {
    case BlockShape.flat:
      canvas.drawRect(face, fill);
      canvas.drawRect(face, stroke);
    case BlockShape.rounded:
      var r = RRect.fromRectAndRadius(face, Radius.circular(face.width * 0.18));
      canvas.drawRRect(r, fill);
      canvas.drawRRect(r, stroke);
    case BlockShape.cube:
      // A cube: the front, then the top and side going back, lit from
      // above.
      var (:top, :side, back: _) = cubeFaces(face, look.depth);
      var a = look.fill.a;
      canvas.drawPath(
          top, Paint()..color = look.fill.withValues(alpha: a * 1.8));
      canvas.drawPath(
          side, Paint()..color = look.fill.withValues(alpha: a * 0.55));
      canvas.drawRect(face, fill);
      canvas.drawPath(top, stroke);
      canvas.drawPath(side, stroke);
      canvas.drawRect(face, stroke);
  }
}

/// _solidBlock is a block lit from above: top catching the light, side in
/// shade, front fading down, a bright edge where top meets front.
void _solidBlock(
    ui.Canvas canvas, Rect face, _BlockLook look, Color base, Paint stroke) {
  var tint = look.fill.withValues(alpha: 1);
  var strength = look.fill.a.clamp(0.0, 1.0);
  Color mix(double k) =>
      Color.lerp(base, tint, (k * strength).clamp(0.0, 1.0))!;
  var front = Paint()
    ..shader = ui.Gradient.linear(
        face.topCenter, face.bottomCenter, [mix(1.0), mix(0.62)]);
  switch (look.shape) {
    case BlockShape.flat:
      canvas.drawRect(face, front);
      canvas.drawRect(face, stroke);
    case BlockShape.rounded:
      var r = RRect.fromRectAndRadius(face, Radius.circular(face.width * 0.18));
      canvas.drawRRect(r, front);
      canvas.drawRRect(r, stroke);
    case BlockShape.cube:
      var (:top, :side, back: d) = cubeFaces(face, look.depth);
      canvas.drawPath(top, Paint()..color = mix(1.55));
      canvas.drawPath(
          side,
          Paint()
            ..shader = ui.Gradient.linear(
                face.topRight, face.bottomRight + d, [mix(0.55), mix(0.3)]));
      canvas.drawRect(face, front);
      canvas.drawPath(top, stroke);
      canvas.drawPath(side, stroke);
      canvas.drawRect(face, stroke);
  }
  canvas.drawLine(
      face.topLeft,
      face.topRight,
      Paint()
        ..strokeWidth = look.stroke * 1.2
        ..color = Color.lerp(look.line, const Color(0xFFFFFFFF), 0.5)!
            .withValues(alpha: look.line.a));
}

/// _blockText is a block's height, hash and transactions inside [face];
/// where too small to read, the transactions alone, as bars.
void _blockText(
    ui.Canvas canvas, Rect face, int seed, int id, Color color, bool words) {
  var b = face.width;
  var pad = b * 0.12;
  if (words && b >= 34) {
    _text(canvas, "#${_withCommas(810000 + id)}",
        Offset(face.left + pad, face.top + pad + b * 0.07), b * 0.115, color);
    _text(
        canvas,
        "${_hex(seed, id, 1, 4)}…${_hex(seed, id, 2, 4)}",
        Offset(face.left + pad, face.top + pad + b * 0.25),
        b * 0.1,
        faded(color, 0.75));
  }
  var rows = words && b >= 34 ? 3 : 4;
  var top = words && b >= 34 ? face.top + b * 0.55 : face.top + pad;
  var step = (face.bottom - pad - top) / rows;
  var bar = Paint()..color = faded(color, 0.45);
  for (var i = 0; i < rows; i++) {
    var len = (b - pad * 2) * (0.35 + hash(seed + 5, id, i) * 0.65);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(face.left + pad, top + i * step + step * 0.3, len,
                math.max(1.0, step * 0.32)),
            Radius.circular(step * 0.16)),
        bar);
  }
}

/// _link joins [a] to [b] as [style] says.
void _link(ui.Canvas canvas, Offset a, Offset b, ChainLink style, double size,
    Color color) {
  var len = (b - a).distance;
  if (len < 2) return;
  var dir = (b - a) / len;
  var normal = Offset(-dir.dy, dir.dx);
  var w = math.max(1.0, size * 0.025);
  var paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..color = color;
  switch (style) {
    case ChainLink.doubleLine:
      var o = normal * size * 0.06;
      canvas.drawLine(a + o, b + o, paint);
      canvas.drawLine(a - o, b - o, paint);
    case ChainLink.chainLinks:
      // Interlocking links, alternately face on and edge on.
      var linkLen = size * 0.3;
      var n = math.max(1, (len / (linkLen * 0.7)).round());
      var step = len / n;
      canvas.save();
      canvas.translate(a.dx, a.dy);
      canvas.rotate(math.atan2(dir.dy, dir.dx));
      for (var i = 0; i < n; i++) {
        var c = Offset(step * (i + 0.5), 0);
        var tall = i.isEven ? size * 0.16 : size * 0.05;
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c, width: step * 1.3, height: tall),
                Radius.circular(tall / 2)),
            paint..strokeWidth = w * (i.isEven ? 1.2 : 1.6));
      }
      canvas.restore();
    case ChainLink.dashed:
      var dash = size * 0.08;
      for (var d = 0.0; d < len; d += dash * 2) {
        canvas.drawLine(a + dir * d, a + dir * math.min(len, d + dash), paint);
      }
    case ChainLink.arrows:
      // A hash pointer: each block points back at the one before it.
      canvas.drawLine(a, b, paint);
      var head = size * 0.09;
      canvas.drawPath(
          Path()
            ..moveTo(a.dx, a.dy)
            ..lineTo((a + dir * head + normal * head * 0.6).dx,
                (a + dir * head + normal * head * 0.6).dy)
            ..lineTo((a + dir * head - normal * head * 0.6).dx,
                (a + dir * head - normal * head * 0.6).dy)
            ..close(),
          Paint()..color = color);
    case ChainLink.line:
      canvas.drawLine(a, b, paint);
  }
}

// --------------------------------------------------------------------------
// Chain
// --------------------------------------------------------------------------

/// _chain is rows of blocks, each linked to the one before, the newest
/// arriving from the right: laid flat, at different depths, or running away
/// into the picture.
void _chain(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var short = math.min(rect.width, rect.height);
  var b0 = math.max(10.0, short * spec.scale * 2.4);
  var gap = spec.p("blockGap");
  var rows = spec.p("rows").round().clamp(1, 8);
  var shape = spec.choiceOf(BlockShape.values, "blockShape");
  var linkStyle = spec.choiceOf(ChainLink.values, "link");
  var words = spec.on("hashText");
  var fg = spec.foreground, ac = spec.accent, bg = spec.background;
  var bright = spec.intensity;
  var layout = spec.choiceOf(ChainLayout.values, "layout");

  // The block both layouts draw with (see _ChainBlock).
  void block(
      int seed, int k, Rect face, double dim, Offset? next, double wave) {
    var b = face.width;
    var depth = shape == BlockShape.cube ? spec.p("blockDepth") * b * 0.6 : 0.0;
    var lit = hash(seed, k, 5) < spec.density * 0.35;
    var where = (face.center.dx - rect.left) / rect.width;
    var conf = spec.animated && spec.on("ripple")
        ? math.exp(-math.pow((where - wave) / 0.07, 2))
        : 0.0;
    var line = Color.lerp(
        faded(fg, bright * 0.85 * dim), faded(ac, bright * dim), conf)!;
    if (next != null && (next - face.centerRight).distance > 1) {
      _link(canvas, face.centerRight, next, linkStyle, b,
          faded(lit ? ac : fg, bright * 0.6 * dim));
      if (spec.p("pulses") > 0 && hash(seed, k, 6) < spec.p("pulses")) {
        var f = _frac(t * 0.8 + hash(seed, k, 7));
        pulseDot(canvas, Offset.lerp(face.centerRight, next, f)!,
            math.max(1.2, b * 0.035), faded(ac, bright * dim),
            halo: 0.45);
      }
    }
    _block(
        canvas,
        face,
        _BlockLook(
          shape,
          depth,
          lit ? faded(ac, bright * dim) : line,
          lit
              ? faded(ac, (0.55 + conf * 0.3) * dim)
              : faded(fg, (0.32 + conf * 0.4) * dim),
          math.max(1.0, b * 0.022),
          base: bg,
        ));
    _blockText(canvas, face.deflate(1), seed, k,
        faded(lit ? ac : Color.lerp(fg, ac, conf)!, dim), words);
  }

  if (layout == ChainLayout.perspective) {
    _chainPerspective(rect, spec, t, b0, gap, rows, block);
  } else {
    _chainRows(rect, spec, t, b0, gap, rows, shape, layout, block);
  }
}

/// _ChainBlock draws block [k] of chain [seed] at [face], dimmed by [dim],
/// with its link to [next], [wave] being where the confirmation has run to.
typedef _ChainBlock = void Function(
    int seed, int k, Rect face, double dim, Offset? next, double wave);

/// _chainPerspective lays [rows] chains running away into the picture: from
/// the near corner, shrinking toward a point high on the far side, side by
/// side.
void _chainPerspective(Rect rect, ProceduralSpec spec, double t, double b0,
    double gap, int rows, _ChainBlock block) {
  var vanish =
      Offset(rect.right - rect.width * 0.12, rect.top + rect.height * 0.28);
  const focal = 4.0;
  for (var r = rows - 1; r >= 0; r--) {
    var seed = spec.seed * 97 + r * 7919;
    var start = Offset(rect.left + rect.width * (0.04 + r * 0.16),
        rect.bottom - rect.height * (0.18 + r * 0.3));
    var speed = 0.25 + hash(seed, 2, 2) * 0.2;
    var along = t * speed + hash(seed, 3, 3) * 50;
    var first = along.floor() - 1;
    var wave = 1.15 - _frac(t * 0.22 + hash(seed, 4, 4)) * 1.5;
    Rect faceAt(int k) {
      var d = (k - along) * (1 + gap);
      var s = focal / (focal + math.max(-0.9 * focal, d));
      var c = vanish + (start - vanish) * s;
      var b = b0 * 1.8 * s;
      return Rect.fromCenter(center: c, width: b, height: b);
    }

    for (var k = first + 60; k >= first; k--) {
      var face = faceAt(k);
      if (face.width < 2) continue;
      var dim = (face.width / (b0 * 1.8)).clamp(0.25, 1.0);
      block(seed, k, face, dim, faceAt(k + 1).centerLeft, wave);
    }
  }
}

/// _chainRows lays [rows] chains across the picture, flat or (by [layout])
/// at different depths, far rows first so the near ones are drawn over
/// them.
void _chainRows(Rect rect, ProceduralSpec spec, double t, double b0, double gap,
    int rows, BlockShape shape, ChainLayout layout, _ChainBlock block) {
  var band = rect.height / rows;
  var order = [for (var r = 0; r < rows; r++) r];
  double scaleOf(int r) => layout == ChainLayout.depth && rows > 1
      ? 1 - 0.6 * (rows - 1 - r) / (rows - 1)
      : 1.0;
  order.sort((a, b) => scaleOf(a).compareTo(scaleOf(b)));
  for (var r in order) {
    var seed = spec.seed * 97 + r * 7919;
    var s = scaleOf(r);
    var b = b0 * s;
    var pitch = b + b * gap;
    var depth = shape == BlockShape.cube ? spec.p("blockDepth") * b * 0.6 : 0.0;
    var y = rect.top +
        band * (r + 0.5) +
        (hash(seed, 1, 1) - 0.5) * band * 0.4 * spec.variation +
        depth * 0.3;
    // Each chain at its own pace so rows do not march in step, far ones
    // slower.
    var speed = (0.25 + hash(seed, 2, 2) * 0.35 * (0.3 + spec.variation)) * s;
    var along = t * speed + hash(seed, 3, 3) * 50;
    var first = (along - 1).floor();
    var count = (rect.width / pitch).ceil() + 3;
    // A confirmation running back down the chain from the newest block.
    var wave = 1.15 - _frac(t * 0.22 + hash(seed, 4, 4)) * 1.5;
    var dim = 0.35 + 0.65 * s;
    for (var k = first; k < first + count; k++) {
      var x = rect.left + (k - along) * pitch;
      block(seed, k, Rect.fromLTWH(x, y - b / 2, b, b), dim,
          Offset(x + pitch, y), wave);
    }
  }
}

// --------------------------------------------------------------------------
// Network
// --------------------------------------------------------------------------

/// _network is nodes joined to their neighbours, with transactions moving
/// along the links.
void _network(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var short = math.min(rect.width, rect.height);
  var long = math.max(rect.width, rect.height);
  var cell = short * (0.26 - spec.density * 0.19);
  var (nodes, ids) = _networkNodes(rect, spec, t, cell);

  var reach = long * spec.p("linkReach");
  var size = math.max(2.0, short * spec.scale * 0.32);
  var fg = spec.foreground, ac = spec.accent;
  var bright = spec.intensity;
  _networkLinks(canvas, spec, nodes, ids, reach, size, t);

  var shape = spec.choiceOf(NodeShape.values, "nodeShape");
  var hubs = spec.p("hubs");
  for (var n = 0; n < nodes.length; n++) {
    var hub = hash(spec.seed + 3, ids[n], 0) < hubs;
    var r = size * (hub ? 2.4 : 0.8 + hash(spec.seed + 4, ids[n], 0) * 0.6);
    var colour = hub ? ac : fg;
    var p = nodes[n];
    var fill = Paint()..color = faded(colour, bright * (hub ? 0.35 : 0.9));
    var edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, r * 0.22)
      ..color = faded(colour, bright);
    _networkNode(canvas, shape, p, r, hub, colour, fill, edge, bright);
    // A hub is a busy node: a ring going out from it when it moves.
    if (hub && spec.animated) {
      var f = _frac(t * 0.5 + hash(spec.seed + 5, ids[n], 0));
      canvas.drawCircle(
          p,
          r * (1.2 + f * 2.5),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.7, r * 0.12)
            ..color = faded(ac, bright * (1 - f) * 0.7));
    }
  }
}

/// _networkNodes is the network's nodes at [t] and an id for each: one per
/// grid [cell], shaken out of line, even enough to fill the frame, loose
/// enough not to look like a grid, each drifting slowly on its own.
(List<Offset>, List<int>) _networkNodes(
    Rect rect, ProceduralSpec spec, double t, double cell) {
  var cols = (rect.width / cell).ceil() + 2;
  var rows = (rect.height / cell).ceil() + 2;
  var shake = cell * (0.25 + spec.variation * 0.45);
  var nodes = <Offset>[];
  var ids = <int>[];
  for (var j = -1; j < rows - 1; j++) {
    for (var i = -1; i < cols - 1; i++) {
      var h = hash(spec.seed, i, j);
      var p = Offset(
        rect.left +
            (i + 0.5) * cell +
            (hash(spec.seed + 1, i, j) - 0.5) * shake * 2,
        rect.top +
            (j + 0.5) * cell +
            (hash(spec.seed + 2, i, j) - 0.5) * shake * 2,
      );
      // A slow drift, each node on its own.
      p += Offset(math.sin(t * 0.35 + h * 40), math.cos(t * 0.3 + h * 70)) *
          cell *
          0.06;
      nodes.add(p);
      ids.add(i * 4099 + j);
    }
  }
  return (nodes, ids);
}

/// _networkLinks joins each node to its nearest few within [reach], with
/// transactions moving along some links: a mesh, not the tangle that
/// joining everything within reach gives.
void _networkLinks(ui.Canvas canvas, ProceduralSpec spec, List<Offset> nodes,
    List<int> ids, double reach, double size, double t) {
  var fg = spec.foreground, ac = spec.accent;
  var bright = spec.intensity;
  var pulses = spec.p("pulses");
  var line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(0.7, size * 0.18);
  var drawn = <int>{};
  for (var a = 0; a < nodes.length; a++) {
    var near = <(double, int)>[];
    for (var b = 0; b < nodes.length; b++) {
      if (a == b) continue;
      var d = (nodes[a] - nodes[b]).distance;
      if (d < reach) near.add((d, b));
    }
    near.sort((x, y) => x.$1.compareTo(y.$1));
    for (var (d, b) in near.take(3 + (spec.variation * 2).round())) {
      var key = a < b ? a * 100000 + b : b * 100000 + a;
      if (!drawn.add(key)) continue;
      var fade = math.pow(1 - d / reach, 0.6).toDouble();
      line.color = faded(fg, bright * 0.55 * fade);
      canvas.drawLine(nodes[a], nodes[b], line);
      var h = hash(spec.seed + 9, ids[a], ids[b]);
      if (h < pulses * 0.7) {
        var f = _frac(t * (0.25 + h) + h * 13);
        var from = h < pulses * 0.35 ? nodes[a] : nodes[b];
        var to = from == nodes[a] ? nodes[b] : nodes[a];
        pulseDot(canvas, Offset.lerp(from, to, f)!, math.max(1.2, size * 0.45),
            faded(ac, bright * fade),
            halo: 0.45);
      }
    }
  }
}

/// _networkNode draws one node at [p] in [shape], [r] across.
void _networkNode(ui.Canvas canvas, NodeShape shape, Offset p, double r,
    bool hub, Color colour, Paint fill, Paint edge, double bright) {
  switch (shape) {
    case NodeShape.hexagon:
      var path = Path();
      for (var k = 0; k < 6; k++) {
        var a = math.pi / 3 * k + math.pi / 6;
        var q = p + Offset(math.cos(a), math.sin(a)) * r * 1.3;
        k == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
      }
      path.close();
      canvas.drawPath(path, fill);
      canvas.drawPath(path, edge);
    case NodeShape.cube:
      _block(
          canvas,
          Rect.fromCenter(center: p, width: r * 2, height: r * 2),
          _BlockLook(BlockShape.cube, r * 0.9, faded(colour, bright),
              faded(colour, 0.25 * bright), math.max(0.7, r * 0.12)));
    case NodeShape.ring:
      canvas.drawCircle(p, r * 1.2, edge);
      canvas.drawCircle(p, r * 0.35, fill..color = faded(colour, bright));
    case NodeShape.dot:
      canvas.drawCircle(p, r, fill);
      if (hub) canvas.drawCircle(p, r, edge);
  }
}

// --------------------------------------------------------------------------
// Ledger
// --------------------------------------------------------------------------

/// _ledgerLines is each ledger line written out once: a line is many
/// hashed characters, and building every line again each frame would be
/// most of a ledger's cost. Emptied wholesale when full, and with the renderer's
/// other caches (clearLedgerLines).
final _ledgerLines =
    <(LedgerKind kind, int seed, int column, int id, int chars), String>{};

const _mostLedgerLines = 4096;

/// clearLedgerLines lets go of every ledger line kept.
void clearLedgerLines() => _ledgerLines.clear();

/// _ledgerLine is line [id] of column [column] in [kind], cut to [chars]:
/// each line fits its column's width, so columns read as columns.
String _ledgerLine(LedgerKind kind, int seed, int column, int id, int chars) {
  var key = (kind, seed, column, id, chars);
  if (_ledgerLines[key] case var line?) return line;
  if (_ledgerLines.length >= _mostLedgerLines) _ledgerLines.clear();
  String s;
  var row = id * 7 + 3;
  switch (kind) {
    case LedgerKind.hashes:
      s = _hex(seed, row, 2, chars);
    case LedgerKind.blocks:
      var tx = "${1 + (hash(seed, row, 3) * 240).floor()} tx".padLeft(7);
      var height = "#${_withCommas(810000 + id + column * 100000)}";
      var room = math.max(4, chars - height.length - tx.length - 4);
      s = "$height  ${"0" * math.min(6, room ~/ 3)}"
          "${_hex(seed, row, 4, room - math.min(6, room ~/ 3))}  $tx";
    case LedgerKind.transactions:
      var amount = (hash(seed, row, 5) * hash(seed, row, 6) * 400)
          .toStringAsFixed(2)
          .padLeft(7);
      var each = math.max(4, (chars - amount.length - 5) ~/ 2);
      s = "${_hex(seed, row, 7, each)} \u00bb ${_hex(seed, row, 9, each)}"
          "  $amount";
  }
  if (s.length > chars) s = s.substring(0, chars);
  return _ledgerLines[key] = s;
}

/// _ledger is columns of records scrolling up, the newest arriving at the
/// bottom, still resolving.
void _ledger(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var short = math.min(rect.width, rect.height);
  var size = math.max(5.0, short * spec.scale * 0.6);
  var lineH = size * 1.75;
  var cols = spec.p("columns").round().clamp(1, 6);
  var colW = rect.width / cols;
  var margin = size * 1.2;
  var chars = math.max(4, ((colW - margin * 2) / (size * 0.6)).floor());
  var kind = spec.choiceOf(LedgerKind.values, "ledgerKind");
  var fg = spec.foreground, ac = spec.accent;
  var bright = spec.intensity;
  var present = 0.35 + spec.density * 0.65;

  var scroll = t * lineH * 1.1;
  var first = (scroll / lineH).floor();
  var shift = scroll - first * lineH;
  var rows = (rect.height / lineH).ceil() + 2;
  var tick = (t * 10).floor();

  for (var c = 0; c < cols; c++) {
    var seed = spec.seed * 31 + c * 977;
    // Each column a little out of step with the next.
    var lag = (hash(seed, 0, 0) * lineH * spec.variation);
    for (var i = 0; i < rows; i++) {
      var id = first + i;
      if (_mixed(seed, id, 1) > present) continue;
      var y = rect.top + i * lineH - shift + lag + lineH / 2;
      if (y < rect.top - lineH || y > rect.bottom + lineH) continue;
      var x = rect.left + c * colW + margin;

      var s = _ledgerLine(kind, seed, c, id, chars);

      // The newest lines are still resolving: some characters change from
      // moment to moment.
      var fromBottom = (rect.bottom - y) / lineH;
      if (spec.animated && fromBottom < 2.5) {
        var b = StringBuffer();
        for (var k = 0; k < s.length; k++) {
          var ch = s[k];
          if (ch != " " && hash(seed + tick, id, k) < 0.4) {
            ch = "0123456789abcdef"[
                (hash(seed + tick + 1, id, k) * 16).floor() % 16];
          }
          b.write(ch);
        }
        s = b.toString();
      }

      var hot = _mixed(seed, id, 11) < spec.p("highlight");
      var shade = 0.35 + _mixed(seed, id, 12) * 0.65;
      if (hot) {
        canvas.drawRect(
            Rect.fromLTWH(
                x - size * 0.4,
                y - lineH * 0.42,
                math.min(
                    colW - margin * 1.2, s.length * size * 0.6 + size * 0.8),
                lineH * 0.84),
            Paint()..color = faded(ac, 0.14 * bright));
      }
      _text(canvas, s, Offset(x, y), size,
          hot ? faded(ac, bright) : faded(fg, bright * shade));
    }
  }
}

// --------------------------------------------------------------------------
// Merkle tree
// --------------------------------------------------------------------------

/// _merkle is a tree of hashes: transactions along the bottom, each pair
/// hashed into the one above, up to the root, with one leaf's proof path
/// lit.
void _merkle(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var levels = spec.p("levels").round().clamp(2, 7);
  var leaves = 1 << (levels - 1);
  var up = spec.choiceOf(TreeRoot.values, "treeDir") == TreeRoot.bottom;
  var margin = rect.height * 0.12;
  var gapY = (rect.height - margin * 2) / (levels - 1);
  var width = rect.width * 0.92;
  var left = rect.left + (rect.width - width) / 2;
  var leafW = width / leaves;
  var b = math.min(math.min(leafW * 0.66, gapY * 0.55),
      math.max(10.0, math.min(rect.width, rect.height) * spec.scale * 2.4));
  var shape = spec.choiceOf(BlockShape.values, "blockShape");
  var depth = shape == BlockShape.cube ? spec.p("blockDepth") * b * 0.5 : 0.0;
  var words = spec.on("hashText");
  var fg = spec.foreground, ac = spec.accent;
  var bright = spec.intensity;

  Offset at(int level, int i) {
    var x = left + (i + 0.5) * width / (1 << level);
    var y = rect.top + margin + level * gapY;
    return Offset(x, up ? rect.bottom - (y - rect.top) : y);
  }

  // Which leaf is being proved, changing every couple of seconds.
  var proving = (hash(spec.seed, (t * 0.45).floor(), 9) * leaves).floor();
  bool onPath(int level, int i) => i == proving >> (levels - 1 - level);

  // The links first, so the blocks sit over their ends.
  _merkleLinks(canvas, spec, t, levels, b, up, at, onPath);

  for (var level = 0; level < levels; level++) {
    for (var i = 0; i < (1 << level); i++) {
      var c = at(level, i);
      var lit = onPath(level, i);
      var face = Rect.fromCenter(center: c, width: b, height: b * 0.62);
      _block(
          canvas,
          face,
          _BlockLook(
              shape,
              depth,
              faded(lit ? ac : fg, bright * (lit ? 1 : 0.8)),
              faded(lit ? ac : fg, bright * (lit ? 0.6 : 0.3)),
              math.max(1.0, b * 0.025),
              base: spec.background));
      if (words && b > 22) {
        var label = level == 0 ? "root" : _hex(spec.seed, level, i, 4);
        _text(canvas, label, c, b * 0.2,
            faded(lit ? ac : fg, bright * (lit ? 1 : 0.85)),
            centred: true);
      }
    }
  }
}

/// _merkleLinks joins each node of the tree to its two children ([at]
/// places a node, [onPath] says whether it is on the proof path), the
/// proof's links lit and, with pulses, climbing towards the root.
void _merkleLinks(
    ui.Canvas canvas,
    ProceduralSpec spec,
    double t,
    int levels,
    double b,
    bool up,
    Offset Function(int level, int i) at,
    bool Function(int level, int i) onPath) {
  var linkStyle = spec.choiceOf(ChainLink.values, "link");
  var bent = linkStyle == ChainLink.chainLinks ? ChainLink.line : linkStyle;
  var fg = spec.foreground, ac = spec.accent;
  var bright = spec.intensity;
  for (var level = 0; level < levels - 1; level++) {
    for (var i = 0; i < (1 << level); i++) {
      var p = at(level, i);
      for (var c in [i * 2, i * 2 + 1]) {
        var q = at(level + 1, c);
        var lit = onPath(level + 1, c);
        var colour = faded(lit ? ac : fg, bright * (lit ? 0.95 : 0.5));
        // Down from the parent, across, and down into the child.
        var dy = up ? -1 : 1;
        var from = p + Offset(0, dy * b / 2);
        var mid = (from.dy + q.dy - dy * b / 2) / 2;
        var to = q - Offset(0, dy * b / 2);
        _link(canvas, from, Offset(from.dx, mid), bent, b, colour);
        _link(
            canvas, Offset(from.dx, mid), Offset(to.dx, mid), bent, b, colour);
        _link(canvas, Offset(to.dx, mid), to, linkStyle, b, colour);
        if (lit && spec.p("pulses") > 0) {
          // The proof climbing towards the root.
          var f = _frac(t * 0.9 - level * 0.18);
          var path = [to, Offset(to.dx, mid), Offset(from.dx, mid), from];
          var seg = (f * 3).floor().clamp(0, 2);
          pulseDot(canvas, Offset.lerp(path[seg], path[seg + 1], f * 3 - seg)!,
              math.max(1.2, b * 0.05), faded(ac, bright),
              halo: 0.45);
        }
      }
    }
  }
}

// --------------------------------------------------------------------------
// Block field
// --------------------------------------------------------------------------

/// _field is ground covered in stacks of blocks, seen from above at an
/// angle: a city of blocks.
void _field(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var short = math.min(rect.width, rect.height);
  var e = math.max(6.0, short * spec.scale * 1.5);
  var halfW = e * math.sqrt(3) / 2, halfH = e / 2;
  var noise = ValueNoise(spec.seed);
  var rise = spec.p("fieldHeight") * e * 3;
  var fg = spec.foreground, ac = spec.accent;
  var bright = spec.intensity;
  var present = 0.3 + spec.density * 0.7;
  var stroke = math.max(0.6, e * 0.03);

  // The ground's grid seen corner on: [s] counts rows back into the
  // picture, [d] places across. Back to front, so nearer stacks overdraw.
  var across = (rect.width / halfW / 2).ceil() + 2;
  var rows = ((rect.height + rise) / halfH).ceil() + 4;
  var origin = Offset(rect.center.dx, rect.top - halfH * 2);
  // One set of paths and paints for every stack: tens of thousands a frame
  // at the smallest Size.
  var topFace = Path(), leftFace = Path(), rightFace = Path();
  var fill = Paint();
  var edge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke
    ..strokeJoin = StrokeJoin.round;
  for (var s = 0; s < rows; s++) {
    for (var d = -across * 2; d <= across * 2; d++) {
      if ((s + d).isOdd) continue;
      var gi = (s + d) ~/ 2, gj = (s - d) ~/ 2;
      var x = origin.dx + d * halfW;
      var y = origin.dy + s * halfH;
      if (x < rect.left - halfW * 2 || x > rect.right + halfW * 2) continue;
      if (hash(spec.seed + 1, gi, gj) > present) continue;

      var f = noise.fbm(gi * 0.12 + t * 0.05, gj * 0.12 + t * 0.03, octaves: 3);
      // Stepped rather than smooth, which is what makes them blocks.
      var z = (f * rise / (e * 0.5)).round() * e * 0.5;
      var top = Offset(x, y - z);

      var lit = hash(
              spec.seed + 2, gi, gj + (spec.animated ? (t * 0.7).floor() : 0)) <
          spec.p("highlight") * 0.6;
      var colour = lit ? ac : fg;
      var shade = 0.6 + f * 0.6;

      var h = z + e * 0.6;
      _stackFaces(top, halfW, halfH, h, topFace, leftFace, rightFace);
      canvas.drawPath(
          leftFace,
          fill
            ..color = Color.lerp(spec.background, colour,
                (0.22 * shade * bright).clamp(0.0, 1.0))!);
      canvas.drawPath(
          rightFace,
          fill
            ..color = Color.lerp(spec.background, colour,
                (0.12 * shade * bright).clamp(0.0, 1.0))!);
      canvas.drawPath(
          topFace,
          fill
            ..color = Color.lerp(spec.background, colour,
                ((lit ? 0.75 : 0.35) * shade * bright).clamp(0.0, 1.0))!);
      edge.color = faded(colour, bright * (lit ? 0.9 : 0.4));
      canvas.drawPath(topFace, edge);
      canvas.drawLine(Offset(top.dx, top.dy + halfH),
          Offset(top.dx, top.dy + halfH + h), edge);
    }
  }
}

/// _stackFaces sets [topFace], [leftFace] and [rightFace] to a stack's
/// three faces seen corner on: its top's middle at [top], [halfW] and
/// [halfH] the top's half diagonals, [h] tall.
void _stackFaces(Offset top, double halfW, double halfH, double h, Path topFace,
    Path leftFace, Path rightFace) {
  topFace
    ..reset()
    ..moveTo(top.dx, top.dy - halfH)
    ..lineTo(top.dx + halfW, top.dy)
    ..lineTo(top.dx, top.dy + halfH)
    ..lineTo(top.dx - halfW, top.dy)
    ..close();
  leftFace
    ..reset()
    ..moveTo(top.dx - halfW, top.dy)
    ..lineTo(top.dx, top.dy + halfH)
    ..lineTo(top.dx, top.dy + halfH + h)
    ..lineTo(top.dx - halfW, top.dy + h)
    ..close();
  rightFace
    ..reset()
    ..moveTo(top.dx + halfW, top.dy)
    ..lineTo(top.dx, top.dy + halfH)
    ..lineTo(top.dx, top.dy + halfH + h)
    ..lineTo(top.dx + halfW, top.dy + h)
    ..close();
}

// --------------------------------------------------------------------------
// Globe
// --------------------------------------------------------------------------

/// _globe is the network round a slowly turning planet of dots, with
/// transactions arcing between nodes above its surface.
void _globe(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var short = math.min(rect.width, rect.height);
  var view = _GlobeView(
      rect.center,
      short * 0.4 * math.pow(spec.relativeScale, 0.35).toDouble(),
      t * 0.12 + hash(spec.seed, 1, 1) * math.pi * 2);
  var fg = spec.foreground, ac = spec.accent;
  var bright = spec.intensity;

  _globeBall(canvas, view, spec);
  _globeLand(canvas, view, spec);

  var count = 8 + (spec.density * 26).round();
  var nodes = [
    for (var i = 0; i < count; i++)
      (
        math.asin(hash(spec.seed, i, 2) * 1.6 - 0.8),
        hash(spec.seed, i, 3) * math.pi * 2
      ),
  ];
  _globeArcs(canvas, view, spec, nodes, t);
  for (var (lat, lon) in nodes) {
    var (p, z) = view.at(lat, lon);
    if (z <= 0) continue;
    pulseDot(canvas, p, math.max(1.5, view.radius * 0.016),
        faded(Color.lerp(fg, ac, 0.5)!, bright),
        halo: 0.45);
  }
}

/// _GlobeView is the globe as seen: its [centre] and [radius] on the page,
/// turned [yaw] about its axis and tilted towards the viewer.
class _GlobeView {
  _GlobeView(this.centre, this.radius, this.yaw);

  final Offset centre;
  final double radius, yaw;
  static const _tilt = 0.38;
  static final _ct = math.cos(_tilt), _st = math.sin(_tilt);

  /// at is a point on the globe (or [lift] above it) on the page, and how
  /// far it faces the viewer.
  (Offset, double) at(double lat, double lon, [double lift = 0]) {
    var r = 1 + lift;
    var x = math.cos(lat) * math.sin(lon + yaw) * r;
    var y = math.sin(lat) * r;
    var z = math.cos(lat) * math.cos(lon + yaw) * r;
    var y2 = y * _ct - z * _st, z2 = y * _st + z * _ct;
    return (centre + Offset(x, -y2) * radius, z2);
  }
}

/// _globeBall is the globe's body: a halo of the accent round it and the
/// ball itself, lit from the upper left.
void _globeBall(ui.Canvas canvas, _GlobeView view, ProceduralSpec spec) {
  var centre = view.centre, radius = view.radius;
  var fg = spec.foreground, ac = spec.accent, bg = spec.background;
  canvas.drawCircle(
      centre,
      radius * 1.3,
      Paint()
        ..shader = ui.Gradient.radial(centre, radius * 1.3, [
          faded(ac, 0.0),
          faded(ac, 0.28 * spec.intensity),
          faded(ac, 0),
        ], [
          0.72,
          0.78,
          1
        ]));
  canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
            centre + Offset(-radius * 0.35, -radius * 0.4), radius * 1.4, [
          Color.lerp(bg, fg, 0.16)!,
          Color.lerp(bg, const Color(0xFF000000), 0.3)!,
        ]));
}

/// _globeLand is land as dots on a latitude/longitude grid, only where the
/// "landmass" field says, so the globe has continents.
void _globeLand(ui.Canvas canvas, _GlobeView view, ProceduralSpec spec) {
  var fg = spec.foreground;
  var bright = spec.intensity;
  var noise = ValueNoise(spec.seed + 5);
  var land = spec.on("landmass");
  var dots = <double>[];
  var backDots = <double>[];
  var edgeDots = <double>[];
  var step = (3.2 + (1 - spec.density) * 3) * math.pi / 180;
  for (var lat = -math.pi / 2 + step; lat < math.pi / 2; lat += step) {
    var n = math.max(1, (math.cos(lat) * math.pi * 2 / step).round());
    for (var i = 0; i < n; i++) {
      var lon = i / n * math.pi * 2;
      if (land) {
        // Sampled on the sphere, not the map, so the land has no seam and
        // no bands round the poles.
        var px = math.cos(lat) * math.cos(lon),
            py = math.cos(lat) * math.sin(lon);
        var pz = math.sin(lat);
        var f = noise.fbm(px * 1.7 + pz * 0.8 + 5, py * 1.7 - pz * 0.9 + 3,
            octaves: 4);
        if (f < 0.53) continue;
      }
      var (p, z) = view.at(lat, lon);
      // Brightest facing the viewer, fading toward the edge: a disc of dots
      // made a ball.
      (z > 0.45 ? dots : (z > 0 ? edgeDots : backDots))
        ..add(p.dx)
        ..add(p.dy);
    }
  }
  var dotSize = math.max(1.0, view.radius * step * 0.45);
  for (var (points, size, strength) in [
    (backDots, dotSize * 0.8, 0.08),
    (edgeDots, dotSize * 0.9, 0.38),
    (dots, dotSize, 0.75),
  ]) {
    canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(points),
        Paint()
          ..strokeWidth = size
          ..strokeCap = StrokeCap.round
          ..color = faded(fg, strength * bright));
  }
}

/// _globeArcs is transactions between [nodes] (latitude, longitude): each
/// along the great circle, rising higher the further apart they are, with a
/// pulse travelling it.
void _globeArcs(ui.Canvas canvas, _GlobeView view, ProceduralSpec spec,
    List<(double, double)> nodes, double t) {
  var ac = spec.accent;
  var bright = spec.intensity;
  var count = nodes.length;
  var arcs = (count * (0.6 + spec.p("pulses"))).round();
  var line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = math.max(0.8, view.radius * 0.006);
  for (var k = 0; k < arcs; k++) {
    var (lat1, lon1) = nodes[(hash(spec.seed, k, 4) * count).floor() % count];
    var (lat2, lon2) = nodes[(hash(spec.seed, k, 5) * count).floor() % count];
    if (lat1 == lat2 && lon1 == lon2) continue;
    var a = [
      math.cos(lat1) * math.cos(lon1),
      math.cos(lat1) * math.sin(lon1),
      math.sin(lat1)
    ];
    var b = [
      math.cos(lat2) * math.cos(lon2),
      math.cos(lat2) * math.sin(lon2),
      math.sin(lat2)
    ];
    var dot = (a[0] * b[0] + a[1] * b[1] + a[2] * b[2]).clamp(-0.999, 0.999);
    var omega = math.acos(dot);
    var lift = 0.08 + omega * 0.18;
    var pts = <(Offset, double)>[];
    const segs = 28;
    for (var i = 0; i <= segs; i++) {
      var f = i / segs;
      var sa = math.sin((1 - f) * omega) / math.sin(omega);
      var sb = math.sin(f * omega) / math.sin(omega);
      var v = [for (var j = 0; j < 3; j++) a[j] * sa + b[j] * sb];
      var lat = math.asin(v[2].clamp(-1.0, 1.0));
      var lon = math.atan2(v[1], v[0]);
      pts.add(view.at(lat, lon, lift * math.sin(f * math.pi)));
    }
    for (var i = 0; i < segs; i++) {
      var (p0, z0) = pts[i];
      var (p1, z1) = pts[i + 1];
      var front = ((z0 + z1) / 2 + 0.15).clamp(0.0, 1.0);
      line.color = faded(ac, bright * (0.12 + 0.6 * front));
      canvas.drawLine(p0, p1, line);
    }
    var f =
        _frac(t * (0.18 + hash(spec.seed, k, 6) * 0.2) + hash(spec.seed, k, 7));
    var (p, z) = pts[(f * segs).floor().clamp(0, segs)];
    if (z > -0.1) {
      pulseDot(canvas, p, math.max(1.2, view.radius * 0.012), faded(ac, bright),
          halo: 0.45);
    }
  }
}
