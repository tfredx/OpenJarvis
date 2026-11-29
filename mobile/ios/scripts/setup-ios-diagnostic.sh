#!/usr/bin/env bash
# Local diagnostic lane. The normal native build and release gates are separate.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ $# -ne 0 ]]; then
  [[ $# -eq 3 && "$1" == --install && "$2" =~ ^[A-Z0-9]{10}$ && "$3" =~ ^[A-Za-z0-9-]+$ ]] ||
    { echo 'Usage: bash scripts/setup-ios-diagnostic.sh [--install TEAM_ID DEVICE_ID]' >&2; exit 2; }
fi
[[ -z $(git -C "$ROOT" status --porcelain --untracked-files=no) ]] ||
  { echo 'Use a clean tracked checkout so the installed source SHA is reproducible.' >&2; exit 2; }
export OPENJARVIS_SOURCE_COMMIT
OPENJARVIS_SOURCE_COMMIT=$(git -C "$ROOT" rev-parse HEAD)
[[ $(uname -s) == Darwin ]] || { echo 'Requires macOS with Xcode 27.' >&2; exit 2; }
for command in xcodegen python3 swift; do
  command -v "$command" >/dev/null || { echo "Required tool unavailable: $command" >&2; exit 2; }
done
sdk_version=$(xcrun --sdk iphoneos --show-sdk-version)
[[ ${sdk_version%%.*} -ge 27 ]] || { echo 'Select Xcode 27 or later.' >&2; exit 2; }
mkdir -p "$ROOT/audit"
RUN=$(mktemp -d "$ROOT/audit/diagnostic.XXXXXXXX")
{
  printf '%s\n' "$OPENJARVIS_SOURCE_COMMIT"
  xcodebuild -version
  swift --version
  uname -m
} > "$RUN/environment.txt"
printf 'Experimental diagnostic build. Evidence directory: %s\n' "$RUN"

set +e
(cd "$ROOT" && swift test) 2>&1 | tee "$RUN/swift-test.log"
statuses=("${PIPESTATUS[@]}")
set -e
printf '%s\n' "${statuses[0]}" > "$RUN/swift-test-exit.txt"
[[ ${statuses[1]} -eq 0 ]] || { echo 'Could not preserve test log.' >&2; exit 1; }
if ! disposition=$(python3 "$ROOT/scripts/diagnostic-test-gate.py" "$RUN/swift-test.log" "${statuses[0]}"); then
  printf 'Diagnostic build blocked by unexpected or incomplete test evidence. See %s\n' "$RUN/swift-test.log" >&2
  exit 1
fi
printf '%s\n' "$disposition" > "$RUN/test-disposition.txt"
if [[ "$disposition" == known-embedding-failure ]]; then
  echo 'The full suite failed only the documented native embedding threshold assertion.'
  echo 'The failed test remains recorded. This exception applies only to this local diagnostic build.'
  printf 'Type APPROVE DIAGNOSTIC to authorize this one build: '
  if [[ ! -t 0 ]] || ! IFS= read -r approval || [[ "$approval" != 'APPROVE DIAGNOSTIC' ]]; then
    echo 'Diagnostic exception declined.' >&2
    exit 1
  fi
  date -u '+Owner local diagnostic approval %Y-%m-%dT%H:%M:%SZ' > "$RUN/exception-approved.txt"
fi

"$ROOT/scripts/build-rust-bridge.sh" 2>&1 | tee "$RUN/rust-bridge.log"
(cd "$ROOT/ios" && xcodegen generate --spec project-diagnostic.yml) 2>&1 | tee "$RUN/xcodegen.log"
PROJECT="$ROOT/ios/OpenJarvisDiagnostic.xcodeproj"
for sdk in iphoneos iphonesimulator; do
  if [[ "$sdk" == iphoneos ]]; then destination='generic/platform=iOS'
  else destination='generic/platform=iOS Simulator'
  fi
  xcodebuild -project "$PROJECT" -scheme OpenJarvisMobile -sdk "$sdk" -destination "$destination" \
    ARCHS=arm64 -configuration Debug CODE_SIGNING_ALLOWED=NO -derivedDataPath "$RUN/build" build \
    2>&1 | tee "$RUN/xcode-$sdk.log"
done
UNSIGNED_APP="$RUN/build/Build/Products/Debug-iphoneos/OpenJarvisMobile.app"
[[ $(/usr/libexec/PlistBuddy -c 'Print :OpenJarvisSourceCommit' "$UNSIGNED_APP/Info.plist") == "$OPENJARVIS_SOURCE_COMMIT" ]] ||
  { echo 'Diagnostic app source identity is missing or incorrect.' >&2; exit 1; }
printf 'Diagnostic compilation complete. Sign and run on your iPhone in Xcode. Evidence: %s\n' "$RUN"
if [[ $# -eq 0 ]]; then
  open "$PROJECT"
else
  xcodebuild -project "$PROJECT" -scheme OpenJarvisMobile -sdk iphoneos -destination "id=$3" \
    -configuration Debug -derivedDataPath "$RUN/signed" DEVELOPMENT_TEAM="$2" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration build 2>&1 | tee "$RUN/xcode-signed.log"
  APP="$RUN/signed/Build/Products/Debug-iphoneos/OpenJarvisMobile.app"
  [[ $(/usr/libexec/PlistBuddy -c 'Print :OpenJarvisSourceCommit' "$APP/Info.plist") == "$OPENJARVIS_SOURCE_COMMIT" ]]
  xcrun devicectl device install app --device "$3" "$APP" 2>&1 | tee "$RUN/device-install.log"
fi
