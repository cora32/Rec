import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/shader_source.dart';
import '../../infrastructure/settings_store.dart';
import '../../infrastructure/shader_library_store.dart';
import '../../infrastructure/window_service.dart';
import '../selection/selection_painter.dart';
import 'examples.dart';
import 'indentation.dart';
import 'saved_shaders.dart';
import 'shader_code_controller.dart';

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
    this.initialSession,
    required this.buildPreview,
    required this.closePreview,
    super.key,
  });
  final ShaderPreviewBuilder buildPreview;
  final VoidCallback closePreview;
  final WindowService window;
  final SettingsStore store;
  final ShaderLibraryStore library;
  final ShaderSession? initialSession;

  @override
  State<ShaderEditor> createState() => _ShaderEditorState();
}

class _ShaderEditorState extends State<ShaderEditor> {
  final _savedShaders = GlobalKey<SavedShadersState>();
  late final _initialSource =
      widget.store.current.shader ?? shaderExamples.values.first;
  late String _source = widget.initialSession?.source ?? _initialSource;
  late String _previewKey = shaderCompileKey(_source);
  String? _pendingKey;
  late final _text = ShaderCodeController(_source);
  Timer? _debounce;
  String? _compileError;
  String? _saveError;
  bool _previewEnabled = true;
  bool _compiling = true;
  bool _closing = false;
  Completer<void>? _libraryWrite;
  bool get _busy => _closing || _libraryWrite != null;

  @override
  void initState() {
    super.initState();
    widget.window.onClose(_cancel);
  }

  void _loadSource(String source) {
    _text.load(source);
    _edit(source);
  }

  void _restoreEdit({bool redo = false}) {
    if (_busy) return;
    final changed = redo ? _text.redo() : _text.undo();
    if (changed) _edit(_text.text);
  }

  void _edit(String value) {
    setState(() => _saveError = null);
    final key = shaderCompileKey(value);
    if (key == _pendingKey) return;
    _debounce?.cancel();
    _pendingKey = null;
    if (key == _previewKey) return;

    _pendingKey = key;
    _debounce = Timer(const Duration(milliseconds: 400), () {
      setState(() {
        _pendingKey = null;
        _previewKey = key;
        // Include the latest formatting in compiler diagnostics.
        _source = _text.text;
        _compiling = true;
        _compileError = null;
      });
    });
  }

  void _insertNewline() => _updateCode(insertShaderNewline(_text.value));

  void _indent({required bool outdent}) =>
      _updateCode(indentShader(_text.value, outdent: outdent));

  void _updateCode(TextEditingValue updated) {
    if (_busy || updated == _text.value) return;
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

  void _librarySaving(bool saving) {
    setState(() {
      if (saving) {
        _libraryWrite = Completer<void>();
      } else {
        _libraryWrite?.complete();
        _libraryWrite = null;
      }
    });
  }

  Future<void> _cancel() => _close();

  Future<void> _apply(String? source) => _close(apply: true, shader: source);

  Future<bool> _rememberSession() async {
    try {
      // The preview source may still be waiting for its compile debounce.
      await widget.library.saveSession((
        selected: _savedShaders.currentState?.selected,
        source: _text.text,
      ));
      return true;
    } catch (error) {
      final context = _savedShaders.currentContext;
      if (context == null || !context.mounted) return false;
      return await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Could not remember your edits'),
              content: Text(
                'These edits may be lost when you close the editor.\n\n$error',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Keep editing'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Continue anyway'),
                ),
              ],
            ),
          ) ??
          false;
    }
  }

  Future<void> _close({bool apply = false, String? shader}) async {
    if (_closing) return;
    setState(() => _closing = true);
    try {
      // A library write can change the selected name before close.
      final write = _libraryWrite;
      if (write != null) await write.future;
      if (!mounted) return;
      if (!await _rememberSession()) {
        if (mounted) setState(() => _closing = false);
        return;
      }
      if (apply) {
        await widget.store.save(widget.store.current.withShader(shader));
      }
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
          contentPadding: EdgeInsets.symmetric(horizontal: 8),
          dense: true,
          visualDensity: VisualDensity.compact,
          title: const Text('Enable preview', style: TextStyle(fontSize: 12)),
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
    final pending = _compiling || _pendingKey != null;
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
              onSelected: (name) => _updateCode(
                TextEditingValue(
                  text: shaderExamples[name]!,
                  selection: const TextSelection.collapsed(offset: 0),
                ),
              ),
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
              const SingleActivator(LogicalKeyboardKey.enter): _insertNewline,
              const SingleActivator(LogicalKeyboardKey.numpadEnter):
                  _insertNewline,
              const SingleActivator(LogicalKeyboardKey.enter, shift: true):
                  _insertNewline,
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
                  : () => _apply(_text.text),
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
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _cancel,
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
            _restoreEdit,
        const SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          shift: true,
        ): () =>
            _restoreEdit(redo: true),
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): () =>
            _restoreEdit(redo: true),
        const SingleActivator(
          LogicalKeyboardKey.keyS,
          control: true,
          includeRepeats: false,
        ): () {
          if (!_busy) _savedShaders.currentState?.saveSelected();
        },
      },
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
                      key: _savedShaders,
                      store: widget.library,
                      initialSelection: widget.initialSession?.selected,
                      initialSource: _initialSource,
                      code: _text,
                      enabled: !_busy,
                      onSaving: _librarySaving,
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
