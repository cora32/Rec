import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/capture_region.dart';
import '../../domain/recording_config.dart';
import '../recording/ffmpeg_command_builder.dart';
import '../recording_storage.dart';
import 'shader_process.dart';

/// Only the compressed parts and final WebM touch disk. Each pipe applies
/// backpressure, so a slow encoder cannot queue unbounded full-size frames.
Future<void> exportShader({
  required FFmpegCommandBuilder commands,
  required RecordingStorage storage,
  required CaptureRegion region,
  required String source,
  required RecordingSettings settings,
  required void Function(int) onProgress,
}) async {
  final manifest = await storage.manifest();
  final renderer = await ShaderProcess.start(
    commands.config,
    Pixel(region.width, region.height),
    source,
    preview: false,
  );
  final children = <Process>[renderer.process];
  final diagnostics = StringBuffer();
  Future<Process> ffmpeg(List<String> args) async {
    final child = await Process.start(
      commands.config.executable,
      args,
      workingDirectory: storage.root.path,
      environment: storage.environment,
    );
    children.add(child);
    child.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((
      line,
    ) {
      if (diagnostics.length < 2000) diagnostics.write(line);
    });
    unawaited(child.stdin.done.catchError((Object _) {}));
    return child;
  }

  try {
    final encoder = await ffmpeg(
      commands.encode(
        region,
        storage.staging.path,
        settings.quality,
        audioManifest: settings.recordAudio ? manifest.path : null,
      ),
    );
    final decoder = await ffmpeg(commands.decode(manifest.path));
    final bytesPerFrame = region.width * region.height * 4;
    int bytes = 0, frames = 0;
    // Bound stalls from GPU errors or a non-terminating user shader.
    final output = renderer.process.stdout
        .timeout(const Duration(seconds: 45))
        .map((chunk) {
          bytes += chunk.length;
          final count = bytes ~/ bytesPerFrame;
          if (count != frames) {
            frames = count;
            if (count == 1 || count % commands.config.fps == 0) {
              onProgress(count);
            }
          }
          return chunk;
        });
    await Future.wait<void>([
      decoder.stdout.pipe(renderer.process.stdin),
      output.pipe(encoder.stdin),
      encoder.stdout.drain<void>(),
      for (final child in children)
        child.exitCode.then((code) {
          if (code != 0) {
            throw StateError('Video pipeline exited with code $code.');
          }
        }),
    ], eagerError: true);
    if (frames == 0 || bytes % bytesPerFrame != 0) {
      throw StateError('No complete video stream was produced.');
    }
  } catch (e) {
    for (final process in children) {
      process.kill();
    }
    await Future.wait(children.map((child) => child.exitCode));
    throw StateError(
      diagnostics.isNotEmpty ? diagnostics.toString().trim() : '$e',
    );
  }
}
