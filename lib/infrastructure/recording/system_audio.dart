import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// One loopback source per segment. Only the PCM stream goes to FFmpeg,
/// leaving its stdin free for the recorder's graceful 'q' shutdown.
class SystemAudio {
  SystemAudio(this.pipe, this.failure, this.close);

  final String pipe;
  final Future<String?> failure;
  final Future<void> Function() close;

  static Future<SystemAudio> start() async {
    final helper = p.join(
      p.dirname(Platform.resolvedExecutable),
      'rec_audio.exe',
    );
    final child = await Process.start(helper, []);
    final errors = child.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final failure = child.exitCode.then((code) async {
      if (code == 0) return null;
      final detail = (await errors).trim();
      return 'Cannot capture system sound. Check the default playback device '
          'or turn off Record audio. $detail';
    });
    Future<void> close() async {
      // FFmpeg closing the pipe normally stops the helper. If startup
      // failed, it may still be blocked waiting for the first connection.
      await child.exitCode.timeout(
        const Duration(milliseconds: 300),
        onTimeout: () {
          child.kill();
          return child.exitCode;
        },
      );
    }

    try {
      final pipe = await child.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 5));
      return SystemAudio(pipe, failure, close);
    } on TimeoutException {
      await close();
      throw StateError('Timed out opening the Windows playback device.');
    } catch (_) {
      await close();
      throw StateError(await failure ?? 'Could not start system audio.');
    }
  }
}
