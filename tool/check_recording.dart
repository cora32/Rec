// Windows integration check. Records generated color bars, never the desktop.
import 'dart:io';
import 'dart:typed_data';

import 'package:rec/domain/capture_region.dart';
import 'package:rec/domain/preview_frame.dart';
import 'package:rec/domain/recording_config.dart';
import 'package:rec/infrastructure/recording/ffmpeg_command_builder.dart';
import 'package:rec/infrastructure/recording/ffmpeg_recorder.dart';
import 'package:rec/infrastructure/recording/system_audio.dart';
import 'package:rec/infrastructure/shaders/desktop_preview.dart';
import 'package:rec/infrastructure/shaders/shader_process.dart';
import 'package:rec/presentation/shaders/examples.dart';

class _TestPattern extends FFmpegCommandBuilder {
  const _TestPattern(super.config);

  @override
  List<String> desktopPreview(Pixel size) =>
      _replaceDesktop(super.desktopPreview(size));

  @override
  List<String> record(
    CaptureRegion region,
    int port,
    String path, {
    Pixel? preview,
    String? audioPipe,
    VideoQuality quality = const VideoQuality(),
  }) {
    final args = _replaceDesktop(
      super.record(
        region,
        port,
        path,
        preview: preview,
        quality: quality,
        audioPipe: audioPipe,
      ),
    );
    if (audioPipe != null) {
      // Feed deterministic PCM at capture speed without accessing a device.
      args.insertAll(args.indexOf('-probesize'), [
        '-re',
        '-readrate_initial_burst',
        '0',
      ]);
    }
    return args;
  }

  List<String> _replaceDesktop(List<String> args) {
    final index = args.indexOf('-filter_complex') + 1;
    args[index] = args[index].replaceFirst(
      RegExp('^ddagrab=.*?hwdownload,'),
      'color=red:s=640x480:r=30,drawbox=x=320:y=0:w=320:h=480:color=blue:t=fill,realtime,',
    );
    return args;
  }
}

Future<void> main(List<String> args) async {
  final config = RecordingConfig(
    executable: File(args.first).absolute.path,
    shaderExecutable: args.length > 1 ? File(args[1]).absolute.path : null,
  );
  final root = await Directory.systemTemp.createTemp('rec-check-');
  try {
    await checkUnavailableAudio(config, root);
    await checkRecording(config, root);
    final pcm = File('${root.path}/tone.pcm');
    final tone = await Process.run(config.executable, [
      '-v',
      'error',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:sample_rate=48000',
      '-t',
      '15',
      '-ac',
      '2',
      '-f',
      's16le',
      pcm.path,
    ]);
    if (tone.exitCode != 0) throw StateError('${tone.stderr}');
    await checkRecording(config, root, audio: pcm);
    if (args.length > 1) {
      await checkRenderer(config);
      await checkEditorPreview(config);
      await checkRecording(config, root, shader: swap);
      await checkRecording(config, root, shader: swap, audio: pcm);
      await checkRecording(config, root, shader: swap, single: true);
      await checkFailedExport(config, root);
    }
  } finally {
    await root.delete(recursive: true);
  }
}

const swap = '''
void mainImage(out vec4 color, in vec2 pixel) {
  color = texture(iChannel0, pixel / iResolution.xy).bgra;
}
''';

Future<void> checkRenderer(RecordingConfig config) async {
  const size = Pixel(1, 2);
  try {
    final invalid = await ShaderProcess.start(
      config,
      size,
      'broken',
      preview: true,
    );
    invalid.close();
    throw StateError('Invalid shader compiled.');
  } on FormatException catch (error) {
    stdout.writeln('Rejected invalid GLSL: ${error.message}');
  }
  final renderer = await ShaderProcess.start(
    config,
    size,
    swap.replaceFirst(').bgra;', ''').bgra;
      color.g = pixel.y > 1.0 && iFrame == 30 && iTime == 1.0 ? 1.0 : 0.0;'''),
    preview: true,
  );
  try {
    final frame = await renderer.render(
      PreviewFrame(Uint8List.fromList([255, 0, 0, 255, 0, 0, 255, 255]), 30),
    );
    if (frame.join(',') != '0,255,255,255,255,0,0,255') {
      throw StateError('Incorrect preview coordinates or time: $frame');
    }
    stdout.writeln('Verified live preview orientation, frame index and time.');
  } finally {
    renderer.close();
  }
}

Future<void> checkEditorPreview(RecordingConfig config) async {
  const size = Pixel(640, 360);
  final desktop = DesktopPreview(_TestPattern(config), size, () async {});
  try {
    for (final example in shaderExamples.entries) {
      final renderer = await ShaderProcess.start(
        config,
        size,
        example.value,
        preview: true,
      );
      try {
        final frame = await desktop.frames.first.timeout(
          const Duration(seconds: 5),
        );
        final output = await renderer
            .render(frame)
            .timeout(const Duration(seconds: 5));
        if (output.length != size.x * size.y * 4 ||
            (example.key == 'Monochrome' &&
                (output[0] != output[1] || output[1] != output[2]))) {
          throw StateError('Incorrect editor preview for ${example.key}');
        }
      } finally {
        renderer.close();
      }
    }
    stdout.writeln(
      'Rendered all editor examples against the synthetic preview feed.',
    );
  } finally {
    desktop.close();
  }
}

