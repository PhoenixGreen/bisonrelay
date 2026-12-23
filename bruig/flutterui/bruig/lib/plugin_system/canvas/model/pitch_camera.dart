import 'package:bruig/plugin_system/canvas/model/procedural_choices.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';

// pitch_camera.dart is a sports pitch's camera: where it looks from, as the
// pitch's settings hold it, and the usual shots each View offers.

/// PitchCamera is a pitch's viewpoint in its settings' terms: [tilt] up from
/// straight down, [side] sideways and [turn], in degrees; [perspective], from
/// nought (a drawing) to one (a wide lens); [x] and [y], the picture moved;
/// and [zoom], the pitch's Size against the default (one fits the frame).
class PitchCamera {
  final double tilt;
  final double side;
  final double turn;
  final double perspective;
  final double x;
  final double y;
  final double zoom;

  /// zooms is how far a camera zooms out and in.
  static const zooms = Amount(0.1, 5);

  const PitchCamera({
    this.tilt = 0,
    this.side = 0,
    this.turn = 0,
    this.perspective = 0,
    this.x = 0,
    this.y = 0,
    this.zoom = 1,
  });

  /// of is [spec]'s camera, each part but the turn held to its setting's
  /// range: a turn is an angle, so any value draws. A pitch whose camera has
  /// no tilt has its View's (see pitchCameraParams).
  factory PitchCamera.of(ProceduralSpec spec) {
    var params = pitchCameraParams(spec.params);
    double held(String id) {
      var v = params[id] ?? 0;
      for (var p in ProceduralStyle.pitch.params) {
        if (p.id == id) return p.clamped(v);
      }
      return v;
    }

    return PitchCamera(
      tilt: held("tiltV"),
      side: held("tiltH"),
      turn: params["turn"] ?? 0,
      perspective: held("perspective"),
      x: held("panX"),
      y: held("panY"),
      zoom: spec.relativeScale,
    );
  }

  /// read is the camera a shot or saved view holds ([toMap]'s form), any
  /// part it leaves out [base]'s.
  factory PitchCamera.read(Map<String, dynamic> data, PitchCamera base) {
    double at(String key, double was) =>
        data[key] is num ? (data[key] as num).toDouble() : was;
    return PitchCamera(
      tilt: at("tiltV", base.tilt),
      side: at("tiltH", base.side),
      turn: at("turn", base.turn),
      perspective: at("perspective", base.perspective),
      x: at("panX", base.x),
      y: at("panY", base.y),
      zoom: at("zoom", base.zoom),
    );
  }

  /// _params is the camera as the pitch's settings, by id; the zoom is its
  /// Size, not a setting.
  Map<String, double> get _params => {
        "tiltV": tilt,
        "tiltH": side,
        "turn": turn,
        "perspective": perspective,
        "panX": x,
        "panY": y,
      };

  /// toMap is what a shot or saved view keeps: [_params] and the zoom.
  Map<String, double> toMap() => {..._params, "zoom": zoom};

  /// on is [spec] seen through this camera.
  ProceduralSpec on(ProceduralSpec spec) {
    var next = spec;
    for (var MapEntry(:key, :value) in _params.entries) {
      next = next.withParam(key, value);
    }
    return next.withRelativeScale(zoom);
  }

  /// near is whether [other] is this camera to within a hundredth.
  bool near(PitchCamera other) {
    var mine = toMap(), theirs = other.toMap();
    return mine.keys.every((k) => (mine[k]! - theirs[k]!).abs() < 0.01);
  }

  PitchCamera copyWith({
    double? tilt,
    double? side,
    double? turn,
    double? perspective,
    double? zoom,
  }) =>
      PitchCamera(
        tilt: tilt ?? this.tilt,
        side: side ?? this.side,
        turn: turn ?? this.turn,
        perspective: perspective ?? this.perspective,
        x: x,
        y: y,
        zoom: zoom ?? this.zoom,
      );
}

/// PitchShot is one camera position a View offers.
typedef PitchShot = ({String name, PitchCamera camera});

