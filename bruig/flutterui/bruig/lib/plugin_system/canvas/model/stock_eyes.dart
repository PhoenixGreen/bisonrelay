import 'package:bruig/plugin_system/canvas/model/eyes.dart';

// stock_eyes.dart is a pair of cartoon eyes for each look (eyes.dart), and
// one eye for each seen from the side, ready to put on a character and
// change: a dark line round white, a dark pupil with a glint, all in the
// same frame as the stock mouths so the two sit together. An Eyes part
// starts from them ("Stock eyes" in its Add frames); each is then edited as
// any drawn frame is, or the set replaced by the character's own.

/// stockEyeWidth and stockEyeHeight are the frame each is drawn in.
const double stockEyeWidth = 120, stockEyeHeight = 80;

const _line =
    'stroke="#21161B" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round"';
const _white = '#FFFFFF', _pupil = '#21161B';

String _svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 80" width="120" height="80">'
    '$body</svg>';

/// _open is one open eye at [cx], its pupil [look] across from the middle.
String _open(double cx, double look, {double rx = 15}) =>
    '<ellipse cx="$cx" cy="40" rx="$rx" ry="19" fill="$_white" $_line/>'
    '<circle cx="${cx + look}" cy="42" r="7" fill="$_pupil"/>'
    '<circle cx="${cx + look + 2.5}" cy="39" r="2.2" fill="$_white"/>';

/// _half is one eye with its lid half down: the lower half of the eye under
/// a thick lid line.
String _half(double cx, {double rx = 15}) =>
    '<path d="M${cx - rx},42 C${cx - rx},64 ${cx + rx},64 ${cx + rx},42 Z" fill="$_white" $_line/>'
    '<path d="M${cx - 7},44 C${cx - 7},53 ${cx + 7},53 ${cx + 7},44 Z" fill="$_pupil"/>'
    '<path d="M${cx - rx - 2},42 L${cx + rx + 2},42" stroke="#21161B" stroke-width="5" stroke-linecap="round"/>';

/// _shut is one shut eye: a curve, lashes down.
String _shut(double cx, {double rx = 15}) =>
    '<path d="M${cx - rx},42 C${cx - rx / 2},52 ${cx + rx / 2},52 ${cx + rx},42" fill="none" $_line/>'
    '<path d="M${cx - rx / 2},48 L${cx - rx / 2 - 3},54 M$cx,50 L$cx,56 M${cx + rx / 2},48 L${cx + rx / 2 + 3},54" '
    'fill="none" stroke="#21161B" stroke-width="2.5" stroke-linecap="round"/>';

/// stockEyes are the five looks, both eyes, as SVG, by look.
final Map<EyeShape, String> stockEyes = {
  EyeShape.open: _svg(_open(38, 0) + _open(82, 0)),
  EyeShape.half: _svg(_half(38) + _half(82)),
  EyeShape.shut: _svg(_shut(38) + _shut(82)),
  EyeShape.left: _svg(_open(38, -7) + _open(82, -7)),
  EyeShape.right: _svg(_open(38, 7) + _open(82, 7)),
};

/// stockEyesSide are the five looks seen from the side, facing right: the
/// near eye alone, narrow, its pupil at its front. Looking left is looking
/// back, over its shoulder.
final Map<EyeShape, String> stockEyesSide = {
  EyeShape.open: _svg(_open(66, 5, rx: 9)),
  EyeShape.half: _svg(_half(66, rx: 9)),
  EyeShape.shut: _svg(_shut(66, rx: 9)),
  EyeShape.left: _svg(_open(66, -4, rx: 9)),
  EyeShape.right: _svg(_open(66, 7, rx: 9)),
};
