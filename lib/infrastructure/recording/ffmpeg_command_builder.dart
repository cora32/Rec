import '../../domain/capture_region.dart';
import '../../domain/preview_frame.dart';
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

  String _desktop(int fps) =>
      'ddagrab=output_idx=0:framerate=$fps:draw_mouse=1,hwdownload,format=bgra';

  String _scale(Pixel size) =>
      'scale=${size.x}:${size.y}:flags=fast_bilinear,format=rgba';

  static const _rawOutput = [
    '-an',
    '-c:v',
    'rawvideo',
    '-threads',
    '1',
    '-pix_fmt',
    'rgba',
    '-f',
    'rawvideo',
    'pipe:1',
  ];

  List<String> desktopPreview(Pixel size) => [
    ..._common,
    '-stdin',
    '-filter_complex',
    '${_desktop(previewFps)},${_scale(size)}',
    ..._rawOutput,
  ];

  List<String> record(
    CaptureRegion region,
    int port,
    String path, {
    Pixel? preview,
    VideoQuality quality = const VideoQuality(),
  }) {
    // Split after the movable crop. Both outputs follow the same ZMQ
    // commands, and only the preview pays for RGBA scaling.
    final crop =
        '${_desktop(config.fps)},'
        "zmq=b='tcp\\://127.0.0.1\\:$port',"
        '$cropName=${region.width}:${region.height}:${region.x}:${region.y}';
    final graph = preview == null
        ? '$crop,format=yuv420p'
        : '$crop,split=2[full][small];[full]format=yuv420p[video];'
              '[small]fps=$previewFps,${_scale(preview)}[preview]';
    return [
      ..._common,
      '-stdin',
      if (preview == null) ...['-stats_period', '0.1', '-progress', 'pipe:1'],
      '-filter_complex',
      graph,
      if (preview != null) ...['-map', '[video]'],
      ..._encode(region, path, quality),
      if (preview != null) ...['-map', '[preview]', ..._rawOutput],
    ];
  }

  List<String> _encode(
    CaptureRegion region,
    String path,
    VideoQuality quality,
  ) {
    final bitrate = quality.bitrate(region.width, region.height, config.fps);
    return [
      '-an',
      '-c:v',
      'libvpx',
      '-pix_fmt',
      'yuv420p',
      '-deadline',
      'realtime',
      '-cpu-used',
      '7',
      '-lag-in-frames',
      '0',
      '-threads',
      '8',
      '-qmin',
      '0',
      '-qmax',
      '63',
      '-crf',
      '${quality.crf}',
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

  List<String> _concat(String manifest) => [
    ..._common,
    '-nostdin',
    '-f',
    'concat',
    '-safe',
    '1',
    '-i',
    manifest,
  ];

  List<String> join(String manifest, String output) => [
    ..._concat(manifest),
    '-c',
    'copy',
    '-f',
    'webm',
    output,
  ];

  List<String> decode(String manifest) => [
    ..._concat(manifest),
    '-xerror',
    '-vf',
    'fps=${config.fps}',
    ..._rawOutput,
  ];

  List<String> encode(
    CaptureRegion region,
    String output,
    VideoQuality quality,
  ) => [
    ..._common,
    '-nostdin',
    '-f',
    'rawvideo',
    '-pix_fmt',
    'rgba',
    '-video_size',
    '${region.width}x${region.height}',
    '-framerate',
    '${config.fps}',
    '-i',
    'pipe:0',
    ..._encode(region, output, quality),
  ];
}
