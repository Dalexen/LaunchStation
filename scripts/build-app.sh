#!/bin/bash
# Builds build/LaunchStation.app.
#   --debug      faster, for development
#   --universal  include Intel
set -euo pipefail
cd "$(dirname "$0")/.."
flags=(--product LaunchStation)
case "${1:-}" in
  --debug) ;;
  --universal) flags+=(-c release --arch arm64 --arch x86_64) ;;
  *) flags+=(-c release) ;;
esac
swift build "${flags[@]}"
bin="$(swift build "${flags[@]}" --show-bin-path)"

app=build/LaunchStation.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/LaunchStation" "$app/Contents/MacOS/"
strip -Sx "$app/Contents/MacOS/LaunchStation"
cp Resources/Info.plist "$app/Contents/"
cp -R Resources/IconPacks "$app/Contents/Resources/"
# Full paths: actool hands the work to a shared process that may be in another folder.
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$PWD/$app/Contents/Resources" --platform macosx \
  --minimum-deployment-target 26.0 --app-icon AppIcon --output-partial-info-plist /dev/null >/dev/null
# Ad-hoc by default. Set CODESIGN_IDENTITY to sign with your own certificate.
codesign --force --options runtime --sign "${CODESIGN_IDENTITY:--}" "$app"
echo "Built $app"
