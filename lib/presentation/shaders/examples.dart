const shaderExamples = {
  'Monochrome': '''void mainImage(out vec4 color, in vec2 pixel) {
    vec2 uv = pixel / iResolution.xy;
    vec3 rgb = texture(iChannel0, uv).rgb;
    float gray = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
    color = vec4(vec3(gray), 1.0);
}''',
  'Scanlines': '''void mainImage(out vec4 color, in vec2 pixel) {
    vec2 uv = pixel / iResolution.xy;
    vec3 rgb = texture(iChannel0, uv).rgb;
    float wave = sin(uv.y * 520.0 - iTime * 5.0);
    color = vec4(rgb * (0.9 + wave * 0.1), 1.0);
}''',
  'Original': '''void mainImage(out vec4 color, in vec2 pixel) {
    vec2 uv = pixel / iResolution.xy;
    color = texture(iChannel0, uv);
}''',
};
