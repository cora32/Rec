import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../domain/capture_region.dart';

/// Pixel geometry shared with the Win32 window region. Only the two-pixel
/// outline and toolbar accept clicks. The middle belongs to the desktop.
class ToolbarLayout {
  const ToolbarLayout(this.bounds);
  final Int32List bounds;
  int get left => bounds[4];
  int get top => bounds[5];
  static const width = 300.0, height = 48.0;

  factory ToolbarLayout.place(CaptureRegion r, Pixel screen, double scale) {
    final w = (width * scale).ceil(), h = (height * scale).ceil();
    final gap = (6 * scale).ceil();
    final barX = (r.x + (r.width - w) ~/ 2)
        .clamp(0, max(0, screen.x - w))
        .toInt();
    final barY = max(0, r.y - h - gap);
    final x = min(barX, r.x - 2), y = min(barY, r.y - 2);
    return ToolbarLayout(
      Int32List.fromList([
        x,
        y,
        max(barX + w, r.x + r.width + 2) - x,
        max(barY + h, r.y + r.height + 2) - y,
        barX - x,
        barY - y,
        w,
        h,
        r.x - x,
        r.y - y,
        r.width,
        r.height,
      ]),
    );
  }
}

typedef CursorSample = ({Pixel position, bool down});

class WindowService {
  static const _channel = MethodChannel('rec/window');

  late final Future<String?> buildLabel = _channel.invokeMethod<String>(
    'buildLabel',
  );

  Future<Pixel> screen() async {
    final size = (await _channel.invokeMethod<Int32List>('screen'))!;
    return Pixel(size[0], size[1]);
  }

  Future<CursorSample?> cursor() async {
    final p = await _channel.invokeMethod<Int32List>('cursor');
    return p == null ? null : (position: Pixel(p[0], p[1]), down: p[2] != 0);
  }

  Future<void> show(ToolbarLayout layout) =>
      _channel.invokeMethod('toolbar', layout.bounds);
  Future<void> select() => _channel.invokeMethod('select');
  Future<void> openFolder(String folder, {required bool inBackground}) =>
      _channel.invokeMethod(
        inBackground ? 'openFolderInBackground' : 'openFolder',
        folder,
      );
  Future<void> quit() => _channel.invokeMethod('quit');
  void onClose(Future<void> Function() callback) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'close') await callback();
    });
  }
}
