/// Provides the desktop at the requested frame rate for both recording
/// and the shader editor. The shared pipeline handles cropping and scaling.
abstract interface class VideoCaptureSource {
  VideoInput input(int fps);
}

/// FFmpeg can generate frames in the filter graph, or read one video device
/// using input options ending in '-i', followed by the device name.
class VideoInput {
  const VideoInput.filter(String source)
    : filter = source,
      arguments = const [];
  const VideoInput.device(this.arguments) : filter = null;

  final String? filter;
  final List<String> arguments;
}
