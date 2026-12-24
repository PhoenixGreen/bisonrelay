import 'package:bruig/plugin_system/canvas/model/procedural_choices.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';

// procedural_style_params.dart is each style's own settings. See StyleParam.

/// paramsOf is [style]'s own settings, in the order they are shown. Every
/// style is named, so a new one does not compile until its settings are
/// decided.
List<StyleParam> paramsOf(ProceduralStyle style) => switch (style) {
      ProceduralStyle.blockchain => _blockchainParams,
      ProceduralStyle.dotGrid => _dotGridParams,
      ProceduralStyle.lineGrid => _lineGridParams,
      ProceduralStyle.hexGrid => _hexGridParams,
      ProceduralStyle.circuit => _circuitParams,
      ProceduralStyle.rain => _rainParams,
      ProceduralStyle.gradientMesh => _meshParams,
      ProceduralStyle.flowWaves => _waveParams,
      ProceduralStyle.bokeh => _bokehParams,
      ProceduralStyle.starfield => _starParams,
      ProceduralStyle.contours => _contourParams,
      ProceduralStyle.flames => _flameParams,
      ProceduralStyle.halftone => _halftoneParams,
      ProceduralStyle.speedLines => _speedParams,
      ProceduralStyle.crosshatch => _hatchParams,
      ProceduralStyle.splatter => _splatParams,
      ProceduralStyle.surface => _surfaceParams,
      ProceduralStyle.pitch => _pitchParams,
      ProceduralStyle.metal => _metalParams,
      // Rings keeps its settings in RingSpec, for its icon lists.
      ProceduralStyle.plain || ProceduralStyle.rings => const [],
    };

const _chain = {
  "mode": [BlockchainMode.chain]
};
const _blocks = {
  "mode": [BlockchainMode.chain, BlockchainMode.merkleTree]
};
const _network = {
  "mode": [BlockchainMode.network]
};
const _ledger = {
  "mode": [BlockchainMode.ledger]
};
const _merkle = {
  "mode": [BlockchainMode.merkleTree]
};

const List<StyleParam> _blockchainParams = [
  StyleParam.choice("mode", "Draw", BlockchainMode.values),
  StyleParam.choice("layout", "Layout", ChainLayout.values, onlyWhen: _chain),
  StyleParam.toggle("landmass", "Land", initial: true, onlyWhen: {
    "mode": [BlockchainMode.globe]
  }),
  // Chain, and the blocks a Merkle tree is made of.
  StyleParam("rows", "Chains",
      min: 1, max: 8, initial: 3, decimals: 0, onlyWhen: _chain),
  StyleParam.choice("blockShape", "Blocks", BlockShape.values,
      onlyWhen: _blocks),
  StyleParam("blockDepth", "Depth", initial: 0.45, onlyWhen: {
    "mode": [BlockchainMode.chain, BlockchainMode.merkleTree],
    "blockShape": [BlockShape.cube],
  }),
  StyleParam("blockGap", "Gap", max: 3, initial: 0.8, onlyWhen: _chain),
  StyleParam.choice("link", "Links", ChainLink.values, onlyWhen: _blocks),
  StyleParam.toggle("hashText", "Hashes", initial: true, onlyWhen: _blocks),
  StyleParam.toggle("ripple", "Confirmations", initial: true, onlyWhen: _chain),
  // Network.
  StyleParam.choice("nodeShape", "Nodes", NodeShape.values, onlyWhen: _network),
  StyleParam("linkReach", "Reach",
      min: 0.05, max: 0.5, initial: 0.18, onlyWhen: _network),
  StyleParam("hubs", "Hubs", initial: 0.15, onlyWhen: _network),
  StyleParam("pulses", "Pulses", initial: 0.5, onlyWhen: {
    "mode": [
      BlockchainMode.chain,
      BlockchainMode.network,
      BlockchainMode.merkleTree,
      BlockchainMode.globe
    ]
  }),
  // Ledger.
  StyleParam.choice("ledgerKind", "Lines", LedgerKind.values,
      initial: LedgerKind.transactions, onlyWhen: _ledger),
  StyleParam("columns", "Columns",
      min: 1, max: 6, initial: 3, decimals: 0, onlyWhen: _ledger),
  StyleParam("highlight", "Highlight", initial: 0.15, onlyWhen: {
    "mode": [BlockchainMode.ledger, BlockchainMode.blockField]
  }),
  // Merkle tree.
  StyleParam("levels", "Levels",
      min: 2, max: 7, initial: 4, decimals: 0, onlyWhen: _merkle),
  StyleParam.choice("treeDir", "Root at", TreeRoot.values, onlyWhen: _merkle),
  // Block field.
  StyleParam("fieldHeight", "Height", initial: 0.5, onlyWhen: {
    "mode": [BlockchainMode.blockField]
  }),
];

