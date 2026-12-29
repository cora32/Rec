import 'dart:io';

import 'package:path/path.dart' as p;

import '../domain/recording_config.dart';

/// Owns only the segments created for this session. Older failed sessions
/// are left untouched so that their videos can be recovered manually.
class RecordingStorage {
  RecordingStorage._(this.root, this.session, this.name);
  final Directory root, session;
  final String name;
  final parts = <File>[];

  static Future<RecordingStorage> create(RecordingSettings settings) async {
    final root = await Directory(settings.finished).create(recursive: true);
    final segments = await Directory(settings.segments).create(recursive: true);
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    final session = await segments.createTemp('rec-$stamp-');
    return RecordingStorage._(root, session, 'rec-$stamp');
  }

  Map<String, String> get environment => {
    'TEMP': root.path,
    'TMP': root.path,
    'TMPDIR': root.path,
  };

  File get next => File('${session.path}/part-${parts.length}.webm');
  File get output => File('${root.path}/$name.webm');
  File get staging => File('${session.path}/joined.webm');

  Future<File> manifest() => File('${session.path}/parts.ffconcat')
      .writeAsString(
        [
          'ffconcat version 1.0',
          for (final part in parts) "file '${part.uri.pathSegments.last}'",
          '',
        ].join('\n'),
      );

  Future<void> discard() async {
    if (await session.exists()) await session.delete(recursive: true);
  }

  Future<String> publish({bool processed = false}) async {
    if (await output.exists()) throw StateError('Output already exists.');
    final video = !processed && parts.length == 1 ? parts.single : staging;
    if (p.equals(p.rootPrefix(video.path), p.rootPrefix(output.path))) {
      await video.rename(output.path);
    } else {
      // Cross-volume renames fail on Windows. Publish only after the copy
      // completes and leave the original segments available on failure.
      final partial = File('${output.path}.partial');
      try {
        await video.copy(partial.path);
        await partial.rename(output.path);
      } finally {
        if (await partial.exists()) await partial.delete();
      }
    }
    // Cleanup failure must never turn a successful save into a failed one.
    try {
      await discard();
    } on FileSystemException {
      // Files may be temporarily locked by other applications.
    }
    return output.absolute.path.replaceAll('/', Platform.pathSeparator);
  }
}
