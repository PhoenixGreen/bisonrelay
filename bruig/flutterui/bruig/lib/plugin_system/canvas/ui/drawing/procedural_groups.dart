part of 'procedural_settings.dart';

// The look's settings, group by group. Part of ProceduralSettings: its fields,
// lifecycle and build are in procedural_settings.dart.

extension ProceduralGroups on ProceduralSettings {
  List<Widget> _groups(BuildContext context) => [
        CanvasControlGroup(label: label, hideCaption: label.isEmpty, children: [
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
            min: 0,
            max: 1000000,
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
        ]),
        if (looksFor(spec.style).isNotEmpty)
          CanvasExpander(
            label: "Looks",
            remember: "background.looks",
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
          ),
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
        ]),
        CanvasControlGroup(label: "Amount", children: [
          _amount(null, "Density", spec.density, Amounts.unit,
              (v) => _set(spec.copyWith(density: v))),
          // Size and Variation: the pattern's unit and how far it may differ
          // from itself. Not for Rings, which has its own width and jitter.
          if (spec.style != ProceduralStyle.rings &&
              spec.style != ProceduralStyle.pitch)
            _amount(
                null,
                "Size",
                spec.scale,
                const Amount(minProceduralScale, 0.25),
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
            min: -360,
            max: 360,
            width: 54,
            suffix: "°",
            onChanged: (v) => _set(spec.copyWith(rotation: v)),
            onCommit: onCommit,
          ),
        ]),
        ..._ownGroups(),
        if (spec.style.usesGlyphs) _symbols(),
        // Metal's own settings: brushing and rust have no name among the five.
        if (spec.style == ProceduralStyle.metal) _metalGroup(),
        // Rings' own settings: where each ring starts and ends, and between.
        if (spec.style == ProceduralStyle.rings) ...[
          // Later sections stay shut until wanted: seventeen number fields,
          // each with state, focus node and controller, cost 40 ms a build.
          CanvasControlGroup(label: "Rings", children: [
            CanvasNumberField(
              key: const ValueKey("ringCount"),
              label: "How many",
              value: rings.count.toDouble(),
              min: Amounts.ringCount.least,
              max: Amounts.ringCount.most,
              width: 54,
              onChanged: (v) => _rings(rings.copyWith(count: v.round())),
              onCommit: onCommit,
            ),
            CanvasNumberField(
              key: const ValueKey("ringWidth"),
              label: "Width",
              decimals: 4,
              width: 66,
              // A thousandth a pixel, not the ten-thousandth the digits imply:
              // across a fifth of the page the last digit is two thousand
              // pixels of drag. Shift gives ten-thousandths.
              step: 0.001,
              value: rings.width,
              min: Amounts.ringWidth.least,
              max: Amounts.ringWidth.most,
              onChanged: (v) {
                onBegin();
                _rings(rings.copyWith(width: v));
              },
              onCommit: onCommit,
            ),
            CanvasNumberField(
              key: const ValueKey("ringAccentEvery"),
              label: "Accent every",
              value: rings.accentEvery.toDouble(),
              min: Amounts.accentEvery.least,
              max: Amounts.accentEvery.most,
              width: 54,
              onChanged: (v) => _rings(rings.copyWith(accentEvery: v.round())),
              onCommit: onCommit,
            ),
            _amount("ringSpacing", "Spacing", rings.spacing,
                Amounts.ringSpacing, (v) => _rings(rings.copyWith(spacing: v))),
          ]),
          CanvasExpander(
              label: "Where they run",
              remember: "rings.where",
              children: [
                CanvasControlGroup(
                    label: "Where they run",
                    hideCaption: true,
                    children: [
                      // Each end captioned by where a ring sets off:
                      // shrinking runs backwards, so the near end is where
                      // it arrives. Captioned the other way, sets get built
                      // that begin off the page.
                      for (var near in [!rings.inward, rings.inward])
                        if (near)
                          _amount(
                              "ringFrom",
                              rings.inward ? "Ends at" : "Starts at",
                              rings.from,
                              Amounts.ringReach,
                              (v) => _rings(rings.copyWith(from: v)))
                        else
                          _amount(
                              "ringTo",
                              rings.inward ? "Starts at" : "Ends at",
                              rings.to,
                              Amounts.ringReach,
                              (v) => _rings(rings.copyWith(to: v))),
                      _amount(
                          "ringCentreX",
                          "From across",
                          rings.centreX,
                          Amounts.place,
                          (v) => _rings(rings.copyWith(centreX: v))),
                      _amount(
                          "ringCentreY",
                          "From down",
                          rings.centreY,
                          Amounts.place,
                          (v) => _rings(rings.copyWith(centreY: v))),
                      CanvasToggle(
                        key: const ValueKey("ringInward"),
                        label: "Shrink",
                        value: rings.inward,
                        onChanged: (v) => _ringsNow(rings.copyWith(inward: v)),
                      ),
                      const CanvasHint(
                          "Nought is the middle of the page and one is its furthest "
                          "corner, so a ring that ends at one has left the picture. "
                          "Shrink runs the same journey backwards."),
                    ]),
              ]),
          CanvasExpander(
              label: "Arriving and leaving",
              remember: "rings.fade",
              children: [
                CanvasControlGroup(
                    label: "Arriving and leaving",
                    hideCaption: true,
                    children: [
                      CanvasToggle(
                        key: const ValueKey("ringBuildUp"),
                        label: "Build up",
                        value: rings.buildUp,
                        onChanged: (v) => _ringsNow(rings.copyWith(buildUp: v)),
                      ),
                      _amount(
                          "ringFadeIn",
                          "Fade in",
                          rings.fadeIn,
                          Amounts.unit,
                          (v) => _rings(rings.copyWith(fadeIn: v))),
                      _amount(
                          "ringFadeOut",
                          "Fade out",
                          rings.fadeOut,
                          Amounts.unit,
                          (v) => _rings(rings.copyWith(fadeOut: v))),
                      CanvasDropdown<RingEdge>(
                        key: const ValueKey("ringEdge"),
                        label: "Edge",
                        value: rings.edge,
                        width: 92,
                        options: [for (var e in RingEdge.values) (e, e.label)],
                        onChanged: (v) => _ringsNow(rings.copyWith(edge: v)),
                      ),
                      const CanvasHint(
                          "Fade in and out are what happens at the two ends "
                          "of one ring's life. Build up is what happens at "
                          "the start of the animation: the page begins empty "
                          "and the rings arrive one at a time, rather than "
                          "opening on a set that is already there."),
                    ]),
              ]),
          CanvasExpander(
              label: "How much they differ",
              remember: "rings.jitter",
              children: [
                CanvasControlGroup(
                    label: "How much they differ",
                    hideCaption: true,
                    children: [
                      _amount(
                          "ringSpacingJitter",
                          "Spacing",
                          rings.spacingJitter,
                          Amounts.unit,
                          (v) => _rings(rings.copyWith(spacingJitter: v))),
                      _amount(
                          "ringWidthJitter",
                          "Width",
                          rings.widthJitter,
                          Amounts.unit,
                          (v) => _rings(rings.copyWith(widthJitter: v))),
                      _amount(
                          "ringColorJitter",
                          "Colour",
                          rings.colorJitter,
                          Amounts.unit,
                          (v) => _rings(rings.copyWith(colorJitter: v))),
                    ]),
              ]),
          CanvasExpander(
              label: "Texture",
              remember: "rings.texture",
              children: [
                CanvasControlGroup(
                    label: "Texture",
                    hideCaption: true,
                    children: [
                      _amount("ringNoise", "Noise", rings.noise, Amounts.unit,
                          (v) => _rings(rings.copyWith(noise: v))),
                      _amount(
                          "ringGlitch",
                          "Glitch",
                          rings.glitch,
                          Amounts.unit,
                          (v) => _rings(rings.copyWith(glitch: v))),
                      _amount(
                          "ringDistortion",
                          "Distortion",
                          rings.distortion,
                          Amounts.unit,
                          (v) => _rings(rings.copyWith(distortion: v))),
                      _amount(
                          "ringGrunge",
                          "Grunge",
                          rings.grunge,
                          Amounts.unit,
                          (v) => _rings(rings.copyWith(grunge: v))),
                    ]),
              ]),
          // What the rings carry: its own heading, shut until wanted, with room
          // under it so two headings do not read as one section.
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: CanvasExpander(
              label: "Icons",
              remember: "rings.icons",
              trailing: rings.icons.isEmpty ? null : "${rings.icons.length}",
              children: [
                // Two and no more: one in the middle, one set round a ring.
                // More pictures join that set; they make no more sets.
                for (var place in RingIconPlace.values) ...[
                  if (place != RingIconPlace.values.first)
                    const CanvasSeparator(),
                  CanvasControlGroup(
                    label: place.label,
                    children: _iconSlot(context, rings, place),
                  ),
                ],
              ],
            ),
          ),
        ],
        _effects(),
        // A layer keeps the background's time, at a pace of its own.
        if (layer && spec.moves)
          CanvasControlGroup(label: "Movement", children: [
            _amount("layerSpeed", "Speed", spec.speed, const Amount(0, 6),
                (v) => _set(spec.copyWith(speed: v))),
          ]),
        // Offered wherever something in it can move: its own pattern, a
        // layer's, or its film grain.
        if (!layer && (spec.canMove || spec.effects.grain > 0))
          CanvasControlGroup(label: "Movement", children: [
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
              _amount(
                  "loopTimes",
                  "Times",
                  spec.loopTimes.toDouble(),
                  Amounts.frames,
                  (v) => _set(spec.copyWith(loopTimes: v.round())),
                  decimals: 0,
                  width: 54),
              _amount("loopGap", "Gap", spec.loopGap.toDouble(), Amounts.frames,
                  (v) => _set(spec.copyWith(loopGap: v.round())),
                  decimals: 0, width: 54),
            ],
            if (spec.animated && !spec.inRuns)
              _amount("speed", "Speed", spec.speed, const Amount(0.05, 6),
                  (v) => _set(spec.copyWith(speed: v))),
            // A loop that comes back to where it began, for an export that
            // goes round without a jump. See paintProcedural.
            if (spec.animated && !spec.inRuns) ...[
              _amount(
                  "seamlessFrames",
                  "Loop every",
                  spec.loopFrames.toDouble(),
                  Amounts.frames,
                  (v) => _set(spec.copyWith(loopFrames: v.round())),
                  decimals: 0),
              if (canvasFrames != null)
                CanvasIconButton(
                  key: const ValueKey("seamlessFit"),
                  icon: Icons.all_inclusive,
                  tooltip: "Loop the canvas",
                  onPressed: () =>
                      _setNow(spec.copyWith(loopFrames: canvasFrames)),
                ),
              if (spec.loopFrames > 0)
                _amount("seamlessBlend", "Blend", spec.loopBlend,
                    Amounts.loopBlend, (v) => _set(spec.copyWith(loopBlend: v)),
                    width: 58),
            ],
            if (spec.inRuns) ...[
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
                  onPressed: () =>
                      _setNow(spec.copyWith(passFrames: canvasFrames)),
                ),
              const CanvasHint(
                  "How many frames one run takes, start to finish. Finished "
                  "means finished: for rings, every ring born, travelled and "
                  "gone, with nothing left on the page. Times is how many "
                  "runs there are -- nought is for ever -- and Gap is how "
                  "many frames of stillness sit between one and the next."),
            ],
            // A rest: the frame it stops on, how long it stays, and how long it
            // eases in and out. The pattern's clock is held while the
            // document's runs, so it picks up where it left off.
            if (spec.animated) ...[
              // On a line of their own: where it rests is a separate question.
              const CanvasLineBreak(),
              _amount(
                  "pauseAt",
                  "Pause at",
                  spec.pauseAt.toDouble(),
                  Amounts.frames,
                  (v) => _set(spec.copyWith(pauseAt: v.round())),
                  decimals: 0,
                  width: 58),
              _amount(
                  "pauseFor",
                  "Paused for",
                  spec.pauseFor.toDouble(),
                  Amounts.frames,
                  (v) => _set(spec.copyWith(pauseFor: v.round())),
                  decimals: 0,
                  width: 58),
              if (spec.pauseFor > 0)
                _amount(
                    "pauseEase",
                    "Easing",
                    spec.pauseEase.toDouble(),
                    Amounts.ease,
                    (v) => _set(spec.copyWith(pauseEase: v.round())),
                    decimals: 0,
                    width: 58),
            ],
          ]),
        // The light, which every style has: shut until wanted, as most
        // backgrounds are unlit.
        if (!layer)
          CanvasExpander(
            label: "Lights",
            remember: "background.light",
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
                  _amount(
                      "lightSize",
                      "Size",
                      light.size,
                      const Amount(0.02, 3),
                      (v) => _light(light.copyWith(size: v))),
                  _amount("lightFalloff", "Falloff", light.falloff,
                      Amounts.unit, (v) => _light(light.copyWith(falloff: v))),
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
          ),
      ];
}
