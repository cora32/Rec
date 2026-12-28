import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons, TextFormField;
import 'package:rec/app.dart';
import 'package:rec/application/recording_controller.dart';
import 'package:rec/application/recording_state.dart';
import 'package:rec/domain/capture_region.dart';
import 'package:rec/domain/recording_config.dart';
import 'package:rec/domain/screen_recorder.dart';
import 'package:rec/infrastructure/settings_store.dart';
import 'package:rec/infrastructure/window_service.dart';

class FakeWindow implements WindowService {
  @override
  late final buildLabel = Future<String?>.value('v1.0.0+1  /  abcdef12');

  bool exited = false;
  final opened = <({String folder, bool inBackground})>[];
  bool failOpen = false;

  @override
  Future<void> openFolder(String folder, {required bool inBackground}) async {
    if (failOpen) throw StateError('No handler');
    opened.add((folder: folder, inBackground: inBackground));
  }

  final points = <Pixel>[];
  @override
  Future<Pixel> screen() async => const Pixel(800, 600);
  @override
  Future<CursorSample?> cursor() async => points.isEmpty
      ? null
      : (position: points.removeAt(0), down: points.isNotEmpty);
  @override
  Future<void> select() async {}
  @override
  Future<void> show(ToolbarLayout layout) async {}
  @override
  Future<void> quit() async {
    exited = true;
  }

  @override
  void onClose(Future<void> Function() callback) {}
}

class FakeRecorder implements ScreenRecorder {
  final calls = <String>[];
  bool failSave = false;
  Completer<void>? starting;
  Completer<void>? resuming;
  @override
  Stream<String> get failures => const Stream.empty();
  @override
  Future<void> start(CaptureRegion region, RecordingSettings settings) async {
    calls.add('start');
    await starting?.future;
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
  }

  @override
  Future<void> resume(CaptureRegion region) async {
    calls.add('resume');
    await resuming?.future;
  }

  @override
  Future<void> move(CaptureRegion region) async {
    calls.add('move');
  }

  @override
  Future<void> cancel() async {
    calls.add('cancel');
  }

  @override
  Future<String> stop() async {
    calls.add('stop');
    if (failSave) throw StateError('No free space');
    return 'Videos/saved.webm';
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
  }
}

