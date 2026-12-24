part of 'background_settings.dart';

// background_panel_kit.dart is what the pattern panel's groups are built
// with: how an edit is written, the specs of their own each group reads
// and writes, a number held to its range, and a style's own setting as its
// control.

extension _PanelKit on ProceduralSettings {
  void _set(ProceduralSpec next) => onChanged(next);

  /// _setNow is an edit that is one undo step by itself: a press, not a
  /// drag.
  void _setNow(ProceduralSpec next) {
    onBegin();
    onChanged(next);
    onCommit();
  }

  RingSpec get rings => spec.rings;

  LightSpec get light => spec.light;

  MetalSpec get _metal => spec.metal;

  EffectsSpec get _fx => spec.effects;

  /// _rings and _ringsNow are _set and _setNow for the Rings style's own
  /// settings, which live in a spec of their own. See RingSpec.
  void _rings(RingSpec next) => _set(spec.copyWith(rings: next));

  void _ringsNow(RingSpec next) => _setNow(spec.copyWith(rings: next));

  /// _light, _lightNow and _metalSet are _set and _setNow for the two specs
  /// of their own, the way _rings is for the rings.
  void _light(LightSpec next) => _set(spec.copyWith(light: next));

  void _lightNow(LightSpec next) => _setNow(spec.copyWith(light: next));

  void _metalSet(MetalSpec next) => _set(spec.copyWith(metal: next));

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

  /// _paramControl is one of a style's own settings as its control: a
  /// dropdown for a choice, a switch, or a number. See StyleParam.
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
          if (p.camera) {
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
}
