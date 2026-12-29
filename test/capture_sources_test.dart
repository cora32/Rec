import 'package:flutter_test/flutter_test.dart';
import 'package:rec/domain/audio_capture_source.dart';
import 'package:rec/domain/capture_region.dart';
import 'package:rec/domain/preview_frame.dart';
import 'package:rec/domain/recording_config.dart';
import 'package:rec/domain/video_capture_source.dart';
import 'package:rec/infrastructure/capture/windows/ddagrab_video_source.dart';
import 'package:rec/infrastructure/recording/ffmpeg_command_builder.dart';

class _VideoDevice implements VideoCaptureSource {
  @override
  VideoInput input(int fps) =>
      VideoInput.device(['-framerate', '$fps', '-i', 'test display']);
}

class _PlaybackDevice implements AudioCaptureSource {
  @override
  Future<AudioInput> open() async =>
      const AudioInput(['-f', 'test-format', '-i', 'test monitor']);
}

void main() {
  const config = RecordingConfig(executable: 'ffmpeg', fps: 60);
  const region = CaptureRegion(8, 14, 640, 480);
  const preview = Pixel(320, 240);

  String graph(List<String> args) => args[args.indexOf('-filter_complex') + 1];

  test('a video device uses preview FPS in the editor and recording FPS for capture', () {
    final commands = FFmpegCommandBuilder(config, videoSource: _VideoDevice());
    final editor = commands.desktopPreview(preview);
    expect(
      editor,
      containsAllInOrder(['-framerate', '$previewFps', '-i', 'test display']),
    );
    expect(graph(editor), startsWith('[0:v:0]format=bgra,scale=320:240'));
    expect(editor, contains('-an'));

    final recording = commands.record(region, 1234, 'clip.webm');
    expect(
      recording,
      containsAllInOrder(['-framerate', '60', '-i', 'test display']),
    );
    expect(graph(recording), startsWith('[0:v:0]format=bgra,zmq='));
    expect(graph(recording), contains('crop@region=640:480:8:14'));
    expect(recording, contains('-an'));
  });

  test(
    'audio follows a video device and stays out of the live preview',
    () async {
      final commands = FFmpegCommandBuilder(
        config,
        videoSource: _VideoDevice(),
      );
      final audio = await _PlaybackDevice().open();
      final recording = commands.record(
        region,
        1234,
        'clip.webm',
        audio: audio,
        preview: preview,
      );
      expect(
        recording,
        containsAllInOrder([
          'test display',
          '-f',
          'test-format',
          '-i',
          'test monitor',
          '-map',
          '[video]',
          '-map',
          '1:a:0',
          'libopus',
          '-shortest',
          'clip.webm',
          '-map',
          '[preview]',
          '-an',
        ]),
      );
      expect(recording, isNot(contains('s16le')));
      expect(recording, isNot(contains('-probesize')));
    },
  );

  test('Windows desktop duplication leaves input zero available for audio', () async {
    const commands = FFmpegCommandBuilder(
      config,
      videoSource: DdagrabVideoSource(),
    );
    final editor = commands.desktopPreview(preview);
    expect(
      graph(editor),
      startsWith(
        'ddagrab=output_idx=0:framerate=$previewFps:draw_mouse=1,hwdownload,format=bgra,scale=',
      ),
    );
    expect(editor, isNot(contains('-i')));
    final args = commands.record(
      region,
      1234,
      'clip.webm',
      audio: await _PlaybackDevice().open(),
    );
    expect(
      graph(args),
      startsWith(
        'ddagrab=output_idx=0:framerate=60:draw_mouse=1,hwdownload,format=bgra,zmq=',
      ),
    );
    expect(args, containsAllInOrder(['-map', '[video]', '-map', '0:a:0']));
  });
}
