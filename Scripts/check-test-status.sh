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

# Texts and design files need no Mac, the code of one app only its own tests, and shared code or an unknown path both.
check_selection '' README.md ReleaseNotes/1.4.0.en.md Screenshots/hero.png \
    Catalog/bindings/assign.py 'Ressources/Podlive Icon/index.html' .github/workflows/checks.yml
check_selection mac App/macOS/Swift/README.md App/Tests/macOS/FeedCoverTests.swift
check_selection mac THIRD-PARTY-NOTICES.md
check_selection iphone App/iOS/Info.plist App/Tests/iOS/LWAboutTests.m App/LiveActivity/Info.plist README.md
check_selection 'mac iphone' App/iOS/Info.plist App/macOS/Swift/README.md
for path in App/iOS/AppIcons/LiveLight.icon/icon.json App/macOS/Swift/About/Resources/en.lproj/AboutStory.md App/Shared/Macros.h \
    App/Playable.xcodeproj/project.pbxproj Scripts/run-tests.sh .xcode-version \
    Packages/Books/Package.swift Makefile .gitattributes; do
    check_selection 'mac iphone' "$path"
done

# Try the check of a pull request in a repository of its own. GitHub, the other Mac and the app tests are stand-ins.
sandbox=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/home/Library/Caches"
stand_in() { { echo '#!/usr/bin/env bash'; cat; } > "$sandbox/bin/$1" && chmod +x "$sandbox/bin/$1"; }
stand_in gh <<'EOF'
if [[ $1 == pr ]]; then
    printf '%s\t%s\t%s\t%s\n' OPEN main "${FORK:-false}" "$(git ls-remote origin "refs/pull/$3/head" | cut -f 1)"
else
    printf '%s\n' "$*" >> "$SANDBOX/statuses"
fi
EOF
stand_in ssh <<'EOF'
[[ -z ${UNREACHABLE:-} ]] || exit 255
echo "$*" | head -1 >> "$SANDBOX/connections"
[[ -z ${BROKEN:-} ]] || exec bash -c "${*: -1}" < <(head -c 5000)
exec bash -c "${*: -1}"
EOF
stand_in ioreg <<'EOF'
[[ ! -e $SANDBOX/locked ]] || echo '"IOConsoleLocked" = Yes'
EOF
stand_in system_profiler <<< ''
stand_in df <<'EOF'
printf 'Filesystem Blocks Used Available\n/ 0 0 %s\n' "${FREE:-99999999}"
EOF
# The tests wait seldom, so the pauses between two looks can be short.
stand_in sleep <<'EOF'
[[ $1 != 2 && $1 != 30 ]] || set -- 0.1
exec /bin/sleep "$@"
EOF
# shellcheck disable=SC2016 # The stand-ins evaluate these.
stand_in lockf <<< 'exit "${LOCKED_OUT:-0}"'
# shellcheck disable=SC2016
stand_in pgrep <<< '[[ -n ${RUNNING:-} && $* == *"$RUNNING"* ]]'

git() { command git -c user.name=Test -c user.email=test@example.invalid -c commit.gpgSign=false -c init.defaultBranch=main "$@"; }
work=$sandbox/work
git init -q --bare "$sandbox/origin"
git init -q "$work"
cd "$work"
git remote add origin "$sandbox/origin"
mkdir -p Scripts App/iOS App/macOS .build/SourcePackages
cp "$scripts"/*.sh Scripts
for app in mac iphone; do
    [[ $app == mac ]] && file=Scripts/run-tests.sh || file=Scripts/run-iphone-tests.sh
    cat > "$file" <<EOF
#!/usr/bin/env bash
[[ -d .build/tests/SourcePackages ]] || exit 9
echo "$app \${TIME_FACTOR:-1}" >> "\$SANDBOX/runs"
[[ -z \${DURING:-} ]] || eval "\$DURING"
[[ \${FAIL:-} != $app ]]
EOF
done
echo .build > .gitignore
echo 1+A > .xcode-version
echo one | tee App/iOS/both.txt > App/macOS/one.txt
git add . && git commit -qm Before && git push -q origin main

# Offer the changed files as pull request `$1`, each with the content `$2`.
offer() {
    local number=$1 text=$2 file
    shift 2
    git checkout -q --detach main
    for file in "$@"; do echo "$text" > "$file"; done
    git add . && git commit -qm "Change $number" && git push -q origin "HEAD:refs/pull/$number/head"
    git checkout -q main
}
offer 1 new README.md
# Git quotes a path with other than ASCII characters unless told otherwise, and a quoted path matches no folder.
offer 2 new App/iOS/Übersicht.m
offer 3 new App/macOS/Window.m
third=$(git ls-remote origin refs/pull/3/head | cut -f 1)
offer 4 new App/iOS/View.m App/macOS/View.m
offer 5 two App/iOS/both.txt
git checkout -q --detach main && echo three > App/iOS/both.txt && git commit -qam Conflict
git push -q origin HEAD:refs/pull/6/head && git checkout -q main
offer 7 merged App/iOS/both.txt
git push -q origin "$(git ls-remote origin refs/pull/7/head | cut -f 1):main"

# Check pull request `$4`, with `$5` and following in the environment. Compare the exit status with `$1`,
# the started tests with `$2` and the reported states with `$3`, and expect nothing to be left behind.
check_pull_request() {
    local expected=$1 runs=$2 states=$3 number=$4 actual=0
    shift 4
    rm -f "$sandbox"/{runs,statuses,connections,locked}
    env -u TIME_FACTOR PATH="$sandbox/bin:$PATH" HOME="$sandbox/home" SANDBOX="$sandbox" PLAYABLE_TEST_HOST= \
        GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid \
        "$@" bash -c 'echo $$ > "$SANDBOX/process"; exec Scripts/check-pull-request.sh "$@"' _ ${here:+--here} "$number" > "$sandbox/output" 2>&1 || actual=$?
    touch "$sandbox/runs" "$sandbox/statuses"
    runs="$runs|$states" states=$(sed -E 's/.*state=([a-z]+).*/\1/' "$sandbox/statuses" | paste -sd ' ' -)
    if [[ $actual != "$expected" || "$(paste -sd ' ' - < "$sandbox/runs")|$states" != "$runs" ]]; then
        printf 'Pull request %s (%s) ended with %s instead of %s, runs and states "%s" instead of "%s":\n' "$number" "$*" \
            "$actual" "$expected" "$(paste -sd ' ' - < "$sandbox/runs")|$states" "$runs" >&2
        cat "$sandbox/output" >&2
        exit 1
    fi
    if [[ -e .build/pull-request || -n $(ls "$sandbox/home/Library/Caches") || $(git worktree list | wc -l) -ne 1 ]]; then
        printf 'Pull request %s (%s) left something behind.\n' "$number" "$*" >&2
        exit 1
    fi
}

