part of 'generators.dart';

// rings.dart is the Rings style: rings travelling out of or into a point, and
// the icons stamped along them or loose.

/// _rings is concentric rings travelling out of, or into, a point. Each ring
/// lives from [RingSpec.from] to [RingSpec.to] (one is the page's far
/// corner), the set spread evenly through that life. [page] is the canvas,
/// not the larger area a turned pattern is painted over.
void _rings(ui.Canvas canvas, Rect page, ProceduralSpec spec, double t,
    int round, CanvasImageSource? images) {
  var ring = spec.rings;
  var count = ring.count.clamp(1, 200);
  var centre = Offset(
    page.left + page.width * ring.centreX,
    page.top + page.height * ring.centreY,
  );
  // To the farthest corner, so an off-centre set still crosses the page.
  var reach = [
    (centre - page.topLeft).distance,
    (centre - page.topRight).distance,
    (centre - page.bottomLeft).distance,
    (centre - page.bottomRight).distance,
  ].reduce(math.max);
  var unit = math.min(page.width, page.height);
  // One life per [proceduralPass] at speed one.
  var moving = spec.animated ? t * 0.15 : 0.0;

  for (var i = 0; i < count; i++) {
    // Per-ring numbers from seed and index, so a ring keeps width and colour.
    var jitter = (hash(spec.seed + 11, i, 0) - 0.5) * ring.spacingJitter;
    // Age always runs forwards: shrinking rings are born at the outside,
    // not played backwards. Negative is not yet born (see RingSpec.buildUp).
    var age = ring.ageOf(i, moving, jitter: jitter);
    // Whether something of age [at] is born and not yet gone; also asked of
    // pictures offset in age from the ring, which can outlive it.
    bool alive(double at) =>
        !(ring.buildUp && spec.animated && at < 0) && !(spec.inRuns && at > 1);
    var through = ring.spread(i, moving, jitter: jitter);

    // Spacing bunches rings towards one end (a half is even). By age, since
    // a carried icon ahead or behind (RingIcon.driftWhen) follows it too.
    var bias = ring.spacing.clamp(0.05, 0.95);
    double radiusAt(double at) {
      var eased = math.pow(at, bias <= 0 ? 1 : (0.5 / bias)).toDouble();
      var place = ring.inward ? 1 - eased : eased;
      return reach * (ring.from + (ring.to - ring.from) * place);
    }

    // The fade follows the life, not the place on the page.
    var fade = ring.alphaAt(through);
    var alpha = fade * spec.intensity.clamp(0.0, 1.0);
    // An invisible ring may still carry a visible picture (see
    // RingIcon.opacity and holdIn), so only skip it when it carries none.
    var showRing = alpha > 0.004 && alive(age);
    var carries = ring.icons
        .any((carried) => carried.ring - 1 == i && carried.asset.isNotEmpty);
    if (!showRing && !carries) continue;
    if (hash(spec.seed, i, 3) > spec.density * 1.6) continue;

    var radius = radiusAt(through);
    if (radius <= 0.5) continue;

    var paint = _ringPaint(spec, i, unit, fade, alpha);

    if (showRing) _drawRing(canvas, centre, radius, spec, ring, i, paint);

    // Icons after the ring so they sit on the line, at the ring's strength.
    for (var icon in ring.icons) {
      if (icon.ring - 1 != i || icon.asset.isEmpty) continue;
      _drawRingIcons(canvas, images, icon, spec, ring, i, centre, age, alive,
          radiusAt, spec.intensity.clamp(0.0, 1.0), unit, round);
    }
  }

  _drawLooseIcons(canvas, images, spec, centre, t, unit, round);
}

/// _ringPaint is the stroke ring [i] of [spec] is drawn with, [fade]
/// through its life and [alpha] strong, its width a share of [unit].
Paint _ringPaint(
    ProceduralSpec spec, int i, double unit, double fade, double alpha) {
  var ring = spec.rings;
  var width = math.max(
      0.4,
      unit *
          ring.width *
          (1 + (hash(spec.seed + 3, i, 1) - 0.5) * 2 * ring.widthJitter));
  // A soft edge fades the width too: a hairline at a fifth of its strength
  // looks much like one at half, so alpha alone does not read as arriving.
  if (ring.edge == RingEdge.soft) width *= 0.25 + 0.75 * fade;

  // Every accentEvery-th ring in the accent, so the set has a rhythm rather
  // than looking like a target, with colorJitter towards the other.
  var accent = ring.accentEvery > 0 && i % ring.accentEvery == 0;
  var mix = hash(spec.seed + 7, i, 2) * ring.colorJitter;
  var color = Color.lerp(accent ? spec.accent : spec.foreground,
      accent ? spec.foreground : spec.accent, mix)!;

  return Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..color = faded(color, alpha);
}

