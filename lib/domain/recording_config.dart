import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

class RecordingConfig {
  const RecordingConfig({
    required this.executable,
    this.fps = 30,
    this.shaderExecutable,
  });
  final String executable;
  final int fps;
  final String? shaderExecutable;
  String get renderer =>
      shaderExecutable ??
      p.join(
        File(Platform.resolvedExecutable).parent.path,
        Platform.isWindows ? 'rec_shader.exe' : 'rec_shader',
      );
}

/// The slider goes from low to high. VP8's constrained quality runs in reverse.
class VideoQuality {
  const VideoQuality([this.level = defaultLevel])
    : assert(level >= 0 && level <= maxLevel);

  static const defaultLevel = 31;
  static const maxLevel = 63;
  final int level;
  int get crf => maxLevel - level;

  int bitrate(int width, int height, int fps) {
    // Keep the original target at the default. Double the budget every
    // ten steps so small adjustments work at both ends of the slider.
    final base = (width * height * fps ~/ 14).clamp(500000, 36000000);
    return (base * math.pow(2, (level - defaultLevel) / 10)).round();
  }
}

class RecordingSettings {
  RecordingSettings({
    String? finished,
    this.autoOpen = true,
    this.recordAudio = false,
    this.quality = const VideoQuality(),
    this.shader,
    String? segments,
  }) : finished = finished ?? File(Platform.resolvedExecutable).parent.path,
       segments =
           segments ??
           p.join(File(Platform.resolvedExecutable).parent.path, 'segments');
  final String finished;
  final String segments;
  static const audioBitrate = 128000;
  final bool autoOpen;
  final bool recordAudio;
  final VideoQuality quality;
  final String? shader;

  RecordingSettings withShader(String? source) => RecordingSettings(
    finished: finished,
    segments: segments,
    autoOpen: autoOpen,
    recordAudio: recordAudio,
    quality: quality,
    shader: source,
  );
}
