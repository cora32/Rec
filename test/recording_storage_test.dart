import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rec/infrastructure/recording_storage.dart';

void main() {
  test(
    'discard removes only the selected session, including partial files',
    () async {
      final root = await Directory.systemTemp.createTemp('rec-test-');
      addTearDown(() => root.delete(recursive: true));
      final previous = await RecordingStorage.create(root.path);
      final oldFile = await previous.next.writeAsString('recoverable');
      final current = await RecordingStorage.create(root.path);
      current.parts.add(await current.next.writeAsString('finished segment'));
      await current.next.writeAsString('partial segment');
      await current.discard();
      expect(await current.session.exists(), isFalse);
      expect(await current.output.exists(), isFalse);
      expect(await oldFile.readAsString(), 'recoverable');
    },
  );
}