/// _drawLooseIcons draws the icons on no ring (RingIcon.ring 0), at [t]
/// through the pattern's runs. See _drawLooseIcon.
void _drawLooseIcons(ui.Canvas canvas, CanvasImageSource? images,
    ProceduralSpec spec, Offset centre, double t, double unit, int round) {
  var ring = spec.rings;
  for (var icon in ring.icons) {
    if (icon.ring > 0 || icon.asset.isEmpty) continue;
    var span = proceduralRunSeconds(spec);
    var over = !spec.animated || span <= 0 ? 0.0 : t / span;
    if (spec.inRuns && over > 1) continue;
    var within = over % 1;
    _drawLooseIcon(
        canvas,
        images,
        icon,
        spec,
        ring,
        centre,
        within < 0 ? within + 1 : within,
        spec.intensity.clamp(0.0, 1.0),
        unit,
        round);
  }
}

/// _Pictures is the weighted set of pictures an icon may be drawn as (weight
/// two is picked twice as often as one; nought never), each resolved once.
class _Pictures {
  final CanvasImageSource images;
  final List<(String, double)> choices;
  final double weighed;
  final Map<String, (CanvasVector?, ui.Image?, Size)?> made = {};

  _Pictures._(this.images, this.choices, this.weighed);

  static _Pictures? of(CanvasImageSource? images, RingIcon icon) {
    if (images == null) return null;
    var choices = <(String, double)>[
      if (icon.asset.isNotEmpty) (icon.asset, icon.weight.clamp(0.0, 100.0)),
      for (var pick in icon.also)
        if (pick.asset.isNotEmpty) (pick.asset, pick.weight.clamp(0.0, 100.0)),
    ];
    var weighed = choices.fold(0.0, (sum, c) => sum + c.$2);
    if (choices.isEmpty || weighed <= 0) return null;
    return _Pictures._(images, choices, weighed);
  }

  /// chosen is the picture for one place, by weight.
  String chosen(double roll) {
    var want = roll.clamp(0.0, 0.999999) * weighed;
    for (var (asset, weight) in choices) {
      want -= weight;
      if (want < 0) return asset;
    }
    return choices.last.$1;
  }

  (CanvasVector?, ui.Image?, Size)? drawing(String asset) =>
      made.putIfAbsent(asset, () {
        var vector = images.resolveVector(asset);
        var bitmap = vector == null
            ? images.resolve(asset, const BackgroundRemoval())
            : null;
        var natural = vector?.size ??
            (bitmap == null
                ? Size.zero
                : Size(bitmap.width.toDouble(), bitmap.height.toDouble()));
        if (natural.width <= 0 || natural.height <= 0) return null;
        return (vector, bitmap, natural);
      });
}

void _stamp(ui.Canvas canvas, _Pictures from, RingIcon icon, String asset,
    Offset at, double turn, double side, double alpha) {
  if (side < 1 || alpha <= 0.004) return;
  var drawing = from.drawing(asset);
  if (drawing == null) return;
  var (vector, bitmap, natural) = drawing;

  var paint = Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: alpha);
  if (icon.tinted) {
    // srcIn keeps the shape and replaces the colour. The fade stays in the
    // paint only: filter and paint alphas multiply.
    paint.colorFilter = ui.ColorFilter.mode(icon.tint, BlendMode.srcIn);
  }
  // Fitted to a square of [side], so different shapes look the same size.
  var scale = side / math.max(natural.width, natural.height);

  canvas.save();
  canvas.translate(at.dx, at.dy);
  if (turn != 0) canvas.rotate(turn);
  canvas.scale(scale);
  canvas.translate(-natural.width / 2, -natural.height / 2);
  if (vector != null) {
    // A vector has its own colours and alpha, so the paint goes on a layer.
    canvas.saveLayer(Rect.fromLTWH(0, 0, natural.width, natural.height), paint);
    canvas.drawPicture(vector.picture);
    canvas.restore();
  } else {
    canvas.drawImage(bitmap!, Offset.zero, paint);
  }
  canvas.restore();
}

