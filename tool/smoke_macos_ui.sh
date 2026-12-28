#!/usr/bin/env bash
# Run the packaged WKWebView, including the ES module and Dart handshake.
# Usage: tool/smoke_macos_ui.sh [path/to/uessh.app]
set -euo pipefail

app="${1:-build/macos/Build/Products/Release/uessh.app}"
binary="$app/Contents/MacOS/uessh"
if [[ "$(uname -s)" != Darwin || ! -x "$binary" ]]; then
  echo "Expected a macOS build at $app" >&2
  exit 1
fi

work=$(mktemp -d /private/tmp/uessh-smoke.XXXXXXXX)
pid=
cleanup() {
  if [[ -n "$pid" ]]; then
    kill "$pid" || true
    for ((j = 0; j < 20; j++)); do
      kill -0 "$pid" || break
      sleep 0.1
    done
    if kill -0 "$pid"; then
      kill -KILL "$pid" || true
    fi
    wait "$pid" || true
  fi 2>/dev/null
  rm -rf "$work"
}
trap cleanup EXIT

# Dart reads HOME for migration. Foundation uses CFFIXED_USER_HOME for
# Application Support. Check the latter before opening any app or vault.
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/tmp/"
support="$HOME/Library/Application Support"
data="$support/dev.ueee.uessh"
mkdir -p "$data" "$TMPDIR"
actual=$(/usr/bin/osascript -l JavaScript -e 'ObjC.import("Foundation");
  $.NSFileManager.defaultManager.URLsForDirectoryInDomains(
    $.NSApplicationSupportDirectory, $.NSUserDomainMask).firstObject.path.js')
if [[ ! "$actual" -ef "$support" ]]; then
  echo "Cannot isolate Application Support" >&2
  exit 1
fi
printf '%s\n' '{"autoCheckUpdates":false,"runInBackground":false}' > "$data/settings.json"

"$binary" > "$work/output" 2>&1 &
pid=$!
log="$data/logs/uessh.log"
for ((i = 0; i < 250; i++)); do
  kill -0 "$pid" 2>/dev/null || break
  if [[ -f "$log" ]]; then
    grep -Fq '[desktop] WebView failed' "$log" && break
    if grep -Fq '[desktop] UI bridge ready' "$log"; then
      # The first state is sent asynchronously after the handshake.
      sleep 1
      kill -0 "$pid" 2>/dev/null || break
      grep -Fq '[desktop] WebView failed' "$log" && break
      echo "UESSH macOS UI bridge ready"
      exit 0
    fi
  fi
  sleep 0.1
done
echo "UESSH macOS startup failed or timed out" >&2
grep -F '[desktop]' "$log" >&2 2>/dev/null || true
exit 1
