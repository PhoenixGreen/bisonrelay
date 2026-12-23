part of 'procedural_settings.dart';

// Symbols, metal, a look's own groups, each setting's control, and the effects
// over the look. Part of ProceduralSettings: its fields, lifecycle and build
// are in procedural_settings.dart.

extension ProceduralEffects on ProceduralSettings {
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
        _amount("metalRoughness", "Roughness", metal.roughness, Amounts.unit,
            (v) => _metalSet(metal.copyWith(roughness: v))),
        _amount("metalShine", "Shine", metal.shine, Amounts.unit,
            (v) => _metalSet(metal.copyWith(shine: v))),
        _amount("metalRust", "Rust", metal.rust, Amounts.unit,
            (v) => _metalSet(metal.copyWith(rust: v))),
        _amount("metalDamage", "Damage", metal.damage, Amounts.unit,
            (v) => _metalSet(metal.copyWith(damage: v))),
        const CanvasHint("The colours above are the sheet: Base is the "
            "metal, Main is the sheen along the brushing, and Accent is "
            "the rust. Shine is matt at nought and mirrored at one."),
      ]);

  /// _ownGroups is the style's own settings, under their headings. See
  /// StyleParam.
  List<Widget> _ownGroups() {
    var params = spec.style.params;
    if (params.isEmpty) return const [];
    var groups = <String, List<Widget>>{};
    var fineTune = <Widget>[];
    var pitch = spec.style == ProceduralStyle.pitch;
    for (var p in params) {
      if (!spec.shows(p)) continue;
      // A pitch's camera is moved with the orbit pad; its numbers are there
      // for getting one exactly right, behind it.
      if (pitch && ProceduralSettings._fineTune.contains(p.id)) {
        fineTune.add(_paramControl(p));
        continue;
      }
      (groups[p.group ?? spec.style.label] ??= []).add(_paramControl(p));
      // A pitch's Size is how far in the camera is, so it is with the
      // camera, as a zoom: one fits the frame.
      if (spec.style == ProceduralStyle.pitch && p.id == "view") {
        groups["Camera"]!.add(_amount("pitchZoom", "Zoom", spec.relativeScale,
            PitchCamera.zooms, (v) => _set(spec.withRelativeScale(v))));
        groups["Camera"]!.add(pitchShotDropdown(spec, _setNow));
        groups["Camera"]!.add(_orbitPad());
        groups["Camera"]!.add(PitchSavedViews(spec: spec, onChanged: _setNow));
      }
    }
    if (fineTune.isNotEmpty) {
      groups["Camera"]!.add(CanvasExpander(
        label: "Fine tune",
        remember: "pitch.fineTune",
        children: [CanvasWrap(children: fineTune)],
      ));
    }
    return [
      for (var MapEntry(key: label, value: children) in groups.entries)
        CanvasControlGroup(label: label, children: children),
    ];
  }

  /// _orbitPad is the pitch's camera as one control. See PitchOrbitPad.
  Widget _orbitPad() => PitchOrbitPad(
        value: PitchCamera.of(spec),
        onBegin: onBegin,
        onCommit: onCommit,
        onChanged: (camera) => _set(camera.on(spec)),
      );

  Widget _paramControl(StyleParam p) {
    var key = ValueKey("param-${p.id}");
    if (p.isChoice) {
      return CanvasDropdown<int>(
        key: key,
        label: p.label,
        value: spec.choice(p.id),
        width: 110,
        options: [for (var (i, c) in p.choices.indexed) (i, c.label)],
        onChanged: (v) {
          var next = spec.withParam(p.id, v.toDouble());
          // A pitch's View starts on its first shot, framing and all.
          if (spec.style == ProceduralStyle.pitch && p.id == "view") {
            next = PitchView.values[v].shots.first.camera.on(next);
          }
          _setNow(next);
        },
      );
    }
    if (p.toggle) {
      return CanvasToggle(
        key: key,
        label: p.label,
        value: spec.on(p.id),
        onChanged: (v) => _setNow(spec.withParam(p.id, v ? 1 : 0)),
      );
    }
    return CanvasNumberField(
      key: key,
      label: p.label,
      value: spec.p(p.id),
      min: p.min,
      max: p.max,
      decimals: p.decimals,
      width: 62,
      onChanged: (v) {
        onBegin();
        _set(spec.withParam(p.id, v));
      },
      onCommit: onCommit,
    );
  }

  EffectsSpec get fx => spec.effects;

  /// _amount is a number setting held to [range], under [key] when given;
  /// a drag on it is one undo step.
  Widget _amount(String? key, String label, double value, Amount range,
          ValueChanged<double> put,
          {int decimals = 2, double width = 62, String suffix = ""}) =>
      CanvasNumberField(
        key: key == null ? null : ValueKey(key),
        label: label,
        value: value,
        min: range.least,
        max: range.most,
        decimals: decimals,
        suffix: suffix,
        width: width,
        onChanged: (v) {
          onBegin();
          put(v);
        },
        onCommit: onCommit,
      );

  Widget _fxField(String id, String label, double value, Amount range,
          EffectsSpec Function(double) put,
          {int decimals = 2, String suffix = ""}) =>
      _amount("fx-$id", label, value, range,
          (v) => _set(spec.copyWith(effects: put(v))),
          decimals: decimals, suffix: suffix);

  /// _effects is what is done to the pattern once drawn: behind a heading like
  /// the light, each off until wanted.
  Widget _effects() => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: CanvasExpander(
          label: "Effects",
          remember: "background.effects",
          trailing: fx.any ? "On" : "None",
          children: [
            CanvasControlGroup(label: "Finish", children: [
              _fxField("opacity", "Pattern", fx.opacity, Amounts.unit,
                  (v) => fx.copyWith(opacity: v)),
              _fxField("glow", "Glow", fx.glow, Amounts.glow,
                  (v) => fx.copyWith(glow: v)),
              if (fx.glow > 0)
                _fxField("glowSize", "Spread", fx.glowSize, Amounts.unit,
                    (v) => fx.copyWith(glowSize: v)),
              _fxField("blur", "Blur", fx.blur, Amounts.unit,
                  (v) => fx.copyWith(blur: v)),
              if (!layer)
                _amount("fx-vignette", "Vignette", spec.vignette, Amounts.unit,
                    (v) => _set(spec.copyWith(vignette: v))),
              if (!layer) ...[
                const CanvasLineBreak(),
                _fxField("grain", "Grain", fx.grain, Amounts.unit,
                    (v) => fx.copyWith(grain: v)),
              ],
              if (fx.grain > 0 && !layer)
                _fxField("grainSize", "Grain size", fx.grainSize,
                    Amounts.grainSize, (v) => fx.copyWith(grainSize: v),
                    decimals: 1),
              if (fx.grain > 0 && spec.animated && !layer)
                CanvasToggle(
                  key: const ValueKey("fx-grainMoves"),
                  label: "Moves",
                  value: fx.grainMoves,
                  onChanged: (v) => _setNow(
                      spec.copyWith(effects: fx.copyWith(grainMoves: v))),
                ),
              if (!layer)
                _fxField("scanlines", "Scanlines", fx.scanlines, Amounts.unit,
                    (v) => fx.copyWith(scanlines: v)),
              if (fx.scanlines > 0 && !layer)
                _fxField("scanlineSize", "Line gap", fx.scanlineSize,
                    Amounts.scanlineGap, (v) => fx.copyWith(scanlineSize: v),
                    decimals: 1),
            ]),
            // Where the eye goes, and where the pattern keeps clear of what is
            // on top.
            CanvasControlGroup(label: "Focus", children: [
              _fxField("focus", "Fade out", fx.focus, Amounts.unit,
                  (v) => fx.copyWith(focus: v)),
              if (fx.focus > 0) ...[
                _fxField("focusSize", "Size", fx.focusSize, Amounts.focusSize,
                    (v) => fx.copyWith(focusSize: v)),
                _fxField("focusX", "X", fx.focusX, Amounts.place,
                    (v) => fx.copyWith(focusX: v)),
                _fxField("focusY", "Y", fx.focusY, Amounts.place,
                    (v) => fx.copyWith(focusY: v)),
              ],
            ]),
            CanvasControlGroup(label: "Keep clear", children: [
              CanvasDropdown<ClearArea>(
                key: const ValueKey("fx-clear"),
                label: "Area",
                value: fx.clear,
                width: 90,
                options: [for (var a in ClearArea.values) (a, a.label)],
                onChanged: (v) =>
                    _setNow(spec.copyWith(effects: fx.copyWith(clear: v))),
              ),
              if (fx.clear != ClearArea.none) ...[
                _fxField("clearSize", "Size", fx.clearSize, Amounts.unit,
                    (v) => fx.copyWith(clearSize: v)),
                _fxField("clearSoftness", "Softness", fx.clearSoftness,
                    Amounts.unit, (v) => fx.copyWith(clearSoftness: v)),
                _fxField("clearAmount", "Amount", fx.clearAmount, Amounts.unit,
                    (v) => fx.copyWith(clearAmount: v)),
              ],
            ]),
            if (!layer)
              CanvasControlGroup(label: "Colour grade", children: [
                _fxField("hue", "Hue", fx.hue, Amounts.hue,
                    (v) => fx.copyWith(hue: v),
                    decimals: 0, suffix: "°"),
                _fxField("saturation", "Saturation", fx.saturation,
                    Amounts.grade, (v) => fx.copyWith(saturation: v)),
                _fxField("contrast", "Contrast", fx.contrast, Amounts.grade,
                    (v) => fx.copyWith(contrast: v)),
                _fxField("brightness", "Brightness", fx.brightness,
                    Amounts.grade, (v) => fx.copyWith(brightness: v)),
              ]),
          ],
        ),
      );
}
