# Shared by the scripts that build Playable Test for iPhone and Mac. Source this file, do not run it.
# shellcheck shell=bash

readonly display_name="Playable Test"
readonly endpoint="https://parse-server-staging.podlive.eu/parse"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Check the private input or signed output in $1. Compare bytes so a trailing newline
# fails the same exact URL check as `LWBackendSwitch`.
has_staging_endpoint() {
    [[ $(plutil -extract Backends raw -expect array "$1") == 1 ]] &&
        plutil -extract Backends.0.ParseServerUrl raw -expect string -n "$1" |
        cmp -s - <(printf '%s' "$endpoint")
}

# Reject a file with two servers and any production entry in $1 before copying credentials.
check_staging_configuration() {
    if ! has_staging_endpoint "$1"; then
        echo "Provide a private configuration with one staging entry." >&2
        exit 1
    fi
    for field in ParseApplicationId ParseClientKey; do
        if ! plutil -extract "Backends.0.$field" raw -expect string "$1" | grep -q '[^[:space:]]'; then
            echo "Missing staging $field." >&2
            exit 1
        fi
    done
}

# Copy tracked inputs into the private directory $1 so the production icons stay intact, and add the configuration $2.
# $3 is the app's Info.plist below `App`.
prepare_staging_sources() {
    git -C "$root" ls-files -z App THIRD-PARTY-NOTICES.md |
        tar -C "$root" -cf - --null -T - | tar -C "$1" -xf -
    install -m 600 "$2" "$1/App/iOS/Parse.plist"
    # Every icon that a tester can choose carries the badge. The Mac app uses one of them.
    for icon in "$1"/App/iOS/AppIcons/*.icon; do
        install -m 600 "$root/Scripts/staging-badge.svg" "$icon/Assets/staging-badge.svg"
        plutil -insert groups.0.layers.0 -json '{"image-name":"staging-badge.svg","name":"Staging","hidden":false}' "$icon/icon.json"
    done
    plutil -insert CFBundleDisplayName -string "$display_name" "$1/App/$3"
}
