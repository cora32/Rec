class RecordingConfig {
  const RecordingConfig({
    required this.executable,
    this.directory = r'D:\recs',
    this.fps = 30,
  });
  final String executable;
  final String directory;
  final int fps;
}
