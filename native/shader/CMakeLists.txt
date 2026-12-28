cmake_minimum_required(VERSION 3.14)
project(rec_shader LANGUAGES C CXX)

# GLFW also ships the GLAD loader for desktop OpenGL 3.3.
include(FetchContent)
set(GLFW_BUILD_DOCS OFF)
set(GLFW_BUILD_EXAMPLES OFF)
set(GLFW_BUILD_TESTS OFF)
set(GLFW_INSTALL OFF)
if(UNIX)
  set(GLFW_BUILD_WAYLAND OFF)
endif()
if(POLICY CMP0135)
  cmake_policy(SET CMP0135 NEW)
endif()
FetchContent_Declare(glfw
  URL https://codeload.github.com/glfw/glfw/zip/refs/tags/3.4
  URL_HASH SHA256=a133ddc3d3c66143eba9035621db8e0bcf34dba1ee9514a9e23e96afd39fd57a
)
FetchContent_MakeAvailable(glfw)

add_executable(rec_shader main.cpp)
target_compile_features(rec_shader PRIVATE cxx_std_17)
target_include_directories(rec_shader PRIVATE "${glfw_SOURCE_DIR}/deps")
target_link_libraries(rec_shader PRIVATE glfw)
install(FILES "${glfw_SOURCE_DIR}/LICENSE.md" DESTINATION tools/glfw COMPONENT Runtime)
