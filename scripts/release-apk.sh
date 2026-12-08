#!/usr/bin/env bash
# Build a signed release APK for the download website.
#
#   scripts/release-apk.sh <version> [--publish]
#
# Without --publish it only builds and prints the `gh release create` command.
# With --publish it also creates the GitHub release (the website's download link
# always points at the latest release's mess-manager.apk).
set -euo pipefail

VERSION="${1:-}"
PUBLISH="${2:-}"
if [[ -z "$VERSION" || ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: scripts/release-apk.sh <x.y.z> [--publish]" >&2
  exit 2
fi
if [[ -n "$PUBLISH" && "$PUBLISH" != "--publish" ]]; then
  echo "unknown option: $PUBLISH" >&2
  exit 2
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MOBILE="$ROOT/apps/mobile"
OUT_DIR="$ROOT/build/release"
OUT="$OUT_DIR/mess-manager.apk"

# 1. Signing key must exist (never committed; see android/key.properties.example).
if [[ ! -f "$MOBILE/android/key.properties" ]]; then
  echo "error: apps/mobile/android/key.properties is missing — see key.properties.example" >&2
  exit 1
fi

# 2. pubspec version must match.
PUB_VERSION="$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' "$MOBILE/pubspec.yaml")"
if [[ "$PUB_VERSION" != "$VERSION" ]]; then
  echo "error: pubspec.yaml has version $PUB_VERSION, not $VERSION — bump it first" >&2
  exit 1
fi

# 3. Build (phones only: arm + arm64; x86 emulators are left out to keep the APK small).
#    Obfuscated; the symbols to decode crash stack traces go to build/symbols/<version>.
ENV_FILE="env/prod.json"
if [[ ! -f "$MOBILE/$ENV_FILE" ]]; then
  echo "warning: $ENV_FILE not found, building with env/dev.json" >&2
  ENV_FILE="env/dev.json"
fi
(cd "$MOBILE" && flutter build apk --release \
  --target-platform android-arm,android-arm64 \
  --obfuscate --split-debug-info="$ROOT/build/symbols/$VERSION" \
  --dart-define-from-file="$ENV_FILE")

mkdir -p "$OUT_DIR"
cp "$MOBILE/build/app/outputs/flutter-apk/app-release.apk" "$OUT"

# 4. Size and checksum.
SIZE_MB="$(awk -v b="$(stat -f%z "$OUT" 2>/dev/null || stat -c%s "$OUT")" 'BEGIN { printf "%.1f", b / 1048576 }')"
SHA="$(shasum -a 256 "$OUT" | awk '{ print $1 }')"

# 5. Must be signed with the upload key, not the debug key.
APKSIGNER="$(ls -d "${ANDROID_HOME:-$HOME/Library/Android/sdk}"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1 || true)"
if [[ -z "$APKSIGNER" ]]; then
  echo "error: apksigner not found (set ANDROID_HOME)" >&2
  exit 1
fi
CERT="$("$APKSIGNER" verify --print-certs "$OUT" | grep -m1 'certificate DN' || true)"
if [[ -z "$CERT" || "$CERT" == *"Android Debug"* ]]; then
  echo "error: APK is not signed with the release key ($CERT)" >&2
  exit 1
fi

NOTES="মেস ম্যানেজার v$VERSION

আগে test version install করা থাকলে একবার uninstall করে নতুনটা বসান।

SHA-256: $SHA"

echo
echo "APK:      $OUT"
echo "Version:  $VERSION"
echo "Size:     $SIZE_MB MB"
echo "SHA-256:  $SHA"
echo "Signed:   ${CERT##*DN: }"
echo

CMD=(gh release create "v$VERSION" "$OUT" --title "মেস ম্যানেজার v$VERSION" --notes "$NOTES")
if [[ "$PUBLISH" == "--publish" ]]; then
  "${CMD[@]}"
else
  # Plain single quotes keep the Bangla readable (printf %q would escape it).
  echo "To publish, run:"
  echo "gh release create v$VERSION '$OUT' --title 'মেস ম্যানেজার v$VERSION' --notes '$NOTES'"
fi
