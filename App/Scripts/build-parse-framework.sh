#!/bin/bash
#
# Rebuilds Carthage/Build/Mac/{Parse,Bolts}.framework from the committed sources.
#
# Why this exists: Parse's own Carthage graph no longer resolves, because Parse
# pulls facebook-ios-sdk and that introduces a dependency cycle, so
# `carthage bootstrap` cannot build the frameworks. The Parse and Bolts sources
# are already committed under Carthage/Checkouts, so we build the macOS
# frameworks directly from them instead.
#
# Building the Parse-macOS scheme produces two dynamic frameworks: Parse.framework
# links Bolts.framework at runtime (@rpath), so both are installed side by side and
# the app embeds both. Parse's public headers reference <Bolts/BFTask.h>, which
# resolves against Bolts.framework, so no header copying is needed. The iOS-only
# headers that the macOS umbrella (Parse.h) does not include are removed so the
# Parse module compiles without -Wincomplete-umbrella warnings.
#
# The committed sources carry one local change against upstream 1.19.3, in
# Parse/Parse/Internal/PFApplication.m: the macOS badge accessors read and write
# -[NSApplication dockTile] on the main thread and cache the value, because Parse calls
# them from a background queue whilst saving the installation. Rebuilding does not
# discard it, since the build reads these sources rather than fetching upstream.
#
# Run from anywhere; paths are resolved relative to this script.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

PARSE_PROJECT="${APP_DIR}/Carthage/Checkouts/Parse-SDK-iOS-OSX/Parse/Parse.xcodeproj"
# Kept under Carthage/Build, which is git-ignored, so the intermediate build
# output never pollutes the committed Carthage/Checkouts tree.
BUILD_DIR="${APP_DIR}/Carthage/Build/.parse-macos-build"
OUTPUT_DIR="${APP_DIR}/Carthage/Build/Mac"
PRODUCTS_DIR="${BUILD_DIR}/Build/Products/Release"

# iOS-only headers that the macOS umbrella (Parse.h) does not include; leaving
# them in the framework's Headers folder produces -Wincomplete-umbrella warnings.
IOS_ONLY_HEADERS=(PFPurchase.h PFProduct.h PFNetworkActivityIndicatorManager.h)

echo "==> Building Parse-macOS (universal, Release)"
xcodebuild \
    -project "${PARSE_PROJECT}" \
    -scheme "Parse-macOS" \
    -configuration Release \
    -derivedDataPath "${BUILD_DIR}" \
    ONLY_ACTIVE_ARCH=NO \
    MACOSX_DEPLOYMENT_TARGET=15.0 \
    SKIP_INSTALL=NO \
    build

for framework in Parse Bolts; do
    built="${PRODUCTS_DIR}/${framework}.framework"
    if [ ! -d "${built}" ]; then
        echo "error: expected framework not found at ${built}" >&2
        exit 1
    fi
done

echo "==> Installing Parse.framework and Bolts.framework into ${OUTPUT_DIR}"
mkdir -p "${OUTPUT_DIR}"
for framework in Parse Bolts; do
    rm -rf "${OUTPUT_DIR}/${framework}.framework"
    cp -R "${PRODUCTS_DIR}/${framework}.framework" "${OUTPUT_DIR}/"
done

echo "==> Removing iOS-only headers from the macOS Parse umbrella"
PARSE_HEADERS="${OUTPUT_DIR}/Parse.framework/Versions/A/Headers"
for header in "${IOS_ONLY_HEADERS[@]}"; do
    rm -f "${PARSE_HEADERS}/${header}"
done

echo "==> Result"
lipo -info "${OUTPUT_DIR}/Parse.framework/Versions/A/Parse"
lipo -info "${OUTPUT_DIR}/Bolts.framework/Versions/A/Bolts"
echo "Frameworks ready in ${OUTPUT_DIR}"
