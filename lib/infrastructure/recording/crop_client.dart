import 'dart:async';
import 'dart:convert';

import 'package:dartzmq/dartzmq.dart';

import '../../domain/capture_region.dart';
import 'ffmpeg_command_builder.dart';

/// One request per axis can be in flight. Both are sent before waiting for
/// replies, so FFmpeg can apply a diagonal move during one filter pass.
class CropClient {
  CropClient(ZContext context, int port)
    : _x = _Axis(context, port),
      _y = _Axis(context, port);
  final _Axis _x, _y;

  Future<void> move(CaptureRegion region) async {
    await Future.wait([_x.send('x', region.x), _y.send('y', region.y)]);
  }

  void close() {
    _x.close();
    _y.close();
  }
}

class _Axis {
  _Axis(ZContext context, int port)
    : socket = context.createSocket(SocketType.req) {
    socket.setOption(ZMQ_LINGER, 0);
    socket.connect('tcp://127.0.0.1:$port');
    replies = StreamIterator(socket.payloads.map(utf8.decode));
  }
  final ZSocket socket;
  late final StreamIterator<String> replies;
  int? previous;

  Future<void> send(String axis, int value) async {
    if (previous == value) return;
    socket.sendString(
      '${FFmpegCommandBuilder.cropName} $axis $value',
      flags: ZMQ_DONTWAIT,
    );
    if (!await replies.moveNext().timeout(const Duration(seconds: 3))) {
      throw StateError('Lost contact with FFmpeg.');
    }
    if (!replies.current.startsWith('0 ')) {
      throw StateError('FFmpeg rejected the crop: ${replies.current}');
    }
    previous = value;
  }

  void close() {
    unawaited(replies.cancel());
    socket.close();
  }
}
