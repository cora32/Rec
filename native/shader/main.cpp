// One private OpenGL context per process. A bad shader cannot take down
// the Flutter engine or change its graphics state.
#define GLAD_GL_IMPLEMENTATION
#include <glad/gl.h>
#define GLFW_INCLUDE_NONE
#include <GLFW/glfw3.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <stdexcept>
#include <string>
#include <vector>

#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif

namespace {
const char* kVertex = R"(#version 330 core
void main() {
  vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
)";

const char* kHeader = R"(#version 330 core
uniform sampler2D iChannel0;
uniform vec3 iResolution;
uniform float iTime;
uniform float iTimeDelta;
uniform int iFrame;
out vec4 recColor;
#line 1
)";

const char* kFooter = R"(
void main() {
  mainImage(recColor, gl_FragCoord.xy);
  recColor.a = 1.0;
}
)";

GLuint Compile(GLenum type, const std::string& source) {
  const char* text = source.c_str();
  GLuint shader = glCreateShader(type);
  glShaderSource(shader, 1, &text, nullptr);
  glCompileShader(shader);
  GLint ok;
  glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
  if (!ok) {
    char log[8192]{};
    glGetShaderInfoLog(shader, sizeof(log), nullptr, log);
    throw std::runtime_error(log);
  }
  return shader;
}

GLuint CreateProgram(const std::string& source) {
  GLuint program = glCreateProgram();
  glAttachShader(program, Compile(GL_VERTEX_SHADER, kVertex));
  glAttachShader(program, Compile(GL_FRAGMENT_SHADER, kHeader + source + kFooter));
  glLinkProgram(program);
  GLint ok;
  glGetProgramiv(program, GL_LINK_STATUS, &ok);
  if (!ok) {
    char log[8192]{};
    glGetProgramInfoLog(program, sizeof(log), nullptr, log);
    throw std::runtime_error(log);
  }
  glUseProgram(program);
  return program;
}

void PrepareSurface(int width, int height) {
  // Use a fixed-size hidden window and a separate RGBA framebuffer. The
  // framebuffer dimensions are independent of the window manager and DPI.
  GLuint vao, buffer, target, texture;
  glGenVertexArrays(1, &vao);
  glBindVertexArray(vao);
  glGenFramebuffers(1, &buffer);
  glBindFramebuffer(GL_FRAMEBUFFER, buffer);
  glGenRenderbuffers(1, &target);
  glBindRenderbuffer(GL_RENDERBUFFER, target);
  glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, width, height);
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, target);
  if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
    throw std::runtime_error("The GPU cannot render a frame of this size.");
  glViewport(0, 0, width, height);
  glGenTextures(1, &texture);
  glBindTexture(GL_TEXTURE_2D, texture);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
  glDisable(GL_DITHER);
}

void FlipRows(std::vector<uint32_t>& pixels, int width, int height) {
  for (int y = 0; y < height / 2; ++y) {
    auto row = pixels.begin() + y * width;
    std::swap_ranges(row, row + width, pixels.begin() + (height - 1 - y) * width);
  }
}

// Input begins with a little-endian uint32 byte count followed by UTF-8
// source. Preview frames also carry a uint32 timeline index so dropped
// frames don't slow down animated effects. Export uses consecutive frames.
void Run(int width, int height, int fps, bool preview) {
  uint32_t length;
  if (fread(&length, sizeof(length), 1, stdin) != 1 || !length || length > 1024 * 1024)
    throw std::runtime_error("Enter a shader of up to 1 MiB.");
  std::string source(length, '\0');
  if (fread(source.data(), 1, length, stdin) != length || source.find('\0') != std::string::npos)
    throw std::runtime_error("Invalid shader source.");
  GLuint program = CreateProgram(source);
  PrepareSurface(width, height);
  glUniform1i(glGetUniformLocation(program, "iChannel0"), 0);
  glUniform3f(glGetUniformLocation(program, "iResolution"), float(width), float(height), 1.f);
  glUniform1f(glGetUniformLocation(program, "iTimeDelta"), 1.f / fps);
  const GLint time = glGetUniformLocation(program, "iTime");
  const GLint frame = glGetUniformLocation(program, "iFrame");
  std::vector<uint32_t> pixels(size_t(width) * height);
  const auto bytes = pixels.size() * sizeof(uint32_t);
  if (glGetError() != GL_NO_ERROR) throw std::runtime_error("OpenGL setup failed.");
  fputs("READY\n", stderr);
  fflush(stderr);
  for (uint32_t index = 0;; ++index) {
    if (preview && fread(&index, sizeof(index), 1, stdin) != 1) break;
    const size_t count = fread(pixels.data(), 1, bytes, stdin);
    if (count == 0 && !preview && feof(stdin)) break;
    if (count != bytes) throw std::runtime_error("Incomplete input frame.");
    // Pipes use top-down RGBA. Shadertoy coordinates start at bottom left.
    FlipRows(pixels, width, height);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, pixels.data());
    glUniform1f(time, float(index) / fps);
    glUniform1i(frame, static_cast<int>(index));
    glClear(GL_COLOR_BUFFER_BIT);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, pixels.data());
    if (glGetError() != GL_NO_ERROR) throw std::runtime_error("OpenGL failed to render the frame.");
    FlipRows(pixels, width, height);
    if (fwrite(pixels.data(), 1, bytes, stdout) != bytes || fflush(stdout) != 0)
      throw std::runtime_error("Could not write the rendered frame.");
    glfwPollEvents();
  }
}
}  // namespace

int main(int argc, char** argv) {
#ifdef _WIN32
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stdout), _O_BINARY);
#endif
  if (argc != 4 && argc != 5) return 1;
  const int width = atoi(argv[1]), height = atoi(argv[2]), fps = atoi(argv[3]);
  if (width < 1 || height < 1 || width > 16384 || height > 16384 || fps < 1) return 1;
  glfwSetErrorCallback([](int, const char* text) { fprintf(stderr, "%s\n", text); });
  if (!glfwInit()) return 1;
  int status = 0;
  try {
    glfwWindowHint(GLFW_VISIBLE, GLFW_FALSE);
    glfwWindowHint(GLFW_CONTEXT_VERSION_MAJOR, 3);
    glfwWindowHint(GLFW_CONTEXT_VERSION_MINOR, 3);
    glfwWindowHint(GLFW_OPENGL_PROFILE, GLFW_OPENGL_CORE_PROFILE);
    auto window = glfwCreateWindow(16, 16, "Rec shader", nullptr, nullptr);
    if (!window) throw std::runtime_error("Shaders require OpenGL 3.3.");
    glfwMakeContextCurrent(window);
    if (!gladLoadGL(glfwGetProcAddress)) throw std::runtime_error("Cannot load OpenGL.");
    Run(width, height, fps, argc == 5);
  } catch (const std::exception& error) {
    fprintf(stderr, "%s\n", error.what());
    status = 1;
  }
  // Destroying the only context also frees the GL resources it owns.
  glfwTerminate();
  return status;
}
