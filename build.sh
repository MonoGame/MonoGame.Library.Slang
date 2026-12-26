#!/usr/bin/env bash
# MonoGame - Copyright (C) MonoGame Foundation, Inc

set -euo pipefail

ROOT_DIR="$(pwd)"
PLATFORM_NAME="${1:-local}"
OS_ARCHS="${2:-}"

is_windows() { [[ "$OSTYPE" == "msys" || "$OSTYPE" == "cygwin" ]]; }

# Check the registry for the machines architecture.
host_is_arm64() 
{
  [[ "${RUNNER_ARCH:-}" == "ARM64" ]] && return 0
  local arch
  arch="$(MSYS_NO_PATHCONV=1 reg query "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" /v PROCESSOR_ARCHITECTURE 2>/dev/null | tr -d '\r' | awk '/PROCESSOR_ARCHITECTURE/ {print $NF}' || true)"
  [[ "$arch" == "ARM64" ]]
}

log() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }


# Catch any unexpected platform names.
case "$PLATFORM_NAME" in
  local|win-x64|win-arm64|linux-x64|linux-arm64|osx-universal) ;;
  *)
  die "Unknown platform name '$PLATFORM_NAME'. Expected one of: win-x64, win-arm64, linux-x64, linux-arm64, osx-universal, local."
  ;;
esac

# Windows must be built on Windows.
if [[ "$PLATFORM_NAME" == win-* ]] && ! is_windows; then
  die "'$PLATFORM_NAME' must be built on Windows."
fi

# Linux must be built on Linux with the correct matching architecture.
if [[ "$PLATFORM_NAME" == linux-* ]]; then
  [[ "$(uname -s)" == "Linux" ]] || die "'$PLATFORM_NAME' must be built on Linux."
  case "$PLATFORM_NAME:$(uname -m)" in
    linux-x64:x86_64|linux-arm64:aarch64|linux-arm64:arm64) ;;
    *) die "'$PLATFORM_NAME' must be built on a matching Linux machine." ;;
  esac
fi

log "Platform: $PLATFORM_NAME"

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

if [[ -n "$OS_ARCHS" ]]; then
  CMAKE_ARGS+=(-DCMAKE_OSX_ARCHITECTURES="$OS_ARCHS")
fi

# Move to the slang folder.
pushd "$ROOT_DIR/slang" > /dev/null

if is_windows; then

  # Slang can cross-compile, but it is simpler to build ARM64 on a ARM64 machine.
  VS_ARCH=x64
  if [[ "$PLATFORM_NAME" == "win-arm64" ]]; then
    VS_ARCH=ARM64
    if ! host_is_arm64; then
      die "win-arm64 should be built on an ARM64 windows machine."
    fi
  fi

  # Use the Slang preset matching the latest Visual Studio installed on the runner.
  VSWHERE="$(cygpath -u "$(printenv 'ProgramFiles(x86)' || echo 'C:\Program Files (x86)')")/Microsoft Visual Studio/Installer/vswhere.exe"
  [[ -f "$VSWHERE" ]] || die "vswhere.exe not found!!"
  VS_VERSION="$("$VSWHERE" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.CoreIde -property installationVersion | tr -d '\r')"
  case "${VS_VERSION%%.*}" in
    17) VS_PRESET="vs2022" ;;
    18) VS_PRESET="vs2026" ;;
    *)  die "Unsupported Visual Studio version '$VS_VERSION'." ;;
  esac
  log "VSPreset: $VS_PRESET ($VS_ARCH)"

  # We force the build to use the VS2022 toolset (v143), so that the libraries
  # can be linked by VS2022 as the MonoGame runners require.
  cmake --preset "$VS_PRESET" -A "$VS_ARCH" -T v143 "${CMAKE_ARGS[@]}" -DCMAKE_CXX_FLAGS_RELEASE="-MT -O1 -Ob1 -DNDEBUG"
  cmake --build --preset "$VS_PRESET-release" --parallel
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
  "cmark-gfm"
)

for lib in "${REQUIRED_LIBS[@]}"; do
  if is_windows; then
    find build -path "*/Release/*" -name "${lib}.lib" -exec cp {} "$ROOT_DIR/install/lib/$PLATFORM_NAME/" \;
  else
    find build -path "*/Release/*" -name "lib${lib}.a" -exec cp {} "$ROOT_DIR/install/lib/$PLATFORM_NAME/" \;
  fi
done

# Copy the licenses over too.
mkdir -p "$ROOT_DIR/install/LICENSES"
cp LICENSE "$ROOT_DIR/install/LICENSE"
cp -R LICENSES/. "$ROOT_DIR/install/LICENSES/"

# Move back to the root folder.
popd > /dev/null
