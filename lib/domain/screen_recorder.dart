import 'capture_region.dart';
import 'recording_config.dart';

abstract interface class ScreenRecorder {
  Stream<String> get failures;
  Future<void> start(CaptureRegion region, RecordingSettings settings);
  Future<void> move(CaptureRegion region);
  Future<void> pause();
  Future<void> resume(CaptureRegion region);
  Future<String> stop();
  Future<void> cancel();
  Future<void> dispose();
}
