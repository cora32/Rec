import '../../domain/audio_capture_source.dart';
import '../../domain/capture_region.dart';
import '../../domain/preview_frame.dart';
import '../../domain/recording_config.dart';
import '../../domain/video_capture_source.dart';

class FFmpegCommandBuilder {
  const FFmpegCommandBuilder(this.config, {required this.videoSource});
  final VideoCaptureSource videoSource;
  final RecordingConfig config;

  static const _common = [
    '-hide_banner',
    '-loglevel',
    'error',
    '-nostats',
    '-n',
  ];
  static const cropName = 'crop@region';

  // A filter source consumes no input index. A device is always input 0,
  // so an optional audio device follows it at index 1.
  String _desktop(VideoInput video) => video.filter == null
      ? '[0:v:0]format=bgra'
      : '${video.filter},format=bgra';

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

  List<String> desktopPreview(Pixel size) {
    final video = videoSource.input(previewFps);
    return [
      ..._common,
      '-stdin',
      ...video.arguments,
      '-filter_complex',
      '${_desktop(video)},${_scale(size)}',
      ..._rawOutput,
    ];
  }

  List<String> record(
    CaptureRegion region,
    int port,
    String path, {
    Pixel? preview,
    AudioInput? audio,
    VideoQuality quality = const VideoQuality(),
  }) {
    // Split after the movable crop. Both outputs follow the same ZMQ
    // commands, and only the preview pays for RGBA scaling.
    final video = videoSource.input(config.fps);
    final crop =
        '${_desktop(video)},'
        "zmq=b='tcp\\://127.0.0.1\\:$port',"
        '$cropName=${region.width}:${region.height}:${region.x}:${region.y}';
    final graph = preview == null
        ? '$crop,format=yuv420p[video]'
        : '$crop,split=2[full][small];[full]format=yuv420p[video];'
              '[small]fps=$previewFps,${_scale(preview)}[preview]';
    return [
      ..._common,
      '-stdin',
      ...video.arguments,
      ...?audio?.arguments,
      if (preview == null) ...['-stats_period', '0.1', '-progress', 'pipe:1'],
      '-filter_complex',
      graph,
      '-map',
      '[video]',
      if (audio != null) ...[
        '-map',
        video.filter == null ? '1:a:0' : '0:a:0',
        '-c:a',
        'libopus',
        // A graceful stop can leave buffered packets on one stream.
        // Trim each part before concatenation to avoid gaps after pauses.
        '-shortest',
        '-b:a',
        '${RecordingSettings.audioBitrate}',
      ] else
        '-an',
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

  List<String> _concatInput(String manifest) => [
    '-f',
    'concat',
    '-safe',
    '1',
    '-i',
    manifest,
  ];

  List<String> join(String manifest, String output) => [
    ..._common,
    '-nostdin',
    ..._concatInput(manifest),
    '-c',
    'copy',
    '-f',
    'webm',
    output,
  ];

  List<String> decode(String manifest) => [
    ..._common,
    '-nostdin',
    ..._concatInput(manifest),
    '-xerror',
    '-vf',
    'fps=${config.fps}',
    ..._rawOutput,
  ];

  List<String> encode(
    CaptureRegion region,
    String output,
    VideoQuality quality, {
    String? audioManifest,
  }) => [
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
    // The renderer only sees RGBA. Remux the original Opus packets alongside
    // its output without re-encoding them or adding a temporary audio file.
    if (audioManifest != null) ...[
      ..._concatInput(audioManifest),
      '-map',
      '0:v:0',
      '-map',
      '1:a:0',
      '-c:a',
      'copy',
    ] else
      '-an',
    ..._encode(region, output, quality),
  ];
}