/// _iconStrength is how strongly an icon is drawn at [at] in the ring's
/// life: its own opacity if set, otherwise the ring's, skipping the fades
/// it holds (holdIn, holdOut).
double _iconStrength(RingIcon icon, RingSpec ring, double at) =>
    icon.opacity ??
    ring.alphaAt(at, arriving: !icon.holdIn, leaving: !icon.holdOut);

/// _iconSide clamps [side] to the icon's smallest and largest, fractions of
/// the page ([unit]), so a growing ring cannot grow it off the page.
double _iconSide(RingIcon icon, double side, double unit) {
  if (icon.smallest != null) side = math.max(side, icon.smallest! * unit);
  if (icon.largest != null) side = math.min(side, icon.largest! * unit);
  return side;
}

/// _drawLooseIcon draws a picture on no ring, at the rings' centre: its
/// moment is how far through a run the pattern is, its size a fraction of
/// the page. With both fades held it is a badge for the whole animation.
void _drawLooseIcon(
    ui.Canvas canvas,
    CanvasImageSource? images,
    RingIcon icon,
    ProceduralSpec spec,
    RingSpec ring,
    Offset centre,
    double through,
    double strength,
    double unit,
    int round) {
  if (icon.firstRunOnly && round > 0) return;
  var from = _Pictures.of(images, icon);
  if (from == null) return;

  var alpha = (_iconStrength(icon, ring, through) * strength).clamp(0.0, 1.0);
  var side = _iconSide(icon, unit * icon.size.clamp(0.01, 4.0), unit);
  _stamp(canvas, from, icon, from.chosen(hash(spec.seed + 23, 0, 99)), centre,
      icon.turn * math.pi / 180, side, alpha);
}

/// _drawRingIcons puts one icon setting's pictures on a ring: in the middle,
/// one sized against the ring so it grows with it; around, several spaced
/// along it, each facing out and drifted on its own (see RingDrift).
void _drawRingIcons(
    ui.Canvas canvas,
    CanvasImageSource? images,
    RingIcon icon,
    ProceduralSpec spec,
    RingSpec ring,
    int index,
    Offset centre,
    double age,
    bool Function(double) alive,
    double Function(double) radiusAt,
    double strength,
    double unit,
    int round) {
  if (strength <= 0.004) return;
  if (icon.firstRunOnly && round > 0) return;
  var from = _Pictures.of(images, icon);
  if (from == null) return;

  /// moment is where a picture offset by [drift] is in the ring's life, or
  /// null when not yet born or already gone. Wrapped rather than clamped,
  /// or a picture drifted back would sit frozen at the start.
  double? moment(double drift) {
    var at = age + drift;
    if (!alive(at)) return null;
    var wrapped = at % 1;
    return wrapped < 0 ? wrapped + 1 : wrapped;
  }

  if (icon.place == RingIconPlace.middle) {
    var mine = moment(0);
    if (mine == null) return;
    var side =
        _iconSide(icon, radiusAt(mine) * icon.size.clamp(0.01, 4.0), unit);
    var alpha = (_iconStrength(icon, ring, mine) * strength).clamp(0.0, 1.0);
    _stamp(canvas, from, icon, from.chosen(hash(spec.seed + 23, index, 99)),
        centre, icon.turn * math.pi / 180, side, alpha);
    return;
  }

  var many = icon.count.clamp(1, 60);
  for (var n = 0; n < many; n++) {
    // A roll per picture and per property, so they do not move together.
    double roll(int of) => hash(spec.seed + 23, index * 64 + of, n);

    // Drifted ahead of or behind its ring in age: it sits at the radius the
    // ring had then, and arrives and leaves then too.
    var mine = moment(icon.driftWhen.at(roll(0)));
    if (mine == null) continue;
    var radius = radiusAt(mine);
    if (radius <= 0.5) continue;

    // Scatter in gaps between pictures, the same whatever the count.
    var gap = 2 * math.pi / many;
    var angle = n * gap + icon.driftWhere.at(roll(1)) * gap;

    var side = _iconSide(
        icon,
        radius *
            (icon.size * (1 + icon.driftSize.at(roll(2)))).clamp(0.01, 4.0),
        unit);

    // A share of the icon's strength (driftFade).
    var alpha = (_iconStrength(icon, ring, mine) *
            strength *
            icon.driftFade.at(roll(4)))
        .clamp(0.0, 1.0);

    _stamp(
        canvas,
        from,
        icon,
        from.chosen(roll(5)),
        centre + Offset(math.cos(angle), math.sin(angle)) * radius,
        angle +
            math.pi / 2 +
            (icon.turn + icon.driftTurn.at(roll(3))) * math.pi / 180,
        side,
        alpha);
  }
}

