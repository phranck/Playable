#!/usr/bin/env bash
#
#  run-tests.sh
#  Runs the unit tests.
#
#  XCTest loads the tests into a copy of Podlive that runs the AppKit event
#  loop without the application delegate. Its bundle ID gives it a separate
#  sandbox for preferences, caches and any local Parse data.
#
#  A name filter can be given, either a class or one test:
#
#      Scripts/run-tests.sh LWAudioStreamTapTests
#      Scripts/run-tests.sh LWAudioStreamTapTests/testTheTapSurvivesTwoThreadsDecidingAtOnce
#
#  The notices check runs first. It answers a question no test can, because what
#  it reads is a file in another repository, and this script is the gate every
#  change here goes through.
#
#  Copyright © 2026 LAYERED. All rights reserved.
#

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

Scripts/check-notices.sh

# Its own derived data, so a test run never disturbs the staging build that sits
# in ~/Applications and is what gets listened to.
derived=".build/tests"

arguments=(
    test
    -project App/Podlive.xcodeproj
    -scheme Podlive
    -destination 'platform=macOS,arch=arm64'
    -derivedDataPath "$derived"
    'PRODUCT_BUNDLE_IDENTIFIER=work.layered.tests.$(TARGET_NAME:rfc1034identifier)'
    # Keep the sandbox and leave out push, network access and backend credentials.
    CODE_SIGN_ENTITLEMENTS=
    ENABLE_APP_SANDBOX=YES
    EXCLUDED_SOURCE_FILE_NAMES=Parse.plist
    GENERATE_INFOPLIST_FILE=YES
    INFOPLIST_KEY_LSUIElement=YES
)

if [ $# -gt 0 ]; then
    arguments+=(-only-testing:"PodliveTests/$1")
fi

# Only the lines worth reading. xcodebuild prints several hundred otherwise, and
# the result is four of them.
if xcodebuild "${arguments[@]}" 2>&1 | grep -E "error:|warning: .*PodliveTests|Test Case .*(failed|passed)|Executed [0-9]+ tests|TEST (SUCCEEDED|FAILED)"; then
    exit "${PIPESTATUS[0]}"
fi
