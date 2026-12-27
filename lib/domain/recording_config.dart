class RecordingConfig {
  const RecordingConfig({required this.executable, this.fps = 30});
  final String executable;
  final int fps;
}

class RecordingSettings {
  const RecordingSettings({
    this.finished = r'D:\recs',
    this.autoOpen = true,
    this.segments = r'D:\recs\segments',
  });
  final String finished;
  final String segments;
  final bool autoOpen;
}