void main() {
  const screen = Pixel(800, 600);
  const region = CaptureRegion(100, 100, 320, 240);
  late FakeRecorder recorder;
  late FakeWindow window;
  late RecordingController controller;
  setUp(() {
    recorder = FakeRecorder();
    window = FakeWindow();
    controller = RecordingController(
      recorder,
      window,
      screen,
      1,
      SettingsStore(File('unused')),
    );
  });

  test('only successful saves open the output folder', () async {
    await controller.start(region);
    await controller.cancel();
    expect(window.opened, isEmpty);
    recorder.failSave = true;
    await controller.start(region);
    await controller.stop();
    expect(window.opened, isEmpty);
    expect(controller.state.error, isTrue);
    recorder.failSave = false;
    await controller.start(region);
    await controller.stop();
    expect(window.opened, [(folder: 'Videos', inBackground: true)]);
    expect(controller.state.phase, Phase.selecting);
    await controller.start(region);
    await controller.quit();
    expect(window.opened, [
      (folder: 'Videos', inBackground: true),
      (folder: 'Videos', inBackground: false),
    ]);
  });

  test('disabling auto-open skips the file manager', () async {
    final root = await Directory.systemTemp.createTemp('rec-test-');
    addTearDown(() => root.delete(recursive: true));
    final store = SettingsStore(File('${root.path}/settings.json'));
    await store.save(
      RecordingSettings(
        finished: root.path,
        segments: root.path,
        autoOpen: false,
      ),
    );
    final configured = RecordingController(recorder, window, screen, 1, store);
    await configured.start(region);
    await configured.stop();
    expect(window.opened, isEmpty);
    expect(configured.state.message, contains('saved.webm'));
  });

  test('a file manager failure preserves the saved video status', () async {
    window.failOpen = true;
    await controller.start(region);
    await controller.stop();
    expect(controller.state.message, contains('Saved to Videos/saved.webm'));
    expect(controller.state.message, contains('Could not open'));
    expect(controller.state.error, isFalse);
  });

  test('reverse selection, even dimensions, and bounds', () {
    final r = CaptureRegion.select(
      const Pixel(121, 91),
      const Pixel(-3, 10),
      screen,
    )!;
    expect([r.x, r.y, r.width, r.height], [0, 10, 120, 80]);
    expect(
      CaptureRegion.select(const Pixel(0, 1), const Pixel(15, 50), screen),
      isNull,
    );
    final moved = r.moveTo(900, 700, screen);
    expect([moved.x, moved.y], [680, 520]);
  });

  test('toolbar stays on screen even at high DPI near a corner', () {
    final layout = ToolbarLayout.place(
      const CaptureRegion(760, 1, 40, 30),
      screen,
      1.5,
    );
    final b = layout.bounds;
    expect([b[0] + layout.left + b[6], b[1] + layout.top], [800, 0]);
    expect([b[0] + b[8], b[1] + b[9]], [760, 1]);
  });

  test(
    'close during startup waits for initialization and saves once',
    () async {
      recorder.starting = Completer<void>();
      final started = controller.start(region);
      await controller.quit();
      await controller.quit();
      expect(window.exited, isFalse);
      recorder.starting!.complete();
      await started;
      expect(recorder.calls, ['start', 'stop', 'dispose']);
      expect(window.exited, isTrue);
    },
  );

  test('live drag moves the crop without splitting the recording', () async {
    await controller.start(region);
    window.points.addAll([const Pixel(120, 90), const Pixel(170, 190)]);
    await controller.drag();
    expect(recorder.calls, ['start', 'move']);
    expect(controller.state.region!.x, 150);
    await controller.togglePause();
    window.points.addAll([const Pixel(120, 90), const Pixel(170, 190)]);
    await controller.drag();
    expect(controller.state.region!.x, 200);
    await controller.togglePause();
    await controller.stop();
    expect(recorder.calls, ['start', 'move', 'pause', 'resume', 'stop']);
    expect(controller.state.phase, Phase.selecting);
  });

  test('a failed start restores selection and permits a retry', () async {
    recorder.starting = Completer<void>();
    final start = controller.start(region);
    await Future<void>.delayed(Duration.zero);
    recorder.starting!.completeError(StateError('drive unavailable'));
    await start;
    expect(controller.state.phase, Phase.selecting);
    expect(controller.state.message, contains('drive unavailable'));
    recorder.starting = null;
    await controller.start(region);
    await controller.togglePause();
    await controller.quit();
    expect(recorder.calls, ['start', 'start', 'pause', 'stop', 'dispose']);
  });

  testWidgets('toolbar distinguishes initial start from resume', (
    tester,
  ) async {
    await tester.pumpWidget(RecApp(controller));
    recorder.starting = Completer<void>();
    final started = controller.start(region);
    await tester.pumpAndSettle();
    expect(find.text('Starting…'), findsOneWidget);
    recorder.starting!.complete();
    await started;
    await controller.togglePause();
    await tester.pumpAndSettle();

    recorder.resuming = Completer<void>();
    await tester.tap(find.byTooltip('Resume'));
    await tester.pumpAndSettle();
    expect(find.text('Resuming…'), findsOneWidget);
    expect(find.text('Starting…'), findsNothing);
    recorder.resuming!.complete();
    await tester.pumpAndSettle();
    expect(controller.state.phase, Phase.recording);
    expect(find.text('Resuming…'), findsNothing);
    await controller.stop();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'Space toggles once per press and Esc discards active or paused video',
    (tester) async {
      await tester.pumpWidget(RecApp(controller));
      await controller.start(region);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      expect(controller.state.phase, Phase.paused);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(controller.state.phase, Phase.recording);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.state.phase, Phase.selecting);
      await controller.start(region);
      await controller.togglePause();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(recorder.calls, [
        'start',
        'pause',
        'resume',
        'cancel',
        'start',
        'pause',
        'cancel',
      ]);
      expect(window.exited, isFalse);
    },
  );

  testWidgets(
    'configuration provides separate editors, validates, and closes with Esc',
    (tester) async {
      await tester.pumpWidget(RecApp(controller));
      await tester.tap(find.byTooltip('Configuration'));
      await tester.pumpAndSettle();
      expect(find.text('Browse'), findsNothing);
      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(2));
      const names = ['finished recordings', 'temporary segments'];
      for (var i = 0; i < names.length; i++) {
        final field = fields.at(i);
        final button = find.descendant(
          of: field,
          matching: find.byTooltip('Browse for ${names[i]}'),
        );
        final icon = find.descendant(
          of: button,
          matching: find.byIcon(Icons.folder_open_outlined),
        );
        final bounds = tester.getRect(field);
        final center = tester.getCenter(icon);
        expect(center.dy, closeTo(bounds.center.dy, 1));
        expect(bounds.right - center.dx, inInclusiveRange(12, 32));
      }
      expect(find.text('v1.0.0+1  /  abcdef12'), findsOneWidget);
      expect(find.text('Open folder after saving'), findsOneWidget);
      await tester.tap(find.text('Open folder after saving'));
      await tester.pumpAndSettle();
      expect(find.text('Finished recordings'), findsOneWidget);
      expect(find.text('Temporary segments'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).first, 'relative');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter an absolute folder path'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.folder_open_outlined), findsNothing);
      expect(window.exited, isFalse);
      expect(recorder.calls, isEmpty);
    },
  );

  testWidgets('left drag, release, pause, resume, stop and select again', (
    tester,
  ) async {
    await tester.pumpWidget(RecApp(controller));
    expect(find.text('Select region'), findsOneWidget);
    final gesture = await tester.startGesture(const Offset(100, 100));
    await gesture.moveTo(const Offset(500, 400));
    await tester.pump();
    expect(find.text('400 × 300'), findsOneWidget);
    expect(recorder.calls, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    for (final title in ['Pause', 'Resume', 'Stop and save']) {
      await tester.tap(find.byTooltip(title));
      await tester.pumpAndSettle();
    }
    expect(recorder.calls, ['start', 'pause', 'resume', 'stop']);
    expect(find.text('Saved to Videos/saved.webm'), findsOneWidget);
  });

  testWidgets('exit button sits right of configuration and closes the app', (
    tester,
  ) async {
    await tester.pumpWidget(RecApp(controller));
    final config = find.byTooltip('Configuration');
    final exit = find.byTooltip('Exit');
    expect(exit, findsOneWidget);
    expect(tester.getCenter(exit).dx, greaterThan(tester.getCenter(config).dx));
    await tester.tap(exit);
    await tester.pumpAndSettle();
    // RecordingController._exit awaits _failures.cancel() on a real stream.
    for (var i = 0; i < 10 && !window.exited; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    expect(recorder.calls, ['dispose']);
    expect(window.exited, isTrue);
  });
}
