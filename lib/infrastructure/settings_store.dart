import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../domain/recording_config.dart';

class SettingsStore {
  SettingsStore(this.file);
  final File file;
  RecordingSettings _current = RecordingSettings();
  RecordingSettings get current => _current;

  Future<void> load() async {
    try {
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString());
      if (data case {
        'finished': String finished,
        'segments': String segments,
      }) {
        if (p.isAbsolute(finished) && p.isAbsolute(segments)) {
          _current = RecordingSettings(
            finished: finished,
            segments: segments,
            shader: switch (data['shader']) {
              String source when source.trim().isNotEmpty => source,
              _ => null,
            },
            autoOpen: data['autoOpen'] != false,
            recordAudio: data['recordAudio'] == true,
            quality: switch (data['videoQuality']) {
              int level when level >= 0 && level <= VideoQuality.maxLevel =>
                VideoQuality(level),
              _ => const VideoQuality(),
            },
          );
        }
      }
    } on FormatException {
      // A damaged preferences file should not prevent launching Rec.
    } on FileSystemException {
      // Keep the defaults if preferences cannot be read.
    }
  }

  Future<void> save(RecordingSettings settings) async {
    for (final path in {settings.finished, settings.segments}) {
      if (!p.isAbsolute(path)) {
        throw const FormatException('Enter an absolute folder path.');
      }
      final dir = await Directory(path).create(recursive: true);
      final probe = await dir.createTemp('rec-write-check-');
      await probe.delete();
    }
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        'finished': settings.finished,
        'segments': settings.segments,
        'autoOpen': settings.autoOpen,
        'recordAudio': settings.recordAudio,
        'videoQuality': settings.quality.level,
        if (settings.shader != null) 'shader': settings.shader,
      }),
      flush: true,
    );
    await temp.rename(file.path);
    _current = settings;
  }
}
