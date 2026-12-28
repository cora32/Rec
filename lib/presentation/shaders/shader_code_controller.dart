import 'package:flutter/widgets.dart';

/// Keep a bounded history for the current shader. The editor also changes
/// text programmatically (Tab, Enter, examples), sometimes in quick succession.
class ShaderCodeController extends TextEditingController {
  ShaderCodeController(String source) : super.fromValue(_start(source));

  static TextEditingValue _start(String source) => TextEditingValue(
    text: source,
    selection: const TextSelection.collapsed(offset: 0),
  );

  static const _historyLimit = 100;
  final _past = <TextEditingValue>[];
  final _future = <TextEditingValue>[];

  @override
  set value(TextEditingValue next) {
    final current = value;
    if (current.text != next.text && current.composing.isCollapsed) {
      if (_past.length == _historyLimit) _past.removeAt(0);
      _past.add(current);
      _future.clear();
    }
    super.value = next;
  }

  void load(String source) {
    _past.clear();
    _future.clear();
    super.value = _start(source);
  }

  bool undo() => _restore(_past, _future);
  bool redo() => _restore(_future, _past);

  bool _restore(List<TextEditingValue> from, List<TextEditingValue> to) {
    if (from.isEmpty) return false;
    to.add(value.copyWith(composing: TextRange.empty));
    super.value = from.removeLast();
    return true;
  }
}
