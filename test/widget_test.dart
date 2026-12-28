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
import 'package:rec/domain/preview_frame.dart';
import 'package:rec/domain/screen_recorder.dart';
import 'package:rec/infrastructure/settings_store.dart';
import 'package:rec/infrastructure/shader_library_store.dart';
import 'package:rec/infrastructure/window_service.dart';
import 'package:rec/presentation/shaders/shader_editor.dart';
import 'package:rec/presentation/shaders/shader_view.dart';

class FakeWindow implements WindowService {
  @override
  late final buildLabel = Future<String?>.value('v1.0.0+1  /  abcdef12');

  bool edited = false;
  @override
  Future<void> editShader() async {
    edited = true;
  }

  @override
  Future<void> excludeFromCapture() async {}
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

class _Library extends ShaderLibraryStore {
  _Library() : super(File('unused'));
  Map<String, String> records = {};

  @override
  Future<Map<String, String>> load() async => records;

  @override
  Future<void> save(Map<String, String> shaders) async {
    records = shaders;
  }
}

class _EditorStore extends SettingsStore {
  _EditorStore() : super(File('unused'));
  RecordingSettings? saved;

  @override
  RecordingSettings get current => saved ?? super.current;

  @override
  Future<void> save(RecordingSettings settings) async {
    saved = settings;
  }
}

class FakeRecorder implements ScreenRecorder {
  @override
  RecordingConfig get config => const RecordingConfig(executable: 'fake');
  @override
  Stream<PreviewFrame> get preview => const Stream.empty();
  @override
  Stream<int> get renderedFrames => const Stream.empty();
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

  testWidgets(
    'Shaders opens its window left of Configuration without starting capture',
    (tester) async {
      await tester.pumpWidget(RecApp(controller));
      final shaders = find.text('Shaders');
      final config = find.byTooltip('Configuration');
      expect(
        tester.getCenter(shaders).dx,
        lessThan(tester.getCenter(config).dx),
      );
      await tester.tap(shaders);
      await tester.pump();
      expect(window.edited, isTrue);
      expect(recorder.calls, isEmpty);
    },
  );

