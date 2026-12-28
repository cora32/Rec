import 'dart:convert';
import 'dart:io';

/// The editor buffer can be empty or invalid and is never applied implicitly.
typedef ShaderSession = ({String? selected, String source});

/// Saved drafts are independent of the shader currently applied to recordings.
class ShaderLibraryStore {
  const ShaderLibraryStore(this.file);
  final File file;

  Future<Map<String, String>> load() async {
    if (!await file.exists()) return {};
    final data = jsonDecode(await file.readAsString());
    if (data is! Map<String, dynamic> ||
        data.values.any((source) => source is! String)) {
      throw const FormatException('Invalid saved shader library.');
    }
    return Map<String, String>.from(data);
  }

  File get _sessionFile => File('${file.parent.path}/shader-session.json');

  Future<ShaderSession?> loadSession() async {
    try {
      if (!await _sessionFile.exists()) return null;
      final data = jsonDecode(await _sessionFile.readAsString());
      if (data case {'source': String source}) {
        final selected = data['selected'];
        return (selected: selected is String ? selected : null, source: source);
      }
    } on FormatException {
      // A damaged session must not prevent opening the shader library.
    } on FileSystemException {
      // Fall back to the applied shader if recovery data is unavailable.
    }
    return null;
  }

  Future<void> saveSession(ShaderSession session) => _write(_sessionFile, {
    'source': session.source,
    if (session.selected != null) 'selected': session.selected,
  });

  Future<void> save(Map<String, String> shaders) => _write(file, shaders);

  static Future<void> _write(File file, Map<String, String?> data) async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(file.path);
  }
}
