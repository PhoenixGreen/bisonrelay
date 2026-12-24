part of 'background_settings.dart';

// background_groups.dart is the groups every pattern has: its style and
// looks, colours and amounts, the style's own settings, and its movement;
// and the style, look and palette choosers the text and shape fills and
// the scenery's layers share.

extension _Groups on ProceduralSettings {
  /// _styleGroup is the style, its seed and shuffle, the reset, and a pitch's
  /// sport.
  Widget _styleGroup() =>
      // No caption: the panel's own header says whose background this is.
      CanvasControlGroup(label: "", hideCaption: true, children: [
        // See patternStyleDropdown.
        patternStyleDropdown(
          key: const ValueKey("backgroundStyle"),
          spec: spec,
          onChanged: _setNow,
        ),
        // The seed and its shuffle together: the number is seldom typed, but
        // pressed until something good appears, then written down.
        CanvasNumberField(
          label: "Seed",
          value: spec.seed.toDouble(),
          min: Amounts.seed.least,
          max: Amounts.seed.most,
          width: 62,
          onChanged: (v) => _set(spec.copyWith(seed: v.round())),
          onCommit: onCommit,
        ),
        CanvasIconButton(
          icon: Icons.casino_outlined,
          tooltip: "Try the next variation",
          onPressed: () => _setNow(spec.shuffled()),
        ),
        // Back to the beginning, beside the shuffle: the two ways out of a
        // pattern fiddled with past remembering.
        if (onReset != null && !layer)
          CanvasIconButton(
            key: const ValueKey("resetBackground"),
            icon: Icons.restart_alt,
            tooltip: "Put every setting here back to its default",
            onPressed: onReset,
          ),
        if (spec.style == ProceduralStyle.pitch)
          CanvasDropdown<PitchSport>(
            label: "Sport",
            value: spec.sport,
            width: 148,
            options: [for (var s in PitchSport.values) (s, s.label)],
            onChanged: (v) => _setNow(spec.copyWith(sport: v)),
          ),
      ]);

