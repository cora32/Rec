import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartzmq/dartzmq.dart';

import '../../domain/capture_region.dart';
import '../../domain/recording_config.dart';
import '../../domain/screen_recorder.dart';
import '../recording_storage.dart';
import 'crop_client.dart';
import 'ffmpeg_command_builder.dart';

class FFmpegRecorder implements ScreenRecorder {
  FFmpegRecorder(this.commands);
  RecordingConfig get config => commands.config;
  final FFmpegCommandBuilder commands;
  final _errors = StreamController<String>.broadcast();
  ZContext? _context;
  late RecordingStorage _storage;
  _Segment? _active;

  @override
  Stream<String> get failures => _errors.stream;

  Map<String, String> get _environment => {
    'TEMP': _storage.root.path,
    'TMP': _storage.root.path,
    'TMPDIR': _storage.root.path,
  };

  @override
  Future<void> start(CaptureRegion region, RecordingSettings settings) async {
    _storage = await RecordingStorage.create(settings);
    await resume(region);
  }

  @override
  Future<void> resume(CaptureRegion region) async {
    if (_active != null) throw StateError('A recording is already running.');
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = listener.port;
    await listener.close();
    final file = _storage.next;
    final client = CropClient(_context ??= ZContext(), port);
    late Process process;
    try {
      process = await Process.start(
        config.executable,
        commands.record(region, port, file.path),
        workingDirectory: _storage.root.path,
        environment: _environment,
      );
    } catch (_) {
      client.close();
      rethrow;
    }
    final segment = _active = _Segment(process, client, file);
    try {
      await segment.ready.future.timeout(const Duration(seconds: 12));
      await client.move(region);
      unawaited(
        segment.done.then((_) {
          if (identical(_active, segment)) {
            _active = null;
            client.close();
            _errors.add(segment.failure);
          }
        }),
      );
    } catch (_) {
      _active = null;
      await segment.finish();
      rethrow;
    }
  }

  @override
  Future<void> move(CaptureRegion region) async {
    await _active?.client.move(region);
  }

  @override
  Future<void> pause() async {
    final segment = _active;
    if (segment == null) throw StateError('No running segment.');
    _active = null;
    await segment.finish();
    _storage.parts.add(segment.file);
  }

  @override
  Future<void> cancel() async {
    try {
      if (_active != null) await pause();
    } finally {
      // FFmpeg has released the file even if the last segment was invalid.
      await _storage.discard();
    }
  }

  @override
  Future<String> stop() async {
    if (_active != null) await pause();
    if (_storage.parts.isEmpty) throw StateError('No video frames recorded.');
    if (_storage.parts.length > 1) {
      final manifest = await _storage.manifest();
      final result = await Process.run(
        config.executable,
        commands.join(manifest.path, _storage.staging.path),
        workingDirectory: _storage.root.path,
        environment: _environment,
      );
      if (result.exitCode != 0) {
        throw StateError('Cannot join segments: ${result.stderr}');
      }
    }
    return _storage.publish();
  }

  @override
  Future<void> dispose() async {
    try {
      if (_active != null) await pause();
    } finally {
      await _context?.stop();
      await _errors.close();
    }
  }
}

class _Segment {
  _Segment(this.process, this.client, this.file) {
    final progress = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (!ready.isCompleted &&
              line.startsWith('frame=') &&
              (int.tryParse(line.substring(6).trim()) ?? 0) > 0) {
            ready.complete();
          }
        })
        .asFuture<void>();
    final logs = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen((chunk) {
          _log += chunk;
          if (_log.length > 1500) _log = _log.substring(_log.length - 1500);
        })
        .asFuture<void>();
    // Always drain both pipes, including while waiting for the encoder to exit.
    done = process.exitCode.then((code) async {
      await Future.wait([progress, logs]);
      if (!ready.isCompleted) ready.completeError(StateError(failure));
      return code;
    });
    unawaited(process.stdin.done.catchError((Object _) {}));
  }
  final Process process;
  final CropClient client;
  final File file;
  final ready = Completer<void>();
  late final Future<int> done;
  String _log = '';
  String get failure =>
      _log.trim().isEmpty ? 'FFmpeg stopped unexpectedly.' : _log.trim();

  Future<void> finish() async {
    client.close();
    try {
      process.stdin.writeln('q');
      await process.stdin.flush();
    } on IOException {
      // Already exited. The process result below has the encoder diagnostics.
    }
    final code = await done.timeout(
      const Duration(seconds: 15),
      onTimeout: () async {
        process.kill();
        await done;
        throw TimeoutException('FFmpeg did not finish in time.');
      },
    );
    if (code != 0 || !await file.exists() || await file.length() == 0) {
      throw StateError(failure);
    }
  }
}
