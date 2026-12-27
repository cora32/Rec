import '../../domain/capture_region.dart';
import '../../domain/recording_config.dart';

class FFmpegCommandBuilder {
  const FFmpegCommandBuilder(this.config);
  final RecordingConfig config;

  static const _common = [
    '-hide_banner',
    '-loglevel',
    'error',
    '-nostats',
    '-n',
  ];
  static const cropName = 'crop@region';

  List<String> record(CaptureRegion region, int port, String path) {
    // Crop BGRA before conversion so even an odd x/y is pixel accurate.
    final graph =
        'ddagrab=output_idx=0:framerate=${config.fps}:draw_mouse=1,'
        'hwdownload,format=bgra,'
        "zmq=b='tcp\\://127.0.0.1\\:$port',"
        '$cropName=${region.width}:${region.height}:${region.x}:${region.y},'
        'format=yuv420p';
    final bitrate = (region.width * region.height * config.fps ~/ 14).clamp(
      500000,
      36000000,
    );
    return [
      ..._common,
      '-stdin',
      '-stats_period',
      '0.1',
      '-progress',
      'pipe:1',
      '-filter_complex',
      graph,
      '-an',
      '-c:v',
      'libvpx',
      '-deadline',
      'realtime',
      '-cpu-used',
      '7',
      '-lag-in-frames',
      '0',
      '-threads',
      '8',
      '-b:v',
      '$bitrate',
      '-g',
      '${config.fps * 2}',
      '-cluster_time_limit',
      '1000',
      '-f',
      'webm',
      path,
    ];
  }

  List<String> join(String manifest, String output) => [
    ..._common,
    '-nostdin',
    '-f',
    'concat',
    '-safe',
    '1',
    '-i',
    manifest,
    '-c',
    'copy',
    '-f',
    'webm',
    output,
  ];
}
