part of 'generators.dart';

// lighting.dart is the light thrown across a finished background (LightSpec),
// whatever its style.

/// _paintLight throws one light across the finished background, so every
/// style is lit without code of its own. Added (BlendMode.plus), so it lifts
/// the pattern rather than covering it with a flat disc.
void _paintLight(ui.Canvas canvas, Rect rect, LightSpec light) {
  if (rect.width <= 0 || rect.height <= 0 || light.brightness <= 0) return;

  var radius = math.max(rect.width, rect.height) * light.size.clamp(0.01, 3.0);
  if (radius <= 0) return;

  // Past full, the light burns towards white, as an overexposed light does.
  var over = (light.brightness - 1).clamp(0.0, 1.0);
  var colour = Color.lerp(light.color, const Color(0xFFFFFFFF), over)!;
  var alpha = (light.brightness.clamp(0.0, 1.0) * colour.a).clamp(0.0, 1.0);

  // Where the falloff starts: nought fades from the middle, one is a hard
  // circle with a thin soft edge against aliasing.
  var hard = light.falloff.clamp(0.0, 1.0);

  var centre = Offset(
    rect.left + rect.width * light.x,
    rect.top + rect.height * light.y,
  );

  canvas.save();
  canvas.clipRect(rect);
  canvas.translate(centre.dx, centre.dy);
  // Compass degrees, like every direction in a canvas: 0 is up the page.
  canvas.rotate(light.direction * math.pi / 180);

  // A raking light lands as a long pool. Scaling the canvas rather than
  // using an elliptical gradient keeps the falloff's shape when stretched.
  var stretch = 1 + light.reach.clamp(0.0, 1.0) * 2.4;
  canvas.scale(1, stretch);
  // Thrown forward: the light's position is the pool's near edge.
  var along = -radius * (stretch - 1) / stretch;

  canvas.drawCircle(
    Offset(0, along),
    radius,
    Paint()
      ..blendMode = ui.BlendMode.plus
      ..shader = ui.Gradient.radial(
        Offset(0, along),
        radius,
        [
          colour.withValues(alpha: alpha),
          colour.withValues(alpha: alpha),
          colour.withValues(alpha: 0),
        ],
        [0, hard * 0.92, 1.0],
      ),
  );
  canvas.restore();
}