/// _drawRing draws one ring. A clean or only distorted ring is one call; one
/// with noise, glitch or grunge is walked round in steps.
void _drawRing(ui.Canvas canvas, Offset centre, double radius,
    ProceduralSpec spec, RingSpec ring, int index, Paint paint) {
  var wobbly = ring.noise > 0 || ring.grunge > 0;
  var broken = ring.glitch > 0;

  if (!wobbly && !broken) {
    if (ring.distortion <= 0) {
      canvas.drawCircle(centre, radius, paint);
      return;
    }
    // Distortion alone is a squashed, leaned oval.
    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.rotate(hash(spec.seed + 5, index, 4) * math.pi);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset.zero,
            width: radius * 2 * (1 - ring.distortion * 0.5),
            height: radius * 2 * (1 + ring.distortion * 0.35)),
        paint);
    canvas.restore();
    return;
  }

  var full = paint.strokeWidth;
  var path = _wobblyRing(centre, radius, spec, ring, index);
  if (ring.grunge > 0) {
    // Grunge thins the line as well as breaking it.
    paint.strokeWidth = math.max(0.4, full * (1 - ring.grunge * 0.35));
  }
  canvas.drawPath(path, paint);
  paint.strokeWidth = full;
}

/// _wobblyRing is ring [index]'s outline walked round in steps: wandering
/// with its noise, sliced by its glitch, broken by its grunge.
ui.Path _wobblyRing(Offset centre, double radius, ProceduralSpec spec,
    RingSpec ring, int index) {
  var broken = ring.glitch > 0;
  // Enough steps that the wobble is not a polygon, few enough to be cheap.
  var steps = (36 + radius * 0.35).clamp(36, 220).round();
  var lean = hash(spec.seed + 5, index, 4) * math.pi;
  var squashX = 1 - ring.distortion * 0.5;
  var squashY = 1 + ring.distortion * 0.35;

  Offset at(double turn, double wobble) {
    var x = math.cos(turn) * radius * squashX * wobble;
    var y = math.sin(turn) * radius * squashY * wobble;
    // Leaned about the centre, so a squashed ring lies at an angle.
    return centre +
        Offset(x * math.cos(lean) - y * math.sin(lean),
            x * math.sin(lean) + y * math.cos(lean));
  }

  var path = ui.Path();
  var open = false;
  for (var s = 0; s <= steps; s++) {
    var f = s / steps;
    var turn = f * 2 * math.pi;

    // The outline's wander: jitter plus a slow three-lobed swell.
    var wobble = 1 +
        (hash(spec.seed + 13, index, s % 17) - 0.5) * ring.noise * 0.12 +
        math.sin(turn * 3 + index) * ring.noise * 0.03;

    // Glitch: whole slices knocked out of place, their neighbours not.
    if (broken) {
      var slice = (f * 12).floor();
      if (hash(spec.seed + 17, index, slice) < ring.glitch * 0.5) {
        wobble += (hash(spec.seed + 19, index, slice) - 0.5) * ring.glitch;
      }
    }

    var gone =
        ring.grunge > 0 && hash(spec.seed + 23, index, s) < ring.grunge * 0.45;
    if (gone) {
      open = false;
      continue;
    }

    var spot = at(turn, wobble);
    if (!open) {
      path.moveTo(spot.dx, spot.dy);
      open = true;
    } else {
      path.lineTo(spot.dx, spot.dy);
    }
  }

  return path;
}