# Only the needed tests run, on the merge, and the status names the tested commit of main.
check_pull_request 0 '' 'success' 1
check_pull_request 0 'iphone 1' 'pending success' 2
check_pull_request 0 'mac 1 iphone 1' 'pending success' 4
grep -q "statuses/$(git ls-remote origin refs/pull/4/head | cut -f 1) .*on main $(git ls-remote origin refs/heads/main | cut -c 1-8)" "$sandbox/statuses"
check_pull_request 1 'mac 1 iphone 1' 'pending failure' 4 FAIL=mac
check_pull_request 1 'mac 1 iphone 1' 'pending failure' 4 FAIL=iphone
# The simulator is free only after other iPhone tests, but the wait for a run that hangs ends.
check_pull_request 75 '' 'pending error' 2 RUNNING='scheme Playable'
# A conflict and a fork cannot be tested.
check_pull_request 2 '' '' 6
grep -q App/iOS/both.txt "$sandbox/output"
check_pull_request 2 '' '' 2 FORK=true
# Nothing starts whilst this Mac is unsuitable, and nothing then counts as a failure.
check_pull_request 75 '' '' 2 LOCKED_OUT=75
check_pull_request 75 '' '' 2 RUNNING='Playable Test'
check_pull_request 75 '' '' 2 FREE=1000000
# shellcheck disable=SC2016 # The stand-in for the tests evaluates these.
{
    check_pull_request 75 'mac 1' 'pending error' 3 DURING='touch "$SANDBOX/locked"; sleep 1' FAIL=mac
    # What moved in the meantime was not tested.
    check_pull_request 75 'mac 1' 'pending error' 3 DURING='git push -qf origin "$(git ls-remote origin refs/pull/1/head | cut -f 1):main"'
    check_pull_request 75 'mac 1' 'pending error' 3 DURING='git push -qf origin origin/main:refs/pull/3/head'
    # An interruption ends the tests and cleans up, on both Macs.
    git push -qf origin "$third:refs/pull/3/head"
    interrupt='kill $(cat "$SANDBOX/process"); sleep 60; echo survived >> "$SANDBOX/runs"'
    check_pull_request 75 'mac 1' 'pending error' 3 DURING="$interrupt"
    check_pull_request 75 'mac 1.5' 'pending error' 3 PLAYABLE_TEST_HOST=other DURING="$interrupt"
}
# A locked screen matters only to the Mac app, and only where it runs.
stand_in ioreg <<< 'echo "\"IOConsoleLocked\" = Yes"'
check_pull_request 75 '' '' 3
check_pull_request 0 'iphone 1' 'pending success' 2
stand_in ioreg <<< ''

# With another Mac the Mac app is tested there, with wider time limits.
check_pull_request 0 'mac 1.5 iphone 1' 'pending success' 4 PLAYABLE_TEST_HOST=other
check_pull_request 1 'mac 1.5' 'pending failure' 3 PLAYABLE_TEST_HOST=other FAIL=mac
check_pull_request 75 '' 'pending error' 3 PLAYABLE_TEST_HOST=other UNREACHABLE=1
check_pull_request 75 '' 'pending error' 3 PLAYABLE_TEST_HOST=other RUNNING=xcodebuild
# A broken transfer is no failed test.
check_pull_request 75 '' 'pending error' 3 PLAYABLE_TEST_HOST=other BROKEN=1
here=1 check_pull_request 0 'mac 1' 'pending success' 3 PLAYABLE_TEST_HOST=other
cd "$scripts/.."
unset -f git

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
