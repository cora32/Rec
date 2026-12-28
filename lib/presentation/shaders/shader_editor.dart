import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../infrastructure/settings_store.dart';
import '../../infrastructure/shader_library_store.dart';
import '../../infrastructure/window_service.dart';
import '../selection/selection_painter.dart';
import 'examples.dart';
import 'indentation.dart';
import 'saved_shaders.dart';

/// Reporting the source with the compiler result prevents an older edit
/// from enabling Apply while a newer version is still compiling.
typedef ShaderPreviewBuilder = Widget Function(
  String source,
  bool shaderEnabled,
  void Function(String source, String? error) onCompiled,
);

class ShaderEditor extends StatefulWidget {
  const ShaderEditor({
    required this.window,
    required this.store,
    required this.library,
    required this.buildPreview,
    required this.closePreview,
    super.key,
  });
  final ShaderPreviewBuilder buildPreview;
  final VoidCallback closePreview;
  final WindowService window;
  final SettingsStore store;
  final ShaderLibraryStore library;

  @override
  State<ShaderEditor> createState() => _ShaderEditorState();
}

class _ShaderEditorState extends State<ShaderEditor> {
  late String _source =
      widget.store.current.shader ?? shaderExamples.values.first;
  late final _text = TextEditingController(text: _source);
  Timer? _debounce;
  String? _compileError;
  String? _saveError;
  bool _previewEnabled = true;
  bool _compiling = true;
  bool _closing = false;
  bool _savingLibrary = false;
  bool get _busy => _closing || _savingLibrary;

  @override
  void initState() {
    super.initState();
    widget.window.onClose(_cancel);
  }

  void _loadSource(String source) {
    _text.value = TextEditingValue(
      text: source,
      selection: const TextSelection.collapsed(offset: 0),
    );
    _edit(source);
  }

  void _edit(String value) {
    _debounce?.cancel();
    setState(() => _saveError = null);
    if (value == _source) return;
    _debounce = Timer(const Duration(milliseconds: 400), () {
      setState(() {
        _source = value;
        _compiling = true;
        _compileError = null;
      });
    });
  }

  void _indent({required bool outdent}) {
    if (_busy) return;
    final updated = indentShader(_text.value, outdent: outdent);
    if (updated.text == _text.text) return;
    _text.value = updated;
    _edit(updated.text);
  }

  void _compiled(String source, String? error) {
    if (_source != source) return;
    setState(() {
      _compiling = false;
      _compileError = error;
    });
  }

  Future<void> _cancel() async {
    if (_busy) return;
    _closing = true;
    widget.closePreview();
    await widget.window.quit();
  }

  Future<void> _apply(String? source) async {
    if (_busy) return;
    setState(() => _closing = true);
    try {
      await widget.store.save(widget.store.current.withShader(source));
      widget.closePreview();
      await widget.window.quit();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saveError = e.toString();
        _closing = false;
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    widget.closePreview();
    super.dispose();
  }

  Widget _preview() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(
          height: 48,
          child: Row(
            children: [
              Icon(Icons.desktop_windows_outlined, size: 19, color: accent),
              SizedBox(width: 10),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Live preview',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Primary display',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: widget.buildPreview(_source, _previewEnabled, _compiled),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Enable preview'),
          activeThumbColor: accent,
          value: _previewEnabled,
          onChanged: (enabled) => setState(() => _previewEnabled = enabled),
        ),
        const SizedBox(height: 4),
        const Text(
          'Shader inputs',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'sampler2D  iChannel0    Desktop image\n'
            'vec3       iResolution  Frame size, 1.0\n'
            'float      iTime        Video time in seconds\n'
            'float      iTimeDelta   Seconds per frame\n'
            'int        iFrame       Frame number',
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: 12,
              height: 1.6,
              color: Colors.white70,
            ),
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _editor() {
    final pending = _compiling || _text.text != _source;
    final error = _saveError ?? (pending ? null : _compileError);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.code, size: 20, color: accent),
            const SizedBox(width: 10),
            const Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'GLSL 330',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Load example',
              itemBuilder: (context) => [
                for (final name in shaderExamples.keys)
                  PopupMenuItem(value: name, child: Text(name)),
              ],
              enabled: !_busy,
              onSelected: (name) => _loadSource(shaderExamples[name]!),
              child: const SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Text('Examples', style: TextStyle(color: accent)),
                    Icon(Icons.arrow_drop_down, color: accent),
                  ],
                ),
              ),
            ),
          ],
        ),
        Expanded(
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.tab): () =>
                  _indent(outdent: false),
              const SingleActivator(LogicalKeyboardKey.tab, shift: true): () =>
                  _indent(outdent: true),
            },
            child: TextField(
              controller: _text,
              expands: true,
              minLines: null,
              maxLines: null,
              onChanged: _edit,
              autofocus: true,
              readOnly: _busy,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              autocorrect: false,
              enableSuggestions: false,
              textAlignVertical: TextAlignVertical.top,
              style: const TextStyle(
                fontFamily: 'Consolas',
                fontSize: 14,
                height: 1.5,
              ),
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0xFF080D11),
                hintText: 'Write a mainImage function…',
                contentPadding: const EdgeInsets.all(16),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 76),
            child: SingleChildScrollView(
              child: SelectableText(
                error ?? (pending ? 'Compiling…' : 'Compiled successfully'),
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: 13,
                  color: error != null
                      ? const Color(0xFFFFA190)
                      : pending
                      ? Colors.white60
                      : accent,
                ),
              ),
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          children: [
            if (widget.store.current.shader != null)
              TextButton(
                onPressed: _busy ? null : () => _apply(null),
                child: const Text('Disable shader'),
              ),
            TextButton(
              onPressed: _busy ? null : _cancel,
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: pending || _compileError != null || _busy
                  ? null
                  : () => _apply(_source),
              icon: const Icon(Icons.check, size: 18),
              label: const Text('Apply'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorSchemeSeed: accent,
      scaffoldBackgroundColor: panel,
    ),
    home: CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _cancel},
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final gap = bounds.maxWidth < 960 ? 12.0 : 20.0;
              return Row(
                children: [
                  Expanded(flex: 5, child: _preview()),
                  SizedBox(width: gap),
                  Expanded(flex: 7, child: _editor()),
                  SizedBox(width: gap),
                  SizedBox(
                    width: (bounds.maxWidth * 0.21).clamp(190.0, 300.0),
                    child: SavedShaders(
                      store: widget.library,
                      source: _text.text,
                      enabled: !_busy,
                      onSaving: (value) =>
                          setState(() => _savingLibrary = value),
                      onLoad: _loadSource,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}