Future<void> checkFailedExport(RecordingConfig config, Directory root) async {
  final recorder = FFmpegRecorder(_TestPattern(config));
  try {
    await recorder.start(
      const CaptureRegion(0, 0, 160, 120),
      RecordingSettings(
        finished: root.path,
        segments: root.path,
        shader: 'invalid',
      ),
    );
    try {
      await recorder.stop();
    } on StateError catch (e) {
      if (!e.toString().contains('Original clips kept')) rethrow;
      final clip = await root
          .list(recursive: true)
          .where((item) => item.path.endsWith('.webm'))
          .cast<File>()
          .single;
      if (!clip.path.endsWith('part-0.webm') || await clip.length() == 0) {
        throw StateError('Original clip was lost.');
      }
      stdout.writeln(
        'Verified recovery of the original segment after export failure.',
      );
      return;
    }
    throw StateError('Invalid shader export unexpectedly succeeded.');
  } finally {
    await recorder.dispose();
  }
}

Future<void> checkUnavailableAudio(
  RecordingConfig config,
  Directory root,
) async {
  final recorder = FFmpegRecorder(
    _TestPattern(config),
    startAudio: () async => throw StateError('No playback device'),
  );
  try {
    await recorder.start(
      const CaptureRegion(0, 0, 160, 120),
      RecordingSettings(
        recordAudio: true,
        finished: root.path,
        segments: root.path,
      ),
    );
    throw StateError('Started without a playback device.');
  } on StateError catch (e) {
    if (e.message != 'No playback device' || !await root.list().isEmpty) {
      rethrow;
    }
    stdout.writeln('Verified clean failure when system audio is unavailable.');
  } finally {
    await recorder.dispose();
  }
}

Future<void> checkRecording(
  RecordingConfig config,
  Directory root, {
  String? shader,
  bool single = false,
  File? audio,
}) async {
  int opened = 0, closed = 0;
  final recorder = FFmpegRecorder(
    _TestPattern(config),
    startAudio: () async {
      opened++;
      return SystemAudio(audio!.path, Future.value(null), () async {
        closed++;
      });
    },
  );
  final errors = <String>[];
  recorder.failures.listen(errors.add);
  var preview = '';
  recorder.preview.listen((frame) {
    final current = frame.rgba[0] > frame.rgba[2] ? 'R' : 'B';
    if (!preview.endsWith(current)) preview += current;
  });
  const red = CaptureRegion(0, 0, 160, 120);
  const blue = CaptureRegion(380, 190, 160, 120);
  Future<void> wait() => Future.delayed(const Duration(milliseconds: 700));
  try {
    await recorder.start(
      red,
      RecordingSettings(
        shader: shader,
        recordAudio: audio != null,
        finished: root.path,
        segments: root.path,
      ),
    );
    await wait();
    if (!single) {
      await recorder.move(blue);
      await wait();
      await recorder.pause();
      await wait();
      await recorder.resume(red);
      await wait();
    }
    final path = await recorder.stop();
    if (opened != closed || opened != (audio == null ? 0 : (single ? 1 : 2))) {
      throw StateError(
        'Audio lifecycle mismatch: $opened opened, $closed closed.',
      );
    }
    final result = await Process.run(config.executable, [
      '-v',
      'error',
      '-i',
      path,
      '-vf',
      'scale=1:1',
      '-pix_fmt',
      'rgb24',
      '-f',
      'rawvideo',
      '-',
    ], stdoutEncoding: null);
    final pixels = result.stdout as List<int>;
    if (audio != null) {
      final decoded = await Process.run(config.executable, [
        '-v',
        'error',
        '-i',
        path,
        '-map',
        '0:a:0',
        '-ac',
        '1',
        '-ar',
        '48000',
        '-f',
        's16le',
        '-',
      ], stdoutEncoding: null);
      final samples = decoded.stdout as Uint8List;
      final duration = samples.length / (48000 * 2);
      final videoDuration = pixels.length / (3 * config.fps);
      if (decoded.exitCode != 0 ||
          !samples.any((b) => b != 0) ||
          (duration - videoDuration).abs() > 0.12) {
        throw StateError(
          'Unexpected audio: ${duration}s for ${videoDuration}s of video. ${decoded.stderr}',
        );
      }
      stdout.writeln(
        'Verified Opus audio, ${duration}s for ${videoDuration}s of video.',
      );
    }
    String colors = '';
    for (int i = 0; i < pixels.length; i += 3) {
      final current = pixels[i] > pixels[i + 2] ? 'R' : 'B';
      if (!colors.endsWith(current)) colors += current;
    }
    final original = single ? 'R' : 'RBR';
    final expected = shader == null ? original : (single ? 'B' : 'BRB');
    if (preview != (shader == null ? '' : original)) {
      throw StateError('Unexpected preview frames: $preview');
    }
    if (errors.isNotEmpty || result.exitCode != 0 || colors != expected) {
      throw StateError('Unexpected colors $colors. $errors ${result.stderr}');
    }
    stdout.writeln(
      'Verified ${pixels.length ~/ 3} frames, $colors, joined WebM: $path',
    );
    await File(path).delete();
  } finally {
    await recorder.dispose();
  }
}
