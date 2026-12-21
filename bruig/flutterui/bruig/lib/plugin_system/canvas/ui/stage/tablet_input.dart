import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// tablet_input.dart is a drawing tablet's pen as the macOS runner reports it
// (TabletStream in macos/Runner/MainFlutterWindow.swift). Flutter's macOS
// pointer events lack pressure, tilt and which end is down, so the pencil
// reads those from here.

/// TabletInput is the pen's last reading: one for the app, as the runner
/// sends its readings whatever is listening. It tells its listeners of each
/// reading, so what shows one (the pen meter) need not keep asking.
class TabletInput extends ChangeNotifier {
  TabletInput._();
  static final TabletInput instance = TabletInput._();

  static const _channel = EventChannel("bruig/tablet");
  StreamSubscription<dynamic>? _listening;

  /// pressure is from 0 to 1.
  double pressure = 0;

  /// tiltX and tiltY are the tablet's readings, -1 to 1; tilt is the lean
  /// in radians, from 0 upright to pi/2 flat.
  double tiltX = 0, tiltY = 0;
  double get tilt =>
      math.min(1.0, math.sqrt(tiltX * tiltX + tiltY * tiltY)) * math.pi / 2;

  /// buttons is the pen's button mask: 1 the tip, and 2, 4 and 8 its first,
  /// second and third button, where the tablet passes them on.
  int buttons = 0;

  /// eraser is whether the end near the tablet is the eraser.
  bool eraser = false;

  /// near is whether the pen is in the tablet's range.
  bool near = false;

  /// heard is whether any reading has come at all, to tell a pen the app
  /// cannot hear from one not yet used.
  bool heard = false;

  /// readAt is when the last reading arrived.
  DateTime readAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// fresh is whether the last reading is recent enough to be this press,
  /// not one left behind before a mouse was used.
  bool get fresh => DateTime.now().difference(readAt) < freshFor;

  /// freshFor is how long a reading stays [fresh].
  static const freshFor = Duration(milliseconds: 150);

  /// start listens to the runner, once, on macOS only. Elsewhere and in
  /// tests the pencil goes by Flutter's own pointer events.
  void start() {
    if (!reading) return;
    if (_listening != null || kIsWeb || !Platform.isMacOS) return;
    if (Platform.environment.containsKey("FLUTTER_TEST")) return;
    _listening = _channel
        .receiveBroadcastStream()
        .listen(handle, onError: (Object e) => debugPrint("Tablet input: $e"));
  }

  /// reading is whether the runner is listened to. Off, the runner's watch
  /// on the window's events is taken down and the pencil goes by Flutter's.
  bool get reading => _reading;
  bool _reading = true;
  set reading(bool on) {
    if (_reading == on) return;
    _reading = on;
    if (on) {
      start();
    } else {
      _listening?.cancel();
      _listening = null;
      reset();
    }
  }

  @visibleForTesting
  void handle(dynamic message) {
    if (message is! Map) return;
    heard = true;
    if (message["proximity"] is bool) {
      near = message["proximity"] as bool;
      eraser = near && message["eraser"] == true;
      notifyListeners();
      return;
    }
    double n(String key) =>
        message[key] is num ? (message[key] as num).toDouble() : 0;
    pressure = n("pressure").clamp(0.0, 1.0);
    tiltX = n("tiltX").clamp(-1.0, 1.0);
    tiltY = n("tiltY").clamp(-1.0, 1.0);
    buttons = message["buttons"] is int ? message["buttons"] as int : 0;
    near = true;
    readAt = DateTime.now();
    notifyListeners();
  }

  /// reset forgets every reading.
  @visibleForTesting
  void reset() {
    pressure = tiltX = tiltY = 0;
    buttons = 0;
    eraser = near = heard = false;
    readAt = DateTime.fromMillisecondsSinceEpoch(0);
    notifyListeners();
  }
}
