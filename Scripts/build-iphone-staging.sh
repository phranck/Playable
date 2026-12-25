#!/usr/bin/env bash
# Build a signed staging preview without changing the app installed on a phone.
set -euo pipefail
umask 077
# shellcheck source=Scripts/staging-build.sh
source "$(dirname "$0")/staging-build.sh"

# Build settings affect optimization only. The app identity and server are fixed.
readonly build_configuration="${3-Debug}"
if [[ $# -lt 2 || $# -gt 3 || ! $2 =~ ^[1-9][0-9]*$ || ! $build_configuration =~ ^(Debug|Release)$ ]]; then
    echo "Usage: $0 STAGING_PLIST BUILD_NUMBER [Debug|Release]" >&2
    exit 1
fi

readonly configuration="$1"
readonly build_number="$2"
readonly identifier="work.layered.playable-ios.staging"

check_staging_configuration "$configuration"

mkdir -p "$root/.build"
work="$(mktemp -d "$root/.build/iphone-staging.XXXXXX")"
prepare_staging_sources "$work" "$configuration" iOS/Info.plist
# The pictures of the icons inside the app carry the badge too.
"$root/Scripts/render-app-icons.sh" "$work/App/iOS/AppIcons"

# Set ALLOW_PROVISIONING_UPDATES=1 once after a capability changed, so Xcode may update the developer account.
xcodebuild ${ALLOW_PROVISIONING_UPDATES:+-allowProvisioningUpdates} -project "$work/App/Playable.xcodeproj" -scheme Playable -configuration "$build_configuration" \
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
grep -q '<string>iCloud.work.layered.playable</string>' < <(codesign -d --entitlements - --xml "$app" 2>/dev/null)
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
