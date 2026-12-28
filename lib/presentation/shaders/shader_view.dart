import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../domain/capture_region.dart';
import '../../domain/preview_frame.dart';
import '../../domain/recording_config.dart';
import '../../infrastructure/shaders/shader_process.dart';
import '../selection/selection_painter.dart';

/// Live views skip incoming frames while rendering. A slow shader must
/// never stop FFmpeg's preview pipe from being drained by the recorder.
class ShaderView extends StatefulWidget {
  const ShaderView({
    required this.config,
    required this.size,
    required this.source,
    required this.frames,
    this.onCompiled,
    super.key,
  });
  final RecordingConfig config;
  final Pixel size;
  final String source;
  final Stream<PreviewFrame> frames;
  final void Function(String source, String? error)? onCompiled;

  @override
  State<ShaderView> createState() => _ShaderViewState();
}

class _ShaderViewState extends State<ShaderView> {
  ShaderProcess? _renderer;
  late final StreamSubscription<PreviewFrame> _subscription;
  ui.Image? _image;
  String? _error;
  int _version = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _subscription = widget.frames.listen(
      _render,
      onError: (Object e) {
        if (mounted) setState(() => _error = '$e');
      },
    );
    _compile();
  }

  @override
  void didUpdateWidget(ShaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source != oldWidget.source) _compile();
  }

  Future<void> _compile() async {
    final version = ++_version;
    final source = widget.source;
    try {
      final next = await ShaderProcess.start(
        widget.config,
        widget.size,
        source,
        preview: true,
      );
      if (!mounted || version != _version) {
        next.close();
        return;
      }
      _renderer?.close();
      _renderer = next;
      widget.onCompiled?.call(source, null);
    } catch (error) {
      if (!mounted || version != _version) return;
      final message = error is FormatException
          ? error.message
          : error.toString();
      widget.onCompiled?.call(source, message);
      if (_renderer == null) setState(() => _error = message);
    }
  }

  Future<void> _render(PreviewFrame frame) async {
    final renderer = _renderer;
    if (renderer == null || _busy) return;
    _busy = true;
    try {
      final rgba = await renderer
          .render(frame)
          .timeout(const Duration(seconds: 8));
      final image = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        rgba,
        renderer.size.x,
        renderer.size.y,
        ui.PixelFormat.rgba8888,
        image.complete,
      );
      final next = await image.future;
      if (!mounted || renderer != _renderer) {
        next.dispose();
        return;
      }
      setState(() {
        _error = null;
        _image?.dispose();
        _image = next;
      });
    } catch (e) {
      if (!mounted || renderer != _renderer) return;
      renderer.close();
      _renderer = null;
      widget.onCompiled?.call(widget.source, '$e');
      setState(() => _error = '$e');
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    _renderer?.close();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF080D11),
    child: _error != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFFFA190), fontSize: 12),
              ),
            ),
          )
        : _image == null
        ? const Center(
            child: CircularProgressIndicator(strokeWidth: 2, color: accent),
          )
        : RawImage(image: _image, fit: BoxFit.contain),
  );
}
