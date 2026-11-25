#!/usr/bin/env bash
set -euo pipefail

# Builds LuaJIT v2.1 (ROLLING, GC64/FR2 on 64-bit) as static libraries for Android
# and installs them + headers into love-android/love/src/jni/LuaJIT-2.1.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LUAJIT_SRC="${LUAJIT_SRC:-/home/antigravity/build/LuaJIT}"
LOVE_LUAJIT_DIR="${REPO_ROOT}/love-android/love/src/jni/LuaJIT-2.1"
ANDROID_HOME="${ANDROID_HOME:-/opt/android-sdk}"
NDK_DIR="${NDK_DIR:-${ANDROID_HOME}/ndk/21.3.6528147}"
TOOLCHAIN="${NDK_DIR}/toolchains/llvm/prebuilt/linux-x86_64/bin"

if [[ ! -d "${TOOLCHAIN}" ]]; then
  echo "ERROR: NDK toolchain not found at ${TOOLCHAIN}" >&2
  exit 1
fi

if [[ ! -d "${LUAJIT_SRC}" ]]; then
  echo "Cloning LuaJIT v2.1 into ${LUAJIT_SRC}..."
  mkdir -p "$(dirname "${LUAJIT_SRC}")"
  git clone --branch v2.1 --depth 1 https://github.com/LuaJIT/LuaJIT.git "${LUAJIT_SRC}"
fi

if [[ ! -d "${LOVE_LUAJIT_DIR}" ]]; then
  echo "ERROR: love-android submodule not initialized at ${LOVE_LUAJIT_DIR}" >&2
  exit 1
fi

JOBS="$(nproc)"

build_abi() {
  local abi="$1"
  local host_cc="$2"
  local cross="$3"
  local clang_cc="$4"

  echo "=== Building LuaJIT v2.1 for ${abi} ==="
  make -C "${LUAJIT_SRC}/src" clean
  make -C "${LUAJIT_SRC}/src" -j"${JOBS}" \
    BUILDMODE=static \
    TARGET_SYS=Linux \
    HOST_CC="${host_cc}" \
    CROSS="${cross}" \
    STATIC_CC="${clang_cc} -fPIC" \
    DYNAMIC_CC="${clang_cc} -fPIC" \
    TARGET_LD="${clang_cc}" \
    TARGET_AR="${cross}ar rcus" \
    TARGET_STRIP="${cross}strip" \
    libluajit.a

  mkdir -p "${LOVE_LUAJIT_DIR}/android/${abi}"
  cp -f "${LUAJIT_SRC}/src/libluajit.a" "${LOVE_LUAJIT_DIR}/android/${abi}/libluajit.a"
  echo "Installed ${LOVE_LUAJIT_DIR}/android/${abi}/libluajit.a"
}

# arm64-v8a: API 21 (GC64 / FR2 enabled by default on aarch64)
build_abi "arm64-v8a" \
  "gcc -m64" \
  "${TOOLCHAIN}/aarch64-linux-android-" \
  "${TOOLCHAIN}/aarch64-linux-android21-clang"

# armeabi-v7a: API 16 (avoids mmap64/sigemptyset link issues on minSdk 16)
build_abi "armeabi-v7a" \
  "gcc -m32" \
  "${TOOLCHAIN}/arm-linux-androideabi-" \
  "${TOOLCHAIN}/armv7a-linux-androideabi16-clang"

# x86_64: API 21 (used by love-android debug build)
build_abi "x86_64" \
  "gcc -m64" \
  "${TOOLCHAIN}/x86_64-linux-android-" \
  "${TOOLCHAIN}/x86_64-linux-android21-clang"

echo "=== Copying LuaJIT public headers into ${LOVE_LUAJIT_DIR}/src ==="
# Ensure luajit.h is generated
make -C "${LUAJIT_SRC}/src" luajit.h
for hdr in lua.h luaconf.h lualib.h lauxlib.h luajit.h lua.hpp; do
  cp -f "${LUAJIT_SRC}/src/${hdr}" "${LOVE_LUAJIT_DIR}/src/${hdr}"
done

echo "Done! LuaJIT v2.1 libraries and headers updated."
