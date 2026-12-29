import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path/path.dart' as p;

import '../domain/capture_region.dart';
import '../domain/screen_recorder.dart';
import '../infrastructure/settings_store.dart';
import '../infrastructure/window_service.dart';
import 'recording_state.dart';

class RecordingController extends Cubit<RecordingState> {
  RecordingController(
    this.recorder,
    this.window,
    this.screen,
    this.scale,
    this.settings,
  ) : super(const RecordingState(Phase.selecting)) {
    _failures = recorder.failures.listen(_failed);
    window.onClose(quit);
  }

  final ScreenRecorder recorder;
  final WindowService window;
  final SettingsStore settings;
  final Pixel screen;
  final double scale;
  final clock = Stopwatch();
  late final StreamSubscription<String> _failures;
  bool _editing = false;
  bool _quitting = false;
  bool _closed = false;
  bool _dragging = false;
  Future<void>? _moving;
  ToolbarLayout layout(CaptureRegion region) => ToolbarLayout.place(
    region,
    screen,
    scale,
    preview: settings.current.shader != null,
  );

  Future<void> editShader() async {
    if (_editing || state.phase != Phase.selecting || _quitting) return;
    _editing = true;
    try {
      final previous = settings.current.shader;
      await window.editShader();
      await settings.load();
      final source = settings.current.shader;
      if (!_quitting && previous != source) {
        emit(
          RecordingState(
            Phase.selecting,
            message: source == null
                ? 'Shader disabled'
                : 'Shader applied to future recordings',
          ),
        );
      }
    } catch (e) {
      if (!_quitting) await _failed(e.toString());
    } finally {
      _editing = false;
    }
  }

  Future<void> start(CaptureRegion region) async {
    if (state.phase != Phase.selecting || _quitting || _editing) return;
    clock.reset();
    await _begin(region, first: true);
  }

  Future<void> _begin(CaptureRegion region, {required bool first}) async {
    final phase = first ? Phase.starting : Phase.resuming;
    emit(RecordingState(phase, region: region));
    try {
      if (first) {
        await window.show(layout(region));
        await recorder.start(region, settings.current);
      } else {
        await recorder.resume(region);
      }
      clock.start();
      emit(RecordingState(Phase.recording, region: region));
      if (_quitting) await stop();
    } catch (e) {
      await _failed(e.toString());
    }
  }

  Future<void> togglePause() async {
    if (!state.interactive || _dragging || _quitting) return;
    final region = state.region!;
    if (state.phase == Phase.paused) {
      await _begin(region, first: false);
      return;
    }
    clock.stop();
    emit(RecordingState(Phase.pausing, region: region));
    try {
      await recorder.pause();
      emit(RecordingState(Phase.paused, region: region));
      if (_quitting) await stop();
    } catch (e) {
      await _failed(e.toString());
    }
  }

  // GetCursorPos stays in monitor coordinates as the Flutter window moves.
  // Awaiting each pair of crop replies drops stale mouse positions.
  Future<void> drag() async {
    if (!state.interactive || _dragging || _quitting) return;
    _dragging = true;
    try {
      await (_moving = _track());
    } catch (e) {
      if (state.interactive) {
        final moving = state.phase == Phase.recording;
        emit(RecordingState(Phase.saving, region: state.region));
        try {
          if (moving) await recorder.pause();
        } catch (_) {
          // The original crop or window error is more useful here.
        }
        await _failed('Cannot move the recording. $e');
      }
    } finally {
      _moving = null;
      _dragging = false;
    }
  }

  Future<void> _track() async {
    final initial = state.region!;
    final sample = await window.cursor();
    if (sample == null) return;
    final anchor = sample.position;
    var down = sample.down;
    while (down && state.interactive && !_quitting) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      final cursor = await window.cursor();
      if (cursor == null || !state.interactive) break;
      // Include the final position even if release happened during a ZMQ round trip.
      down = cursor.down;
      final point = cursor.position;
      final next = initial.moveTo(
        initial.x + point.x - anchor.x,
        initial.y + point.y - anchor.y,
        screen,
      );
      final current = state.region!;
      if (next.x == current.x && next.y == current.y) continue;
      final phase = state.phase;
      emit(RecordingState(phase, region: next));
      await Future.wait([
        window.show(layout(next)),
        if (phase == Phase.recording) recorder.move(next),
      ]);
    }
  }

  Future<void> stop() => _finish(discard: false);
  Future<void> cancel() => _finish(discard: true);

  Future<void> _finish({required bool discard}) async {
    if (!state.interactive) return;
    clock.stop();
    emit(
      RecordingState(
        discard ? Phase.cancelling : Phase.saving,
        region: state.region,
      ),
    );
    try {
      try {
        await _moving;
      } catch (_) {
        // Even if a crop command failed, finalize the video on close.
      }
      String? saved;
      if (discard) {
        await recorder.cancel();
      } else {
        saved = await recorder.stop();
      }
      if (!_quitting) await window.select();
      var message = saved == null ? 'Recording cancelled' : 'Saved to $saved';
      if (saved != null && settings.current.autoOpen) {
        try {
          await window.openFolder(p.dirname(saved), inBackground: !_quitting);
        } catch (_) {
          // The video is already safely published. Keep its path visible.
          message += '\nCould not open the folder.';
        }
      }
      if (_quitting) {
        await _exit();
      } else {
        emit(RecordingState(Phase.selecting, message: message));
      }
    } catch (e) {
      await _failed(e.toString());
    }
  }

  Future<void> _failed(String message) async {
    clock.stop();
    _quitting = false;
    await window.select();
    emit(RecordingState(Phase.selecting, error: true, message: message));
  }

  Future<void> quit() async {
    if (_quitting) return;
    _quitting = true;
    if (state.interactive) {
      await stop();
    } else if (state.phase == Phase.selecting) {
      await _exit();
    }
    // Pending transitions check _quitting once their work finishes.
  }

  Future<void> _exit() async {
    if (_closed) return;
    _closed = true;
    await _failures.cancel();
    await recorder.dispose();
    await window.quit();
  }
}
