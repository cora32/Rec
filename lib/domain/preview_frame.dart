import 'dart:math';
import 'dart:typed_data';

import 'capture_region.dart';

const previewFps = 15;

/// The preview stream is deliberately smaller than the recording. All sizes
/// refer to physical pixels, independent of Windows display scaling.
Pixel previewSize(int width, int height) {
  final ratio = min(1.0, min(640 / width, 360 / height));
  return Pixel(
    max(1, (width * ratio).round()),
    max(1, (height * ratio).round()),
  );
}

class PreviewFrame {
  const PreviewFrame(this.rgba, this.index);
  final Uint8List rgba;
  final int index;
}
