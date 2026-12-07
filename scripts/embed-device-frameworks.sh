#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu

if [ "${PLATFORM_NAME:-}" != "iphoneos" ]; then
    exit 0
fi

VENDOR_DIR="${SRCROOT}/Vendor/DeviceFrameworks"
if [ ! -d "$VENDOR_DIR" ]; then
    echo "note: skipping device framework embedding (no $VENDOR_DIR)"
    exit 0
fi

DEST_DIR="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"
mkdir -p "$DEST_DIR"

for fw in "$VENDOR_DIR"/*.framework; do
    [ -d "$fw" ] || continue
    name=$(basename "$fw")
    rm -rf "${DEST_DIR}/${name}"
    cp -R "$fw" "${DEST_DIR}/${name}"
    if [ "${CODE_SIGNING_ALLOWED:-NO}" = "YES" ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
        /usr/bin/codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --preserve-metadata=identifier,entitlements,flags "${DEST_DIR}/${name}"
    fi
done
