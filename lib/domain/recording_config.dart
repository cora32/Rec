import 'dart:io';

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

class RecordingSettings {
  RecordingSettings({
    String? finished,
    this.autoOpen = true,
    this.shader,
    String? segments,
  }) : finished = finished ?? File(Platform.resolvedExecutable).parent.path,
       segments =
           segments ??
           p.join(File(Platform.resolvedExecutable).parent.path, 'segments');
  final String finished;
  final String segments;
  final bool autoOpen;
  final String? shader;

  RecordingSettings withShader(String? source) => RecordingSettings(
    finished: finished,
    segments: segments,
    autoOpen: autoOpen,
    shader: source,
  );
}
