#!/bin/sh
# Builds and signs "build/Zealot Snap.app". With --install, also replaces the copy in ~/Applications and opens it.
set -eu
cd "$(dirname "$0")/.."

# The release certificate comes first, so a local build and a download share the Screen Recording permission.
identity=$(security find-identity -p codesigning | awk '/"Zealot Snap"/ { print $2; exit }')
[ -n "$identity" ] || identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')
[ -n "$identity" ] || { echo "No Apple Development certificate found. Screen Recording permission would reset on every build." >&2; exit 1; }

swift build -c release --product ZealotSnap
app="build/Zealot Snap.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/ZealotSnap" "$app/Contents/MacOS/"
cp App/Info.plist "$app/Contents/"
# The build number and source folder let About > Check for updates compare with newer commits. Same paths as Update.paths.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(git rev-list --count HEAD -- Sources App Package.swift)" \
  -c "Add :ZSSource string $PWD" "$app/Contents/Info.plist"
cp App/AppIcon.icns "$app/Contents/Resources/"
codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app"

if [ "${1:-}" = "--install" ]; then
  installed="$HOME/Applications/Zealot Snap.app"
  osascript -e 'if application id "com.nonserx.zealot-snap" is running then tell application id "com.nonserx.zealot-snap" to quit' 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x ZealotSnap >/dev/null || break; sleep 0.5; done
  mkdir -p "$HOME/Applications"
  rm -rf "$installed"
  ditto "$app" "$installed"
  open "$installed"
  echo "Installed $installed"
fi
