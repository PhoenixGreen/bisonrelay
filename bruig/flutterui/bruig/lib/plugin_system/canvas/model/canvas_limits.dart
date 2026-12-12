// canvas_limits.dart is the sizes and counts a canvas is held to, as it is
// made here and as a received one is read: how long a scene may run, how
// many scenes, elements and guides there may be, and how much one picture
// may hold. The limits every field shares (a string's length, a list's
// count where its field sets none) are with the readers, in json_read.dart.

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
