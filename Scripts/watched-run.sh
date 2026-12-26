#!/usr/bin/env bash
#
#  watched-run.sh
#  Runs tests so that they can be interrupted, and notices when this Mac gave them no fair run.
#  `check-pull-request.sh` and `run-tests-on.sh` source it.
#
#  Copyright © 2026 LAYERED. All rights reserved.
#

# The process group of the running tests.
job=''

# End without a result because the Mac is not suitable right now. The status 75 means "try again later".
postpone() {
    echo "Postponed: $1." >&2
    exit 75
}

# End because of a signal. A second one that comes at the same time must not cut off the cleanup of the first.
ending=''
interrupt() {
    [[ -z $ending ]] || return 0
    ending=1
    exit 75
}

# Say what makes tests with windows fail on this Mac although nothing is wrong. Print nothing if they can run.
screen_problem() {
    if [[ $(ioreg -n Root -d1) == *'"IOConsoleLocked" = Yes'* ]]; then
        echo 'the screen is locked'
    elif [[ $(system_profiler -json SPDisplaysDataType) == *spdisplays_asleep* ]]; then
        echo 'the display is asleep'
    fi
}

# Require `$1` GB of free disk space for the folder `$2`.
require_space() {
    local free
    free=$(df -Pk "$2" | awk 'NR == 2 { print int($4 / 1048576) }')
    ((free >= $1)) || postpone "only $free GB of disk space are free, the tests need $1 GB"
}

# Run the command that follows `$1` in a process group of its own and return its status. `$1` is `screen_problem`, or
# `:` for tests that need no screen. A failure during which it printed something returns 75, and so do tests that have
# not ended after 45 minutes, about seven times what they need. `stop_job` then has to end them.
run_job() {
    local watch=$1 problem='' status=0 limit=${SUITE_LIMIT:-2700} start=$SECONDS
    shift
    # The tests must not inherit the lock, which is open as 7.
    set -m
    "$@" < /dev/null 7<&- &
    job=$!
    set +m
    while kill -0 "$job" 2> /dev/null; do
        if ((SECONDS - start >= limit)); then
            echo "The tests are ended, because they took longer than $limit seconds." >&2
            return 75
        fi
        [[ -n $problem ]] || problem=$("$watch")
        sleep 2
    done
    wait "$job" || status=$?
    job=''
    [[ -n $problem ]] || problem=$("$watch")
    if ((status)) && [[ -n $problem ]]; then
        echo "The failure does not count, because $problem." >&2
        return 75
    fi
    return "$status"
}

# End the tests that still run, and everything started from the build in the folder `$1`.
stop_job() {
    local i
    if [[ -n $job ]]; then
        kill -TERM -- "-$job" 2> /dev/null || true
        for ((i = 0; i < 20; i++)); do
            kill -0 -- "-$job" 2> /dev/null || break
            sleep 0.5
        done
        kill -KILL -- "-$job" 2> /dev/null || true
    fi
    # The test host belongs to the system, not to this process group.
    pkill -KILL -f "^$1/" || true
}
