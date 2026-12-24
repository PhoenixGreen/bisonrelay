part of 'background_settings.dart';

// background_effects.dart is what is done to a pattern once drawn (finish,
// focus, keeping clear, colour grade), the glyph styles' symbols, the
// Metal style's own settings, and the light thrown over it.

extension _Effects on ProceduralSettings {
  /// _effects is what is done to the pattern once drawn: behind a heading like
  /// the light, each off until wanted.
  Widget _effects() => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: CanvasExpander(
          label: "Effects",
          remember: "$rememberAs.effects",
          trailing: _fx.any ? "On" : "None",
          children: [
            _finishGroup(),
            _focusGroup(),
            _clearGroup(),
            if (!layer) _gradeGroup(),
          ],
        ),
      );

  /// _finishGroup is how strongly the pattern is drawn, its glow and blur, and
  /// (for the background) its vignette, grain and scanlines.
  Widget _finishGroup() => CanvasControlGroup(label: "Finish", children: [
        _fxField("opacity", "Pattern", _fx.opacity, Amounts.unit,
            (v) => _fx.copyWith(opacity: v)),
        _fxField("glow", "Glow", _fx.glow, Amounts.glow,
            (v) => _fx.copyWith(glow: v)),
        if (_fx.glow > 0)
          _fxField("glowSize", "Spread", _fx.glowSize, Amounts.unit,
              (v) => _fx.copyWith(glowSize: v)),
        _fxField("blur", "Blur", _fx.blur, Amounts.unit,
            (v) => _fx.copyWith(blur: v)),
        if (!layer)
          _amount("fx-vignette", "Vignette", spec.vignette, Amounts.unit,
              (v) => _set(spec.copyWith(vignette: v))),
        if (!layer) ...[
          const CanvasLineBreak(),
          _fxField("grain", "Grain", _fx.grain, Amounts.unit,
              (v) => _fx.copyWith(grain: v)),
        ],
        if (_fx.grain > 0 && !layer)
          _fxField("grainSize", "Grain size", _fx.grainSize, Amounts.grainSize,
              (v) => _fx.copyWith(grainSize: v),
              decimals: 1),
        if (_fx.grain > 0 && spec.animated && !layer)
          CanvasToggle(
            key: const ValueKey("fx-grainMoves"),
            label: "Moves",
            value: _fx.grainMoves,
            onChanged: (v) =>
                _setNow(spec.copyWith(effects: _fx.copyWith(grainMoves: v))),
          ),
        if (!layer)
          _fxField("scanlines", "Scanlines", _fx.scanlines, Amounts.unit,
              (v) => _fx.copyWith(scanlines: v)),
        if (_fx.scanlines > 0 && !layer)
          _fxField("scanlineSize", "Line gap", _fx.scanlineSize,
              Amounts.scanlineGap, (v) => _fx.copyWith(scanlineSize: v),
              decimals: 1),
      ]);

  /// _focusGroup is where the eye goes: the pattern faded out round a point.
  Widget _focusGroup() => CanvasControlGroup(label: "Focus", children: [
        _fxField("focus", "Fade out", _fx.focus, Amounts.unit,
            (v) => _fx.copyWith(focus: v)),
        if (_fx.focus > 0) ...[
          _fxField("focusSize", "Size", _fx.focusSize, Amounts.focusSize,
              (v) => _fx.copyWith(focusSize: v)),
          _fxField("focusX", "X", _fx.focusX, Amounts.place,
              (v) => _fx.copyWith(focusX: v)),
          _fxField("focusY", "Y", _fx.focusY, Amounts.place,
              (v) => _fx.copyWith(focusY: v)),
        ],
      ]);

  /// _clearGroup is where the pattern keeps clear of what is on top.
  Widget _clearGroup() => CanvasControlGroup(label: "Keep clear", children: [
        CanvasDropdown<ClearArea>(
          key: const ValueKey("fx-clear"),
          label: "Area",
          value: _fx.clear,
          width: 90,
          options: [for (var a in ClearArea.values) (a, a.label)],
          onChanged: (v) =>
              _setNow(spec.copyWith(effects: _fx.copyWith(clear: v))),
        ),
        if (_fx.clear != ClearArea.none) ...[
          _fxField("clearSize", "Size", _fx.clearSize, Amounts.unit,
              (v) => _fx.copyWith(clearSize: v)),
          _fxField("clearSoftness", "Softness", _fx.clearSoftness, Amounts.unit,
              (v) => _fx.copyWith(clearSoftness: v)),
          _fxField("clearAmount", "Amount", _fx.clearAmount, Amounts.unit,
              (v) => _fx.copyWith(clearAmount: v)),
        ],
      ]);

  /// _gradeGroup is the background's colour grade.
  Widget _gradeGroup() => CanvasControlGroup(label: "Colour grade", children: [
        _fxField(
            "hue", "Hue", _fx.hue, Amounts.hue, (v) => _fx.copyWith(hue: v),
            decimals: 0, suffix: "°"),
        _fxField("saturation", "Saturation", _fx.saturation, Amounts.grade,
            (v) => _fx.copyWith(saturation: v)),
        _fxField("contrast", "Contrast", _fx.contrast, Amounts.grade,
            (v) => _fx.copyWith(contrast: v)),
        _fxField("brightness", "Brightness", _fx.brightness, Amounts.grade,
            (v) => _fx.copyWith(brightness: v)),
      ]);

  /// _symbols is the character set the glyph styles draw from.
  Widget _symbols() => CanvasControlGroup(label: "Symbols", children: [
        // A set to start from, and the set itself as one string, so a
        // character is added by typing it.
        CanvasDropdown<String>(
          key: const ValueKey("glyphSet"),
          label: "Set",
          value: glyphSets
                  .where((g) => g.glyphs == spec.glyphs)
                  .firstOrNull
                  ?.name ??
              "",
          width: 110,
          options: [
            if (!glyphSets.any((g) => g.glyphs == spec.glyphs))
              ("", "Your own"),
            for (var (:name, glyphs: _) in glyphSets) (name, name),
          ],
          onChanged: (name) {
            for (var g in glyphSets) {
              if (g.name == name) _setNow(spec.copyWith(glyphs: g.glyphs));
            }
          },
        ),
        CanvasTextField(
          label: "Characters used",
          value: spec.glyphs,
          width: 240,
          onChanged: (v) => _set(spec.copyWith(glyphs: v)),
          onCommit: onCommit,
        ),
        CanvasIconButton(
          icon: Icons.restart_alt,
          tooltip: "Back to the default characters",
          onPressed: () => _setNow(spec.copyWith(glyphs: defaultGlyphs)),
        ),
      ]);

  /// _metalGroup is the Metal texture's own settings.
  Widget _metalGroup() => CanvasControlGroup(label: "Metal", children: [
        _amount("metalRoughness", "Roughness", _metal.roughness, Amounts.unit,
            (v) => _metalSet(_metal.copyWith(roughness: v))),
        _amount("metalShine", "Shine", _metal.shine, Amounts.unit,
            (v) => _metalSet(_metal.copyWith(shine: v))),
        _amount("metalRust", "Rust", _metal.rust, Amounts.unit,
            (v) => _metalSet(_metal.copyWith(rust: v))),
        _amount("metalDamage", "Damage", _metal.damage, Amounts.unit,
            (v) => _metalSet(_metal.copyWith(damage: v))),
        const CanvasHint("The colours above are the sheet: Base is the "
            "metal, Main is the sheen along the brushing, and Accent is "
            "the rust. Shine is matt at nought and mirrored at one."),
      ]);

  /// _lightsGroup is the light thrown over the background, which every style
  /// has: shut until wanted, as most backgrounds are unlit.
  Widget _lightsGroup() => CanvasExpander(
        label: "Lights",
        remember: "$rememberAs.light",
        trailing: light.on ? "Spotlight" : "None",
        children: [
          CanvasControlGroup(label: "Lights", hideCaption: true, children: [
            CanvasToggle(
              key: const ValueKey("lightOn"),
              label: "Spotlight",
              value: light.on,
              onChanged: (v) => _lightNow(light.copyWith(on: v)),
            ),
            if (!light.on)
              const CanvasHint("A single light thrown over the background, "
                  "whichever one it is. A pattern lit from somewhere reads "
                  "as a place rather than as wallpaper."),
            if (light.on) ...[
              CanvasColorButton(
                key: const ValueKey("lightColour"),
                label: "Colour",
                color: light.color,
                onChanged: (c) => _lightNow(light.copyWith(color: c)),
              ),
              _amount(
                  "lightBrightness",
                  "Brightness",
                  light.brightness,
                  Amounts.brightness,
                  (v) => _light(light.copyWith(brightness: v))),
              _amount("lightSize", "Size", light.size, Amounts.lightSize,
                  (v) => _light(light.copyWith(size: v))),
              _amount("lightFalloff", "Falloff", light.falloff, Amounts.unit,
                  (v) => _light(light.copyWith(falloff: v))),
              const CanvasLineBreak(),
              // A fraction of the frame, not pixels, so a light stays put
              // in a bigger export.
              _amount("lightX", "X", light.x, Amounts.lightPlace,
                  (v) => _light(light.copyWith(x: v)),
                  width: 58),
              _amount("lightY", "Y", light.y, Amounts.lightPlace,
                  (v) => _light(light.copyWith(y: v)),
                  width: 58),
              _amount("lightDirection", "Direction", light.direction,
                  Amounts.turn, (v) => _light(light.copyWith(direction: v)),
                  decimals: 0, width: 58, suffix: "°"),
              _amount("lightReach", "Reach", light.reach, Amounts.unit,
                  (v) => _light(light.copyWith(reach: v)),
                  width: 58),
              CanvasHint(light.reach > 0
                  ? "Direction is which way the light is thrown, off a "
                      "compass. Reach is how far it rakes across the "
                      "surface, and the pool is thrown forward from X and "
                      "Y rather than sitting in the middle of it."
                  : "A light shone straight on lands as a circle whichever "
                      "way it is pointed. Turn Reach up to rake it across "
                      "the surface and the direction starts to show."),
            ],
          ]),
        ],
      );
}