  /// _looksGroup is the style's ready-made looks.
  Widget _looksGroup() => CanvasExpander(
        label: "Looks",
        remember: "$rememberAs.looks",
        initiallyOpen: true,
        trailing: lookMatching(spec)?.name ?? "Custom",
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: canvasGroupGap - 10),
            child: LooksGrid(
              spec: spec,
              onPick: (look) => _setNow(withLook(spec, look)),
            ),
          ),
        ],
      );

  /// _coloursGroup is the palette and the three colours, each with its fade.
  Widget _coloursGroup(BuildContext context) =>
      CanvasControlGroup(label: "Colours", children: [
        // All three colours at once, chosen to go together, or the app's own.
        patternPaletteDropdown(
          context,
          key: const ValueKey("backgroundPalette"),
          spec: spec,
          onChanged: _setNow,
        ),
        const CanvasLineBreak(),
        // The base colour and the one it fades to, both in the picker. A
        // layer's base is the background's, unless it is plain: a wash.
        if (!layer || spec.style == ProceduralStyle.plain)
          CanvasColorButton(
            label: "Base",
            color: spec.background,
            gradient: spec.gradient,
            onChanged: (c) => _setNow(spec.copyWith(background: c)),
            onGradientChanged: (g) => _setNow(g == null
                ? spec.copyWith(flatBackground: true)
                : spec.copyWith(gradient: g)),
          ),
        CanvasColorButton(
          label: "Main",
          color: spec.foreground,
          gradient: spec.foregroundFade,
          onChanged: (c) => _setNow(spec.copyWith(foreground: c)),
          onGradientChanged: (g) => _setNow(g == null
              ? spec.copyWith(flatForeground: true)
              : spec.copyWith(foregroundFade: g)),
        ),
        CanvasColorButton(
          label: "Accent",
          color: spec.accent,
          gradient: spec.accentFade,
          onChanged: (c) => _setNow(spec.copyWith(accent: c)),
          onGradientChanged: (g) => _setNow(g == null
              ? spec.copyWith(flatAccent: true)
              : spec.copyWith(accentFade: g)),
        ),
      ]);

  /// _amountGroup is the five controls every style reads, and the rotation.
  Widget _amountGroup() => CanvasControlGroup(label: "Amount", children: [
        _amount(null, "Density", spec.density, Amounts.unit,
            (v) => _set(spec.copyWith(density: v))),
        // Size and Variation: the pattern's unit and how far it may differ
        // from itself. Not for Rings, which has its own width and jitter.
        if (spec.style != ProceduralStyle.rings &&
            spec.style != ProceduralStyle.pitch)
          _amount(null, "Size", spec.scale, Amounts.scale,
              (v) => _set(spec.copyWith(scale: v)),
              decimals: 3),
        _amount(null, "Brightness", spec.intensity, Amounts.unit,
            (v) => _set(spec.copyWith(intensity: v))),
        if (spec.style != ProceduralStyle.rings)
          _amount(null, "Variation", spec.variation, Amounts.unit,
              (v) => _set(spec.copyWith(variation: v))),
        CanvasNumberField(
          label: "Rotation",
          value: spec.rotation,
          min: Amounts.turn.least,
          max: Amounts.turn.most,
          width: 54,
          suffix: "°",
          onChanged: (v) => _set(spec.copyWith(rotation: v)),
          onCommit: onCommit,
        ),
      ]);

  /// _ownGroups is the style's own settings, under their headings. See
  /// StyleParam.
  List<Widget> _ownGroups() {
    var params = spec.style.params;
    if (params.isEmpty) return const [];
    var groups = <String, List<Widget>>{};
    var fineTune = <Widget>[];
    String? fineGroup;
    for (var p in params) {
      if (!spec.shows(p)) continue;
      var group = p.group ?? spec.style.label;
      // A camera is moved with its pad; its numbers are there for getting
      // one exactly right, behind it.
      if (p.fine) {
        fineTune.add(_paramControl(p));
        fineGroup = group;
        continue;
      }
      var into = groups[group] ??= [];
      into.add(_paramControl(p));
      // A pitch's Size is how far in the camera is, so it is with the
      // camera, as a zoom: one fits the frame.
      if (p.camera) {
        into.addAll([
          _amount("pitchZoom", "Zoom", spec.relativeScale, PitchCamera.zooms,
              (v) => _set(spec.withRelativeScale(v))),
          pitchShotDropdown(spec, _setNow),
          _orbitPad(),
          PitchSavedViews(spec: spec, onChanged: _setNow),
        ]);
      }
    }
    if (fineGroup != null) {
      (groups[fineGroup] ??= []).add(CanvasExpander(
        label: "Fine tune",
        remember: "$rememberAs.pitch.fineTune",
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

  /// _layerMovementGroup is a layer's pace: it keeps the background's time.
  Widget _layerMovementGroup() =>
      CanvasControlGroup(label: "Movement", children: [
        _amount("layerSpeed", "Speed", spec.speed, Amounts.layerSpeed,
            (v) => _set(spec.copyWith(speed: v))),
      ]);

  /// _movementGroup is whether the background moves, how fast, and how its
  /// runs, loop and rest are timed.
  Widget _movementGroup() => CanvasControlGroup(label: "Movement", children: [
        CanvasToggle(
          key: const ValueKey("animate"),
          label: "Animate",
          value: spec.animated,
          onChanged: (v) => _setNow(spec.copyWith(animated: v)),
        ),
        // How many runs, and the rest between them. Nought times is for
        // ever, so there is no Loop switch. Either makes the movement
        // counted, so Frames replaces Speed.
        if (spec.animated) ...[
          _amount("loopTimes", "Times", spec.loopTimes.toDouble(),
              Amounts.frames, (v) => _set(spec.copyWith(loopTimes: v.round())),
              decimals: 0, width: 54),
          _amount("loopGap", "Gap", spec.loopGap.toDouble(), Amounts.frames,
              (v) => _set(spec.copyWith(loopGap: v.round())),
              decimals: 0, width: 54),
        ],
        if (spec.animated && !spec.inRuns)
          _amount("speed", "Speed", spec.speed, Amounts.speed,
              (v) => _set(spec.copyWith(speed: v))),
        // A loop that comes back to where it began, for an export that
        // goes round without a jump. See paintProcedural.
        if (spec.animated && !spec.inRuns) ..._seamlessLoop(),
        if (spec.inRuns) ..._runs(),
        // A rest: the frame it stops on, how long it stays, and how long it
        // eases in and out. The pattern's clock is held while the
        // document's runs, so it picks up where it left off.
        if (spec.animated) ..._rest(),
      ]);

  /// _seamlessLoop is a loop that comes back to where it began, for an export
  /// that goes round without a jump. See paintProcedural.
  List<Widget> _seamlessLoop() => [
        _amount("seamlessFrames", "Loop every", spec.loopFrames.toDouble(),
            Amounts.frames, (v) => _set(spec.copyWith(loopFrames: v.round())),
            decimals: 0),
        if (canvasFrames != null)
          CanvasIconButton(
            key: const ValueKey("seamlessFit"),
            icon: Icons.all_inclusive,
            tooltip: "Loop the canvas",
            onPressed: () => _setNow(spec.copyWith(loopFrames: canvasFrames)),
          ),
        if (spec.loopFrames > 0)
          _amount("seamlessBlend", "Blend", spec.loopBlend, Amounts.loopBlend,
              (v) => _set(spec.copyWith(loopBlend: v)),
              width: 58),
      ];

  /// _runs is a counted movement: its frames, its runs and the gap between.
  List<Widget> _runs() => [
        _amount(
            "passFrames",
            "Frames",
            spec.passFrames.toDouble(),
            Amounts.runFrames,
            (v) => _set(spec.copyWith(passFrames: v.round())),
            decimals: 0),
        // Fit the run to what it is under: a movement ending after the
        // last frame is never seen to end.
        if (canvasFrames != null)
          CanvasIconButton(
            key: const ValueKey("passFramesFit"),
            icon: Icons.fit_screen_outlined,
            tooltip: "Make one run the length of the canvas "
                "($canvasFrames frames)",
            onPressed: () => _setNow(spec.copyWith(passFrames: canvasFrames)),
          ),
        const CanvasHint(
            "How many frames one run takes, start to finish. Finished "
            "means finished: for rings, every ring born, travelled and "
            "gone, with nothing left on the page. Times is how many "
            "runs there are -- nought is for ever -- and Gap is how "
            "many frames of stillness sit between one and the next."),
      ];

  /// _rest is the frame the pattern stops on, how long it stays, and how long
  /// it eases in and out.
  List<Widget> _rest() => [
        // On a line of their own: where it rests is a separate question.
        const CanvasLineBreak(),
        _amount("pauseAt", "Pause at", spec.pauseAt.toDouble(), Amounts.frames,
            (v) => _set(spec.copyWith(pauseAt: v.round())),
            decimals: 0, width: 58),
        _amount("pauseFor", "Paused for", spec.pauseFor.toDouble(),
            Amounts.frames, (v) => _set(spec.copyWith(pauseFor: v.round())),
            decimals: 0, width: 58),
        if (spec.pauseFor > 0)
          _amount("pauseEase", "Easing", spec.pauseEase.toDouble(),
              Amounts.ease, (v) => _set(spec.copyWith(pauseEase: v.round())),
              decimals: 0, width: 58),
      ];
}

/// patternStyleDropdown chooses a pattern's style, shown rather than named,
/// under the kind each one is. Choosing one starts from its first look: a style
/// in the last one's colours and numbers is rarely a good picture of it.
Widget patternStyleDropdown({
  Key? key,
  required ProceduralSpec spec,
  required ValueChanged<ProceduralSpec> onChanged,
  String label = "Style",
  double width = 150,
}) =>
    CanvasDropdown<ProceduralStyle>(
      key: key,
      label: label,
      value: spec.style,
      width: width,
      options: [
        for (var f in StyleFamily.values)
          for (var s in ProceduralStyle.values)
            if (s.family == f) (s, s.label),
      ],
      groupOf: (s) => s.family.label,
      leading: (s) => ProceduralThumb(styleThumbSpec(s)),
      onChanged: (v) {
        if (v == spec.style) return;
        var first = looksFor(v).firstOrNull;
        onChanged(first == null
            ? spec.copyWith(style: v, params: const {})
            : withLook(spec, first));
      },
    );

/// patternLookDropdown chooses one of a style's looks, each shown.
Widget patternLookDropdown({
  Key? key,
  required ProceduralSpec spec,
  required ValueChanged<ProceduralSpec> onChanged,
  double width = 150,
}) {
  var looks = looksFor(spec.style);
  var chosen = lookMatching(spec)?.name ?? "";
  return CanvasDropdown<String>(
    key: key,
    label: "Look",
    value: chosen,
    width: width,
    options: [
      if (chosen.isEmpty) ("", "Custom"),
      for (var l in looks) (l.name, l.name),
    ],
    leading: (name) {
      var look = looks.where((l) => l.name == name).firstOrNull;
      return look == null
          ? const SizedBox(width: 36, height: 20)
          : ProceduralThumb(look.spec);
    },
    onChanged: (name) {
      for (var l in looks) {
        if (l.name == name) onChanged(withLook(spec, l));
      }
    },
  );
}

/// patternPaletteDropdown recolours a pattern with a palette or the app's own.
Widget patternPaletteDropdown(
  BuildContext context, {
  Key? key,
  required ProceduralSpec spec,
  required ValueChanged<ProceduralSpec> onChanged,
  double width = 150,
}) {
  var theme = _themePalette(context);
  // None where the colours are no palette's: Custom, which picks nothing.
  var shown = theme.matches(spec)
      ? theme
      : backgroundPalettes.where((p) => p.matches(spec)).firstOrNull;
  return CanvasDropdown<BackgroundPalette?>(
    key: key,
    label: "Palette",
    value: shown,
    width: width,
    options: [
      if (shown == null) (null, "Custom"),
      (theme, theme.name),
      for (var p in backgroundPalettes) (p, p.name),
    ],
    leading: _paletteSwatch,
    onChanged: (p) {
      if (p != null) onChanged(p.on(spec));
    },
  );
}

/// _themePalette is the colours the app is wearing, as a palette.
BackgroundPalette _themePalette(BuildContext context) {
  var c = Theme.of(context).colorScheme;
  return BackgroundPalette("My theme", c.surface, c.primary, c.secondary,
      baseTo: c.surfaceContainerHighest);
}

/// _paletteSwatch is a palette's colours side by side, or a blank the same
/// size for none.
Widget _paletteSwatch(BackgroundPalette? p) => SizedBox(
      width: 36,
      height: 16,
      child: p == null
          ? null
          : ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var c in p.colours)
                      Expanded(child: ColoredBox(color: c)),
                  ]),
            ),
    );
