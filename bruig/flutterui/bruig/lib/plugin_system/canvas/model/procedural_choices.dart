// procedural_choices.dart is the answers to the background styles' choice
// settings (StyleParam.choice), one enum per choice. A document holds the
// index of the answer chosen, so each enum's order is saved: a new answer
// goes at the end, and none is ever moved or taken out.

/// StyleChoice is an answer to a style's choice setting. Its label is its
/// name in words ("sixBlades" is "Six blades"), unless it says otherwise.
mixin StyleChoice on Enum {
  String get label {
    var words = name.replaceAllMapped(
        RegExp("[A-Z]"), (m) => " ${m[0]!.toLowerCase()}");
    return words[0].toUpperCase() + words.substring(1);
  }
}

// ---------- Blockchain ----------

/// BlockchainMode is what the Blockchain style draws ("mode"); order saved.
enum BlockchainMode with StyleChoice {
  chain,
  network,
  ledger,
  merkleTree,
  blockField,
  globe
}

/// ChainLayout is how a chain's rows are laid ("layout"); order saved.
enum ChainLayout with StyleChoice { rows, depth, perspective }

/// BlockShape is how a block is drawn ("blockShape"); order saved.
enum BlockShape with StyleChoice { cube, flat, rounded }

/// ChainLink is how one block is joined to the next ("link"); order saved.
enum ChainLink with StyleChoice {
  line,
  doubleLine,
  chainLinks,
  dashed,
  arrows;

  @override
  String get label => this == doubleLine ? "Double" : super.label;
}

/// NodeShape is a network's nodes ("nodeShape"); order saved.
enum NodeShape with StyleChoice { dot, hexagon, cube, ring }

/// LedgerKind is what a ledger's lines are ("ledgerKind"); order saved.
enum LedgerKind with StyleChoice { hashes, transactions, blocks }

/// TreeRoot is where a Merkle tree's root is ("treeDir"); order saved.
enum TreeRoot with StyleChoice { top, bottom }

// ---------- Grids & tech ----------

/// DotKind is the dot grid's kind ("dotKind"); order saved.
enum DotKind with StyleChoice {
  dots,
  ledWall;

  @override
  String get label => this == ledWall ? "LED wall" : super.label;
}

/// DotShape is a dot grid's dot ("dotShape"); order saved.
enum DotShape with StyleChoice { circle, square, diamond, cross }

/// DotLayout is how a dot grid's rows sit ("layout"); order saved.
enum DotLayout with StyleChoice { square, staggered }

/// DotShading is how a dot grid is lit ("shading"); order saved.
enum DotShading with StyleChoice { drifts, even, ripple, sweep }

/// GridLayout is the line grid's layout ("gridLayout"); order saved.
enum GridLayout with StyleChoice { square, isometric, perspective }

/// HexCells is how the hex grid's cells are drawn ("hexStyle"); order saved.
enum HexCells with StyleChoice { outline, tiles, raised }

/// HexShading is how the hex grid is lit ("shading"); order saved.
enum HexShading with StyleChoice { scattered, drifts, ripple }

/// CircuitCorners is how a trace turns ("corners"); order saved.
enum CircuitCorners with StyleChoice { square, angled }

/// CircuitPads is what ends a trace ("pads"); order saved.
enum CircuitPads with StyleChoice { dots, rings, none }

/// RainKind is the symbol rain's kind ("mode"); order saved.
enum RainKind with StyleChoice { rain, field }

/// GlyphFont is the symbols' font ("glyphFont"); order saved.
enum GlyphFont with StyleChoice { system, mono, serif }

/// RainFalls is which way the rain runs ("direction"); order saved.
enum RainFalls with StyleChoice { down, up }

// ---------- Gradient & light ----------

/// MeshKind is the gradient mesh's kind ("meshKind"); order saved.
enum MeshKind with StyleChoice { blooms, mesh, aurora }

/// WaveKind is the flow waves' kind ("waveKind"); order saved.
enum WaveKind with StyleChoice { strands, silk, lines }

/// Aperture is the bokeh discs' shape ("aperture"); order saved.
enum Aperture with StyleChoice { round, sixBlades, eightBlades }

// ---------- Organic ----------

/// ContourKind is the contours' kind ("contourKind"); order saved.
enum ContourKind with StyleChoice { lines, terrain }

/// FlameKind is the flames' kind ("flameKind"); order saved.
enum FlameKind with StyleChoice { tongues, softFire }

// ---------- Graphic & comic ----------

/// HalftoneDot is the halftone's dot ("dotShape"); order saved.
enum HalftoneDot with StyleChoice { circle, square, diamond, lines }

/// HalftoneInk is where the halftone's ink lies ("ink"); order saved.
enum HalftoneInk with StyleChoice { drifts, across, fromMiddle }

/// BurstKind is the speed lines' kind ("burstKind"); order saved.
enum BurstKind with StyleChoice { burst, parallel }

/// BurstAim is where a burst is centred ("aim"); order saved.
enum BurstAim with StyleChoice {
  shuffled,
  middle,
  placed;

  @override
  String get label => this == placed ? "Set" : super.label;
}

/// HatchTone is the crosshatch's tone ("tone"); order saved.
enum HatchTone with StyleChoice { even, shaded }

/// SplatKind is the paint splatter's kind ("splatKind"); order saved.
enum SplatKind with StyleChoice { blobs, drips, spray, splash, watercolour }

// ---------- Surfaces ----------

/// SurfaceKind is the Surface style's kind ("surfaceKind"); order saved.
enum SurfaceKind with StyleChoice {
  paper,
  concrete,
  wood,
  marble,
  carbonFibre,
  fabric,
  leather
}

/// Weave is a fabric's weave ("weave"); order saved.
enum Weave with StyleChoice { plain, twill }

/// MetalFinish is the Metal texture's finish ("finish"); order saved.
enum MetalFinish with StyleChoice {
  brushed,
  fineBrushed,
  polished,
  diamondPlate,
  hammered,
  corrugated,
  perforated,
  rivetedPanels
}

// ---------- Sport ----------

/// PitchArea is how much of a pitch is shown ("area"); order saved.
enum PitchArea with StyleChoice { whole, half }

/// PitchRuns is which way a pitch runs ("runs"); order saved.
enum PitchRuns with StyleChoice { across, upThePage }

/// PitchSurround is what is round a pitch ("surround"); order saved.
enum PitchSurround with StyleChoice { plain, stadium, track }

/// PitchView is a pitch camera's starting point ("view"); order saved.
enum PitchView with StyleChoice { flat, isometric, broadcast, endOn }

/// PitchSurface is a pitch's ground ("surface"): Auto is the sport's usual
/// surface; order saved.
enum PitchSurface with StyleChoice {
  auto,
  stripes,
  checks,
  plain,
  woodFloor,
  hardCourt,
  clay,
  ice
}

/// StadiumRoof is a stadium's roof ("roof"); order saved.
enum StadiumRoof with StyleChoice { none, canopy, full }

/// StadiumCorners is whether a stadium's stands meet ("corners"); order
/// saved.
enum StadiumCorners with StyleChoice { bowl, open }

/// StadiumBoards is the boards round a pitch ("boards"); order saved.
enum StadiumBoards with StyleChoice {
  seatColour,
  led,
  none;

  @override
  String get label => this == led ? "LED" : super.label;
}

/// TrackColour is a running track's colour ("trackColour"); a named
/// choice, not a colour, so not put through mapColours; order saved.
enum TrackColour with StyleChoice { red, blue, green, grey, purple }
