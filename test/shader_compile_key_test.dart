import 'package:flutter_test/flutter_test.dart';
import 'package:rec/domain/shader_source.dart';

void main() {
  test('spacing, line wrapping and comments leave the same shader tokens', () {
    const source = 'float x=1.0e-3+2.;';
    for (final formatted in [
      '\n\n\tfloat x=1.0e-3+2.;  \r\n   \n',
      'float    x = 1.0e-3 + 2. ;',
      'float\n x = 1.0e-3\n + 2.;',
      'float/* gap */x = 1.0e-3 // comment\n + 2.;',
    ]) {
      expect(shaderCompileKey(formatted), shaderCompileKey(source));
    }
  });

  test(
    'formatting that exceeds the renderer limit invalidates a cached result',
    () {
      const code = 'float x;';
      final padded = code.padRight(maxShaderSourceBytes + 1);
      expect(shaderCompileKey(padded), isNot(shaderCompileKey(code)));
    },
  );

  test('token boundaries, comments and directives can change the program', () {
    for (final (before, after) in [
      ('float x;', 'floatx;'),
      ('a + +b;', 'a++b;'),
      ('a << b;', 'a < < b;'),
      ('float x=.5;', 'float x=. 5;'),
      ('x = 1e-3;', 'x = 1e -3;'),
      ('// off\nx++;', '// off x++;'),
      ('x++;', '/* x++;'),
      ('#define F(x) x', '#define F (x) x'),
      ('#define N 2\nx++;', '#define N 2 x++;'),
      ('int n = __LINE__;', '\nint n = __LINE__;'),
    ]) {
      expect(
        shaderCompileKey(after),
        isNot(shaderCompileKey(before)),
        reason: after,
      );
    }
  });
}
