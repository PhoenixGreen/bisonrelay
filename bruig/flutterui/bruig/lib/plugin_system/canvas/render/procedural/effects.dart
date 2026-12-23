part of 'generators.dart';

// effects.dart is the finish laid over a whole background: the colour grade,
// the clearing masks, scan lines, film grain and the vignette.

/// _gradeFilter is the colour grade as one matrix: hue turned, then
/// saturation, then contrast and brightness.
ui.ColorFilter _gradeFilter(EffectsSpec fx) {
  // Hue turned about the grey axis, luminance-weighted to keep lightness.
  var a = fx.hue * math.pi / 180, c = math.cos(a), s = math.sin(a);
  const lr = 0.213, lg = 0.715, lb = 0.072;
  var hue = [
    [
      lr + c * (1 - lr) - s * lr,
      lg - c * lg - s * lg,
      lb - c * lb + s * (1 - lb)
    ],
    [
      lr - c * lr + s * 0.143,
      lg + c * (1 - lg) + s * 0.140,
      lb - c * lb - s * 0.283
    ],
    [
      lr - c * lr - s * (1 - lr),
      lg - c * lg + s * lg,
      lb + c * (1 - lb) + s * lb
    ],
  ];
  var k = 1 + fx.saturation;
  var sr = (1 - k) * 0.2126, sg = (1 - k) * 0.7152, sb = (1 - k) * 0.0722;
  var sat = [
    [sr + k, sg, sb],
    [sr, sg + k, sb],
    [sr, sg, sb + k],
  ];
  List<List<double>> times(List<List<double>> x, List<List<double>> y) => [
        for (var i = 0; i < 3; i++)
          [
            for (var j = 0; j < 3; j++)
              x[i][0] * y[0][j] + x[i][1] * y[1][j] + x[i][2] * y[2][j],
          ],
      ];
  var m = times(sat, hue);
  // Contrast pivots on middle grey; brightness slides everything.
  var gain = fx.contrast >= 0 ? 1 + fx.contrast * 2 : 1 + fx.contrast;
  var offset = (0.5 * (1 - gain) + fx.brightness * 0.5) * 255;
  return ui.ColorFilter.matrix([
    for (var i = 0; i < 3; i++) ...[
      m[i][0] * gain,
      m[i][1] * gain,
      m[i][2] * gain,
      0,
      offset,
    ],
    0,
    0,
    0,
    1,
    0,
  ]);
}

/// _masks removes the pattern away from the focus and from the clear area.
void _masks(ui.Canvas canvas, Rect rect, EffectsSpec fx) {
  var long = math.max(rect.width, rect.height);
  if (fx.focus > 0) {
    var centre = Offset(
        rect.left + rect.width * fx.focusX, rect.top + rect.height * fx.focusY);
    var inner = long * fx.focusSize;
    var outer = inner + long * 0.65;
    canvas.drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.radial(centre, outer, [
            const Color(0xFFFFFFFF),
            const Color(0xFFFFFFFF),
            Color.fromRGBO(255, 255, 255, 1 - fx.focus),
          ], [
            0,
            inner / outer,
            1
          ]));
  }

  if (fx.clear == ClearArea.none || fx.clearAmount <= 0) return;
  var gone = Color.fromRGBO(0, 0, 0, fx.clearAmount);
  var none = const Color(0x00000000);
  // Softness spreads the change across the edge rather than moving it.
  var soft = fx.clearSoftness.clamp(0.0, 1.0);
  var size = fx.clearSize.clamp(0.0, 1.0);
  var hard = size * (1 - soft * 0.6), fade = size * (1 + soft * 0.4) + 1e-4;
  var paint = Paint()..blendMode = BlendMode.dstOut;

  // From an edge, across a fraction of the frame.
  Shader fromEdge(Offset edge, Offset across) => ui.Gradient.linear(
      edge, edge + across * fade, [gone, gone, none], [0, hard / fade, 1]);
  Shader fromMiddle(Offset middle, Offset across) {
    var half = across * (fade / 2);
    var h = hard / fade;
    return ui.Gradient.linear(middle - half, middle + half,
        [none, gone, gone, none], [0, 0.5 - h / 2, 0.5 + h / 2, 1]);
  }

  var w = Offset(rect.width, 0), h = Offset(0, rect.height);
  switch (fx.clear) {
    case ClearArea.none:
      return;
    case ClearArea.centre:
      // An oval the shape of the frame, not a circle.
      canvas.save();
      canvas.translate(rect.center.dx, rect.center.dy);
      canvas.scale(1, rect.height / rect.width);
      var r = rect.width * 0.7 * fade;
      paint.shader = ui.Gradient.radial(
          Offset.zero, r, [gone, gone, none], [0, hard / fade, 1]);
      canvas.drawCircle(Offset.zero, r, paint);
      canvas.restore();
      return;
    case ClearArea.left:
      paint.shader = fromEdge(rect.centerLeft, w);
    case ClearArea.right:
      paint.shader = fromEdge(rect.centerRight, -w);
    case ClearArea.top:
      paint.shader = fromEdge(rect.topCenter, h);
    case ClearArea.bottom:
      paint.shader = fromEdge(rect.bottomCenter, -h);
    case ClearArea.band:
      paint.shader = fromMiddle(rect.center, h);
    case ClearArea.column:
      paint.shader = fromMiddle(rect.center, w);
  }
  canvas.drawRect(rect, paint);
}

