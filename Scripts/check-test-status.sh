#!/usr/bin/env bash
# Check the shell code around the tests without invoking Xcode or launching an app.
set -euo pipefail

scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Compare the status of the Xcode check with `$1` while `xcodebuild` reports version `$2` and build `$3`.
check_xcode() {
    # The check runs as its own process, so the stand-in has to be exported.
    local actual=0
    (
        reported=$(printf 'Xcode %s\nBuild version %s' "$2" "$3")
        # shellcheck disable=SC2329 # The check calls it.
        xcodebuild() { printf '%s\n' "$reported"; }
        export reported
        export -f xcodebuild
        "$scripts/check-xcode.sh"
    ) >/dev/null 2>&1 || actual=$?
    if [[ $actual != "$1" ]]; then
        printf 'Xcode %s (%s) ended the check with status %s instead of %s.\n' "$2" "$3" "$actual" "$1" >&2
        exit 1
    fi
}

# Only the pinned release passes. A beta has the version of the release and another build.
IFS=+ read -r version build < "$scripts/../.xcode-version"
check_xcode 0 "$version" "$build"
check_xcode 1 "$version.1" "$build"
check_xcode 1 "$version" "${build}x"

# Compare the tests selected for the changed paths `$2` and following with `$1`.
check_selection() {
    local expected=$1 actual
    shift
    actual=$(printf '%s\n' "$@" | "$scripts/changed-tests.sh")
    if [[ $actual != "$expected" ]]; then
        printf 'The paths "%s" selected %s instead of %s.\n' "$*" "$actual" "$expected" >&2
        exit 1
    fi
}

# Documents and design files need no Mac, the code of one app only its own tests, and shared code or an unknown path both.
check_selection '[]' README.md Documents/adr/0001-objective-c-appkit-core-animation.md Screenshots/hero.png \
    Catalog/bindings/assign.py 'Ressources/Podlive Icon/index.html' .github/workflows/bindings.yml
check_selection '["mac"]' App/macOS/Swift/README.md App/Tests/macOS/FeedCoverTests.swift
check_selection '["mac"]' THIRD-PARTY-NOTICES.md
check_selection '["iphone"]' App/iOS/Info.plist App/Tests/iOS/LWAboutTests.m App/LiveActivity/Info.plist README.md
check_selection '["mac","iphone"]' App/iOS/Info.plist App/macOS/Swift/README.md
for path in App/iOS/AppIcons/LiveLight.icon/icon.json App/macOS/Swift/About/Resources/en.lproj/AboutStory.md App/Shared/Macros.h \
    App/Playable.xcodeproj/project.pbxproj Scripts/run-tests.sh .xcode-version .github/workflows/checks.yml \
    Packages/Books/Package.swift Makefile .gitattributes; do
    check_selection '["mac","iphone"]' "$path"
done

# Git quotes a path with other than ASCII characters unless told otherwise, and a quoted path matches no folder.
# The command comes from the workflow, so this checks the one that runs there.
diff_command=$(grep -o 'git .*diff .* HEAD^1 HEAD' "$scripts/../.github/workflows/checks.yml")
repository=$(mktemp -d)
trap 'rm -rf "$repository"' EXIT
(
    cd "$repository"
    commit() { git -c user.name=Test -c user.email=test@example.invalid -c commit.gpgSign=false commit -q --allow-empty -m "$1"; }
    git init -q
    commit Before
    mkdir -p App/iOS
    touch App/iOS/Übersicht.m
    git add .
    commit After
)
changed=$(cd "$repository" && bash -c "$diff_command")
check_selection '["iphone"]' "$changed"

# Stand in for `xcodebuild` with a diagnostic on stderr and a chosen exit status.
xcodebuild() {
    printf '%s\n' "$1" >&2
    return "$2"
}

# shellcheck source=Scripts/run-tests.sh
source "$scripts/run-tests.sh"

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
