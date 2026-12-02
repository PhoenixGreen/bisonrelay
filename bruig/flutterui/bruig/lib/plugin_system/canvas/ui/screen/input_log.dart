import 'dart:io';

import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as path;

// input_log.dart writes down what the pointer devices send the canvas, for
// a device that behaves oddly (a pen display's touch, say): what kind each
// says it is, what it sends, and which keys are down as it does -- some
// drivers hold a key down of their own. Off unless a file named
// "input-log.on" is in the Canvas folder; then each visit to the canvas
// writes "input-log.txt" beside it, from fresh, up to [_most] lines.

const int _most = 6000;

/// InputLog passes everything through to [child], writing it down when
/// the log is on.
class InputLog extends StatefulWidget {
  final Widget child;
  const InputLog({required this.child, super.key});

  @override
  State<InputLog> createState() => _InputLogState();
}

class _InputLogState extends State<InputLog> {
  IOSink? _sink;
  int _lines = 0;
  final _clock = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      var dir = await CanvasStorage.libraryDir();
      var on = await File(path.join(dir, "input-log.on")).exists();
      if (!on || !mounted) return;
      _sink = File(path.join(dir, "input-log.txt")).openWrite();
      _sink!.writeln("# ms event kind device x,y details keys");
      setState(() {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _sink?.close();
    super.dispose();
  }

  String _keys() => HardwareKeyboard.instance.logicalKeysPressed
      .map((k) => k.keyLabel)
      .join("+");

  void _log(String what, PointerEvent e, [String more = ""]) {
    var s = _sink;
    if (s == null || _lines >= _most) return;
    _lines++;
    var p = e.localPosition;
    s.writeln("${_clock.elapsedMilliseconds} $what ${e.kind.name} ${e.device} "
        "${p.dx.toStringAsFixed(1)},${p.dy.toStringAsFixed(1)} $more keys=${_keys()}");
    if (_lines == _most) s.writeln("# full");
  }

  String _o(Offset o) =>
      "${o.dx.toStringAsFixed(2)},${o.dy.toStringAsFixed(2)}";

  @override
  Widget build(BuildContext context) {
    if (_sink == null) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _log("down", e, "buttons=${e.buttons}"),
      onPointerMove: (e) => _log("move", e, "d=${_o(e.delta)}"),
      onPointerUp: (e) => _log("up", e),
      onPointerCancel: (e) => _log("cancel", e),
      onPointerSignal: (e) => switch (e) {
        PointerScrollEvent s => _log("scroll", s, "d=${_o(s.scrollDelta)}"),
        PointerScaleEvent s =>
          _log("scale", s, "x=${s.scale.toStringAsFixed(3)}"),
        _ => _log(e.runtimeType.toString(), e),
      },
      onPointerPanZoomStart: (e) => _log("panzoom-start", e),
      onPointerPanZoomUpdate: (e) => _log("panzoom", e,
          "pan=${_o(e.pan)} d=${_o(e.panDelta)} scale=${e.scale.toStringAsFixed(3)} turn=${e.rotation.toStringAsFixed(3)}"),
      onPointerPanZoomEnd: (e) => _log("panzoom-end", e),
      child: widget.child,
    );
  }
}