/// _scanlines darkens every other line of the frame, as a screen does.
void _scanlines(ui.Canvas canvas, Rect rect, EffectsSpec fx) {
  var short = math.min(rect.width, rect.height);
  var step = math.max(2.0, short * fx.scanlineSize / 1000);
  var paint = Paint()
    ..color = Color.fromRGBO(0, 0, 0, (fx.scanlines * 0.6).clamp(0.0, 1.0));
  for (var y = rect.top; y < rect.bottom; y += step) {
    canvas.drawRect(
        Rect.fromLTWH(rect.left, y, rect.width, step * 0.45), paint);
  }
}

/// _grain is film grain: a lighter or darker speck every few pixels, drawn
/// as points rather than a noise image so it suits any export size.
void _grain(ui.Canvas canvas, Rect rect, EffectsSpec fx, int seed) {
  var short = math.min(rect.width, rect.height);
  var dot = math.max(0.6, short * fx.grainSize / 1000);
  var cell = dot * 1.6;
  // Capped at 260k specks: past that the grain is coarsened instead.
  var cells = rect.width * rect.height / (cell * cell);
  if (cells > 260000) {
    cell *= math.sqrt(cells / 260000);
    dot = cell / 1.6;
  }
  var cols = (rect.width / cell).ceil(), rows = (rect.height / cell).ceil();
  // Each speck's tone first, counted, so the four lists of points are made
  // at their size: a growable list held every coordinate boxed, hundreds of
  // thousands of them a frame.
  var tone = Uint8List(cols * rows);
  var counts = List.filled(4, 0);
  for (var iy = 0; iy < rows; iy++) {
    for (var ix = 0; ix < cols; ix++) {
      var v = hash(seed, ix, iy);
      var b = v < 0.25 ? 0 : (v < 0.5 ? 1 : (v < 0.75 ? 2 : 3));
      tone[iy * cols + ix] = b;
      counts[b]++;
    }
  }
  var buckets = [for (var n in counts) Float32List(n * 2)];
  var filled = List.filled(4, 0);
  for (var iy = 0; iy < rows; iy++) {
    for (var ix = 0; ix < cols; ix++) {
      var b = tone[iy * cols + ix];
      var points = buckets[b];
      var at = filled[b];
      points[at] = rect.left + (ix + hash(seed + 1, ix, iy)) * cell;
      points[at + 1] = rect.top + (iy + hash(seed + 2, ix, iy)) * cell;
      filled[b] = at + 2;
    }
  }
  var a = fx.grain.clamp(0.0, 1.0);
  const tones = [
    (Color(0xFF000000), 0.30),
    (Color(0xFF000000), 0.12),
    (Color(0xFFFFFFFF), 0.10),
    (Color(0xFFFFFFFF), 0.24),
  ];
  for (var (i, (colour, strength)) in tones.indexed) {
    canvas.drawRawPoints(
        ui.PointMode.points,
        buckets[i],
        Paint()
          ..strokeWidth = dot
          ..strokeCap = StrokeCap.square
          ..color = colour.withValues(alpha: strength * a));
  }
}

void _vignette(ui.Canvas canvas, Rect rect, double amount) {
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.radial(
        rect.center,
        math.max(rect.width, rect.height) * 0.72,
        [const Color(0x00000000), Color.fromRGBO(0, 0, 0, amount)],
        [0.45, 1.0],
      ),
  );
}
