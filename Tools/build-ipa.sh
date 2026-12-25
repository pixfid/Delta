#!/bin/bash
# Builds build/ipa/Delta.ipa.
#
#   Tools/build-ipa.sh                    unsigned: sign it when installing (Sideloadly, AltStore…)
#   TEAM_ID=ABCDE12345 Tools/build-ipa.sh signed with your Apple developer team
#
# METHOD, for a signed build: debugging (default), release-testing,
# app-store-connect or enterprise. A signed build may create a certificate and
# a provisioning profile in your Apple account; Xcode must be signed in to it.
# BUILD_NUMBER overrides the build number from project.yml.
set -euo pipefail
cd "$(dirname "$0")/.."

out=build/ipa
archive=$out/Delta.xcarchive
log=$out/build.log
team=${TEAM_ID:-}
rm -rf "$out"
mkdir -p "$out"

fail() { grep -E "error:" "$log" | sort -u >&2 || tail -20 "$log" >&2; echo "Failed, full log: $log" >&2; exit 1; }

if command -v xcodegen >/dev/null; then xcodegen -q; fi

settings=()
if [[ -n $team ]]; then
    settings+=(DEVELOPMENT_TEAM="$team" -allowProvisioningUpdates)
else
    settings+=(CODE_SIGNING_ALLOWED=NO)
fi
if [[ -n ${BUILD_NUMBER:-} ]]; then settings+=(CURRENT_PROJECT_VERSION="$BUILD_NUMBER"); fi

echo "Archiving…"
xcodebuild -project Delta.xcodeproj -scheme Delta -configuration Release -destination 'generic/platform=iOS' \
    -archivePath "$archive" "${settings[@]}" archive >"$log" 2>&1 || fail

if [[ -n $team ]]; then
    echo "Exporting…"
    options=$out/ExportOptions.plist
    plutil -create xml1 "$options"
    plutil -insert method -string "${METHOD:-debugging}" "$options"
    plutil -insert teamID -string "$team" "$options"
    plutil -insert signingStyle -string automatic "$options"
    # Without this Xcode uploads an app-store-connect build instead of saving it.
    plutil -insert destination -string export "$options"
    xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out" -exportOptionsPlist "$options" \
        -allowProvisioningUpdates >>"$log" 2>&1 || fail
else
    mkdir "$out/Payload"
    ditto "$archive/Products/Applications/Delta.app" "$out/Payload/Delta.app"
    (cd "$out" && zip -qry Delta.ipa Payload)
    rm -rf "$out/Payload"
    echo "Not signed: an iPhone accepts it only after signing."
fi
echo "$PWD/$out/Delta.ipa ($(du -h "$out/Delta.ipa" | cut -f1 | tr -d ' '))"
