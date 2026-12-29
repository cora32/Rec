import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'domain/preview_frame.dart';
import 'presentation/shaders/shader_view.dart';
import 'presentation/selection/selection_painter.dart';
import 'application/recording_controller.dart';
import 'application/recording_state.dart';
import 'presentation/recording/recording_toolbar.dart';
import 'presentation/selection/selection_overlay.dart';

class RecApp extends StatelessWidget {
  const RecApp(this.controller, {super.key});
  final RecordingController controller;

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: controller,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      color: Colors.transparent,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: Colors.transparent,
        tooltipTheme: const TooltipThemeData(
          waitDuration: Duration(milliseconds: 500),
        ),
      ),
      home: Focus(
        autofocus: true,
        onKeyEvent: (_, event) {
          final key = event.logicalKey;
          final keyboard = HardwareKeyboard.instance;
          if (keyboard.isAltPressed ||
              keyboard.isControlPressed ||
              keyboard.isMetaPressed ||
              keyboard.isShiftPressed) {
            return KeyEventResult.ignored;
          }
          if (key == LogicalKeyboardKey.escape) {
            if (event is KeyDownEvent) {
              if (controller.state.phase == Phase.selecting) {
                controller.quit();
              } else {
                controller.cancel();
              }
            }
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.space &&
              controller.state.region != null) {
            if (event is KeyDownEvent) controller.togglePause();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: BlocBuilder<RecordingController, RecordingState>(
          builder: (context, state) {
            final region = state.region;
            if (region == null) return RegionOverlay(state);
            final layout = controller.layout(region);
            final b = layout.bounds;
            return ColoredBox(
              color: state.phase == Phase.paused
                  ? const Color(0xFFFFBF60)
                  : const Color(0xFF39E4BF),
              child: Stack(
                children: [
                  Positioned(
                    left: layout.left / controller.scale,
                    top: layout.top / controller.scale,
                    width: layout.bounds[6] / controller.scale,
                    height: layout.bounds[7] / controller.scale,
                    child: RecordingToolbar(state),
                  ),
                  if (layout.hasPreview)
                    Positioned(
                      left: b[12] / controller.scale,
                      top: b[13] / controller.scale,
                      width: b[14] / controller.scale,
                      height: b[15] / controller.scale,
                      child: Material(
                        color: panel,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(
                              height: 32,
                              child: Row(
                                children: [
                                  SizedBox(width: 10),
                                  Icon(
                                    Icons.auto_awesome_outlined,
                                    size: 15,
                                    color: accent,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Shader preview',
                                    style: TextStyle(fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: ShaderView(
                                config: controller.recorder.config,
                                size: previewSize(region.width, region.height),
                                source: controller.settings.current.shader!,
                                frames: controller.recorder.preview,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}
