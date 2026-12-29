import 'package:flutter/gestures.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/recording_controller.dart';
import '../../application/recording_state.dart';
import '../../domain/capture_region.dart';
import 'configuration_panel.dart';
import 'selection_painter.dart';

class RegionOverlay extends StatefulWidget {
  const RegionOverlay(this.state, {super.key});
  final RecordingState state;
  @override
  State<RegionOverlay> createState() => _RegionOverlayState();
}

class _RegionOverlayState extends State<RegionOverlay> {
  Offset? start;
  Offset end = Offset.zero;
  bool small = false;
  bool configuring = false;

  Widget _hint(RecordingState state, VoidCallback onExit) => Material(
    color: panel,
    elevation: 8,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: Colors.white12),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.crop_free, color: accent, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      small
                          ? 'Select at least 16 × 16 pixels'
                          : 'Select region',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Text(
                      'Drag to record  ·  Esc to exit',
                      style: TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: context.read<RecordingController>().editShader,
                icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: const Text('Shaders'),
                style: TextButton.styleFrom(
                  foregroundColor:
                      context
                              .read<RecordingController>()
                              .settings
                              .current
                              .shader ==
                          null
                      ? Colors.white
                      : accent,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Configuration',
                icon: const Icon(Icons.settings_outlined),
                color: configuring ? accent : null,
                onPressed: () => setState(() => configuring = true),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Exit',
                icon: const Icon(Icons.close_rounded),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFF8B1E24),
                  hoverColor: const Color(0xFFA82830),
                  foregroundColor: Colors.white,
                ),
                onPressed: onExit,
              ),
            ],
          ),
          if (state.message != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                state.message!,
                textAlign: TextAlign.center,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: state.error ? const Color(0xFFFF9A88) : accent,
                ),
              ),
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final controller = context.read<RecordingController>();
    final scale = controller.scale;
    Pixel pixel(Offset p) =>
        Pixel((p.dx * scale).round(), (p.dy * scale).round());
    final rect = start == null ? null : Rect.fromPoints(start!, end);
    final selection = start == null
        ? null
        : CaptureRegion.select(pixel(start!), pixel(end), controller.screen);
    final size = MediaQuery.sizeOf(context);
    final state = widget.state;
    final hint = SizedBox(width: 492, child: _hint(state, controller.quit));
    if (configuring) {
      return Align(
        alignment: const Alignment(0, -0.68),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 14,
            runSpacing: 14,
            alignment: WrapAlignment.center,
            children: [
              IgnorePointer(child: ExcludeFocus(child: hint)),
              SizedBox(
                width: 470,
                child: ConfigurationPanel(
                  store: controller.settings,
                  screen: controller.screen,
                  fps: controller.recorder.config.fps,
                  buildLabel: controller.window.buildLabel,
                  onClose: () => setState(() => configuring = false),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (event) {
                if (event.buttons == kPrimaryMouseButton) {
                  setState(() {
                    start = end = event.localPosition;
                    small = false;
                  });
                }
              },
              onPointerMove: (event) {
                if (start != null) setState(() => end = event.localPosition);
              },
              onPointerCancel: (_) => setState(() => start = null),
              onPointerUp: (event) {
                if (start == null) return;
                final region = CaptureRegion.select(
                  pixel(start!),
                  pixel(event.localPosition),
                  controller.screen,
                );
                setState(() {
                  start = null;
                  small = region == null;
                });
                if (region != null) controller.start(region);
              },
              child: CustomPaint(painter: SelectionPainter(rect)),
            ),
          ),
          if (rect == null)
            Align(alignment: const Alignment(0, -0.68), child: hint),
          if (rect != null)
            Positioned(
              left: (rect.center.dx - 66).clamp(
                0.0,
                (size.width - 132).clamp(0.0, double.infinity),
              ),
              top: rect.top >= 64 ? rect.top - 60 : rect.top + 8,
              child: IgnorePointer(
                child: Container(
                  width: 132,
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: panel,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Column(
                    children: [
                      Text(
                        selection == null
                            ? '16 × 16 min'
                            : '${selection.width} × ${selection.height}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (selection != null)
                        Text(
                          estimatedRate(
                            controller.settings.current.quality,
                            selection.width,
                            selection.height,
                            controller.recorder.config.fps,
                            recordAudio:
                                controller.settings.current.recordAudio,
                          ),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
