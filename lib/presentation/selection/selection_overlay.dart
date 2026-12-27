import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../application/recording_controller.dart';
import '../../application/recording_state.dart';
import '../../domain/capture_region.dart';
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
            IgnorePointer(
              child: Align(
                alignment: const Alignment(0, -0.68),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 530),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 15,
                  ),
                  decoration: BoxDecoration(
                    color: panel,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white12),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 20,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.crop_free,
                              color: accent,
                              size: 22,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              small
                                  ? 'Select at least 16 × 16 pixels'
                                  : 'Drag to record a region',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 24),
                            const Text(
                              'Esc to exit',
                              style: TextStyle(
                                color: Colors.white60,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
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
                              color: state.error
                                  ? const Color(0xFFFF9A88)
                                  : accent,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (rect != null)
            Positioned(
              left: (rect.center.dx - 66).clamp(
                0.0,
                (size.width - 132).clamp(0.0, double.infinity),
              ),
              top: rect.top >= 44 ? rect.top - 40 : rect.top + 8,
              child: IgnorePointer(
                child: Container(
                  width: 132,
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: panel,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    selection == null
                        ? '16 × 16 min'
                        : '${selection.width} × ${selection.height}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
