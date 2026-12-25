#!/usr/bin/env bash
#
#  run-iphone-tests.sh
#  Runs the unit tests of Playable for iPhone in the simulator, without server keys.
#
#  A name filter can be given, either a class or one test. `SIMULATOR` selects another
#  device, by default an iPhone 17e with the iOS version of the selected Xcode:
#
#      Scripts/run-iphone-tests.sh LWCatalogViewTests
#      SIMULATOR='name=iPhone Air' Scripts/run-iphone-tests.sh
#
#  Copyright © 2026 LAYERED. All rights reserved.
#

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

# shellcheck source=Scripts/run-tests.sh
source Scripts/run-tests.sh

Scripts/check-xcode.sh

# The Mac tests use the same derived data, so both share the packages.
arguments=(
    test
    -project App/Playable.xcodeproj
    -scheme Playable
    -destination "platform=iOS Simulator,${SIMULATOR:-name=iPhone 17e,OS=$(xcrun --sdk iphonesimulator --show-sdk-version)}"
    -derivedDataPath .build/tests
    -skipPackageUpdates -disableAutomaticPackageResolution
    EXCLUDED_SOURCE_FILE_NAMES=Parse.plist
    CODE_SIGNING_ALLOWED=NO
)

if [ $# -gt 0 ]; then
    arguments+=(-only-testing:"PlayableTests/$1")
fi

run_xcodebuild "${arguments[@]}"
