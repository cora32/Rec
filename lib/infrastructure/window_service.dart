import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../domain/capture_region.dart';

/// Pixel geometry shared with the Win32 window region. The two-pixel
/// outline, toolbar and optional preview accept clicks. The middle belongs to the desktop.
class ToolbarLayout {
  const ToolbarLayout(this.bounds);
  final Int32List bounds;
  int get left => bounds[4];
  int get top => bounds[5];
  bool get hasPreview => bounds.length == 16;
  static const width = 300.0, height = 48.0;

  factory ToolbarLayout.place(
    CaptureRegion r,
    Pixel screen,
    double scale, {
    bool preview = false,
  }) {
    final w = (width * scale).ceil(), h = (height * scale).ceil();
    final gap = (6 * scale).ceil();
    final barX = (r.x + (r.width - w) ~/ 2)
        .clamp(0, max(0, screen.x - w))
        .toInt();
    final barY = max(0, r.y - h - gap);
    var x = min(barX, r.x - 2), y = min(barY, r.y - 2);
    var right = max(barX + w, r.x + r.width + 2);
    var bottom = max(barY + h, r.y + r.height + 2);
    final pane = preview
        ? _preview(r, screen, scale, Rectangle(barX, barY, w, h))
        : null;
    if (pane != null) {
      x = min(x, pane.left);
      y = min(y, pane.top);
      right = max(right, pane.right);
      bottom = max(bottom, pane.bottom);
    }
    return ToolbarLayout(
      Int32List.fromList([
        x,
        y,
        right - x,
        bottom - y,
        barX - x,
        barY - y,
        w,
        h,
        r.x - x,
        r.y - y,
        r.width,
        r.height,
        if (pane != null) ...[
          pane.left - x,
          pane.top - y,
          pane.width,
          pane.height,
        ],
      ]),
    );
  }
  // Prefer the right edge. If space is tight, move the entire pane to
  // another edge or omit it, always keeping the capture interior clear.
  static Rectangle<int>? _preview(
    CaptureRegion r,
    Pixel screen,
    double scale,
    Rectangle<int> bar,
  ) {
    int px(double value) => (value * scale).ceil();
    final gap = px(10);
    final targetWidth = px(360);
    final targetHeight =
        px((360 * r.height / r.width).clamp(96, 248).toDouble()) + px(32);
    for (final right in [true, false]) {
      final edge = right ? r.x + r.width + gap : r.x - gap;
      final w = min(targetWidth, right ? screen.x - edge : edge);
      if (w < px(164)) continue;
      final x = right ? edge : edge - w;
      final top = x < bar.right && x + w > bar.left ? bar.bottom + gap : 0;
      final h = min(targetHeight, screen.y - top);
      if (h < px(108)) continue;
      return Rectangle(x, r.y.clamp(top, screen.y - h), w, h);
    }
    final w = min(targetWidth, screen.x);
    final x = (r.x + (r.width - w) ~/ 2).clamp(0, screen.x - w);
    for (final below in [true, false]) {
      final edge = below ? r.y + r.height + gap : bar.top - gap;
      final h = min(targetHeight, below ? screen.y - edge : edge);
      if (h >= px(108) && w >= px(164)) {
        return Rectangle(x, below ? edge : edge - h, w, h);
      }
    }
    return null;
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

  // The editor has its own ordinary resizable window. Let the selector
  // sleep until the editor has saved its settings or closed without applying.
  Future<void> editShader() async {
    await _channel.invokeMethod('hide');
    try {
      final result = await Process.run(Platform.resolvedExecutable, [
        '--shader-editor',
      ]);
      if (result.exitCode != 0) {
        throw StateError('Shader editor closed unexpectedly.');
      }
    } finally {
      await select();
    }
  }

  Future<void> excludeFromCapture() =>
      _channel.invokeMethod('excludeFromCapture');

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
