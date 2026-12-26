#!/usr/bin/env bash
#
#  run-tests-on.sh
#  Runs the tests of the Mac app for the commit checked out in this folder on another Mac.
#
#      ../../Scripts/run-tests-on.sh <host>
#
#  The other Mac needs SSH access, the Xcode release of the project and a user who is logged in at the screen.
#  It gets the source and the packages, but neither credentials nor settings, and keeps nothing.
#
#  The status 75 means that the other Mac cannot run the tests now. Any other status comes from the tests.
#
#  Copyright © 2026 LAYERED. All rights reserved.
#

set -euo pipefail

# An error before the tests start says nothing about them, here or on the other Mac.
trap 'exit 75' EXIT
host=$1
# shellcheck source=Scripts/watched-run.sh
source "$(dirname "${BASH_SOURCE[0]}")/watched-run.sh"

# What the other Mac does. Its input is an archive of `$1` bytes, and stays open for as long as somebody waits.
read -r -d '' program <<'REMOTE' || true
set -euo pipefail
trap 'exit 75' EXIT
folder=$HOME/Library/Caches/playable-tests
exec 7< "$HOME/Library/Caches"
lockf -s -t 0 7 || postpone 'the other Mac already tests Playable'
runner=$(pgrep -x gitea-runner | head -1) || true
if [[ -n $runner ]] && pgrep -P "$runner" > /dev/null || pgrep -x xcodebuild > /dev/null; then
    postpone 'the other Mac runs a build'
fi
problem=$(screen_problem)
[[ -z $problem ]] || postpone "on the other Mac $problem"
require_space 10 "$HOME"

connection='' ready=''
finish() {
    local status=$?
    trap '' HUP INT TERM
    [[ -z $connection ]] || kill -- "-$connection" 2> /dev/null || true
    stop_job "$folder"
    rm -rf "$folder"
    [[ -n $ready ]] || exit 75
    exit "$status"
}
trap finish EXIT
trap interrupt HUP INT TERM

# A crash can have left a folder.
stop_job "$folder"
rm -rf "$folder"
mkdir "$folder"
cd "$folder"
head -c "$1" | tar -xf -
set -m
{ cat; kill -TERM $$; } <&0 > /dev/null 2>&1 7<&- &
connection=$!
set +m

IFS=+ read -r version _ < .xcode-version || true
[[ ! -d /Applications/Xcode_$version.app ]] || export DEVELOPER_DIR=/Applications/Xcode_$version.app/Contents/Developer
# Two compilers at a time leave memory for other work. The factor comes from measurements on a slower Mac.
export CODE_SIGN_IDENTITY=- JOBS=2 TIME_FACTOR=1.5
Scripts/check-xcode.sh
ready=1
run_job screen_problem nice -n 10 Scripts/run-tests.sh
REMOTE
program="$(declare -f postpone interrupt screen_problem require_space run_job stop_job)
job='' ending=''
$program"

mkdir -p .build
archive=.build/source.tar
git archive -o "$archive" HEAD
tar -rf "$archive" .build/tests/SourcePackages

# The second command keeps the connection open after the archive.
input=.build/input
mkfifo "$input"
{ cat "$archive"; exec sleep 86400; } > "$input" &
connected=''
# shellcheck disable=SC2329 # The trap calls it.
finish() {
    local status=$?
    kill %1 2> /dev/null || true
    [[ -n $connected ]] || exit 75
    exit "$status"
}
trap finish EXIT
trap interrupt HUP INT TERM

status=0
size=$(($(wc -c < "$archive")))
connected=1
ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 "$host" \
    "bash -c $(printf %q "$program") _ $size" < "$input" || status=$?
[[ $status != 255 ]] || postpone 'the connection to the other Mac failed'
exit "$status"
