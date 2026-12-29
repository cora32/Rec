import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/capture_region.dart';
import '../../domain/preview_frame.dart';
import '../recording/ffmpeg_command_builder.dart';
import 'shader_process.dart';

/// The editor shows the primary display before a recording area exists.
/// The selector is hidden and the editor is excluded from desktop capture.
class DesktopPreview {
  DesktopPreview(this.commands, this.size, this.excludeEditor) {
    _frames.onListen = _start;
  }
  final Future<void> Function() excludeEditor;
  final FFmpegCommandBuilder commands;
  final Pixel size;
  final _frames = StreamController<PreviewFrame>.broadcast();
  Stream<PreviewFrame> get frames => _frames.stream;
  Process? _process;

  Future<void> _start() async {
    _frames.onListen = null;
    try {
      await excludeEditor();
      if (_frames.isClosed) return;
      final process = await Process.start(
        commands.config.executable,
        commands.desktopPreview(size),
      );
      if (_frames.isClosed) {
        process.kill();
        return;
      }
      _process = process;
      final log = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      var count = 0;
      await for (final frame in rgbaFrames(process.stdout, size)) {
        if (_frames.isClosed) break;
        _frames.add(
          PreviewFrame(frame, count++ * commands.config.fps ~/ previewFps),
        );
      }
      final error = (await log).trim();
      if (!_frames.isClosed) {
        _frames.addError(error.isEmpty ? 'Desktop preview stopped.' : error);
      }
    } catch (error) {
      if (!_frames.isClosed) _frames.addError(error);
    } finally {
      _process?.kill();
    }
  }

  void close() {
    if (_frames.isClosed) return;
    _frames.close();
    _process?.kill();
  }
}
