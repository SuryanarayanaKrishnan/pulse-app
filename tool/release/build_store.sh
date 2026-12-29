#!/usr/bin/env bash
# Builds Pulse the way a store release is meant to be built
# (docs/RELEASE_BUILDS.md). Not used by any workflow yet; the tester builds
# in .github/workflows are unchanged.
#
#   tool/release/build_store.sh android   # Play bundle: build/app/outputs/bundle/release/
#   tool/release/build_store.sh ios       # Xcode archive input, no signing
#
# What differs from a tester build:
# - STORE_BUILD=true: Settings > Beta tools stay out, whatever the defines
#   file says about BETA_BUILD.
# - --obfuscate --split-debug-info: Dart class and function names are
#   renamed. The symbol files that turn crash traces back into readable ones
#   go to build/symbols/<platform>/<build-number>; keep them with the build,
#   never in a public download.
# - Android: the extra R8 settings in android/app/proguard-strict.pro
#   (pulseStrictR8). R8's mapping file is in
#   build/app/outputs/mapping/release/; keep it with the symbols.
#
# BUILD_NUMBER (optional) sets the build number; GIT_SHA is taken from git.
set -euo pipefail

platform="${1:-}"
case "$platform" in
  android | ios) ;;
  *)
    echo "usage: $0 android|ios" >&2
    exit 64
    ;;
esac

cd "$(dirname "$0")/../.."
build_number="${BUILD_NUMBER:-$(date +%s)}"
symbols="build/symbols/$platform/$build_number"
mkdir -p "$symbols"

args=(
  --release
  --dart-define-from-file=deploy/app.defines.json
  --dart-define=STORE_BUILD=true
  --dart-define=GIT_SHA="$(git rev-parse --short=7 HEAD)"
  --build-number "$build_number"
  --obfuscate
  --split-debug-info="$symbols"
)

if [[ "$platform" == android ]]; then
  ORG_GRADLE_PROJECT_pulseStrictR8=true flutter build appbundle "${args[@]}"
else
  flutter build ios --no-codesign "${args[@]}"
fi
echo "Symbols: $symbols (keep private, with this build)"
