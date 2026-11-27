#!/usr/bin/env bash
set -euo pipefail

# Builds the Intravenous Android APK using love-android 11.4 + LuaJIT 2.1.ROLLING.
# Automatically applies patches/, Adaptive Icons, and Android App Shortcuts for reproducible builds.
# Usage:
#   ./scripts/build_apk.sh [normal|embed] [debug|release]
# Default: embed debug (assembleEmbedNoRecordDebug)

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOVE_ANDROID_DIR="${REPO_ROOT}/love-android"
LOVE_CORE_DIR="${LOVE_ANDROID_DIR}/love/src/jni/love"
FLAVOR="${1:-embed}"
BUILD_TYPE="${2:-debug}"

export JAVA_HOME="${JDK17_HOME:-/usr/lib/jvm/java-17-openjdk-amd64}"
export ANDROID_HOME="${ANDROID_HOME:-/opt/android-sdk}"
export ANDROID_SDK_ROOT="${ANDROID_HOME}"
export PATH="${JAVA_HOME}/bin:${PATH}"

if [[ ! -d "${JAVA_HOME}" ]]; then
  echo "ERROR: JAVA_HOME (${JAVA_HOME}) does not exist. Install openjdk-17-jdk." >&2
  exit 1
fi

apply_patch_if_needed() {
  local repo_dir="$1"
  local patch_file="$2"
  if git -C "${repo_dir}" apply --check --reverse "${patch_file}" >/dev/null 2>&1; then
    echo "Patch already applied: $(basename "${patch_file}")"
  else
    echo "Applying patch: $(basename "${patch_file}")"
    git -C "${repo_dir}" apply "${patch_file}"
  fi
}

echo "=== Syncing patches and embed resources ==="
apply_patch_if_needed "${LOVE_ANDROID_DIR}" "${REPO_ROOT}/patches/love-android-embed.patch"
apply_patch_if_needed "${LOVE_CORE_DIR}" "${REPO_ROOT}/patches/love-core-android-saf.patch"

if [[ "${FLAVOR}" == "embed" ]]; then
  cp "${REPO_ROOT}/patches/embed-AndroidManifest.xml" "${LOVE_ANDROID_DIR}/app/src/embed/AndroidManifest.xml"
  if [[ -d "${REPO_ROOT}/patches/embed-res" ]]; then
    mkdir -p "${LOVE_ANDROID_DIR}/app/src/embed/res"
    cp -r "${REPO_ROOT}/patches/embed-res/." "${LOVE_ANDROID_DIR}/app/src/embed/res/"
  fi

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

MAVEN_MIRROR_INIT="$(mktemp /tmp/iv-gradle-mirror-XXXXXX.gradle)"
trap 'rm -f "${MAVEN_MIRROR_INIT}"' EXIT
cat > "${MAVEN_MIRROR_INIT}" << 'EOF'
allprojects {
    buildscript {
        repositories {
            all { ArtifactRepository repo ->
                if (repo instanceof MavenArtifactRepository) {
                    def url = repo.url.toString()
                    if (url.startsWith('https://repo.maven.apache.org/maven2') || url.startsWith('https://repo1.maven.org/maven2')) {
                        repo.url = 'https://maven-central.storage-download.googleapis.com/maven2'
                    }
                }
            }
        }
    }
    repositories {
        all { ArtifactRepository repo ->
            if (repo instanceof MavenArtifactRepository) {
                def url = repo.url.toString()
                if (url.startsWith('https://repo.maven.apache.org/maven2') || url.startsWith('https://repo1.maven.org/maven2')) {
                    repo.url = 'https://maven-central.storage-download.googleapis.com/maven2'
                }
            }
        }
    }
}
EOF

cd "${LOVE_ANDROID_DIR}"
./gradlew -I "${MAVEN_MIRROR_INIT}" "${GRADLE_TASK}"

APK_DIR="${LOVE_ANDROID_DIR}/app/build/outputs/apk/${FLAVOR}NoRecord/${BUILD_TYPE}"
echo "=== Build complete ==="
ls -lh "${APK_DIR}"/*.apk
