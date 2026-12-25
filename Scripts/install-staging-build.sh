#!/usr/bin/env bash
# Build Playable Test for the Mac the way Playable ships, and install it into ~/Applications.
#
# It has its own identifier, so it keeps its data apart from Playable and Podlive. It talks only to the staging server.
set -euo pipefail
umask 077
# shellcheck source=Scripts/staging-build.sh
source "$(dirname "$0")/staging-build.sh"

if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [STAGING_PLIST]" >&2
    exit 1
fi

readonly configuration="${1-$root/Config/Staging/Parse.plist}"
readonly identifier="work.layered.playable-mac.staging"
readonly installed="$HOME/Applications/$display_name.app"

# A running app would lose the files it still reads. Quitting it is up to the person who uses it.
refuse_if_running() {
    if pgrep -f "$installed/Contents/MacOS/" >/dev/null; then
        echo "$display_name is running from ~/Applications. Quit it, then run this again." >&2
        exit 1
    fi
}

refuse_if_running
check_staging_configuration "$configuration"

# The copy holds the credentials and the build, so it goes when the script ends.
mkdir -p "$root/.build"
work="$(mktemp -d "$root/.build/mac-staging.XXXXXX")"
trap 'rm -rf "$work"' EXIT
prepare_staging_sources "$work" "$configuration" "macOS/Supporting Files/Playable-Info.plist"

# Set ALLOW_PROVISIONING_UPDATES=1 once for a new identifier or capability, so Xcode may update the developer account.
xcodebuild ${ALLOW_PROVISIONING_UPDATES:+-allowProvisioningUpdates} -project "$work/App/Playable.xcodeproj" -scheme PlayableMac -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$work/DerivedData" \
    -clonedSourcePackagesDirPath "${SOURCE_PACKAGES_DIR:-$root/.build/SourcePackages}" \
    -disableAutomaticPackageResolution -skipPackageUpdates \
    PLAYABLE_IDENTIFIER="$identifier" PLAYABLE_CLOUD_ENVIRONMENT=Development build

# Check the actual signed product before installing it.
readonly app="$work/DerivedData/Build/Products/Release/Playable.app"
codesign --verify --strict -R="identifier \"$identifier\"" "$app"
# Without this entitlement AirPlay cannot open its sockets, which looks like a speaker that refuses.
codesign --verify --strict -R='entitlement["com.apple.security.network.server"] exists' "$app"
# Without this one no window opens to choose or save the file with the subscriptions.
codesign --verify --strict -R='entitlement["com.apple.security.files.user-selected.read-write"] exists' "$app"
# Without this container the app crashes at launch. Reports of a test version belong to the development data.
entitlements="$(codesign -d --entitlements - --xml "$app" 2>/dev/null)"
grep -q '<string>iCloud.work.layered.playable</string>' <<<"$entitlements"
grep -q '<key>com.apple.developer.icloud-container-environment</key><string>Development</string>' <<<"$entitlements"
# The app and its notification extension share the settings and the announced broadcasts through this group.
readonly extension="$app/Contents/PlugIns/PlayableNotificationService.appex"
codesign --verify --strict -R="identifier \"$identifier.NotificationService\"" "$extension"
for bundle in "$app" "$extension"; do
    grep -q "<string>group.$identifier</string>" <<<"$(codesign -d --entitlements - --xml "$bundle" 2>/dev/null)"
    [[ $(plutil -extract LWAppGroup raw "$bundle/Contents/Info.plist") == "group.$identifier" ]]
done
# macOS starts the extension only in a sandbox, and it asks the server about every broadcast.
for entitlement in app-sandbox network.client; do
    codesign --verify --strict -R="entitlement[\"com.apple.security.$entitlement\"] exists" "$extension"
done
has_staging_endpoint "$extension/Contents/Resources/Parse.plist"
[[ $(plutil -extract CFBundleDisplayName raw "$app/Contents/Info.plist") == "$display_name" ]]
has_staging_endpoint "$app/Contents/Resources/Parse.plist"

refuse_if_running
mkdir -p "$HOME/Applications"
rm -rf "$installed"
ditto "$app" "$installed"
echo "$installed"
