import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rec/infrastructure/recording_storage.dart';
import 'package:rec/infrastructure/settings_store.dart';
import 'package:rec/domain/recording_config.dart';

void main() {
  test(
    'folder preferences persist and storage uses both configured folders',
    () async {
      final root = await Directory.systemTemp.createTemp('rec-test-');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/config/rec.json');
      final store = SettingsStore(file);
      final settings = RecordingSettings(
        autoOpen: false,
        recordAudio: true,
        quality: const VideoQuality(53),
        finished: '${root.path}/Saved videos',
        segments: '${root.path}/Temp files',
      );
      await store.save(settings);
      final reloaded = SettingsStore(file);
      await reloaded.load();
      expect(reloaded.current.autoOpen, isFalse);
      expect(reloaded.current.withShader(null).recordAudio, isTrue);
      expect(reloaded.current.withShader('example').quality.level, 53);
      expect(reloaded.current.finished, settings.finished);
      expect(reloaded.current.segments, settings.segments);
      final session = await RecordingStorage.create(reloaded.current);
      expect(
        await FileSystemEntity.identical(
          session.session.parent.path,
          settings.segments,
        ),
        isTrue,
      );
      session.parts.add(await session.next.writeAsString('video data'));
      final result = File(await session.publish());
      expect(
        await FileSystemEntity.identical(result.parent.path, settings.finished),
        isTrue,
      );
      expect(await result.readAsString(), 'video data');
      expect(await session.session.exists(), isFalse);
    },
  );
  test(
    'discard removes only the selected session, including partial files',
    () async {
      final root = await Directory.systemTemp.createTemp('rec-test-');
      addTearDown(() => root.delete(recursive: true));
      final settings = RecordingSettings(
        finished: root.path,
        segments: '${root.path}/segments',
      );
      final previous = await RecordingStorage.create(settings);
      final oldFile = await previous.next.writeAsString('recoverable');
      final current = await RecordingStorage.create(settings);
      current.parts.add(await current.next.writeAsString('finished segment'));
      await current.next.writeAsString('partial segment');
      await current.discard();
      expect(await current.session.exists(), isFalse);
      expect(await current.output.exists(), isFalse);
      expect(await oldFile.readAsString(), 'recoverable');
    },
  );
}
