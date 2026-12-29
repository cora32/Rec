/// Opens a fresh playback source on each start or resume.
abstract interface class AudioCaptureSource {
  Future<AudioInput> open();
}

/// One FFmpeg audio input. Direct device inputs need only arguments.
/// Sources with a helper can report its failure and release it on close.
class AudioInput {
  const AudioInput(this.arguments, {this.failure, this.close = _noop});

  final List<String> arguments;
  final Future<String?>? failure;
  final Future<void> Function() close;

  static Future<void> _noop() async {}
}
