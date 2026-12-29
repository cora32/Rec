import '../../../domain/video_capture_source.dart';

/// Desktop Duplication on the primary DXGI output. Download GPU frames
/// before the shared CPU crop and preview filters.
class DdagrabVideoSource implements VideoCaptureSource {
  const DdagrabVideoSource();

  @override
  VideoInput input(int fps) => VideoInput.filter(
    'ddagrab=output_idx=0:framerate=$fps:draw_mouse=1,hwdownload',
  );
}
