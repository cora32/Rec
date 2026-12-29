import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rec/domain/audio_capture_source.dart';
import 'package:rec/domain/capture_region.dart';
import 'package:rec/domain/preview_frame.dart';
import 'package:rec/domain/recording_config.dart';
import 'package:rec/infrastructure/capture/windows/ddagrab_video_source.dart';
import 'package:rec/infrastructure/recording/ffmpeg_command_builder.dart';
import 'package:rec/infrastructure/recording_storage.dart';
import 'package:rec/infrastructure/settings_store.dart';
import 'package:rec/infrastructure/shader_library_store.dart';
import 'package:rec/infrastructure/shaders/shader_process.dart';
import 'package:rec/infrastructure/window_service.dart';
import 'package:rec/presentation/shaders/examples.dart';

void main() {
  test('shader library survives reopening and replaces records without touching settings', () async {
    final root = await Directory.systemTemp.createTemp('rec-library-');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/Rec/shaders.json');
    final library = ShaderLibraryStore(file);
    expect(await library.load(), isEmpty);
    final records = {
      'Waves': shaderExamples['Scanlines']!,
      'グレー': '// Draft\n\tvec3 c;',
    };
    await library.save(records);
    expect(await ShaderLibraryStore(file).load(), records);
    await library.save({'Grey': records['グレー']!});
    expect(await ShaderLibraryStore(file).load(), {'Grey': records['グレー']!});
    expect(await File('${file.path}.tmp').exists(), isFalse);
    expect(await File('${file.parent.path}/settings.json').exists(), isFalse);
    await file.writeAsString('{"Grey":3}');
    await expectLater(library.load(), throwsFormatException);
  });

  test(
    'editor session round trips unsaved code separately from named shaders',
    () async {
      final root = await Directory.systemTemp.createTemp('rec-session-');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/Rec/shaders.json');
      final library = ShaderLibraryStore(file);
      expect(await library.loadSession(), isNull);
      await library.save({'Wave': 'original'});
      const draft = (selected: 'Wave', source: '// draft\n\tunfinished(');
      await library.saveSession(draft);
      expect(await ShaderLibraryStore(file).loadSession(), draft);
      await library.saveSession((selected: null, source: ''));
      expect(await ShaderLibraryStore(file).loadSession(), (
        selected: null,
        source: '',
      ));
      await File('${file.parent.path}/shader-session.json')
          .writeAsString('invalid');
      expect(await library.loadSession(), isNull);
      expect(await library.load(), {'Wave': 'original'});
    },
  );

  const screen = Pixel(1920, 1080);
  const region = CaptureRegion(120, 210, 960, 540);
  const commands = FFmpegCommandBuilder(
    RecordingConfig(executable: 'ffmpeg'),
    videoSource: DdagrabVideoSource(),
  );

  test('raw frame parser preserves split pixels and adjacent frames', () async {
    final frames = await rgbaFrames(
      Stream.fromIterable([
        [1, 2, 3],
        [4, 5, 6, 7, 8, 9, 10],
        [11, 12],
      ]),
      const Pixel(1, 1),
    ).toList();
    expect(frames, [
      [1, 2, 3, 4],
      [5, 6, 7, 8],
      [9, 10, 11, 12],
    ]);
    await expectLater(
      rgbaFrames(Stream.value([1, 2, 3]), const Pixel(1, 1)).toList(),
      throwsFormatException,
    );
  });

  test('VP8 quality spans both extremes for recording and shader export', () {
    const normal = VideoQuality();
    expect(normal.bitrate(1920, 1080, 30), 1920 * 1080 * 30 ~/ 14);
    var previous = 0;
    for (var level = 0; level <= 63; level++) {
      final quality = VideoQuality(level);
      final target = quality.bitrate(region.width, region.height, 30);
      expect(target, greaterThan(previous));
      previous = target;
      for (final args in [
        commands.record(region, 4567, 'part.webm', quality: quality),
        commands.encode(region, 'out.webm', quality),
      ]) {
        expect(args[args.indexOf('-crf') + 1], '${63 - level}');
        expect(args[args.indexOf('-b:v') + 1], '$target');
      }
    }
  });

  test('audio is opt-in and stays out of preview and shader pixels', () {
    expect(RecordingSettings().recordAudio, isFalse);
    final silent = commands.record(region, 4567, 'part.webm');
    expect(silent, contains('-an'));
    expect(silent, isNot(contains('libopus')));
    final args = commands.record(
      region,
      4567,
      'part.webm',
      audio: const AudioInput(['-i', 'audio-input']),
      preview: const Pixel(320, 180),
    );
    expect(
      args,
      containsAllInOrder([
        '-i',
        'audio-input',
        '-map',
        '[video]',
        '-map',
        '0:a:0',
        '-c:a',
        'libopus',
        '-b:a',
        '128000',
        'part.webm',
        '-map',
        '[preview]',
        '-an',
        'rawvideo',
      ]),
    );
    expect(commands.decode('clips'), contains('-an'));
    final export = commands.encode(
      region,
      'out.webm',
      const VideoQuality(),
      audioManifest: 'clips',
    );
    expect(
      export,
      containsAllInOrder([
        '-i',
        'pipe:0',
        '-i',
        'clips',
        '-map',
        '0:v:0',
        '-map',
        '1:a:0',
        '-c:a',
        'copy',
        'out.webm',
      ]),
    );
  });

  test('preview is bounded, preserves aspect ratio and never upscales', () {
    expect(previewSize(3840, 2160), const Pixel(640, 360));
    expect(previewSize(1080, 1920), const Pixel(203, 360));
    expect(previewSize(160, 120), const Pixel(160, 120));
  });

  test(
    'only a shader recording taps the movable crop for live RGBA frames',
    () {
      final plain = commands.record(region, 4567, 'out.webm');
      expect(plain, contains('-progress'));
      expect(plain, isNot(contains('rawvideo')));
      final args = commands.record(
        region,
        4567,
        'out.webm',
        preview: previewSize(960, 540),
      );
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(graph, contains('crop@region=960:540:120:210,split=2'));
      expect(graph, contains('[small]fps=15,scale=640:360'));
      expect(args, isNot(contains('-progress')));
      expect(args.last, 'pipe:1');
      expect(
        args,
        containsAllInOrder(['[video]', 'out.webm', '[preview]', 'rawvideo']),
      );
    },
  );

  Rectangle<int> rect(Int32List b, int i) =>
      Rectangle(b[0] + b[i], b[1] + b[i + 1], b[i + 2], b[i + 3]);

  test(
    'preview prefers the right and falls back without obscuring the region',
    () {
      expect(ToolbarLayout.place(region, screen, 1).hasPreview, isFalse);
      Rectangle<int> place(CaptureRegion r) {
        final b = ToolbarLayout.place(r, screen, 1, preview: true).bounds;
        return rect(b, 12);
      }

      expect(place(region).left, greaterThan(1080));
      expect(
        place(const CaptureRegion(940, 210, 960, 540)).right,
        lessThan(940),
      );
      expect(
        place(const CaptureRegion(0, 100, 1920, 540)).top,
        greaterThan(640),
      );
      expect(
        place(const CaptureRegion(0, 540, 1920, 540)).bottom,
        lessThan(540),
      );
      expect(
        ToolbarLayout.place(
          const CaptureRegion(0, 0, 1920, 1080),
          screen,
          1,
          preview: true,
        ).hasPreview,
        isFalse,
      );
    },
  );

  test(
    'moving a preview at fractional DPI never covers the toolbar or capture',
    () {
      final random = Random(31);
      for (var i = 0; i < 1000; i++) {
        final w = random.nextInt(screen.x - 15) + 16;
        final h = random.nextInt(screen.y - 15) + 16;
        final r = CaptureRegion(
          random.nextInt(screen.x - w + 1),
          random.nextInt(screen.y - h + 1),
          w,
          h,
        );
        final layout = ToolbarLayout.place(r, screen, 1.25, preview: true);
        final b = layout.bounds;
        expect(rect(b, 8), Rectangle(r.x, r.y, w, h));
        if (!layout.hasPreview) continue;
        final pane = rect(b, 12);
        expect(pane.intersects(rect(b, 4)), isFalse);
        expect(pane.intersects(rect(b, 8)), isFalse);
        expect(
          Rectangle(0, 0, screen.x, screen.y).containsRectangle(pane),
          isTrue,
        );
        expect(
          Rectangle(b[0], b[1], b[2], b[3]).containsRectangle(pane),
          isTrue,
        );
      }
    },
  );

  test(
    'shader settings round trip, disable, and preserve directory preferences',
    () async {
      final root = await Directory.systemTemp.createTemp('rec-shader-');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/settings.json');
      final store = SettingsStore(file);
      final settings = RecordingSettings(
        finished: root.path,
        segments: '${root.path}/segments',
        autoOpen: false,
      );
      await store.save(settings);
      final reloaded = SettingsStore(file);
      await reloaded.load();
      expect(reloaded.current.shader, isNull);
      final source = shaderExamples.values.first;
      await store.save(settings.withShader(source));
      await reloaded.load();
      expect(reloaded.current.shader, source);
      await reloaded.save(reloaded.current.withShader(null));
      await store.load();
      expect(store.current.shader, isNull);
      expect(store.current.autoOpen, isFalse);
      expect(store.current.finished, settings.finished);
      expect(store.current.segments, settings.segments);
    },
  );

  test('even one part publishes the processed file and only then removes originals', () async {
    final root = await Directory.systemTemp.createTemp('rec-shader-');
    addTearDown(() => root.delete(recursive: true));
    final storage = await RecordingStorage.create(
      RecordingSettings(finished: root.path, segments: root.path),
    );
    storage.parts.add(await storage.next.writeAsString('original'));
    await expectLater(
      storage.publish(processed: true),
      throwsA(isA<FileSystemException>()),
    );
    expect(await storage.parts.single.readAsString(), 'original');
    await storage.staging.writeAsString('effect');
    final video = File(await storage.publish(processed: true));
    expect(await video.readAsString(), 'effect');
    expect(await storage.session.exists(), isFalse);
  });
}
