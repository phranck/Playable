#!/usr/bin/env bash
#
#  check-pull-request.sh
#  Tests a pull request of this repository the way it would be on `main`, and reports the result to GitHub as the
#  commit status "Local tests".
#
#      Scripts/check-pull-request.sh [--here] <number>
#
#  It merges the pull request with the current `main` in a fresh checkout and runs only the tests that the changed
#  paths need. The tests of the Mac app can run on another Mac, which `--here` prevents. PLAYABLE_TEST_HOST or a
#  setting outside the repository names it as SSH does:
#
#      git config playable.testHost <host>
#
#  Exit status:
#      0   All needed tests passed.
#      1   Tests failed.
#      2   This pull request cannot be tested, for example because it conflicts with `main`.
#      75  No result was reported, because a Mac was not suitable, GitHub was out of reach, the tests hung or something
#          moved. Try again later.
#
#  Neither an interruption nor a crash leaves anything that the next run would not clear. The exception is a `kill -9` of
#  this script: tests that run at that moment go on until they end, and have to be ended by hand before the next run.
#
#  Copyright © 2026 LAYERED. All rights reserved.
#

set -euo pipefail

scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$scripts/.."
# shellcheck source=Scripts/watched-run.sh
source Scripts/watched-run.sh

locked='' reported=''
finish() {
    local status=$?
    trap '' HUP INT TERM
    # Without a reported result, no error along the way says anything about the pull request.
    [[ -n $reported || $status == 2 ]] || status=75
    [[ -z $locked ]] || clear_run || true
    exit "$status"
}
trap finish EXIT
trap 'exit 75' HUP INT TERM

refuse() {
    echo "$1" >&2
    exit 2
}

host=${PLAYABLE_TEST_HOST-$(git config playable.testHost || true)}
if [[ ${1:-} == --here ]]; then
    host=''
    shift
fi
number=${1:-}
[[ $# == 1 && $number =~ ^[0-9]+$ ]] || refuse 'Usage: Scripts/check-pull-request.sh [--here] <number>'

# All worktrees share the lock and the folder.
common=$(git rev-parse --path-format=absolute --git-common-dir)
build=$(dirname "$common")/.build
folder=$build/pull-request
source=$folder/source

# Set the status of the commit `$1` to the state `$2` with the description `$3`.
report() {
    gh api -X POST "repos/{owner}/{repo}/statuses/$1" -f "state=$2" -f context='Local tests' -f "description=$3" > /dev/null
}

# Remove the checkout and end a status that would stay pending. This also clears what a crash left.
clear_run() {
    cd "$scripts/.."
    stop_job "$folder"
    rm -rf "$source"
    if [[ -s $folder/pending ]] && ! report "$(< "$folder/pending")" error 'Not tested to the end, the check has to run again'; then
        echo 'The status on GitHub is still pending. The next run tries to end it.' >&2
    else
        rm -rf "$folder"
    fi
    # Git keeps a checkout locked if it died whilst creating it. Usually none is left, which is an error for git.
    git worktree remove --force --force "$source" 2> /dev/null || true
}

# Print the head commit of the pull request. Accept only an open one for `main` from this repository, never a fork.
read_head() {
    local answer state base fork head
    answer=$(gh pr view "$number" --json state,baseRefName,isCrossRepository,headRefOid \
        --jq '[.state, .baseRefName, .isCrossRepository, .headRefOid] | @tsv') || exit 75
    IFS=$'\t' read -r state base fork head <<< "$answer"
    [[ $state == OPEN ]] || refuse "Pull request $number is not open."
    [[ $base == main ]] || refuse "Pull request $number is not for main."
    [[ $fork == false ]] || refuse "Pull request $number comes from a fork, whose code does not run here."
    echo "$head"
}

read_main() {
    git ls-remote --exit-code origin refs/heads/main | cut -f 1 || exit 75
}

exec 7< "$common"
lockf -s -t 0 7 || postpone 'another pull request is being tested'
locked=1
clear_run

head=$(read_head)
main=$(read_main)
git fetch -q origin "$main" "$head"
on_main="on main ${main:0:8}"

# Git ends with 1 for a conflict and with another status for an error.
status=0
tree=$(git merge-tree --write-tree --name-only --no-messages "$main" "$head") || status=$?
if ((status == 1)); then
    refuse "Pull request $number conflicts with main in:"$'\n'"$(tail -n +2 <<< "$tree")"
fi
((status == 0)) || exit 75
merge=$(git commit-tree -p "$main" -p "$head" -m "Merge pull request $number for its tests" "$tree")
suites=$(git -c core.quotePath=false diff --name-only --no-renames "$main" "$merge" | Scripts/changed-tests.sh)
if [[ -z $suites ]]; then
    report "$head" success "No app tests needed $on_main"
    reported=1
    echo "Pull request $number needs no app tests."
    exit
fi

# Tests on this Mac would disturb a listener, and the tests of the Mac app need its screen.
if [[ -z $host || $suites == *iphone* ]]; then
    ! pgrep -f 'Playable Test\.app/Contents/MacOS/' > /dev/null || postpone 'Playable Test is running'
fi
if [[ -z $host && $suites == *mac* ]]; then
    problem=$(screen_problem)
    [[ -z $problem ]] || postpone "$problem"
fi
[[ -d $build/SourcePackages ]] || postpone 'the packages are missing until an app was built here once'
mkdir -p "$folder"
require_space 5 "$folder"

git worktree add -q --detach "$source" "$merge"
mkdir -p "$source/.build/tests"
# A clone takes no space on APFS.
cp -cR "$build/SourcePackages" "$source/.build/tests/" 2> /dev/null || cp -R "$build/SourcePackages" "$source/.build/tests/"
cd "$source"
if [[ -z $host || $suites == *iphone* ]]; then
    Scripts/check-xcode.sh || postpone 'this Mac needs another Xcode'
fi

echo "$head" > "$folder/pending"
report "$head" pending "Testing $suites $on_main"

failed=''
for suite in $suites; do
    status=0
    if [[ $suite == iphone ]]; then
        # All runs share one simulator.
        for ((waits = 0; ; waits++)); do
            pgrep -f '^[^ ]*xcodebuild test .*-scheme Playable( |$)' > /dev/null || break
            ((waits < 60)) || postpone 'other iPhone tests have used the simulator for 30 minutes'
            ((waits)) || echo 'Waiting for other iPhone tests.'
            sleep 30
        done
        run_job : Scripts/run-iphone-tests.sh || status=$?
    elif [[ -n $host ]]; then
        run_job : "$scripts/run-tests-on.sh" "$host" || status=$?
    else
        run_job screen_problem Scripts/run-tests.sh || status=$?
    fi
    [[ $status != 75 ]] || exit 75
    ((status == 0)) || failed+="${failed:+ and }$suite"
done
cd "$scripts/.."

if [[ -n $failed ]]; then
    state=failure result="Failed: $failed, $on_main"
else
    [[ $(read_main) == "$main" ]] || postpone 'main moved during the tests, so the result says nothing about it'
    [[ $(read_head) == "$head" ]] || postpone 'the pull request got new commits during the tests'
    state=success result="Passed: ${suites/ / and }, $on_main"
fi
report "$head" "$state" "$result"
reported=1
rm "$folder/pending"
echo "$result"
[[ $state == success ]]
