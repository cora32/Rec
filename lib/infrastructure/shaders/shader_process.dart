import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../domain/capture_region.dart';
import '../../domain/preview_frame.dart';
import '../../domain/recording_config.dart';
import '../../domain/shader_source.dart';

/// FFmpeg and the renderer both write headerless top-down RGBA to stdout.
/// OS pipe chunks can split a pixel or span several frames.
Stream<Uint8List> rgbaFrames(Stream<List<int>> chunks, Pixel size) async* {
  final bytes = size.x * size.y * 4;
  var frame = Uint8List(bytes);
  var used = 0;
  await for (final chunk in chunks) {
    var offset = 0;
    while (offset < chunk.length) {
      final count = min(bytes - used, chunk.length - offset);
      frame.setRange(used, used + count, chunk, offset);
      offset += count;
      used += count;
      if (used == bytes) {
        yield frame;
        frame = Uint8List(bytes);
        used = 0;
      }
    }
  }
  if (used != 0) throw const FormatException('Incomplete RGBA frame.');
}

Uint8List _uint32(int n) =>
    (ByteData(4)..setUint32(0, n, Endian.little)).buffer.asUint8List();

/// Each instance owns one hidden GL context. Source travels over stdin
/// (never on a command line or through a temporary shader file).
class ShaderProcess {
  ShaderProcess._(this.process, this.size);
  final Process process;
  final Pixel size;
  String _error = '';
  String get error =>
      _error.trim().isEmpty ? 'Shader renderer stopped.' : _error.trim();
  StreamIterator<Uint8List>? _output;

  static Future<ShaderProcess> start(
    RecordingConfig config,
    Pixel size,
    String source, {
    required bool preview,
  }) async {
    final code = utf8.encode(source);
    if (source.trim().isEmpty || code.length > maxShaderSourceBytes) {
      throw const FormatException('Enter a shader of up to 1 MiB.');
    }
    final process = await Process.start(config.renderer, [
      '${size.x}',
      '${size.y}',
      '${config.fps}',
      if (preview) '--preview',
    ]);
    final renderer = ShaderProcess._(process, size);
    final ready = Completer<void>();
    process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (line == 'READY' && !ready.isCompleted) {
              ready.complete();
            } else {
              renderer._error += '$line\n';
            }
          },
          onDone: () {
            if (!ready.isCompleted) {
              ready.completeError(FormatException(renderer.error));
            }
          },
        );
    unawaited(process.stdin.done.catchError((Object _) {}));
    try {
      process.stdin
        ..add(_uint32(code.length))
        ..add(code);
      await ready.future.timeout(const Duration(seconds: 15));
      return renderer;
    } catch (_) {
      renderer.close();
      rethrow;
    }
  }

  /// Only one preview frame is in flight. Exports instead pipe continuous
  /// frames through the process, letting the OS provide backpressure.
  Future<Uint8List> render(PreviewFrame frame) async {
    process.stdin
      ..add(_uint32(frame.index))
      ..add(frame.rgba);
    await process.stdin.flush();
    final frames = _output ??= StreamIterator(rgbaFrames(process.stdout, size));
    if (!await frames.moveNext()) throw StateError(error);
    return frames.current;
  }

  void close() {
    process.kill();
    unawaited(_output?.cancel());
    unawaited(process.stdin.close().catchError((Object _) {}));
  }
}
