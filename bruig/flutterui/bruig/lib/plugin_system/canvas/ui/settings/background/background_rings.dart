part of 'background_settings.dart';

// background_rings.dart is the Rings style's own settings: where the rings
// run, how they arrive and differ, and the icons they carry, each icon's
// slot with its other pictures and its drift.

extension _Rings on ProceduralSettings {
  /// _put replaces or removes the icon for one of the two placings. A document
  /// holding more than one of a placing is collapsed to the first when touched.
  void _put(RingSpec rings, RingIconPlace place, RingIcon? next) {
    var kept = {
      for (var p in RingIconPlace.values)
        p: p == place
            ? next
            : rings.icons.where((icon) => icon.place == p).firstOrNull,
    };
    _ringsNow(rings.copyWith(icons: [
      for (var p in RingIconPlace.values)
        if (kept[p] != null) kept[p]!,
    ]));
  }

  /// _ringsGroups is the Rings style's own settings: where each ring starts
  /// and ends, and between, and the icons they carry.
  List<Widget> _ringsGroups(BuildContext context) => [
        // Later sections stay shut until wanted: seventeen number fields,
        // each with state, focus node and controller, cost 40 ms a build.
        _ringsMain(),
        _ringsWhere(),
        _ringsFading(),
        _ringsJitter(),
        _ringsTexture(),
        _ringsIcons(context),
      ];

  /// _ringsMain is how many rings, how wide, which in the accent, and their
  /// spacing.
  Widget _ringsMain() => CanvasControlGroup(label: "Rings", children: [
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
        _amount("ringSpacing", "Spacing", rings.spacing, Amounts.ringSpacing,
            (v) => _rings(rings.copyWith(spacing: v))),
      ]);

