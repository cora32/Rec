import 'dart:math';

/// All values are monitor-relative physical pixels. VP8 uses 4:2:0 chroma.
typedef Pixel = Point<int>;

class CaptureRegion {
  const CaptureRegion(this.x, this.y, this.width, this.height);
  final int x, y, width, height;

  static CaptureRegion? select(Pixel from, Pixel to, Pixel screen) {
    final left = min(from.x, to.x).clamp(0, screen.x);
    final top = min(from.y, to.y).clamp(0, screen.y);
    final width = (max(from.x, to.x).clamp(left, screen.x) - left) & ~1;
    final height = (max(from.y, to.y).clamp(top, screen.y) - top) & ~1;
    if (width < 16 || height < 16) return null;
    return CaptureRegion(left, top, width, height);
  }

  CaptureRegion moveTo(int left, int top, Pixel screen) => CaptureRegion(
    left.clamp(0, screen.x - width),
    top.clamp(0, screen.y - height),
    width,
    height,
  );
}
