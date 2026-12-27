// Windows integration check. Records generated color bars, never the desktop.
import 'dart:io';

import 'package:rec/domain/capture_region.dart';
import 'package:rec/domain/recording_config.dart';
import 'package:rec/infrastructure/recording/ffmpeg_command_builder.dart';
import 'package:rec/infrastructure/recording/ffmpeg_recorder.dart';

class _TestPattern extends FFmpegCommandBuilder {
  const _TestPattern(super.config);
  @override
  List<String> record(CaptureRegion region, int port, String path) {
    final args = super.record(region, port, path);
    final index = args.indexOf('-filter_complex') + 1;
    args[index] = args[index].replaceFirst(
      RegExp('^ddagrab=.*?hwdownload,'),
      'color=red:s=640x480:r=30,drawbox=x=320:y=0:w=320:h=480:color=blue:t=fill,realtime,',
    );
    return args;
  }
}

Future<void> main(List<String> args) async {
  final config = RecordingConfig(executable: File(args.single).absolute.path);
  final recorder = FFmpegRecorder(_TestPattern(config));
  final errors = <String>[];
  recorder.failures.listen(errors.add);
  const red = CaptureRegion(0, 0, 160, 120);
  const blue = CaptureRegion(380, 190, 160, 120);
  Future<void> wait() => Future.delayed(const Duration(milliseconds: 700));
  try {
    await recorder.start(red, const RecordingSettings());
    await wait();
    await recorder.move(blue);
    await wait();
    await recorder.pause();
    await wait();
    await recorder.resume(red);
    await wait();
    final path = await recorder.stop();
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
    String colors = '';
    for (int i = 0; i < pixels.length; i += 3) {
      final current = pixels[i] > pixels[i + 2] ? 'R' : 'B';
      if (!colors.endsWith(current)) colors += current;
    }
    if (errors.isNotEmpty || result.exitCode != 0 || colors != 'RBR') {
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
