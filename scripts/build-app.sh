#!/usr/bin/env bash
# Builds Vellum.app from the Swift package. Requires Xcode 15.3+ (macOS 14 SDK) on a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/Vellum.app"

echo "▸ Compiling (${CONFIG})…"
swift build -c "${CONFIG}"
BIN="$(swift build -c "${CONFIG}" --show-bin-path)/Vellum"

echo "▸ Assembling ${APP}…"
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN}" "${APP}/Contents/MacOS/Vellum"
cp Support/Info.plist "${APP}/Contents/Info.plist"

echo "▸ Drawing the icon…"
if swift scripts/make-icon.swift build/AppIcon.iconset >/dev/null 2>&1 \
   && iconutil -c icns build/AppIcon.iconset -o "${APP}/Contents/Resources/AppIcon.icns"; then
  echo "  icon ready"
else
  echo "  (skipped icon — the app still works)"
fi

echo "▸ Signing ad hoc…"
codesign --force --deep --sign - "${APP}"

echo "✓ Built ${APP} — open it with: open ${APP}"
