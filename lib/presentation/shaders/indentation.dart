import 'dart:math';

import 'package:flutter/services.dart';

const _indent = '    ';

int _lineStart(String text, int offset) =>
    offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;

/// Read indentation at the current caret so moving between lines, undoing
/// changes, or opening an older shader always uses the right level.
TextEditingValue insertShaderNewline(TextEditingValue value) {
  final selection = value.selection;
  if (!selection.isValid) return value;

  final start = _lineStart(value.text, selection.start);
  var columns = 0;
  for (var i = start; i < selection.start; i++) {
    final char = value.text[i];
    if (char == ' ') {
      columns++;
    } else if (char == '\t') {
      // Shaders written by older versions can contain literal tabs.
      columns += _indent.length;
    } else {
      break;
    }
  }
  final levels = (columns / _indent.length).round();
  final insertion = '\n${_indent * levels}';
  return TextEditingValue(
    text: value.text.replaceRange(selection.start, selection.end, insertion),
    selection: TextSelection.collapsed(
      offset: selection.start + insertion.length,
    ),
  );
}

/// Tab inserts at a caret. A selection targets complete lines, excluding
/// the next line when the selection ends exactly at its start.
TextEditingValue indentShader(TextEditingValue value, {required bool outdent}) {
  final selection = value.selection;
  final text = value.text;
  if (!selection.isValid) return value;
  if (!outdent && selection.isCollapsed) {
    return value.replaced(selection, _indent);
  }

  final first = _lineStart(text, selection.start);
  final buffer = StringBuffer(text.substring(0, first));
  var start = selection.start;
  var end = selection.end;
  var cursor = first;
  do {
    final newline = text.indexOf('\n', cursor);
    final next = newline == -1 ? text.length : newline + 1;
    final line = text.substring(cursor, next);
    final edited = outdent
        ? line.replaceFirst(RegExp(r'^(?:\t| {1,4})'), '')
        : '$_indent$line';
    final delta = edited.length - line.length;
    if (cursor == first) start = max(cursor, start + delta);
    end = max(buffer.length, end + delta);
    buffer.write(edited);
    cursor = next;
  } while (cursor < selection.end);
  buffer.write(text.substring(cursor));

  final forward = selection.baseOffset <= selection.extentOffset;
  return TextEditingValue(
    text: buffer.toString(),
    selection: selection.copyWith(
      baseOffset: forward ? start : end,
      extentOffset: forward ? end : start,
    ),
  );
}
