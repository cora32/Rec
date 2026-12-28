import 'capture_region.dart';
import 'preview_frame.dart';
import 'recording_config.dart';

abstract interface class ScreenRecorder {
  Stream<String> get failures;
  Stream<PreviewFrame> get preview;
  Stream<int> get renderedFrames;
  RecordingConfig get config;
  Future<void> start(CaptureRegion region, RecordingSettings settings);
  Future<void> move(CaptureRegion region);
  Future<void> pause();
  Future<void> resume(CaptureRegion region);
  Future<String> stop();
  Future<void> cancel();
  Future<void> dispose();
}
