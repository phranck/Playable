#!/usr/bin/env bash
#
#  run-tests.sh
#  Runs the unit tests of Playable for the Mac. `run-iphone-tests.sh` runs those of the iPhone app.
#
#  XCTest loads the tests into a copy of Playable that runs the AppKit event
#  loop without the application delegate. Its bundle ID gives it a separate
#  sandbox for preferences, caches and any local Parse data.
#
#  A name filter can be given, either a class or one test:
#
#      Scripts/run-tests.sh LWAudioStreamTapTests
#      Scripts/run-tests.sh LWAudioStreamTapTests/testTheTapSurvivesTwoThreadsDecidingAtOnce
#
#  The package that paints the books brings its own tests, which need no app.
#  They run first, or alone for a filter that starts with LWBook.
#
#  A Mac without a developer certificate signs the test host ad hoc. JOBS limits
#  how many files are compiled at once, and TIME_FACTOR widens the time limits
#  of the tests on a slower Mac:
#
#      CODE_SIGN_IDENTITY=- JOBS=2 TIME_FACTOR=2 Scripts/run-tests.sh
#
#  The notices check runs before all tests. It answers a question no test can, because what
#  it reads is a file in another repository, and this script is the gate every
#  change here goes through.
#
#  Copyright © 2026 LAYERED. All rights reserved.
#

set -euo pipefail

# XCTest hands only variables with this prefix to the tests in an app, and removes it there.
[[ -z ${TIME_FACTOR:-} ]] || export TEST_RUNNER_TIME_FACTOR=$TIME_FACTOR

# Show only diagnostics and test results. With `tests` as `$1`, fail unless the outermost suite ended with at least
# one test and no failure, because a host that exits early or runs nothing can still end with status 0.
show_results() {
    LC_ALL=C awk -v needed="$1" '
        /error:|warning: .*Playable(Mac)?Tests|Test Case .*(failed|passed)|Executed [0-9]+ tests?,|TEST (SUCCEEDED|FAILED)/
        /^Test Suite .(All|Selected) tests. (passed|failed)/ { outermost = 1; next }
        outermost && /Executed [0-9]+ tests?,/ {
            outermost = 0
            ended = 1
            if (!/Executed [1-9]/ || !/(with|and) 0 failures/) bad = 1
        }
        END {
            if (needed == "tests" && (!ended || bad)) {
                print "error: The tests did not end with a result of at least one test and no failure."
                exit 1
            }
        }'
}

# Run the command that follows `$1` through this filter. Its own failure status goes first.
run_filtered() {
    local needed=$1 status
    shift
    "$@" 2>&1 | show_results "$needed" || {
        status=("${PIPESTATUS[@]}")
        ((status[0] == 0)) || return "${status[0]}"
        return "${status[1]}"
    }
}

# Pass all arguments to `xcodebuild`. Every action but a build has to run tests.
run_xcodebuild() {
    local needed=tests
    [[ $1 != build-for-testing ]] || needed=''
    run_filtered "$needed" xcodebuild "$@"
}

# Test the package of the books, which needs neither the app nor its sandbox, and the names it brings into the app.
run_book_tests() {
    run_filtered tests swift test --package-path App/Shared/Books --scratch-path .build/books ${JOBS:+--jobs "$JOBS"} "$@"
    Scripts/check-book-symbols.sh .build/books
}

# The shell regression check sources the filter without building or running the app.
[[ ${BASH_SOURCE[0]} == "$0" ]] || return 0

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

Scripts/check-xcode.sh
Scripts/check-notices.sh

case "${1:-}" in
LWBook*)
    run_book_tests --filter "$1"
    exit
    ;;
"")
    run_book_tests
    ;;
esac

# Its own derived data, so a test run never disturbs the staging build that sits
# in ~/Applications and is what gets listened to.
derived=".build/tests"

# Both actions must use the same local Mac and test products.
destination='platform=macOS,arch=arm64'
# The notification extension adds its own name to this ID, and the test bundle has another one.
host_id=work.layered.tests.PlayableMac

# Keep the sandbox and leave out push, network access and backend credentials.
build_arguments=(
    build-for-testing
    -project App/Playable.xcodeproj
    -scheme PlayableMac
    -destination "$destination"
    -derivedDataPath "$derived"
    -skipPackageUpdates -disableAutomaticPackageResolution
    ${JOBS:+-jobs "$JOBS"}
    "PLAYABLE_IDENTIFIER=$host_id"
    CODE_SIGN_ENTITLEMENTS=
    ENABLE_APP_SANDBOX=YES
    EXCLUDED_SOURCE_FILE_NAMES=Parse.plist
    GENERATE_INFOPLIST_FILE=YES
    INFOPLIST_KEY_LSUIElement=YES
)
# Automatic signing would look for a certificate of the team.
if [[ -n ${CODE_SIGN_IDENTITY:-} ]]; then
    build_arguments+=("CODE_SIGN_IDENTITY=$CODE_SIGN_IDENTITY" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
fi
run_xcodebuild "${build_arguments[@]}"

# Select only the plan for the active SDK, even if older builds are present.
products="$derived/Build/Products"
plan="$products/PlayableMac_macosx$(xcrun --sdk macosx --show-sdk-version)-arm64.xctestrun"
# The Debug entry point skips the application delegate under XCTest.
host_path=Debug/Playable.app
if [[ $(plutil -extract PlayableMacTests.TestHostBundleIdentifier raw "$plan") != "$host_id" ||
      $(plutil -extract PlayableMacTests.TestHostPath raw "$plan") != "__TESTROOT__/$host_path" ]]; then
    echo "The test plan does not select the isolated Playable host." >&2
    exit 1
fi

# Check the signed product before allowing XCTest to launch it.
host="$products/$host_path"
codesign --verify --strict -R="identifier \"$host_id\" and info[CFBundleIdentifier] = \"$host_id\"
    and info[LSUIElement] exists
    and entitlement[\"com.apple.security.app-sandbox\"] exists
    and ! entitlement[\"com.apple.security.network.client\"] exists
    and ! entitlement[\"com.apple.security.network.server\"] exists
    and ! entitlement[\"com.apple.developer.aps-environment\"] exists
    and ! entitlement[\"aps-environment\"] exists" "$host"
# A failed search must also stop the run.
credentials=$(find "$host" -iname Parse.plist)
if [[ -n $credentials ]]; then
    echo "The test host contains Parse.plist." >&2
    exit 1
fi

# Run exactly the checked plan without asking Xcode to regenerate it.
arguments=(
    test-without-building
    -xctestrun "$plan"
    -destination "$destination"
    -derivedDataPath "$derived"
)

if [ $# -gt 0 ]; then
    arguments+=(-only-testing:"PlayableMacTests/$1")
fi

run_xcodebuild "${arguments[@]}"
