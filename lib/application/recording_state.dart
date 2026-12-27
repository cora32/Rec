import '../domain/capture_region.dart';

enum Phase {
  selecting,
  starting,
  recording,
  pausing,
  paused,
  resuming,
  cancelling,
  saving,
}

class RecordingState {
  const RecordingState(
    this.phase, {
    this.region,
    this.message,
    this.error = false,
  });
  final Phase phase;
  final CaptureRegion? region;
  final String? message;
  final bool error;
  bool get interactive => phase == Phase.recording || phase == Phase.paused;
}
