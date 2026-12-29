import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';

import 'app.dart';
import 'application/recording_controller.dart';
import 'domain/audio_capture_source.dart';
import 'domain/preview_frame.dart';
import 'domain/recording_config.dart';
import 'domain/screen_recorder.dart';
import 'domain/video_capture_source.dart';
import 'infrastructure/capture/windows/ddagrab_video_source.dart';
import 'infrastructure/capture/windows/wasapi_audio_source.dart';
import 'infrastructure/recording/ffmpeg_command_builder.dart';
import 'infrastructure/recording/ffmpeg_recorder.dart';
import 'infrastructure/settings_store.dart';
import 'infrastructure/shader_library_store.dart';
import 'infrastructure/shaders/desktop_preview.dart';
import 'infrastructure/window_service.dart';
import 'presentation/shaders/shader_editor.dart';
import 'presentation/shaders/shader_view.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = GetIt.instance;
  final base = File(Platform.resolvedExecutable).parent.path;
  services.registerSingleton(
    RecordingConfig(executable: '$base/tools/ffmpeg/ffmpeg.exe'),
  );
  services.registerSingleton<VideoCaptureSource>(const DdagrabVideoSource());
  services.registerSingleton<AudioCaptureSource>(const WasapiAudioSource());
  services.registerSingleton(WindowService());
  final settings = SettingsStore(
    File('${Platform.environment['LOCALAPPDATA']}/Rec/settings.json'),
  );
  await settings.load();
  services.registerSingleton(settings);
  final window = services<WindowService>();
  final screen = await window.screen();
  final config = services<RecordingConfig>();
  final commands = FFmpegCommandBuilder(
    config,
    videoSource: services<VideoCaptureSource>(),
  );
  if (arguments.length == 1 && arguments.single == '--shader-editor') {
    final size = previewSize(screen.x, screen.y);
    final desktop = DesktopPreview(commands, size, window.excludeFromCapture);
    final library = ShaderLibraryStore(
      File('${settings.file.parent.path}/shaders.json'),
    );
    runApp(
      ShaderEditor(
        window: window,
        store: settings,
        library: library,
        initialSession: await library.loadSession(),
        closePreview: desktop.close,
        buildPreview: (source, shaderEnabled, onCompiled) => ShaderView(
          shaderEnabled: shaderEnabled,
          config: config,
          size: size,
          source: source,
          frames: desktop.frames,
          onCompiled: onCompiled,
        ),
      ),
    );
    return;
  }
  services.registerLazySingleton<ScreenRecorder>(
    () => FFmpegRecorder(commands, audioSource: services<AudioCaptureSource>()),
  );
  final scale =
      WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
  services.registerSingleton(
    RecordingController(
      services<ScreenRecorder>(),
      window,
      screen,
      scale,
      services<SettingsStore>(),
    ),
  );
  runApp(RecApp(services<RecordingController>()));
}
