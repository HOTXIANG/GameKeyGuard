#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_ROOT}"

BUNDLE_ID="com.hotxiang.GameKeyGuard"
WATCHDOG_ID="com.hotxiang.GameKeyGuard.watchdog"
APP_NAME="GameKeyGuard"
APP_BUNDLE="${REPO_ROOT}/build/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
INFO_PLIST="${CONTENTS_DIR}/Info.plist"

echo "==> Building release binaries..."
swift build -c release --product GameKeyGuard && swift build -c release --product gamekeyguard-watchdog

SDK_VERSION="$(xcrun --show-sdk-version)"
BIN_DIR="$(swift build -c release --show-bin-path)"
MAIN_BIN="${BIN_DIR}/GameKeyGuard"
WATCHDOG_BIN="${BIN_DIR}/gamekeyguard-watchdog"

if [[ ! -f "${MAIN_BIN}" ]]; then
    echo "error: built binary not found: ${MAIN_BIN}" >&2
    exit 1
fi

if [[ ! -f "${WATCHDOG_BIN}" ]]; then
    echo "error: built binary not found: ${WATCHDOG_BIN}" >&2
    exit 1
fi

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${MAIN_BIN}" "${MACOS_DIR}/GameKeyGuard"
cp "${WATCHDOG_BIN}" "${MACOS_DIR}/gamekeyguard-watchdog"
chmod +x "${MACOS_DIR}/GameKeyGuard" "${MACOS_DIR}/gamekeyguard-watchdog"

echo "==> Stamping LC_BUILD_VERSION sdk=${SDK_VERSION} (minos=14.0) for native Liquid Glass rendering..."
xcrun vtool -set-build-version macos 14.0 "${SDK_VERSION}" -replace -output "${MACOS_DIR}/GameKeyGuard" "${MACOS_DIR}/GameKeyGuard"
xcrun vtool -set-build-version macos 14.0 "${SDK_VERSION}" -replace -output "${MACOS_DIR}/gamekeyguard-watchdog" "${MACOS_DIR}/gamekeyguard-watchdog"

echo "==> Generating AppIcon.icns..."
swift "${REPO_ROOT}/scripts/generate-icon.swift" "${RESOURCES_DIR}/AppIcon.icns"

cat > "${INFO_PLIST}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>${BUNDLE_ID}</string>
	<key>CFBundleName</key>
	<string>${APP_NAME}</string>
	<key>CFBundleExecutable</key>
	<string>GameKeyGuard</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>DTSDKName</key>
	<string>macosx${SDK_VERSION}</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHighResolutionCapable</key>
	<true/>
</dict>
</plist>
PLIST

if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="${CODESIGN_IDENTITY}"
    SIGN_SOURCE="CODESIGN_IDENTITY"
else
    DETECTED_LINE="$(
        security find-identity -v -p codesigning 2>/dev/null \
            | grep -E '"Apple Development:' \
            | head -n 1 \
            || true
    )"
    if [[ -n "${DETECTED_LINE}" ]]; then
        SIGN_IDENTITY="$(printf '%s\n' "${DETECTED_LINE}" | awk '{print $2}')"
        SIGN_LABEL="$(printf '%s\n' "${DETECTED_LINE}" | sed -E 's/^[^"]*"([^"]+)".*$/\1/')"
        SIGN_SOURCE="auto-detected Apple Development (${SIGN_LABEL})"
    else
        SIGN_IDENTITY="-"
        SIGN_SOURCE="ad-hoc fallback"
    fi
fi

echo "==> Signing with identity: ${SIGN_IDENTITY} [${SIGN_SOURCE}]"
if [[ "${SIGN_IDENTITY}" == "-" ]]; then
    codesign --force --identifier "${WATCHDOG_ID}" --sign - "${MACOS_DIR}/gamekeyguard-watchdog"
    codesign --force --identifier "${BUNDLE_ID}" --sign - "${APP_BUNDLE}"
    cat <<'NOTICE'
[Reminder] Ad-hoc signing (-) was used. Each rebuild produces a new CDHash, so macOS TCC may require re-checking (or removing and re-adding) GameKeyGuard in System Settings -> Privacy & Security -> Accessibility.
NOTICE
else
    codesign --force --options runtime --timestamp=none --identifier "${WATCHDOG_ID}" --sign "${SIGN_IDENTITY}" "${MACOS_DIR}/gamekeyguard-watchdog"
    codesign --force --options runtime --timestamp=none --identifier "${BUNDLE_ID}" --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"
fi

echo "==> Verifying bundle..."
xcrun vtool -show-build "${MACOS_DIR}/GameKeyGuard" | grep -E "platform|minos|sdk"
plutil -lint "${INFO_PLIST}"
codesign --verify --deep --strict "${APP_BUNDLE}"
echo "==> Done: ${APP_BUNDLE}"