  testWidgets('Tab edits code without moving focus and updates the preview', (
    tester,
  ) async {
    late String compiled;
    await tester.pumpWidget(
      ShaderEditor(
        library: _Library(),
        store: _EditorStore(),
        window: window,
        closePreview: () {},
        buildPreview: (source, shaderEnabled, onCompiled) {
          compiled = source;
          return const SizedBox();
        },
      ),
    );
    final code = find.byType(EditableText).first;
    await tester.enterText(code, 'ab');
    final field = tester.widget<EditableText>(code);
    field.controller.selection = const TextSelection.collapsed(offset: 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump(const Duration(milliseconds: 401));
    expect(field.focusNode.hasFocus, isTrue);
    expect(field.controller.text, 'a\tb');
    expect(field.controller.selection.extentOffset, 2);
    expect(compiled, 'a\tb');

    await tester.enterText(code, 'a\nb\nc');
    field.controller.selection = const TextSelection(
      baseOffset: 4,
      extentOffset: 0,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(field.controller.text, '\ta\n\tb\nc');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(field.controller.text, 'a\nb\nc');
    expect(
      field.controller.selection,
      const TextSelection(baseOffset: 4, extentOffset: 0),
    );
    expect(field.focusNode.hasFocus, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'named shader drafts can be created, edited, renamed, loaded and removed',
    (tester) async {
      final library = _Library();
      final settings = _EditorStore();
      late String preview;
      await tester.pumpWidget(
        ShaderEditor(
          library: library,
          store: settings,
          window: window,
          closePreview: () {},
          buildPreview: (source, shaderEnabled, onCompiled) {
            preview = source;
            return const SizedBox();
          },
        ),
      );
      await tester.pumpAndSettle();
      final code = find.byType(EditableText).first;
      final controller = tester.widget<EditableText>(code).controller;
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> create(String name) async {
        await tap(find.text('Save new'));
        await tester.enterText(find.byType(TextFormField), name);
        await tap(find.text('Create'));
      }

      expect(
        tester.getCenter(find.text('Saved shaders')).dx,
        greaterThan(tester.getRect(code).right),
      );
      await tester.enterText(code, 'gray');
      await create('  Grey  ');
      expect(library.records, {'Grey': 'gray'});
      await tester.enterText(code, 'waves');
      await create('Waves');
      expect(library.records, {'Waves': 'waves', 'Grey': 'gray'});
      expect(
        tester.getCenter(find.text('Save new')).dy,
        greaterThan(tester.getCenter(find.text('Waves')).dy),
      );

      await tap(find.text('Grey'));
      await tester.pump(const Duration(milliseconds: 450));
      expect(controller.text, 'gray');
      expect(preview, 'gray');
      await tester.enterText(code, 'draft');
      await tester.pump();
      expect(find.byTooltip('Unsaved edits'), findsOneWidget);
      await tap(find.byTooltip('Rename Grey'));
      await tester.enterText(find.byType(TextFormField), 'waves');
      await tap(find.text('Rename'));
      expect(
        find.text('A shader with this name already exists'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField), 'Mono');
      await tap(find.text('Rename'));
      expect(library.records, {'Waves': 'waves', 'Mono': 'gray'});
      expect(controller.text, 'draft');
      await tap(find.text('Save'));
      expect(library.records, {'Waves': 'waves', 'Mono': 'draft'});
      expect(find.byTooltip('Unsaved edits'), findsNothing);

      await tester.enterText(code, 'more edits');
      await tester.pump();
      await tap(find.text('Waves'));
      expect(find.text('Discard edits?'), findsOneWidget);
      await tap(find.text('Discard'));
      expect(controller.text, 'waves');
      await tap(find.byTooltip('Remove Waves'));
      expect(library.records, contains('Waves'));
      await tap(find.text('Remove'));
      expect(library.records, {'Mono': 'draft'});
      expect(controller.text, 'waves');
      await tap(find.text('Mono'));
      expect(controller.text, 'draft');
      await tap(find.text('Cancel'));
      expect(settings.saved, isNull);
      expect(library.records, {'Mono': 'draft'});
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Enable preview switches only the editor feed and leaves Apply active',
    (tester) async {
      final settings = _EditorStore();
      late bool enabled;
      late String previewSource;
      late void Function(String, String?) compiled;
      await tester.pumpWidget(
        ShaderEditor(
          library: _Library(),
          store: settings,
          window: window,
          closePreview: () {},
          buildPreview: (source, shaderEnabled, onCompiled) {
            enabled = shaderEnabled;
            previewSource = source;
            compiled = onCompiled;
            return const SizedBox(key: ValueKey('feed'));
          },
        ),
      );
      await tester.pumpAndSettle();
      final toggle = find.text('Enable preview');
      expect(
        tester.getRect(toggle).top,
        greaterThan(tester.getRect(find.byKey(const ValueKey('feed'))).bottom),
      );
      expect(enabled, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(enabled, isFalse);
      await tester.enterText(find.byType(EditableText).first, 'new effect');
      await tester.pump(const Duration(milliseconds: 401));
      expect(previewSource, 'new effect');
      compiled(previewSource, null);
      await tester.pump();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(enabled, isTrue);
      expect(previewSource, 'new effect');
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(enabled, isFalse);
      expect(settings.saved, isNull);
      await tester.tap(find.text('Apply'));
      await tester.pump();
      expect(settings.saved?.shader, 'new effect');
    },
  );

  testWidgets(
    'original preview displays unmodified pixels even when GLSL fails',
    (tester) async {
      final frames = StreamController<PreviewFrame>.broadcast(sync: true);
      addTearDown(frames.close);
      String? compileError;
      Widget view(bool enabled) => Directionality(
        textDirection: TextDirection.ltr,
        child: ShaderView(
          config: recorder.config,
          size: const Pixel(2, 1),
          frames: frames.stream,
          source: '',
          shaderEnabled: enabled,
          onCompiled: (_, error) => compileError = error,
        ),
      );
      await tester.pumpWidget(view(true));
      await tester.pump();
      expect(compileError, isNotNull);
      expect(find.text(compileError!), findsOneWidget);

      await tester.pumpWidget(view(false));
      final pixels = Uint8List.fromList([255, 0, 0, 255, 0, 0, 255, 255]);
      frames.add(PreviewFrame(pixels, 0));
      // Image decoding runs on a real engine thread outside the test clock.
      for (var i = 0; i < 50 && find.byType(RawImage).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
      final bytes = await tester.runAsync(() => image.toByteData());
      expect(bytes!.buffer.asUint8List(), pixels);

      await tester.pumpWidget(view(true));
      expect(find.text(compileError!), findsOneWidget);
      expect(find.byType(RawImage), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('shader editor applies only the latest successful compile', (
    tester,
  ) async {
    final store = _EditorStore();
    late void Function(String, String?) result;
    late String compiled;
    var closed = false;
    await tester.pumpWidget(
      ShaderEditor(
        library: _Library(),
        store: store,
        window: window,
        closePreview: () => closed = true,
        buildPreview: (source, shaderEnabled, onCompiled) {
          result = onCompiled;
          compiled = source;
          return const ColoredBox(
            key: ValueKey('preview'),
            color: Color(0xff111111),
          );
        },
      ),
    );
    final preview = find.byKey(const ValueKey('preview'));
    final code = find.byType(EditableText).first;
    final apply = find.text('Apply');
    expect(tester.getCenter(preview).dx, lessThan(tester.getCenter(code).dx));
    expect(
      tester.getCenter(apply).dy,
      greaterThan(tester.getBottomRight(code).dy),
    );
    final original = compiled;
    result(original, null);
    await tester.pump();
    await tester.enterText(code, 'bad shader');
    await tester.pump();
    await tester.tap(apply);
    expect(store.saved, isNull);
    await tester.pump(const Duration(milliseconds: 401));
    expect(compiled, 'bad shader');
    result(compiled, 'Missing mainImage');
    result(original, null);
    await tester.pump();
    expect(find.text('Missing mainImage'), findsOneWidget);
    await tester.tap(apply);
    expect(store.saved, isNull);
    await tester.enterText(code, 'updated shader');
    await tester.pump(const Duration(milliseconds: 401));
    expect(compiled, 'updated shader');
    result(compiled, null);
    await tester.pump();
    await tester.tap(apply);
    await tester.pump();
    expect(store.saved?.shader, 'updated shader');
    expect(closed, isTrue);
    expect(window.exited, isTrue);
  });

  testWidgets('cancelling the shader editor keeps the applied shader', (
    tester,
  ) async {
    final store = _EditorStore();
    store.saved = RecordingSettings(shader: 'keep');
    await tester.pumpWidget(
      ShaderEditor(
        library: _Library(),
        store: store,
        window: window,
        closePreview: () {},
        buildPreview: (source, shaderEnabled, onCompiled) => const SizedBox(),
      ),
    );
    expect(find.text('Disable shader'), findsOneWidget);
    await tester.enterText(find.byType(EditableText).first, 'discard');
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(store.saved?.shader, 'keep');
    expect(window.exited, isTrue);
    await tester.pumpWidget(const SizedBox());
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