  /// _ringsWhere is where the rings start and end, and which way they run.
  Widget _ringsWhere() => CanvasExpander(
          label: "Where they run",
          remember: "$rememberAs.rings.where",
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
                  _amount("ringCentreX", "From across", rings.centreX,
                      Amounts.place, (v) => _rings(rings.copyWith(centreX: v))),
                  _amount("ringCentreY", "From down", rings.centreY,
                      Amounts.place, (v) => _rings(rings.copyWith(centreY: v))),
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
          ]);

  /// _ringsFading is how the rings arrive and leave.
  Widget _ringsFading() => CanvasExpander(
          label: "Arriving and leaving",
          remember: "$rememberAs.rings.fade",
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
                  _amount("ringFadeIn", "Fade in", rings.fadeIn, Amounts.unit,
                      (v) => _rings(rings.copyWith(fadeIn: v))),
                  _amount("ringFadeOut", "Fade out", rings.fadeOut,
                      Amounts.unit, (v) => _rings(rings.copyWith(fadeOut: v))),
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
          ]);

  /// _ringsJitter is how much the rings differ from one another.
  Widget _ringsJitter() => CanvasExpander(
          label: "How much they differ",
          remember: "$rememberAs.rings.jitter",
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
          ]);

  /// _ringsTexture is the rings' noise, glitch, grunge and distortion.
  Widget _ringsTexture() => CanvasExpander(
          label: "Texture",
          remember: "$rememberAs.rings.texture",
          children: [
            CanvasControlGroup(label: "Texture", hideCaption: true, children: [
              _amount("ringNoise", "Noise", rings.noise, Amounts.unit,
                  (v) => _rings(rings.copyWith(noise: v))),
              _amount("ringGlitch", "Glitch", rings.glitch, Amounts.unit,
                  (v) => _rings(rings.copyWith(glitch: v))),
              _amount("ringDistortion", "Distortion", rings.distortion,
                  Amounts.unit, (v) => _rings(rings.copyWith(distortion: v))),
              _amount("ringGrunge", "Grunge", rings.grunge, Amounts.unit,
                  (v) => _rings(rings.copyWith(grunge: v))),
            ]),
          ]);

  /// _ringsIcons is what the rings carry: its own heading, shut until
  /// wanted, with room under it so two headings do not read as one section.
  Widget _ringsIcons(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: CanvasExpander(
          label: "Icons",
          remember: "$rememberAs.rings.icons",
          trailing: rings.icons.isEmpty ? null : "${rings.icons.length}",
          children: [
            // Two and no more: one in the middle, one set round a ring.
            // More pictures join that set; they make no more sets.
            for (var place in RingIconPlace.values) ...[
              if (place != RingIconPlace.values.first) const CanvasSeparator(),
              CanvasControlGroup(
                label: place.label,
                children: _iconSlot(context, rings, place),
              ),
            ],
          ],
        ),
      );

  /// _iconSlot is one placing: the picture, what it is drawn like, and, round
  /// a ring, the others it may be drawn as and how far each may differ.
  List<Widget> _iconSlot(
      BuildContext context, RingSpec rings, RingIconPlace place) {
    var at = place.name;
    var icon = rings.icons.where((i) => i.place == place).firstOrNull;
    var around = place == RingIconPlace.around;

    void set(RingIcon next) => _put(rings, place, next);

    if (icon == null) return _iconSlotEmpty(context, place, set);

    return [
      // From a file, or from the pictures this canvas already has, the
      // usual source.
      ...pictureChoosers(context, (id) => set(icon.copyWith(asset: id)),
          fileKey: ValueKey("ringIconPick-$at"),
          libraryKey: ValueKey("ringIconLibrary-$at"),
          fileIcon: Icons.image_outlined,
          fileTooltip: "Choose a different picture from a file"),
      CanvasNumberField(
        key: ValueKey("ringIconRing-$at"),
        label: "On ring",
        width: 54,
        value: icon.ring.toDouble(),
        // Nought is no ring at all, for the one in the middle: a picture tied
        // to the movement, simply there while rings come and go.
        min: around ? Amounts.ringCount.least : 0,
        max: Amounts.ringCount.most,
        onChanged: (v) => set(icon.copyWith(ring: v.round())),
        onCommit: onCommit,
      ),
      if (!around && icon.ring <= 0)
        const CanvasHint(
            "On no ring. It lives the length of one run rather than of a "
            "ring, and its size is a fraction of the page rather than of a "
            "radius. With both fades held it is simply there, for the whole "
            "animation."),
      if (around)
        CanvasNumberField(
          key: ValueKey("ringIconCount-$at"),
          label: "How many",
          width: 54,
          value: icon.count.toDouble(),
          min: Amounts.iconCount.least,
          max: Amounts.iconCount.most,
          onChanged: (v) => set(icon.copyWith(count: v.round())),
          onCommit: onCommit,
        ),
      ..._iconLook(rings, icon, place, set),
      if (around) ..._iconAround(context, icon, place, set),
      if (!around) ..._iconMiddle(icon, place, set),
    ];
  }

  /// _iconLook is a chosen picture's size, turn and colour, and the way to
  /// take it off.
  List<Widget> _iconLook(RingSpec rings, RingIcon icon, RingIconPlace place,
      void Function(RingIcon) set) {
    var at = place.name;
    return [
      CanvasNumberField(
        key: ValueKey("ringIconSize-$at"),
        label: "Size",
        decimals: 2,
        width: 58,
        value: icon.size,
        min: Amounts.iconSize.least,
        max: Amounts.iconSize.most,
        onChanged: (v) {
          onBegin();
          set(icon.copyWith(size: v));
        },
        onCommit: onCommit,
      ),
      CanvasNumberField(
        key: ValueKey("ringIconTurn-$at"),
        label: "Turn",
        width: 54,
        suffix: "\u00b0",
        value: icon.turn,
        min: Amounts.turn.least,
        max: Amounts.turn.most,
        onChanged: (v) {
          onBegin();
          set(icon.copyWith(turn: v));
        },
        onCommit: onCommit,
      ),
      // The design's colour rather than its own, as a ring's line drawing
      // usually wants.
      CanvasToggle(
        key: ValueKey("ringIconTinted-$at"),
        label: "Colour it",
        value: icon.tinted,
        onChanged: (v) => set(icon.copyWith(tinted: v)),
      ),
      if (icon.tinted)
        CanvasColorButton(
          key: ValueKey("ringIconTint-$at"),
          label: "Colour",
          color: icon.tint,
          onChanged: (c) => set(icon.copyWith(tint: c)),
        ),
      CanvasIconButton(
        key: ValueKey("ringIconRemove-$at"),
        icon: Icons.close,
        tooltip: "Take this picture off the rings",
        onPressed: () => _put(rings, place, null),
      ),
    ];
  }

  /// _iconSlotEmpty is a placing with nothing chosen yet: the two ways of
  /// choosing one, and what it would do.
  List<Widget> _iconSlotEmpty(
      BuildContext context, RingIconPlace place, void Function(RingIcon) set) {
    var at = place.name;
    return [
      ...pictureChoosers(
          context, (id) => set(RingIcon(asset: id, place: place)),
          fileKey: ValueKey("ringIconPick-$at"),
          libraryKey: ValueKey("ringIconLibrary-$at")),
      CanvasHint(place == RingIconPlace.around
          ? "Pictures spaced around a ring like beads on it, each turned to "
              "face out of it. They inherit the ring: where it is, how big "
              "it has grown and how far through its fade it is."
          : "One picture in the middle of the rings, sized against the ring "
              "it is tied to -- so it arrives, swells and dissolves with "
              "it."),
    ];
  }

  /// _iconAround is what a set round a ring may also be drawn as, and how
  /// far each picture may differ (see RingDrift).
  List<Widget> _iconAround(BuildContext context, RingIcon icon,
      RingIconPlace place, void Function(RingIcon) set) {
    var at = place.name;
    return [
      // What it may be drawn as instead, and how often. Six of one picture
      // round a ring is a pattern; a crest, a ball and a boot is a set.
      const CanvasLineBreak(),
      for (var (n, pick) in icon.also.indexed)
        ..._alsoPick(context, icon, n, pick, place, set),
      // The first picture's own share, meaningless until there is another.
      if (icon.also.isNotEmpty)
        CanvasNumberField(
          key: ValueKey("ringIconWeight-$at"),
          label: "First one",
          decimals: 1,
          width: 58,
          value: icon.weight,
          min: Amounts.weight.least,
          max: Amounts.weight.most,
          onChanged: (v) {
            onBegin();
            set(icon.copyWith(weight: v));
          },
          onCommit: onCommit,
        ),
      CanvasIconButton(
        key: ValueKey("ringIconAlsoAdd-$at"),
        icon: Icons.library_add_outlined,
        tooltip: "Another picture to use around this ring",
        onPressed: () =>
            set(icon.copyWith(also: [...icon.also, const RingPick()])),
      ),
      if (icon.also.isNotEmpty)
        const CanvasHint(
            "Each place around the ring takes one of these pictures at "
            "random. How often is how much of the draw it gets: one at two "
            "comes up twice as often as one at one, and one at nought "
            "never."),
      ..._iconDrifts(icon, place),
    ];
  }

  /// _alsoPick is picture [n] that a set round a ring may also be drawn as,
  /// and how often.
  List<Widget> _alsoPick(BuildContext context, RingIcon icon, int n,
      RingPick pick, RingIconPlace place, void Function(RingIcon) set) {
    var at = place.name;
    return [
      ...pictureChoosers(
          context, (id) => set(_withPick(icon, n, pick.copyWith(asset: id))),
          fileKey: ValueKey("ringIconAlsoPick-$at$n"),
          libraryKey: ValueKey("ringIconAlsoLibrary-$at$n"),
          fileIcon: pick.asset.isEmpty
              ? Icons.add_photo_alternate
              : Icons.image_outlined,
          fileTooltip: "Choose this picture from a file"),
      CanvasNumberField(
        key: ValueKey("ringIconAlsoWeight-$at$n"),
        label: "How often",
        decimals: 1,
        width: 58,
        value: pick.weight,
        min: Amounts.weight.least,
        max: Amounts.weight.most,
        onChanged: (v) {
          onBegin();
          set(_withPick(icon, n, pick.copyWith(weight: v)));
        },
        onCommit: onCommit,
      ),
      CanvasIconButton(
        key: ValueKey("ringIconAlsoRemove-$at$n"),
        icon: Icons.close,
        tooltip: "Stop using this picture",
        onPressed: () => set(icon.copyWith(also: [
          for (var (m, other) in icon.also.indexed)
            if (m != n) other,
        ])),
      ),
      // A line each: side by side, two pictures' buttons look alike.
      const CanvasLineBreak(),
    ];
  }

  /// _iconDrifts is how far each picture of a set round a ring may differ
  /// from the rest: pictures threaded on a wire, or pictures that happen to
  /// be near a ring.
  List<Widget> _iconDrifts(RingIcon icon, RingIconPlace place) => [
        const CanvasLineBreak(),
        ..._drift(place, "When", "Time", icon.driftWhen,
            (d) => icon.copyWith(driftWhen: d)),
        ..._drift(place, "Where", "Position", icon.driftWhere,
            (d) => icon.copyWith(driftWhere: d)),
        ..._drift(place, "Size", "Size", icon.driftSize,
            (d) => icon.copyWith(driftSize: d),
            range: Amounts.driftSize),
        ..._drift(place, "Turn", "Turn", icon.driftTurn,
            (d) => icon.copyWith(driftTurn: d),
            range: Amounts.turn, decimals: 0, suffix: "\u00b0"),
        // A share of the ring's strength, nought invisible and one the ring's
        // own; never more: a full-strength ring cannot be brightened.
        ..._drift(place, "Fade", "Fade", icon.driftFade,
            (d) => icon.copyWith(driftFade: d),
            least: 0),
        const CanvasHint(
            "How far each of these pictures is allowed to differ from the "
            "rest, and every one of them takes its own place in the range. "
            "Time is measured in the ring's life, so a picture moved through "
            "it sits off the line -- ahead of the ring or behind it -- and "
            "arrives and leaves at its own moment. One moved past either end "
            "of the life is not born yet, or gone. Position is measured in "
            "the gap to the next picture. Size is added to one: a half is "
            "half as big again. Fade is a share of the strength its ring is "
            "drawn at, so a half is half of it and nought is nothing."),
      ];

  /// _iconMiddle is what a picture in the middle may set rather than inherit
  /// from its ring, each off until switched on. Only in the middle: a set
  /// round a ring differs by the ranges [_iconAround] gives.
  List<Widget> _iconMiddle(
      RingIcon icon, RingIconPlace place, void Function(RingIcon) set) {
    var at = place.name;
    return [
      const CanvasLineBreak(),
      ..._ownValue(
          place,
          ("ringIconOwnFade", "ringIconOpacity"),
          ("Own opacity", "Opacity"),
          icon.opacity,
          1.0,
          Amounts.unit,
          (v) => set(icon.copyWith(setOpacity: true, opacity: v))),
      ..._ownValue(
          place,
          ("ringIconOwnSmallest", "ringIconSmallest"),
          ("Smallest", "No smaller than"),
          icon.smallest,
          0.1,
          Amounts.iconBounds,
          (v) => set(icon.copyWith(setSmallest: true, smallest: v))),
      ..._ownValue(
          place,
          ("ringIconOwnLargest", "ringIconLargest"),
          ("Largest", "No bigger than"),
          icon.largest,
          0.4,
          Amounts.iconBounds,
          (v) => set(icon.copyWith(setLargest: true, largest: v))),
      CanvasToggle(
        key: ValueKey("ringIconHoldIn-$at"),
        label: "No fade in",
        value: icon.holdIn,
        onChanged: (v) => set(icon.copyWith(holdIn: v)),
      ),
      CanvasToggle(
        key: ValueKey("ringIconHoldOut-$at"),
        label: "No fade out",
        value: icon.holdOut,
        onChanged: (v) => set(icon.copyWith(holdOut: v)),
      ),
      CanvasToggle(
        key: ValueKey("ringIconFirstRun-$at"),
        label: "First run only",
        value: icon.firstRunOnly,
        onChanged: (v) => set(icon.copyWith(firstRunOnly: v)),
      ),
      const CanvasHint(
          "Off, each of these is inherited from the ring the picture is "
          "tied to. Own opacity draws it at one strength whatever the ring "
          "is doing. Smallest and largest hold its size between two "
          "fractions of the page, so it stops growing with the ring rather "
          "than growing out of the picture. The two fades leave out the "
          "ring's arrival or its departure, and first run only says it "
          "once."),
    ];
  }

  /// _ownValue is a toggle that gives a picture in the middle its own
  /// [value] (keys and labels: the toggle's, then the field's), starting at
  /// [onAt] when switched on, and the field over [range] while it is on;
  /// [set] is handed null when it is switched off.
  List<Widget> _ownValue(
      RingIconPlace place,
      (String, String) keys,
      (String, String) labels,
      double? value,
      double onAt,
      Amount range,
      void Function(double?) set) {
    var at = place.name;
    return [
      CanvasToggle(
        key: ValueKey("${keys.$1}-$at"),
        label: labels.$1,
        value: value != null,
        onChanged: (v) => set(v ? onAt : null),
      ),
      if (value != null)
        CanvasNumberField(
          key: ValueKey("${keys.$2}-$at"),
          label: labels.$2,
          decimals: 2,
          width: 58,
          value: value,
          min: range.least,
          max: range.most,
          onChanged: (v) {
            onBegin();
            set(v);
          },
          onCommit: onCommit,
        ),
    ];
  }

  /// _withPick is [icon] with one of its other pictures replaced.
  RingIcon _withPick(RingIcon icon, int which, RingPick next) =>
      icon.copyWith(also: [
        for (var (n, pick) in icon.also.indexed)
          if (n == which) next else pick,
      ]);

  /// _drift is the two ends of one of an icon's scatter ranges: a pair, since
  /// the useful thing to say is usually lopsided (a little smaller and a lot
  /// bigger, late but never early). See RingDrift.
  List<Widget> _drift(
    RingIconPlace place,
    String name,
    String label,
    RingDrift value,
    RingIcon Function(RingDrift) put, {
    Amount range = Amounts.drift,
    double? least,
    int decimals = 2,
    String suffix = "",
  }) =>
      [
        for (var (low, end) in [(true, value.least), (false, value.most)])
          CanvasNumberField(
            key: ValueKey(
                "ringIcon$name${low ? "Least" : "Most"}-${place.name}"),
            label: low ? "$label from" : "to",
            decimals: decimals,
            width: 54,
            suffix: suffix,
            value: end,
            min: least ?? range.least,
            max: range.most,
            onChanged: (v) {
              onBegin();
              _put(
                  spec.rings,
                  place,
                  put(low
                      ? value.copyWith(least: v)
                      : value.copyWith(most: v)));
            },
            onCommit: onCommit,
          ),
      ];
}
