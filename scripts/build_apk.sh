#!/usr/bin/env bash
set -euo pipefail

# Builds the Intravenous Android APK using love-android 11.4 + LuaJIT 2.1.ROLLING.
# Usage:
#   ./scripts/build_apk.sh [normal|embed] [debug|release]
# Default: normal debug (assembleNormalNoRecordDebug)

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOVE_ANDROID_DIR="${REPO_ROOT}/love-android"
FLAVOR="${1:-normal}"
BUILD_TYPE="${2:-debug}"

export JAVA_HOME="${JDK17_HOME:-/usr/lib/jvm/java-17-openjdk-amd64}"
export ANDROID_HOME="${ANDROID_HOME:-/opt/android-sdk}"
export ANDROID_SDK_ROOT="${ANDROID_HOME}"
export PATH="${JAVA_HOME}/bin:${PATH}"

if [[ ! -d "${JAVA_HOME}" ]]; then
  echo "ERROR: JAVA_HOME (${JAVA_HOME}) does not exist. Install openjdk-17-jdk." >&2
  exit 1
fi

if [[ "${FLAVOR}" == "embed" ]]; then
  echo "=== Packaging launcher into game.love ==="
  mkdir -p "${LOVE_ANDROID_DIR}/app/src/embed/assets"
  rm -f "${LOVE_ANDROID_DIR}/app/src/embed/assets/game.love"
  (cd "${REPO_ROOT}/launcher" && zip -9 -r "${LOVE_ANDROID_DIR}/app/src/embed/assets/game.love" .)
  TASK_FLAVOR="EmbedNoRecord"
elif [[ "${FLAVOR}" == "normal" ]]; then
  TASK_FLAVOR="NormalNoRecord"
else
  echo "Unknown flavor: ${FLAVOR}. Use 'normal' or 'embed'." >&2
  exit 1
fi

if [[ "${BUILD_TYPE}" == "debug" ]]; then
  TASK_TYPE="Debug"
elif [[ "${BUILD_TYPE}" == "release" ]]; then
  TASK_TYPE="Release"
else
  echo "Unknown build type: ${BUILD_TYPE}. Use 'debug' or 'release'." >&2
  exit 1
fi

GRADLE_TASK="assemble${TASK_FLAVOR}${TASK_TYPE}"
echo "=== Running Gradle task: ${GRADLE_TASK} ==="

cd "${LOVE_ANDROID_DIR}"
./gradlew "${GRADLE_TASK}"

APK_DIR="${LOVE_ANDROID_DIR}/app/build/outputs/apk/${FLAVOR}NoRecord/${BUILD_TYPE}"
echo "=== Build complete ==="
ls -lh "${APK_DIR}"/*.apk
