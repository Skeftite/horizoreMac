cmake_minimum_required(VERSION 3.16)
project(HorizoreCore VERSION 1.8.1 LANGUAGES CXX)

# The shared core of Horizore (macOS app, Windows app...). Plain C++17, no platform code.
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE Release)
endif()

add_library(horizore_core STATIC
  src/wormhole.cpp
  src/objects.cpp
  src/camera.cpp
  src/model.cpp
  src/project.cpp
  src/version.cpp
  src/c_api.cpp)
target_include_directories(horizore_core PUBLIC include PRIVATE third_party)
if(MSVC)
  target_compile_options(horizore_core PRIVATE /W4 /utf-8)
else()
  target_compile_options(horizore_core PRIVATE -Wall -Wextra -Wpedantic)
endif()

enable_testing()
add_executable(core_tests tests/core_tests.cpp tests/c_api_tests.cpp tests/golden_tests.cpp)
target_link_libraries(core_tests PRIVATE horizore_core)
add_test(NAME core_tests COMMAND core_tests)