extension PitchViewShots on PitchView {
  /// shots is this View's five usual camera positions. The first is the
  /// View's own: what choosing the View puts in place, and the camera of a
  /// pitch saved under it without one.
  List<PitchShot> get shots => switch (this) {
        PitchView.flat => const [
            (name: "Whole pitch", camera: PitchCamera()),
            (name: "Left half", camera: PitchCamera(x: 0.75, zoom: 1.8)),
            (name: "Right half", camera: PitchCamera(x: -0.75, zoom: 1.8)),
            (name: "Centre circle", camera: PitchCamera(zoom: 2.6)),
            (name: "Up the page", camera: PitchCamera(turn: 90)),
          ],
        PitchView.isometric => const [
            (name: "Classic", camera: PitchCamera(tilt: 55, turn: 45)),
            (name: "High", camera: PitchCamera(tilt: 40, turn: 35)),
            (name: "Low", camera: PitchCamera(tilt: 68, turn: 50)),
            (name: "Other corner", camera: PitchCamera(tilt: 55, turn: -45)),
            (name: "Close", camera: PitchCamera(tilt: 55, turn: 45, zoom: 1.7)),
          ],
        PitchView.broadcast => const [
            (
              name: "Main camera",
              camera: PitchCamera(tilt: 58, perspective: 0.85)
            ),
            (
              name: "High gantry",
              camera: PitchCamera(tilt: 42, perspective: 0.7)
            ),
            (
              name: "Low touchline",
              camera: PitchCamera(tilt: 70, perspective: 0.95, zoom: 1.15)
            ),
            (
              name: "Left box",
              camera: PitchCamera(tilt: 55, perspective: 0.9, x: 0.8, zoom: 1.7)
            ),
            (
              name: "Right box",
              camera:
                  PitchCamera(tilt: 55, perspective: 0.9, x: -0.8, zoom: 1.7)
            ),
          ],
        PitchView.endOn => const [
            (
              name: "Behind the goal",
              camera: PitchCamera(tilt: 58, turn: -90, perspective: 0.85)
            ),
            (
              name: "High behind",
              camera: PitchCamera(tilt: 42, turn: -90, perspective: 0.7)
            ),
            (
              name: "Low behind",
              camera:
                  PitchCamera(tilt: 70, turn: -90, perspective: 0.95, zoom: 1.1)
            ),
            (
              name: "Corner flag",
              camera: PitchCamera(tilt: 45, turn: -135, perspective: 0.85)
            ),
            (
              name: "Other end",
              camera: PitchCamera(tilt: 58, turn: 90, perspective: 0.85)
            ),
          ],
      };

  /// shotOf is which of this View's shots [spec]'s camera is, or -1.
  int shotOf(ProceduralSpec spec) {
    var camera = PitchCamera.of(spec);
    return shots.indexWhere((s) => s.camera.near(camera));
  }
}

/// _aimed is the settings a View puts in place: where the camera points,
/// not where the picture sits.
const _aimed = ["tiltV", "tiltH", "turn", "perspective"];

PitchView _viewOf(Map<String, double> params) => PitchView.values[
    (params["view"] ?? 0).round().clamp(0, PitchView.values.length - 1)];

/// pitchCameraParams is [params] with unset camera settings from its View:
/// a camera without a tilt is the View's own.
Map<String, double> pitchCameraParams(Map<String, double> params) {
  if (params.containsKey("tiltV")) return params;
  var view = _viewOf(params);
  if (view == PitchView.flat) return params;
  var own = view.shots.first.camera._params;
  return {...params, for (var id in _aimed) id: own[id]!};
}

/// pitchSavedCamera is the camera settings a pitch is saved with whatever
/// their values: under a View other than Flat, every one the View sets, as
/// it is drawn. Left out, a tilt of nought would come back as the View's.
Map<String, double> pitchSavedCamera(Map<String, double> params) {
  if (_viewOf(params) == PitchView.flat) return const {};
  var camera = pitchCameraParams(params);
  return {for (var id in _aimed) id: camera[id] ?? 0};
}
