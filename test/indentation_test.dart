import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rec/presentation/shaders/indentation.dart';

void main() {
  TextEditingValue atEnd(String text) => TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  test('Enter rounds leading spaces to four-column levels, with ties up', () {
    for (final entry in {
      0: 0,
      1: 0,
      2: 4,
      4: 4,
      5: 4,
      6: 8,
      7: 8,
      8: 8,
      13: 12,
    }.entries) {
      final line = '${' ' * entry.key}value = 1.0;  ';
      expect(
        insertShaderNewline(atEnd(line)),
        atEnd('$line\n${' ' * entry.value}'),
      );
    }
  });

  test(
    'Enter keeps indentation through blank lines and converts legacy tabs',
    () {
      final first = insertShaderNewline(atEnd('\t   code'));
      expect(first, atEnd('\t   code\n        '));
      expect(
        insertShaderNewline(first),
        atEnd('\t   code\n        \n        '),
      );
      expect(insertShaderNewline(atEnd('')), atEnd('\n'));
    },
  );

  test(
    'Enter replaces the selection and leaves the caret before the suffix',
    () {
      const value = TextEditingValue(
        text: '    a + b',
        selection: TextSelection(baseOffset: 8, extentOffset: 5),
      );
      expect(
        insertShaderNewline(value),
        const TextEditingValue(
          text: '    a\n    b',
          selection: TextSelection.collapsed(offset: 10),
        ),
      );
    },
  );

  test('Shift+Tab removes a four-space level or a legacy tab', () {
    for (final prefix in ['    ', '\t', '  ']) {
      expect(indentShader(atEnd('$prefix();'), outdent: true), atEnd('();'));
    }
  });
}
