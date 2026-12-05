#!/bin/sh
# Builds the core and runs its tests with the compiler that comes with the system (no CMake needed):
#   ./build.sh          build + test
#   ./build.sh clean    remove the build folder
set -e
cd "$(dirname "$0")"
[ "$1" = clean ] && { rm -rf build; exit 0; }
mkdir -p build
CXX="${CXX:-c++}"
FLAGS="-std=c++17 -O2 -Wall -Wextra -Wpedantic -Iinclude -Ithird_party"
for f in src/*.cpp; do
  $CXX $FLAGS -c "$f" -o "build/$(basename "$f" .cpp).o" &
done
wait
$CXX $FLAGS tests/*.cpp build/*.o -o build/core_tests
./build/core_tests
