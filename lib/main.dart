import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';

import 'app.dart';
import 'application/recording_controller.dart';
import 'domain/recording_config.dart';
import 'domain/screen_recorder.dart';
import 'infrastructure/recording/ffmpeg_command_builder.dart';
import 'infrastructure/recording/ffmpeg_recorder.dart';
import 'infrastructure/settings_store.dart';
import 'infrastructure/window_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = GetIt.instance;
  final base = File(Platform.resolvedExecutable).parent.path;
  services.registerSingleton(
    RecordingConfig(executable: '$base/tools/ffmpeg/ffmpeg.exe'),
  );
  services.registerSingleton(WindowService());
  final settings = SettingsStore(
    File('${Platform.environment['LOCALAPPDATA']}/Rec/settings.json'),
  );
  await settings.load();
  services.registerSingleton(settings);
  services.registerLazySingleton<ScreenRecorder>(
    () => FFmpegRecorder(FFmpegCommandBuilder(services<RecordingConfig>())),
  );
  final screen = await services<WindowService>().screen();
  final scale =
      WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
  services.registerSingleton(
    RecordingController(
      services<ScreenRecorder>(),
      services<WindowService>(),
      screen,
      scale,
      services<SettingsStore>(),
    ),
  );
  runApp(RecApp(services<RecordingController>()));
}
