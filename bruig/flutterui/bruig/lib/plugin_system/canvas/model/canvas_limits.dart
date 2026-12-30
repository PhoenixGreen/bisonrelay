// canvas_limits.dart is the sizes and counts a canvas is held to, as it is
// made here and as a received one is read: how long a scene may run, how
// many scenes, elements and guides there may be, and how much one picture
// may hold. The limits every field shares (a string's length, a list's
// count where its field sets none) are with the readers, in json_read.dart.

/// SetRange is the least and most a number can be set to: the one range
/// every control of that number offers, whichever panel it is in.
typedef SetRange = ({double min, double max});

/// defaultFrameRate is the rate a canvas for a screen runs at.
const int defaultFrameRate = 24;

/// defaultFrameCount is one frame: a still.
const int defaultFrameCount = 1;

/// maxFrameCount is the longest one scene may be: twenty minutes at
/// [audioFrameRate], a hundred at 24 a second.
const int maxFrameCount = 144000;

/// maxSceneElements and maxScenes are the most of each a canvas is read
/// with: far more than any canvas made here, and a received one's million
/// shapes would be drawn every frame.
const int maxSceneElements = 10000, maxScenes = 1000;

/// maxGuides is the most guide lines a canvas is read with: more than
/// anyone puts down by hand, and few enough that drawing every one on each
/// repaint and snapping to them on each step of a drag stays cheap.
const int maxGuides = 1000;

/// maxPathNodes, maxTeamPlayers and maxCodeSteps are the most points a
/// path, players a team and steps a Code panel's lesson are read with: far
/// more than anyone makes by hand, and few enough that a received canvas
/// cannot make one element cost what a thousand should (every node of a
/// path is sampled at each hit test and each frame something follows it).
const int maxPathNodes = 2000, maxTeamPlayers = 200, maxCodeSteps = 2000;

/// maxPathFraction is how many of its box's widths (or heights) a path's
/// point, or a handle from its point, is read as lying from the box: far
/// past what the panel's X and Y can set on a box a unit wide anywhere a box
/// is read, and few enough that every point stays a place a page can be
/// drawn and pressed with.
const double maxPathFraction = 1e8;

/// audioFrameRate is the steps a second a piece of sound's timeline counts
/// in: fine enough that any beat lands within a few milliseconds of a step.
const int audioFrameRate = 120;

/// maxSequenceFrames is the longest a whole document may run, every scene
/// end to end. It must stay well above [maxFrameCount], or a run of long
/// scenes is cut short.
const int maxSequenceFrames = maxFrameCount * 100;

// A picture. Each of these is drawn, worked out or rasterised for every
// layer, stroke or mark a picture holds, so a received one is read with no
// more than these: far more than anyone makes, and few enough that one
// picture cannot cost what a thousand should.

/// maxImageLayers is the most layers an action done to a picture brings,
/// and maxPictureLayers the most a picture is read with: each layer is drawn
/// again for every adjustment over it. A picture holds more than one action
/// can, since layers are added by hand and action after action is done to
/// it, and nothing in the editor stops at a number.
const int maxImageLayers = 48, maxPictureLayers = 256;

/// maxLayerEffects is the most effects on one layer: each can draw the
/// layer again.
const int maxLayerEffects = 16;

/// maxStrokes is the most paint or retouching strokes a layer or picture
/// is read with, and maxMaskMarks the most marks on a mask; each is laid
/// down a dab at a time.
const int maxStrokes = 20000, maxMaskMarks = 20000;

/// maxRemovalStrokes is the most brush strokes, and the most hints, a
/// background removal is read with: they are worked pixel by pixel each
/// time the cut-out is made, so they are held tighter than paint.
const int maxRemovalStrokes = 2000;

/// maxMarkPoints is the most points a stroke or a mark is read with; its
/// pressures and tilts are no more than its points.
const int maxMarkPoints = 100000;

/// maxCurvePoints is the most points a curve is read with: a curve is
/// sampled a thousand times to be drawn, each sample a walk along it.
const int maxCurvePoints = 64;

/// maxFadeColours is the most colours a fade written as a step is read
/// with: a gradient map's or a colour layer's, spread dark to light, and
/// past a handful the steps between them are too fine to see.
const int maxFadeColours = 8;

/// maxLookNameLength is the most characters a name an action, a preset or a
/// colour table gives itself is read with: it is shown in a list.
const int maxLookNameLength = 80;

// A drawing (a Vector element). Its points are in its own units, set by the
// file it came from rather than by the page, so they are held to a range
// rather than to its box. Each shape, run and point is drawn on every
// frame, so a received one is read with no more than these.

/// maxDrawingShapes is the most shapes a drawing is read with: over twice
/// what one import keeps (svg_import.dart stops at 20,000), so a drawing
/// built from several still reads whole.
const int maxDrawingShapes = 50000;

/// maxShapeRuns is the most runs one shape is read with: a shape that is a
/// page of words has a run for each letter and for each hole in one.
const int maxShapeRuns = 20000;

/// maxShapeTints is the most tint strokes, and the most rub-outs, one
/// shape is read with: as many as a picture's paint strokes.
const int maxShapeTints = maxStrokes;

/// maxDrawingPoints is the most points a whole drawing is read with: its
/// runs' points and its tints' and rub-outs' together, each run and stroke
/// counting as one more, so empty ones cannot be piled up either. Each
/// list's own limit alone would let a drawing hold billions; this is past
/// any drawing drawn or imported here, and few enough that one paints in a
/// moment.
const int maxDrawingPoints = 2000000;

/// maxDrawingCoordinate is how far from nought a point, a handle, a step
/// or a bone of a drawing is read as lying, and how wide a line or a tint
/// is read as being, in the drawing's own units: past any file's viewBox (a
/// map drawn in metres runs to tens of millions), and short of the billions
/// where a point stops being a place that can be drawn and pressed.
const double maxDrawingCoordinate = 1e8;

/// minDashLength is the shortest a dash or a gap of a drawing's line is
/// read as, in its units. The panel's dotted line makes its dots a
/// hundredth of a unit long (round ends make them dots), and a drawing
/// placed a hundred times smaller makes that a ten-thousandth; nothing is
/// drawn shorter. A received dash of a trillionth would cut each unit of
/// line into a trillion pieces; the painter stops cutting at
/// maxDashPieces (vector_painter.dart) whatever the dash.
const double minDashLength = 1e-4;

/// maxDashLengths is the most lengths a drawing's dash is read with: the
/// panel makes two, and a file's dash array rarely more than six.
const maxDashLengths = 8;

// A generated background. Each of these is drawn for every frame the
// background moves, and walked on every paint even while it is kept as a
// picture, so a received one is read with no more than these.

/// maxBackgroundLayers is the most patterns laid over a background: the
/// panel stops adding them here, since each is a whole background drawn
/// again through its own layer.
const int maxBackgroundLayers = 3;

/// maxRingIcons is the most pictures a Rings background's icons are read
/// with, and maxRingPicks the most other pictures one icon may be drawn as.
/// The panel makes two icons, one in the middle and one set round a ring;
/// sixteen is far past that, and keeps the worst a received background can
/// ask for (every layer a ring set of sixteen icons, sixty round a ring
/// each: about four thousand stamps) to half a second at 1080p. Picks are
/// added one at a time, each a picture chosen by hand, with no stop in the
/// panel; they cost a lookup each, not a stamp, and sixty-four is past any
/// made that way.
const int maxRingIcons = 16, maxRingPicks = 64;
