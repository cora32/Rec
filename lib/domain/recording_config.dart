import 'dart:io';

import 'package:path/path.dart' as p;

class RecordingConfig {
  const RecordingConfig({required this.executable, this.fps = 30});
  final String executable;
  final int fps;
}

class RecordingSettings {
  RecordingSettings({String? finished,
    this.autoOpen = true,
    String? segments})
    : finished = finished ?? File(Platform.resolvedExecutable).parent.path,
      segments =
          segments ??
          p.join(File(Platform.resolvedExecutable).parent.path, 'segments');
  final String finished;
  final String segments;
  final bool autoOpen;
}
