import 'dart:convert';
import 'dart:io';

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

  Future<void> save(Map<String, String> shaders) async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(shaders), flush: true);
    await temp.rename(file.path);
  }
}