// ---------- Grids & tech ----------

const _dots = {
  "dotKind": [DotKind.dots]
};

const List<StyleParam> _dotGridParams = [
  StyleParam.choice("dotKind", "Kind", DotKind.values),
  StyleParam.choice("dotShape", "Shape", DotShape.values, onlyWhen: _dots),
  StyleParam("dotSize", "Dot size",
      min: 0.02, max: 0.5, initial: 0.12, onlyWhen: _dots),
  StyleParam.choice("layout", "Layout", DotLayout.values, onlyWhen: _dots),
  StyleParam.choice("shading", "Light", DotShading.values, onlyWhen: _dots),
  StyleParam.toggle("unlit", "Unlit cells", onlyWhen: {
    "dotKind": [DotKind.ledWall]
  }),
];

const _floor = {
  "gridLayout": [GridLayout.perspective]
};

const List<StyleParam> _lineGridParams = [
  StyleParam.choice("gridLayout", "Layout", GridLayout.values),
  StyleParam("major", "Bold every", min: 0, max: 12, initial: 4, decimals: 0),
  StyleParam("weight", "Weight", min: 0.2, max: 4, initial: 1, decimals: 1),
  StyleParam("horizon", "Horizon",
      min: 0.1, max: 0.9, initial: 0.45, onlyWhen: _floor),
  StyleParam.toggle("sun", "Sun", onlyWhen: _floor),
];

const List<StyleParam> _hexGridParams = [
  StyleParam.choice("hexStyle", "Cells", HexCells.values),
  StyleParam("gap", "Gap", max: 0.6, initial: 0),
  StyleParam("weight", "Weight", min: 0.2, max: 4, initial: 1, decimals: 1),
  StyleParam.choice("shading", "Light", HexShading.values),
];

const List<StyleParam> _circuitParams = [
  StyleParam.choice("corners", "Corners", CircuitCorners.values),
  StyleParam("weight", "Weight", min: 0.2, max: 4, initial: 1, decimals: 1),
  StyleParam.choice("pads", "Pads", CircuitPads.values),
  StyleParam("chips", "Chips", initial: 0),
  StyleParam("pulses", "Pulses", initial: 0),
];

const _rainOnly = {
  "mode": [RainKind.rain]
};

const List<StyleParam> _rainParams = [
  StyleParam.choice("mode", "Kind", RainKind.values),
  StyleParam.choice("glyphFont", "Font", GlyphFont.values),
  StyleParam("trail", "Trail",
      min: 0.2, max: 3, initial: 1, decimals: 1, onlyWhen: _rainOnly),
  StyleParam("spacing", "Spacing",
      min: 0.6, max: 3, initial: 1, decimals: 1, onlyWhen: _rainOnly),
  StyleParam.choice("direction", "Falls", RainFalls.values,
      onlyWhen: _rainOnly),
  StyleParam.toggle("headGlow", "Glowing heads", onlyWhen: _rainOnly),
];

/// GlyphSet is a set of characters the symbol rain may draw, by name.
typedef GlyphSet = ({String name, String glyphs});

/// glyphSets is the character sets offered for the symbol rain.
const List<GlyphSet> glyphSets = [
  (name: "Katakana", glyphs: defaultGlyphs),
  (name: "Binary", glyphs: "01"),
  (name: "Hex", glyphs: "0123456789ABCDEF"),
  (name: "Letters", glyphs: "ABCDEFGHIJKLMNOPQRSTUVWXYZ"),
  (
    name: "Crypto",
    glyphs: "\u20bf\u039e\u0110\u0141\u20ae\$\u20ac\u00a5\u25ce"
  ),
  (
    name: "Maths",
    glyphs:
        "+\u2212\u00d7\u00f7=\u2260\u2248\u2211\u220f\u221a\u221e\u222b\u2202\u03c0"
  ),
  (name: "Arrows", glyphs: "\u2190\u2191\u2192\u2193\u2196\u2197\u2198\u2199"),
  (
    name: "Blocks",
    glyphs: "\u2580\u2584\u2588\u258c\u2590\u2591\u2592\u2593\u25a0\u25a1"
  ),
];

