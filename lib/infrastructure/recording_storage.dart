import 'dart:io';

/// Owns only the segments created for this session. Older failed sessions
/// are left untouched so that their videos can be recovered manually.
class RecordingStorage {
  RecordingStorage._(this.root, this.session, this.name);
  final Directory root, session;
  final String name;
  final parts = <File>[];

  static Future<RecordingStorage> create(String path) async {
    final root = Directory(path);
    final segments = await Directory('$path/segments').create(recursive: true);
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    final session = await segments.createTemp('rec-$stamp-');
    return RecordingStorage._(root, session, 'rec-$stamp');
  }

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

  Future<String> publish() async {
    if (await output.exists()) throw StateError('Output already exists.');
    final video = parts.length == 1 ? parts.single : staging;
    await video.rename(output.path);
    // Cleanup failure must never turn a successful save into a failed one.
    try {
      await discard();
    } on FileSystemException {
      // Files may be temporarily locked by other applications.
    }
    return output.absolute.path.replaceAll('/', Platform.pathSeparator);
  }
}
