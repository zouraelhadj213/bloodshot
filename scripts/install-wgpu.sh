#!/usr/bin/env bash
# Install the pinned wgpu-native release on Linux (x86_64 or aarch64/arm64)
# directly from gfx-rs/wgpu-native GitHub Releases.
set -euo pipefail

VER="v29.0.1.1"
REPO="gfx-rs/wgpu-native"

case "$*" in
  "") ;;
  -h|--help)
    echo "usage: $0"
    echo "Install pinned wgpu-native ${VER} into ~/.local/opt/wgpu-29 on Linux (x86_64 or aarch64)."
    echo "Set BLOODSHOT_SKIP_WGPU=1 to skip, or WGPU_HOME / WGPU_NATIVE_DIR to override the destination."
    exit 0
    ;;
  *) echo "usage: $0" >&2; exit 2 ;;
esac

if [[ "${BLOODSHOT_SKIP_WGPU:-0}" == "1" ]]; then
  echo "install-wgpu.sh: skipping wgpu-native (BLOODSHOT_SKIP_WGPU=1)." >&2
  exit 0
fi

case "$(uname -sm)" in
  "Linux x86_64")
    ARCH="x86_64"
    ARCHIVE="wgpu-linux-x86_64-release.zip"
    EXPECTED_SHA256="95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a"
    ;;
  "Linux aarch64"|"Linux arm64")
    ARCH="aarch64"
    ARCHIVE="wgpu-linux-aarch64-release.zip"
    EXPECTED_SHA256="015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a"
    ;;
  *)
    exit 0
    ;;
esac

if [[ -z "${WGPU_HOME:-${WGPU_NATIVE_DIR:-}}" && -z "${HOME:-}" ]]; then
  echo "install-wgpu.sh: HOME is unset; set WGPU_HOME or BLOODSHOT_SKIP_WGPU=1" >&2
  exit 1
fi

DEST="${WGPU_HOME:-${WGPU_NATIVE_DIR:-$HOME/.local/opt/wgpu-29}}"
URL="https://github.com/${REPO}/releases/download/${VER}/${ARCHIVE}"

is_ready() {
  [[ -s "$1/include/webgpu/webgpu.h" &&
     -s "$1/include/webgpu/wgpu.h" &&
     ( -s "$1/lib/libwgpu_native.a" || -s "$1/lib/libwgpu_native.so" ) &&
     -f "$1/.sha256" &&
     "$(tr -d '\r' < "$1/.sha256")" == "$EXPECTED_SHA256" ]]
}

if is_ready "$DEST"; then
  printf 'wgpu-native %s ready (linux-%s).\n' "$VER" "$ARCH" >&2
  exit 0
fi

# Respect an existing manual install that already contains headers and library.
if [[ -s "$DEST/include/webgpu/webgpu.h" &&
      -s "$DEST/include/webgpu/wgpu.h" &&
      ( -s "$DEST/lib/libwgpu_native.a" || -s "$DEST/lib/libwgpu_native.so" ) &&
      ! -f "$DEST/.sha256" ]]; then
  printf 'wgpu-native present at %s (leaving existing install untouched).\n' "$DEST" >&2
  exit 0
fi

PARENT="$(dirname "$DEST")"
mkdir -p "$PARENT"
STAGE="$PARENT/.install-wgpu-${VER}"
if ! mkdir -m 700 "$STAGE"; then
  echo "install-wgpu.sh: check for another setup before removing $STAGE" >&2
  exit 1
fi
TMP_DL=""
trap 'rm -rf "$STAGE" ${TMP_DL:+"$TMP_DL"}' EXIT

tmp_base="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
mkdir -p "$tmp_base"
TMP_DL="$(mktemp -d "${tmp_base%/}/bloodshot-wgpu.XXXXXX")"
archive="$TMP_DL/$ARCHIVE"

printf 'Downloading %s from %s (%s)...\n' "$ARCHIVE" "$REPO" "$VER" >&2
if ! command -v curl >/dev/null || ! curl -fsSL --proto '=https' --tlsv1.2 -o "$archive" "$URL"; then
  rm -f "$archive"
  if ! command -v gh >/dev/null || ! gh release download "$VER" -R "$REPO" -p "$ARCHIVE" -D "$TMP_DL"; then
    printf 'install-wgpu.sh: failed to download %s\n' "$URL" >&2
    exit 1
  fi
fi

sha=(shasum -a 256)
if command -v sha256sum >/dev/null; then sha=(sha256sum); fi
if ! printf '%s  %s\n' "$EXPECTED_SHA256" "$archive" | "${sha[@]}" -c - >/dev/null; then
  echo "install-wgpu.sh: SHA-256 checksum verification failed for $ARCHIVE" >&2
  exit 1
fi

if command -v unzip >/dev/null; then
  unzip -q -o "$archive" -d "$STAGE"
elif command -v python3 >/dev/null; then
  python3 -m zipfile -e "$archive" "$STAGE"
else
  echo "install-wgpu.sh: install unzip or python3 to extract $ARCHIVE" >&2
  exit 1
fi

if [[ ! -s "$STAGE/include/webgpu/webgpu.h" ||
      ! -s "$STAGE/include/webgpu/wgpu.h" ||
      ( ! -s "$STAGE/lib/libwgpu_native.a" && ! -s "$STAGE/lib/libwgpu_native.so" ) ]]; then
  echo "install-wgpu.sh: archive missing wgpu-native headers or library" >&2
  exit 1
fi

printf '%s\n' "$EXPECTED_SHA256" > "$STAGE/.sha256"
rm -rf "$DEST"
mv "$STAGE" "$DEST"
printf 'wgpu-native %s ready (linux-%s).\n' "$VER" "$ARCH" >&2
