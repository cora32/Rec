import 'package:material_ui/material_ui.dart';

import '../../infrastructure/shader_library_store.dart';
import '../selection/selection_painter.dart';

class SavedShaders extends StatefulWidget {
  const SavedShaders({
    required this.store,
    required this.code,
    required this.initialSource,
    this.initialSelection,
    required this.onLoad,
    required this.onSaving,
    required this.enabled,
    super.key,
  });

  final ShaderLibraryStore store;
  final TextEditingController code;
  final String initialSource;
  final String? initialSelection;
  String get source => code.text;
  final ValueChanged<String> onLoad;
  final ValueChanged<bool> onSaving;
  final bool enabled;

  @override
  State<SavedShaders> createState() => SavedShadersState();
}

class SavedShadersState extends State<SavedShaders> {
  Map<String, String>? _shaders;
  static const _rowHeight = 44.0;
  final _scroll = ScrollController();
  String? _selected;
  String? get selected => _selected;
  String? _loadError;
  late String _baseline;

  @override
  void initState() {
    super.initState();
    _baseline = widget.initialSource;
    _selected = widget.initialSelection;
    _load();
  }

  Future<void> _load() async {
    try {
      final shaders = await widget.store.load();
      if (!mounted) return;
      final name = _selected;
      setState(() {
        _shaders = shaders;
        if (name != null && shaders.containsKey(name)) {
          _baseline = shaders[name]!;
        } else {
          _selected = null;
        }
      });
      if (_selected != null) {
        final index = shaders.keys.toList().indexOf(_selected!);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scroll.hasClients) return;
          final position = _scroll.position;
          if ((index + 1) * _rowHeight > position.viewportDimension) {
            _scroll.jumpTo(
              (index * _rowHeight).clamp(0.0, position.maxScrollExtent),
            );
          }
        });
      }
    } catch (e) {
      // Never overwrite an unreadable library with an empty one.
      if (mounted) {
        setState(() => _loadError = 'Could not load saved shaders.\n$e');
      }
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool get _canSave =>
      widget.enabled &&
      _shaders != null &&
      _selected != null &&
      widget.source != _baseline;

  Future<void> saveSelected() async {
    if (!_canSave) return;
    final name = _selected!;
    await _write({..._shaders!, name: widget.source}, name);
  }

  Future<void> _write(Map<String, String> shaders, String? selected) async {
    widget.onSaving(true);
    try {
      await widget.store.save(shaders);
      if (!mounted) return;
      setState(() {
        _shaders = shaders;
        _selected = selected;
        if (selected != null) _baseline = shaders[selected]!;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save shaders. $e')));
      }
    } finally {
      if (mounted) widget.onSaving(false);
    }
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _select(String name) async {
    if (name == _selected) return;
    final source = _shaders![name]!;
    if (widget.source != _baseline &&
        widget.source != source &&
        !await _confirm(
          'Discard edits?',
          'Loading “$name” will replace your unsaved code.',
          'Discard',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _selected = name;
      _baseline = source;
    });
    widget.onLoad(source);
  }

  Future<void> _remove(String name) async {
    final confirmed = await _confirm(
      'Remove shader?',
      'Remove “$name” from saved shaders?',
      'Remove',
    );
    if (!confirmed || !mounted) return;
    await _write(
      {..._shaders!}..remove(name),
      _selected == name ? null : _selected,
    );
  }

  Future<void> _nameShader([String? previous]) async {
    final shaders = _shaders!;
    final name = await showDialog<String>(
      context: context,
      builder: (_) =>
          _ShaderNameDialog(names: shaders.keys, previous: previous),
    );
    if (name == null || name == previous || !mounted) return;
    if (previous == null) {
      await _write({name: widget.source, ...shaders}, name);
    } else {
      // Renaming must preserve the saved code, even if the editor has a draft.
      await _write({
        for (final entry in shaders.entries)
          (entry.key == previous ? name : entry.key): entry.value,
      }, _selected == previous ? name : _selected);
    }
  }

  Widget _entry(String name) {
    final selected = _selected == name;
    Widget action(String label, IconData icon, VoidCallback callback) =>
        IconButton(
          tooltip: '$label $name',
          icon: Icon(icon, size: 16),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 30, height: 32),
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: widget.enabled ? callback : null,
        );
    return Material(
      color: selected ? const Color(0xFF173B37) : Colors.transparent,
      child: InkWell(
        onTap: widget.enabled ? () => _select(name) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 5, 4, 5),
          child: Row(
            children: [
              if (selected && widget.source != _baseline)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Tooltip(
                    message: 'Unsaved edits',
                    child: Icon(Icons.circle, size: 7, color: accent),
                  ),
                ),
              Expanded(
                child: Tooltip(
                  message: name,
                  child: Text(
                    name,
                    style: TextStyle(
                      fontSize: 14,
                      color: selected ? accent : Colors.white,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              action('Rename', Icons.edit_outlined, () => _nameShader(name)),
              action('Remove', Icons.delete_outline, () => _remove(name)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list() {
    final shaders = _shaders;
    if (_loadError != null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Text(
          _loadError!,
          style: const TextStyle(color: Color(0xFFFFA190)),
        ),
      );
    }
    if (shaders == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (shaders.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'No saved shaders yet',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Colors.white60),
          ),
        ),
      );
    }
    final names = shaders.keys.toList();
    return ListView.builder(
      itemExtent: _rowHeight,
      controller: _scroll,
      itemCount: names.length,
      itemBuilder: (_, index) => _entry(names[index]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled && _shaders != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(
          height: 48,
          child: Row(
            children: [
              Icon(Icons.bookmarks_outlined, size: 18, color: accent),
              SizedBox(width: 10),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Saved shaders',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: const Color(0xFF080D11),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white24),
            ),
            child: _list(),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              flex: 6,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: enabled ? _nameShader : null,
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Save new'),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: FilledButton.tonal(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: _canSave ? saveSelected : null,
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Save'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ShaderNameDialog extends StatefulWidget {
  const _ShaderNameDialog({required this.names, this.previous});
  final Iterable<String> names;
  final String? previous;

  @override
  State<_ShaderNameDialog> createState() => _ShaderNameDialogState();
}

class _ShaderNameDialogState extends State<_ShaderNameDialog> {
  late String _name = widget.previous ?? '';
  String? _error;

  void _submit() {
    final name = _name.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name');
    } else if (widget.names.any(
      (other) =>
          other != widget.previous && other.toLowerCase() == name.toLowerCase(),
    )) {
      setState(() => _error = 'A shader with this name already exists');
    } else {
      Navigator.pop(context, name);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.previous == null ? 'Save new shader' : 'Rename shader'),
    content: TextFormField(
      autofocus: true,
      initialValue: widget.previous,
      decoration: InputDecoration(labelText: 'Shader name', errorText: _error),
      onChanged: (value) => _name = value,
      onFieldSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(widget.previous == null ? 'Create' : 'Rename'),
      ),
    ],
  );
}