// ---------- Gradient & light ----------

const _meshOnly = {
  "meshKind": [MeshKind.mesh]
};

const List<StyleParam> _meshParams = [
  StyleParam.choice("meshKind", "Kind", MeshKind.values),
  StyleParam("points", "Points",
      min: 2, max: 9, initial: 5, decimals: 0, onlyWhen: _meshOnly),
  StyleParam("softness", "Softness", initial: 0.4, onlyWhen: _meshOnly),
  StyleParam("warp", "Warp", initial: 0.4, onlyWhen: _meshOnly),
];

const _waves = {
  "waveKind": [WaveKind.silk, WaveKind.lines]
};

const List<StyleParam> _waveParams = [
  StyleParam.choice("waveKind", "Kind", WaveKind.values),
  StyleParam("waves", "Waves",
      min: 1, max: 40, initial: 6, decimals: 0, onlyWhen: _waves),
  StyleParam("amplitude", "Height", initial: 0.6, onlyWhen: _waves),
  StyleParam("spread", "Spread", initial: 0.3, onlyWhen: _waves),
  StyleParam("twist", "Twist", initial: 0.3, onlyWhen: _waves),
  StyleParam("thickness", "Thickness", initial: 0.4, onlyWhen: _waves),
];

const List<StyleParam> _bokehParams = [
  StyleParam.choice("aperture", "Aperture", Aperture.values),
  StyleParam("rim", "Rim", initial: 0.5),
  StyleParam.toggle("depth", "Near and far"),
];

const List<StyleParam> _starParams = [
  StyleParam("nebula", "Nebula", initial: 0),
  StyleParam("spikes", "Spikes", max: 0.3, initial: 0.04),
  StyleParam("shooting", "Shooting", initial: 0),
  StyleParam.toggle("warp", "Warp speed"),
];

// ---------- Organic ----------

const List<StyleParam> _contourParams = [
  StyleParam.choice("contourKind", "Kind", ContourKind.values),
  StyleParam("weight", "Weight", min: 0.2, max: 4, initial: 1, decimals: 1),
  StyleParam("major", "Bold every", min: 0, max: 10, initial: 0, decimals: 0),
];

const List<StyleParam> _flameParams = [
  StyleParam.choice("flameKind", "Kind", FlameKind.values),
  StyleParam("height", "Height", min: 0.3, max: 1.6, initial: 1, decimals: 2),
  StyleParam("embers", "Embers", initial: 0),
];

// ---------- Graphic & comic ----------

const List<StyleParam> _halftoneParams = [
  StyleParam.choice("dotShape", "Dots", HalftoneDot.values),
  StyleParam.choice("ink", "Ink", HalftoneInk.values),
];

const _aimSet = {
  "aim": [BurstAim.placed]
};

const List<StyleParam> _speedParams = [
  StyleParam.choice("burstKind", "Kind", BurstKind.values),
  StyleParam.choice("aim", "Centre", BurstAim.values, onlyWhen: {
    "burstKind": [BurstKind.burst]
  }),
  StyleParam("aimX", "X", min: -0.5, max: 1.5, initial: 0.5, onlyWhen: _aimSet),
  StyleParam("aimY", "Y", min: -0.5, max: 1.5, initial: 0.5, onlyWhen: _aimSet),
];

const List<StyleParam> _hatchParams = [
  StyleParam.choice("tone", "Tone", HatchTone.values),
  StyleParam("wobble", "Wobble", initial: 0),
];

const List<StyleParam> _splatParams = [
  StyleParam.choice("splatKind", "Kind", SplatKind.values),
];

// ---------- Surfaces ----------

const List<StyleParam> _surfaceParams = [
  StyleParam.choice("surfaceKind", "Kind", SurfaceKind.values),
  StyleParam("relief", "Relief", initial: 0.5),
  StyleParam("polish", "Polish", initial: 0.3),
  StyleParam.toggle("laid", "Laid lines", onlyWhen: {
    "surfaceKind": [SurfaceKind.paper]
  }),
  StyleParam.toggle("panels", "Formwork", onlyWhen: {
    "surfaceKind": [SurfaceKind.concrete]
  }),
  StyleParam.toggle("planks", "Planks", onlyWhen: {
    "surfaceKind": [SurfaceKind.wood]
  }),
  StyleParam.choice("weave", "Weave", Weave.values, onlyWhen: {
    "surfaceKind": [SurfaceKind.fabric]
  }),
];

