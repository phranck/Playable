#!/usr/bin/env bash
# Build a signed staging preview without changing the app installed on a phone.
set -euo pipefail
umask 077

# Build settings affect optimization only. The app identity and server are fixed.
readonly build_configuration="${3-Debug}"
if [[ $# -lt 2 || $# -gt 3 || ! $2 =~ ^[1-9][0-9]*$ || ! $build_configuration =~ ^(Debug|Release)$ ]]; then
    echo "Usage: $0 STAGING_PLIST BUILD_NUMBER [Debug|Release]" >&2
    exit 1
fi

readonly configuration="$1"
readonly build_number="$2"
readonly identifier="work.layered.playable-ios.staging"
readonly display_name="Playable Test"
readonly endpoint="https://parse-server-staging.podlive.eu/parse"
root="$(cd "$(dirname "$0")/.." && pwd)"

# Check the private input or signed output in $1. Compare bytes so a trailing newline
# fails the same exact URL check as `LWBackendSwitch`.
has_staging_endpoint() {
    [[ $(plutil -extract Backends raw -expect array "$1") == 1 ]] &&
        plutil -extract Backends.0.ParseServerUrl raw -expect string -n "$1" |
        cmp -s - <(printf '%s' "$endpoint")
}

# Reject the Mac's two-server file and any production entry before copying credentials.
if ! has_staging_endpoint "$configuration"; then
    echo "Provide a private configuration with one staging entry." >&2
    exit 1
fi
for field in ParseApplicationId ParseClientKey; do
    if ! plutil -extract "Backends.0.$field" raw -expect string "$configuration" | grep -q '[^[:space:]]'; then
        echo "Missing staging $field." >&2
        exit 1
    fi
done

# Copy tracked inputs into a private directory so the production icons stay intact.
mkdir -p "$root/.build"
work="$(mktemp -d "$root/.build/iphone-staging.XXXXXX")"
git -C "$root" ls-files -z App THIRD-PARTY-NOTICES.md |
    tar -C "$root" -cf - --null -T - | tar -C "$work" -xf -
install -m 600 "$configuration" "$work/App/iOS/Parse.plist"
# Every icon that a tester can choose carries the badge, and so do its pictures inside the app.
for icon in "$work"/App/iOS/AppIcons/*.icon; do
    install -m 600 "$root/Scripts/staging-badge.svg" "$icon/Assets/staging-badge.svg"
    plutil -insert groups.0.layers.0 -json '{"image-name":"staging-badge.svg","name":"Staging","hidden":false}' "$icon/icon.json"
done
"$root/Scripts/render-app-icons.sh" "$work/App/iOS/AppIcons"
plutil -insert CFBundleDisplayName -string "$display_name" "$work/App/iOS/Info.plist"

# Set ALLOW_PROVISIONING_UPDATES=1 once after a capability changed, so Xcode may update the developer account.
xcodebuild ${ALLOW_PROVISIONING_UPDATES:+-allowProvisioningUpdates} -project "$work/App/Podlive.xcodeproj" -scheme Playable -configuration "$build_configuration" \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/DerivedData" \
    -clonedSourcePackagesDirPath "${SOURCE_PACKAGES_DIR:-$root/.build/SourcePackages}" \
    -disableAutomaticPackageResolution -skipPackageUpdates \
    PLAYABLE_IDENTIFIER="$identifier" PLAYABLE_CLOUD_ENVIRONMENT=Development CURRENT_PROJECT_VERSION="$build_number" build

# Check the actual signed product before offering it for installation.
readonly app="$work/DerivedData/Build/Products/$build_configuration-iphoneos/Playable.app"
codesign --verify --strict -R="identifier \"$identifier\"" "$app"
# Without this entitlement the app receives no pushes.
codesign --verify --strict -R='entitlement["aps-environment"] exists' "$app"
# Without this container the app crashes at launch.
codesign -d --entitlements - --xml "$app" 2>/dev/null | grep -q '<string>iCloud.work.layered.playable</string>'
# Each extension carries its own identifier below the app's, and iOS installs it only with the same build number.
for name in LiveActivity NotificationService; do
    extension="$app/PlugIns/Playable$name.appex"
    codesign --verify --strict -R="identifier \"$identifier.$name\"" "$extension"
    [[ $(plutil -extract CFBundleVersion raw "$extension/Info.plist") == "$build_number" ]]
done
[[ $(plutil -extract CFBundleDisplayName raw "$app/Info.plist") == "$display_name" ]]
[[ $(plutil -extract CFBundleVersion raw "$app/Info.plist") == "$build_number" ]]
has_staging_endpoint "$app/Parse.plist"
echo "$app"
