import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../domain/capture_region.dart';
import '../../domain/recording_config.dart';
import '../../infrastructure/settings_store.dart';
import 'selection_painter.dart';

String estimatedRate(
  VideoQuality quality,
  int width,
  int height,
  int fps, {
  required bool recordAudio,
}) {
  final audio = recordAudio ? RecordingSettings.audioBitrate : 0;
  final rate = (quality.bitrate(width, height, fps) + audio) / 8000000;
  return '≈ ${rate.toStringAsFixed(rate < 0.1 ? 3 : 2)} MB/s';
}

class ConfigurationPanel extends StatefulWidget {
  const ConfigurationPanel({
    super.key,
    required this.store,
    required this.screen,
    required this.fps,
    required this.buildLabel,
    required this.onClose,
  });
  final SettingsStore store;
  final Pixel screen;
  final int fps;
  final Future<String?> buildLabel;
  final VoidCallback onClose;

  @override
  State<ConfigurationPanel> createState() => _ConfigurationPanelState();
}

class _ConfigurationPanelState extends State<ConfigurationPanel> {
  final _form = GlobalKey<FormState>();
  late final _finished = TextEditingController(
    text: widget.store.current.finished,
  );
  late final _segments = TextEditingController(
    text: widget.store.current.segments,
  );
  late bool _recordAudio = widget.store.current.recordAudio;
  late bool _autoOpen = widget.store.current.autoOpen;
  late VideoQuality _quality = widget.store.current.quality;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _finished.dispose();
    _segments.dispose();
    super.dispose();
  }

  Future<void> _browse(TextEditingController field) async {
    try {
      final folder = await getDirectoryPath(
        initialDirectory: field.text.trim(),
        confirmButtonText: 'Select folder',
      );
      if (mounted && folder != null) field.text = folder;
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message ?? 'Could not open the folder picker.');
    }
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.save(
        RecordingSettings(
          finished: p.normalize(_finished.text.trim()),
          segments: p.normalize(_segments.text.trim()),
          autoOpen: _autoOpen,
          recordAudio: _recordAudio,
          quality: _quality,
          shader: widget.store.current.shader,
        ),
      );
      if (mounted) widget.onClose();
    } on FileSystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            'Cannot write to ${e.path}. ${e.osError?.message ?? e.message}';
        _busy = false;
      });
    }
  }

  Widget _folder(String label, TextEditingController field) => TextFormField(
    controller: field,
    enabled: !_busy,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      suffixIcon: IconButton(
        tooltip: 'Browse for ${label.toLowerCase()}',
        icon: const Icon(Icons.folder_open_outlined),
        onPressed: _busy ? null : () => _browse(field),
      ),
    ),
    validator: (text) => p.isAbsolute(text?.trim() ?? '')
        ? null
        : 'Enter an absolute folder path',
  );

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (_, event) {
      if (event.logicalKey != LogicalKeyboardKey.escape) {
        return KeyEventResult.ignored;
      }
      if (event is KeyDownEvent && !_busy) widget.onClose();
      return KeyEventResult.handled;
    },
    child: Material(
      color: panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Colors.white12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Configuration',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 22),
              _folder('Finished recordings', _finished),
              const SizedBox(height: 18),
              _folder('Temporary segments', _segments),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(child: Text('Video quality')),
                  Text(
                    '${_quality.level} / ${VideoQuality.maxLevel}',
                    style: const TextStyle(color: accent),
                  ),
                ],
              ),
              Row(
                children: [
                  const Text('Lowest'),
                  Expanded(
                    child: Slider(
                      activeColor: accent,
                      max: VideoQuality.maxLevel.toDouble(),
                      divisions: VideoQuality.maxLevel,
                      value: _quality.level.toDouble(),
                      onChanged: _busy
                          ? null
                          : (value) => setState(
                              () => _quality = VideoQuality(value.round()),
                            ),
                    ),
                  ),
                  const Text('Highest'),
                ],
              ),
              Text(
                '${estimatedRate(_quality, widget.screen.x, widget.screen.y, widget.fps, recordAudio: _recordAudio)} '
                'at ${widget.screen.x} × ${widget.screen.y} · varies with content',
                style: const TextStyle(fontSize: 13, color: Colors.white70),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Record audio'),
                subtitle: const Text(
                  'System sound from the default playback device',
                ),
                activeThumbColor: accent,
                value: _recordAudio,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _recordAudio = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Open folder after saving'),
                activeThumbColor: accent,
                value: _autoOpen,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _autoOpen = value),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFFF9A88)),
                  ),
                ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: FutureBuilder<String?>(
                      future: widget.buildLabel,
                      builder: (_, snapshot) => Text(
                        snapshot.data ?? '',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white60,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : widget.onClose,
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: panel,
                    ),
                    onPressed: _busy ? null : _save,
                    child: Text(_busy ? 'Saving…' : 'Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