// ---------- Sport ----------

const List<StyleParam> _pitchParams = [
  StyleParam.choice("area", "Show", PitchArea.values),
  StyleParam.choice("runs", "Runs", PitchRuns.values),
  StyleParam.choice("surround", "Surround", PitchSurround.values),
  // A starting point for the camera: choosing one puts its first shot in
  // place (PitchViewShots.shots). The camera is moved with the orbit pad;
  // its numbers are for getting one exactly right.
  StyleParam.choice("view", "View", PitchView.values,
      group: "Camera", camera: true),
  StyleParam("perspective", "Perspective",
      initial: 0, group: "Camera", fine: true),
  StyleParam("tiltV", "Tilt up/down",
      min: 0, max: 80, initial: 0, decimals: 0, group: "Camera", fine: true),
  StyleParam("tiltH", "Tilt left/right",
      min: -60, max: 60, initial: 0, decimals: 0, group: "Camera", fine: true),
  StyleParam("turn", "Turn",
      min: -180,
      max: 180,
      initial: 0,
      decimals: 0,
      group: "Camera",
      fine: true),
  StyleParam("panX", "Left/right",
      min: -3, max: 3, initial: 0, group: "Camera", fine: true),
  StyleParam("panY", "Up/down",
      min: -3, max: 3, initial: 0, group: "Camera", fine: true),
  StyleParam.choice("surface", "Surface", PitchSurface.values,
      group: "Surface"),
  StyleParam("lineWeight", "Lines",
      min: 0.5, max: 4, initial: 1, decimals: 1, group: "Surface"),
  StyleParam.toggle("painted", "Painted areas",
      initial: true, group: "Surface"),
  StyleParam.toggle("goals", "Goals", initial: true, group: "Surface"),
  StyleParam.toggle("numbers", "Numbers", initial: true, group: "Surface"),
  StyleParam.toggle("floodlights", "Floodlights", group: "Surface"),
  // The stadium round it.
  StyleParam("standSize", "Stand size",
      min: 0.5,
      max: 2,
      initial: 1,
      decimals: 2,
      group: "Stadium",
      onlyWhen: _stadium),
  StyleParam("tiers", "Tiers",
      min: 1,
      max: 3,
      initial: 1,
      decimals: 0,
      group: "Stadium",
      onlyWhen: _stadium),
  StyleParam.choice("roof", "Roof", StadiumRoof.values,
      group: "Stadium", onlyWhen: _stadium),
  StyleParam.choice("corners", "Corners", StadiumCorners.values,
      group: "Stadium", onlyWhen: _stadium),
  StyleParam.choice("boards", "Boards", StadiumBoards.values,
      group: "Stadium", onlyWhen: _stadium),
  StyleParam("crowd", "Crowd",
      initial: 0.6, group: "Stadium", onlyWhen: _stadium),
  StyleParam.toggle("pylons", "Pylons", group: "Stadium", onlyWhen: _stadium),
  // The near stand is drawn in front of the pitch, soft and faded; focus
  // softens the stands away from the pitch.
  StyleParam("nearStands", "Near stand",
      initial: 0.45, group: "Stadium", onlyWhen: _stadium),
  StyleParam("depthOfField", "Depth of field",
      initial: 0.35, group: "Stadium", onlyWhen: _stadium),
  // The running track round it.
  StyleParam("lanes", "Lanes",
      min: 4,
      max: 10,
      initial: 8,
      decimals: 0,
      group: "Track",
      onlyWhen: _track),
  StyleParam.choice("trackColour", "Colour", TrackColour.values,
      group: "Track", onlyWhen: _track),
  StyleParam.toggle("markings", "Markings",
      initial: true, group: "Track", onlyWhen: _track),
  StyleParam.toggle("fieldEvents", "Field events",
      initial: true, group: "Track", onlyWhen: _track),
];

const _stadium = {
  "surround": [PitchSurround.stadium]
};
const _track = {
  "surround": [PitchSurround.track]
};

const List<StyleParam> _metalParams = [
  StyleParam.choice("finish", "Finish", MetalFinish.values),
];

/// styleParamIds is every id some style has a setting under: what a saved
/// background's settings are read for.
final Set<String> styleParamIds = {
  for (var style in ProceduralStyle.values)
    for (var p in style.params) p.id,
};
