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
    this.shaderEnabled = true,
    this.onCompiled,
    super.key,
  });
  final RecordingConfig config;
  final Pixel size;
  final String source;
  final bool shaderEnabled;
  final Stream<PreviewFrame> frames;
  final void Function(String source, String? error)? onCompiled;

  @override
  State<ShaderView> createState() => _ShaderViewState();
}

class _ShaderViewState extends State<ShaderView> {
  ShaderProcess? _renderer;
  late final StreamSubscription<PreviewFrame> _subscription;
  ui.Image? _image;
  String? _feedError;
  String? _shaderError;
  int _version = 0;
  bool _rendering = false;
  bool _decoding = false;

  @override
  void initState() {
    super.initState();
    _subscription = widget.frames.listen(
      _render,
      onError: (Object e) {
        if (mounted) setState(() => _feedError = '$e');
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
      _shaderError = null;
      widget.onCompiled?.call(source, null);
    } catch (error) {
      if (!mounted || version != _version) return;
      final message = error is FormatException
          ? error.message
          : error.toString();
      widget.onCompiled?.call(source, message);
      if (_renderer == null) setState(() => _shaderError = message);
    }
  }

  Future<void> _render(PreviewFrame frame) async {
    if (_decoding) return;
    final enabled = widget.shaderEnabled;
    final renderer = _renderer;
    var rgba = frame.rgba;

    // Keep compiling for Apply, but let the original feed bypass the GPU
    // even if a previous shader frame is still in flight.
    if (enabled) {
      if (renderer == null || _rendering) return;
      _rendering = true;
      try {
        rgba = await renderer.render(frame).timeout(const Duration(seconds: 8));
      } catch (e) {
        if (!mounted || renderer != _renderer) return;
        renderer.close();
        _renderer = null;
        widget.onCompiled?.call(widget.source, '$e');
        setState(() => _shaderError = '$e');
        return;
      } finally {
        _rendering = false;
      }
      if (!mounted ||
          !widget.shaderEnabled ||
          renderer != _renderer ||
          _decoding) {
        return;
      }
    }

    _decoding = true;
    try {
      final image = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        rgba,
        widget.size.x,
        widget.size.y,
        ui.PixelFormat.rgba8888,
        image.complete,
      );
      final next = await image.future;
      if (!mounted ||
          enabled != widget.shaderEnabled ||
          (enabled && renderer != _renderer)) {
        next.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = next;
      });
    } finally {
      _decoding = false;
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
  Widget build(BuildContext context) {
    final error = _feedError ?? (widget.shaderEnabled ? _shaderError : null);
    return ColoredBox(
      color: const Color(0xFF080D11),
      child: error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  error,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFFFA190),
                    fontSize: 12,
                  ),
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
}
