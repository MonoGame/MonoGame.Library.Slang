#!/usr/bin/env bash
# MonoGame - Copyright (C) MonoGame Foundation, Inc

set -euo pipefail

ROOT_DIR="$(pwd)"
PLATFORM_NAME="${1:-local}"
OS_ARCHS="${2:-}"

# The arguments for cmake.
CMAKE_ARGS=(
  -DSLANG_LIB_TYPE=STATIC
  -DSLANG_ENABLE_RELEASE_DEBUG_INFO=OFF
  -DSLANG_ENABLE_SLANG_LLVM=OFF
  -DSLANG_SLANG_LLVM_FLAVOR=DISABLE
  -DSLANG_ENABLE_SLANG_GLSLANG=OFF
  -DSLANG_ENABLE_DXIL=OFF
  #-DSLANG_ENABLE_SLANGC=OFF
  -DSLANG_ENABLE_SLANGD=OFF
  -DSLANG_ENABLE_SLANGRT=OFF
  -DSLANG_ENABLE_SLANGI=OFF
  -DSLANG_ENABLE_SLANG_RHI=OFF
  -DSLANG_ENABLE_GFX=OFF
  -DSLANG_ENABLE_REPLAYER=OFF
  -DSLANG_ENABLE_TESTS=OFF
  -DSLANG_ENABLE_EXAMPLES=OFF
  -DCMAKE_INSTALL_PREFIX="$ROOT_DIR/install"
)

# TODO: What about ARM on Windows?
if [[ -n "$OS_ARCHS" ]]; then
  CMAKE_ARGS+=(-DCMAKE_OSX_ARCHITECTURES="$OS_ARCHS")
fi

# Move to the slang folder.
pushd "$ROOT_DIR/slang" > /dev/null

if [[ "$OSTYPE" == "msys" || "$OSTYPE" == "cygwin" ]]; then

  # For Windows default to vs2026 if found, otherwise vs2022.
  VS_WHERE="/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe"
  VS_MAJOR=$("$VS_WHERE" -latest -property installationVersion 2>/dev/null | cut -d. -f1 || echo "17")
  
  if [[ "$VS_MAJOR" == "18" ]]; then
    VS_PRESET="vs2026"    
  else
    VS_PRESET="vs2022"
  fi
  
  echo "Using CMake with $VS_PRESET"
  cmake --preset "$VS_PRESET" "${CMAKE_ARGS[@]}" -DCMAKE_CXX_FLAGS_RELEASE="-MD -O1 -Ob1 -DNDEBUG"
  cmake --build --preset "${VS_PRESET}-release" --parallel
  
else
  # Mac and Linux
  cmake --preset default "${CMAKE_ARGS[@]}" -DCMAKE_CXX_FLAGS_RELEASE="-Os -DNDEBUG"
  cmake --build --preset release --parallel
fi

cmake --install build --config Release

# Clean the install to only include our required static libs and headers.
rm -rf "$ROOT_DIR/install/bin"
rm -rf "$ROOT_DIR/install/cmake"
rm -rf "$ROOT_DIR/install/share"
rm -rf "$ROOT_DIR/install/lib"
mkdir -p "$ROOT_DIR/install/lib/$PLATFORM_NAME"

REQUIRED_LIBS=(
  "slang-compiler"
  "compiler-core"
  "core"
  "miniz"
  "lz4"
)

for lib in "${REQUIRED_LIBS[@]}"; do
  if [[ "$OSTYPE" == "msys" || "$OSTYPE" == "cygwin" ]]; then
    find build -path "*/Release/*" -name "${lib}.lib" -exec cp {} "$ROOT_DIR/install/lib/$PLATFORM_NAME/" \;
  else
    find build -path "*/Release/*" -name "lib${lib}.a" -exec cp {} "$ROOT_DIR/install/lib/$PLATFORM_NAME/" \;
  fi
done

# Move back to the root folder.
popd > /dev/null