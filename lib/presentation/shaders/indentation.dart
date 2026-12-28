import 'dart:math';

import 'package:flutter/services.dart';

/// Tab inserts at a caret. A selection targets complete lines, excluding
/// the next line when the selection ends exactly at its start.
TextEditingValue indentShader(TextEditingValue value, {required bool outdent}) {
  final selection = value.selection;
  final text = value.text;
  if (!selection.isValid) return value;
  if (!outdent && selection.isCollapsed) {
    return value.replaced(selection, '\t');
  }

  final first = selection.start == 0
      ? 0
      : text.lastIndexOf('\n', selection.start - 1) + 1;
  final buffer = StringBuffer(text.substring(0, first));
  var start = selection.start;
  var end = selection.end;
  var cursor = first;
  do {
    final newline = text.indexOf('\n', cursor);
    final next = newline == -1 ? text.length : newline + 1;
    final line = text.substring(cursor, next);
    // The built-in examples use four spaces per level.
    final edited = outdent
        ? line.replaceFirst(RegExp(r'^(?:\t| {1,4})'), '')
        : '\t$line';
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
