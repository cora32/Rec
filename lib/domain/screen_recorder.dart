import 'capture_region.dart';

abstract interface class ScreenRecorder {
  Stream<String> get failures;
  Future<void> start(CaptureRegion region);
  Future<void> move(CaptureRegion region);
  Future<void> pause();
  Future<void> resume(CaptureRegion region);
  Future<String> stop();
  Future<void> cancel();
  Future<void> dispose();
}
