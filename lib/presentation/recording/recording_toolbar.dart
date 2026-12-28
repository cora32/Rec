import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../application/recording_controller.dart';
import '../../application/recording_state.dart';
import '../selection/selection_painter.dart';

class RecordingToolbar extends StatefulWidget {
  const RecordingToolbar(this.state, {super.key});
  final RecordingState state;
  @override
  State<RecordingToolbar> createState() => _RecordingToolbarState();
}

class _RecordingToolbarState extends State<RecordingToolbar> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (widget.state.phase == Phase.recording) setState(() {});
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<RecordingController>();
    final state = widget.state;
    final paused = state.phase == Phase.paused;
    final time = controller.clock.elapsed;
    String two(int n) => n.toString().padLeft(2, '0');
    final label = switch (state.phase) {
      Phase.starting => 'Starting…',
      Phase.resuming => 'Resuming…',
      Phase.pausing => 'Pausing…',
      Phase.cancelling => 'Cancelling…',
      Phase.saving => 'Saving…',
      _ =>
        '${two(time.inHours)}:${two(time.inMinutes % 60)}:${two(time.inSeconds % 60)}',
    };
    Widget button(
      String title,
      IconData icon,
      VoidCallback? onTap, {
      Color? color,
    }) => SizedBox(
      width: 44,
      child: IconButton(
        onPressed: onTap,
        icon: Icon(icon, size: 21),
        color: color,
        tooltip: title,
        style: IconButton.styleFrom(shape: const RoundedRectangleBorder()),
      ),
    );
    return Material(
      color: panel,
      child: Row(
        children: [
          Expanded(
            child: MouseRegion(
              cursor: state.interactive
                  ? SystemMouseCursors.move
                  : SystemMouseCursors.basic,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) {
                  if (event.buttons == kPrimaryMouseButton) controller.drag();
                },
                child: Row(
                  children: [
                    const SizedBox(width: 9),
                    const Icon(
                      Icons.drag_indicator,
                      size: 18,
                      color: Colors.white54,
                    ),
                    const SizedBox(width: 10),
                    Icon(
                      Icons.circle,
                      size: 10,
                      color: paused
                          ? const Color(0xFFFFBF60)
                          : const Color(0xFFFF535E),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child:
                          state.phase == Phase.saving &&
                              controller.settings.current.shader != null
                          ? StreamBuilder<int>(
                              stream: controller.recorder.renderedFrames,
                              builder: (context, snapshot) {
                                final seconds =
                                    (snapshot.data ?? 0) ~/
                                    controller.recorder.config.fps;
                                return Text(
                                  'Rendering ${two(seconds ~/ 60)}:${two(seconds % 60)}',
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                );
                              },
                            )
                          : Text(
                              label,
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const VerticalDivider(
            width: 1,
            indent: 12,
            endIndent: 12,
            color: Colors.white24,
          ),
          button(
            paused ? 'Resume' : 'Pause',
            paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            state.interactive ? controller.togglePause : null,
            color: paused ? accent : null,
          ),
          button(
            'Stop and save',
            Icons.stop_rounded,
            state.interactive ? controller.stop : null,
            color: const Color(0xFFFF737B),
          ),
          button('Save and exit', Icons.close_rounded, controller.quit),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
