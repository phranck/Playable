#!/bin/zsh
# Run with `zsh Scripts/AirPlayProbe/build.zsh /path/to/clean/AirplayKit`.
# Use a checkout of the published tag at the revision in `playable-airplay-release.json`.
# This produces an unsigned device bundle. It never signs, installs or runs it.
set -euo pipefail

# Resolve all paths independently of the caller's current directory.
source_dir=${0:A:h}
root=${source_dir:h:h}
sender=${1:?Pass the path to the pinned sender checkout.}
sender=${sender:A}
# Refuse a different release or local changes, including untracked sources.
revision=$(plutil -extract revision raw "$source_dir/../playable-airplay-release.json")
if [[ $(git -C "$sender" rev-parse HEAD) != "$revision" || -n $(git -C "$sender" status --porcelain) ]]; then
    print -u2 "The sender checkout must be clean and match the pinned release."
    exit 1
fi
# The sender lockfile must agree with the application's transitive pins.
lock="$root/App/Podlive.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
jq -e --arg revision "$revision" --slurpfile sender "$sender/Package.resolved" '
    any(.pins[]; .state.revision == $revision) and
    (($sender[0].pins - .pins) | length == 0)
' "$lock" >/dev/null || { print -u2 "The package pins disagree."; exit 1; }

# The deployment version in the standalone bundle also determines the compiler target.
plist="$source_dir/Info.plist"
plutil -lint "$plist"
target="arm64-apple-ios$(plutil -extract MinimumOSVersion raw "$plist")"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
# SwiftPM evaluates manifests on macOS and compiles the package for the iPhone SDK.
scratch="$root/build/AirPlayProbe"
args=(--package-path "$sender" --target PlayableAirplay --triple "$target" --sdk "$sdk"
      --force-resolved-versions --disable-dependency-cache --cache-path "$scratch/cache"
      --scratch-path "$scratch/objects" -c release)
xcrun swift build "${args[@]}"
products=$(xcrun swift build "${args[@]}" --show-bin-path)

# Never overwrite a previous device build.
name=$(plutil -extract CFBundleExecutable raw "$plist")
bundle="$(mktemp -d "$scratch/device.XXXXXX")/$name.app"
mkdir "$bundle"
plutil -convert binary1 -o "$bundle/Info.plist" "$plist"
ditto "$products/swift-crypto_Crypto.bundle" "$bundle/swift-crypto_Crypto.bundle"
xcrun --sdk iphoneos swiftc -parse-as-library -swift-version 6 -warnings-as-errors -O \
    -sdk "$sdk" -target "$target" -I "$products" -I "$sender/Sources/CPlayableAirplay/include" \
    "$source_dir"/*.swift "$products"/{BigInt,Crypto,CPlayableAirplay,PlayableAirplaySender,PlayableAirplayDevices,PlayableAirplay}.o \
    -o "$bundle/$name"
xcrun vtool -show-build "$bundle/$name"
