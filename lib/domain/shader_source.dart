import 'dart:convert';

const maxShaderSourceBytes = 1024 * 1024;

// Compare tokens, never send the comparison key to the compiler. In
// particular, "float x" and "floatx", or "+ +" and "++", must stay distinct.
final _tokens = RegExp(
  r'//[^\r\n]*|/\*[\s\S]*?(?:\*/|$)'
  r'|[a-zA-Z_][a-zA-Z_0-9]*'
  r'|(?:[0-9]|\.[0-9])(?:[eE][+-]|[a-zA-Z_0-9.])*'
  r'|<<=?|>>=?|\+\+|--|&&|\|\||\^\^|[+\-*/%<>=!&|^]='
  r'|[^ \t\r\n\f\v]',
);

String shaderCompileKey(String source) {
  // Formatting must not let a previously valid shader bypass the renderer
  // size limit. One UTF-16 code unit takes at most three bytes in UTF-8.
  if (source.length * 3 > maxShaderSourceBytes &&
      utf8.encode(source).length > maxShaderSourceBytes) {
    return 'oversized';
  }

  // A continuation or a line-number macro makes physical lines significant.
  if (source.contains('\\') || source.contains('__LINE__')) {
    return 'raw:$source';
  }

  // Keep directive boundaries and spacing inside macro definitions.
  if (source.contains('#')) {
    final lines = const LineSplitter()
        .convert(source)
        .map((line) => line.trim());
    return 'lines:${lines.where((line) => line.isNotEmpty).join('\n')}';
  }

  final key = StringBuffer('tokens:');
  for (final match in _tokens.allMatches(source)) {
    final token = match[0]!;
    if (token.startsWith('//')) continue;
    if (token.startsWith('/*') && token.endsWith('*/') && token.length >= 4) {
      continue;
    }
    key.writeln(token);
  }
  return key.toString();
}
