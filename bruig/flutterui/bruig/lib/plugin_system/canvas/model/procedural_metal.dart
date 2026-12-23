import 'package:bruig/plugin_system/canvas/model/procedural_params.dart';

// procedural_metal.dart is the Metal style's own settings, saved under the
// background's "metal" key; every finish reads them (see
// render/procedural/metals.dart).

/// MetalSpec is the Metal background's own settings. The shared colours
/// are the metal (base), the sheen along the brushing (main) and the rust
/// (accent).
class MetalSpec {
  /// roughness is how coarse the brushing is: 0 almost glassy, 1 heavily
  /// ground.
  final double roughness;

  /// rust is how far the corrosion has spread, from none to eaten through.
  final double rust;

  /// damage is the knocks: scratches across the grain and dents in it.
  final double damage;

  /// shine is polished against matt: the highlight's width and strength.
  final double shine;

  const MetalSpec({
    this.roughness = 0.45,
    this.rust = 0,
    this.damage = 0.15,
    this.shine = 0.55,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = MetalSpec();

  MetalSpec copyWith({
    double? roughness,
    double? rust,
    double? damage,
    double? shine,
  }) =>
      MetalSpec(
        roughness: roughness ?? this.roughness,
        rust: rust ?? this.rust,
        damage: damage ?? this.damage,
        shine: shine ?? this.shine,
      );

  Map<String, dynamic> toJson() => {
        "roughness": roughness,
        "rust": rust,
        "damage": damage,
        "shine": shine,
      };

  factory MetalSpec.fromJson(Map<String, dynamic> json) => MetalSpec(
        roughness: Amounts.unit.read(json["roughness"], _defaults.roughness),
        rust: Amounts.unit.read(json["rust"], _defaults.rust),
        damage: Amounts.unit.read(json["damage"], _defaults.damage),
        shine: Amounts.unit.read(json["shine"], _defaults.shine),
      );
}
