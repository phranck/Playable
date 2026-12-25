#!/usr/bin/env bash
#
#  check-xcode.sh
#  Fails unless the selected Xcode is the release in `.xcode-version`.
#
#  The file holds the version and the build, because a beta has the same version as its release. The test
#  scripts call this check, and `run-tests-on.sh` selects the Xcode of the other Mac from the same file.
#
#  Copyright © 2026 LAYERED. All rights reserved.
#

set -euo pipefail

IFS=+ read -r version build < "$(dirname "${BASH_SOURCE[0]}")/../.xcode-version"
expected=$(printf 'Xcode %s\nBuild version %s' "$version" "$build")
selected=$(xcodebuild -version)
if [[ $selected != "$expected" ]]; then
    printf 'The project needs Xcode %s (%s), but the selected one is:\n%s\n' "$version" "$build" "$selected" >&2
    exit 1
fi
