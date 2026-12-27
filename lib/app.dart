import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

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
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}
