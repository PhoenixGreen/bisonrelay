part of 'background_settings.dart';

// background_sections.dart is the pattern panel's sections: which each
// group goes in, and the sections drawn.

/// _PatternSection is a section of a pattern's settings, in the order they
/// are shown; which section each group goes in is said beside it, in
/// [_Sections._groups].
enum _PatternSection {
  pattern(Icons.blur_on, "Pattern"),
  colour(Icons.palette_outlined, "Colour and amount"),
  movement(Icons.animation, "Movement"),
  effects(Icons.auto_awesome_outlined, "Effects"),
  lights(Icons.light_mode_outlined, "Lights");

  final IconData icon;
  final String title;
  const _PatternSection(this.icon, this.title);
}

extension _Sections on ProceduralSettings {
  /// _groups is every group, each with the section it goes in.
  List<(_PatternSection, Widget)> _groups(BuildContext context) => [
        (_PatternSection.pattern, _styleGroup()),
        if (looksFor(spec.style).isNotEmpty)
          (_PatternSection.pattern, _looksGroup()),
        (_PatternSection.colour, _coloursGroup(context)),
        (_PatternSection.colour, _amountGroup()),
        for (var g in _ownGroups()) (_PatternSection.pattern, g),
        if (spec.style.usesGlyphs) (_PatternSection.pattern, _symbols()),
        // Metal's own settings: brushing and rust have no name among the five.
        if (spec.style == ProceduralStyle.metal)
          (_PatternSection.pattern, _metalGroup()),
        // Rings' own settings: where each ring starts and ends, and between.
        if (spec.style == ProceduralStyle.rings)
          for (var g in _ringsGroups(context)) (_PatternSection.pattern, g),
        (_PatternSection.effects, _effects()),
        if (layer && spec.moves)
          (_PatternSection.movement, _layerMovementGroup()),
        // Offered wherever something in it can move: its own pattern, a
        // layer's, or its film grain.
        if (!layer && (spec.canMove || spec.effects.grain > 0))
          (_PatternSection.movement, _movementGroup()),
        // The light, which every style has: shut until wanted, as most
        // backgrounds are unlit.
        if (!layer) (_PatternSection.lights, _lightsGroup()),
      ];

  /// _sectioned is [groups] in sections. A section that is a single expander
  /// shows that expander's contents, the section itself being the fold.
  List<Widget> _sectioned(List<(_PatternSection, Widget)> groups) {
    var by = <_PatternSection, List<Widget>>{};
    for (var (section, g) in groups) {
      (by[section] ??= []).add(g);
    }
    List<Widget> unfolded(List<Widget> ws) {
      if (ws.length != 1) return ws;
      var w = ws.single;
      if (w is Padding && w.child is CanvasExpander) w = w.child!;
      if (w is! CanvasExpander) return ws;
      return [
        if (w.action != null)
          Align(alignment: Alignment.centerRight, child: w.action!),
        ...w.children,
      ];
    }

    var look = lookMatching(spec)?.name;
    return [
      for (var section in _PatternSection.values)
        if (by[section] case var ws?)
          CanvasSection(
            key: ValueKey("backgroundSection-${section.name}"),
            icon: section.icon,
            title: section.title,
            summary: switch (section) {
              _PatternSection.pattern =>
                [spec.style.label, if (look != null) look].join(" · "),
              _PatternSection.colour =>
                "Density ${(spec.density * 100).round()}%",
              _PatternSection.movement =>
                spec.animated || layer ? "Moves" : "Still",
              _PatternSection.effects => _fx.any ? "On" : "None",
              _PatternSection.lights => light.on ? "Spotlight" : "None",
            },
            remember: "$rememberAs.${section.name}",
            initiallyOpen: section == _PatternSection.pattern,
            children: unfolded(ws),
          ),
    ];
  }
}
