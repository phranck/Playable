#!/usr/bin/env bash
# Check the Mac runner's filter without invoking Xcode or launching the app.
set -euo pipefail

# Stand in for `xcodebuild` with a diagnostic on stderr and a chosen exit status.
xcodebuild() {
    printf '%s\n' "$1" >&2
    return "$2"
}

# shellcheck source=Scripts/run-tests.sh
source "$(dirname "${BASH_SOURCE[0]}")/run-tests.sh"

# Compare the status and input line with the expected filtered output in `$3`.
check_status() {
    # Keep zero on success and capture a failure before another command runs.
    local actual=0 output
    output=$(run_xcodebuild "$2" "$1") || actual=$?
    if [[ $actual != "$1" || $output != "$3" ]]; then
        printf 'Input "%s" with status %s produced "%s" with status %s.\n' "$2" "$1" "$output" "$actual" >&2
        exit 1
    fi
}

# Exercise both outcomes of `grep` for success and two distinct failure codes.
for expected in 0 65 74; do
    check_status "$expected" 'error: fixture' 'error: fixture'
    check_status "$expected" 'unmatched' ''
done
