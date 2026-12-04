import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';

// stock_mouths.dart is a mouth for each of the nine shapes speech is drawn
// with, ready to put on a character and change: cartoon mouths, a dark line
// round a dark inside, white teeth and a pink tongue, each in the same frame
// so they keep their sizes against each other. A Mouth layer starts from
// them ("Stock mouths" in its Add frames); each is then edited as any drawn
// frame is, or the set replaced by the character's own.

/// stockMouthWidth and stockMouthHeight are the frame each is drawn in.
const double stockMouthWidth = 120, stockMouthHeight = 80;

const _line = 'stroke="#21161B" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"';
const _inside = '#5E1A2A', _teeth = '#FFFFFF', _tongue = '#E77B8E';

String _svg(String body) => '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 80" width="120" height="80">'
    '$body</svg>';

/// stockMouths are the nine, as SVG, by shape.
final Map<MouthShape, String> stockMouths = {
  // Between words: a small, easy smile.
  MouthShape.rest: _svg('<path d="M40,38 C50,46 70,46 80,38" fill="none" $_line/>'),
  // M B P: lips pressed together.
  MouthShape.closed: _svg('<path d="M34,40 C48,36 72,36 86,40" fill="none" $_line/>'
      '<path d="M44,44 C54,47 66,47 76,44" fill="none" stroke="#21161B" stroke-width="2.5" stroke-linecap="round"/>'),
  // K S T EE: teeth together, lips back.
  MouthShape.teeth: _svg('<path d="M30,34 C46,30 74,30 90,34 C86,48 76,52 60,52 C44,52 34,48 30,34 Z" fill="$_inside" $_line/>'
      '<path d="M36,35 C50,32 70,32 84,35 L82,42 C70,40 50,40 38,42 Z" fill="$_teeth"/>'
      '<path d="M40,46 C52,44 68,44 80,46 L78,49 C68,48 52,48 42,49 Z" fill="$_teeth"/>'),
  // EH AE: open, the tongue low.
  MouthShape.open: _svg('<path d="M36,32 C48,28 72,28 84,32 C82,50 72,60 60,60 C48,60 38,50 36,32 Z" fill="$_inside" $_line/>'
      '<path d="M44,32 C54,30 66,30 76,32 L75,37 C66,35 54,35 45,37 Z" fill="$_teeth"/>'
      '<path d="M46,54 C52,46 68,46 74,54 C68,59 52,59 46,54 Z" fill="$_tongue"/>'),
  // AA I: wide open.
  MouthShape.wide: _svg('<path d="M28,28 C46,22 74,22 92,28 C90,54 76,68 60,68 C44,68 30,54 28,28 Z" fill="$_inside" $_line/>'
      '<path d="M36,28 C50,24 70,24 84,28 L83,35 C70,32 50,32 37,35 Z" fill="$_teeth"/>'
      '<path d="M42,60 C48,50 72,50 78,60 C70,66 50,66 42,60 Z" fill="$_tongue"/>'),
  // AO ER: round.
  MouthShape.round: _svg('<ellipse cx="60" cy="42" rx="16" ry="19" fill="$_inside" $_line/>'
      '<path d="M50,54 C54,48 66,48 70,54 C66,58 54,58 50,54 Z" fill="$_tongue"/>'),
  // OO W: pushed out, small.
  MouthShape.pucker: _svg('<ellipse cx="60" cy="40" rx="10" ry="11" fill="$_inside" $_line/>'
      '<path d="M46,32 C50,28 54,28 56,30 M64,30 C66,28 70,28 74,32" fill="none" stroke="#21161B" stroke-width="2.5" stroke-linecap="round"/>'),
  // F V: top teeth on the lower lip.
  MouthShape.lip: _svg('<path d="M34,34 C48,30 72,30 86,34 C82,44 72,46 60,46 C48,46 38,44 34,34 Z" fill="$_inside" $_line/>'
      '<path d="M42,34 C52,32 68,32 78,34 L77,42 C68,40 52,40 43,42 Z" fill="$_teeth"/>'
      '<path d="M38,46 C48,52 72,52 82,46" fill="none" $_line/>'),
  // L: open, the tongue up behind the teeth.
  MouthShape.tongue: _svg('<path d="M34,32 C48,28 72,28 86,32 C84,50 72,58 60,58 C48,58 36,50 34,32 Z" fill="$_inside" $_line/>'
      '<path d="M44,32 C54,30 66,30 76,32 L75,37 C66,35 54,35 45,37 Z" fill="$_teeth"/>'
      '<path d="M48,52 C48,40 54,36 60,36 C66,36 72,40 72,52 C66,56 54,56 48,52 Z" fill="$_tongue"/>'),
};

/// stockMouthsSide are the nine seen from the side, facing right: each
/// mouth narrowed to under half, and set toward the front of the face.
final Map<MouthShape, String> stockMouthsSide = {
  for (var e in stockMouths.entries) e.key: _sideOf(e.value),
};

String _sideOf(String svg) {
  var open = svg.indexOf(">") + 1, close = svg.lastIndexOf("</svg>");
  return '${svg.substring(0, open)}<g transform="translate(70,0) scale(0.45,1) translate(-60,0)">'
      '${svg.substring(open, close)}</g></svg>';
}
