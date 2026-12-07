#!/bin/sh
# Archives Pixora in Release and uploads it to App Store Connect for TestFlight.
#
#   DEVELOPMENT_TEAM=ABCDE12345 scripts/archive-testflight.sh
#
# DEVELOPMENT_TEAM   the Apple Developer Program team that owns com.pixoraapp.pixora (required)
# PRIVACY_POLICY_URL the published policy, shown in Settings; defaults to the GitHub Pages copy
#                    of docs/privacy-policy.md (the gh-pages branch). "none" leaves it out.
# BUILD_NUMBER       defaults to the UTC time, YYYYMMDDHHMM, so every upload is new
# UPLOAD=0           export the .ipa into ios/build-archive instead of uploading it
#
# Uploading uses the Apple account signed in to Xcode (Settings › Accounts). Nothing here
# reads or stores a password or key.
set -eu
cd "$(dirname "$0")/.."

: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM to the team ID from developer.apple.com › Membership}"
PRIVACY_POLICY_URL=${PRIVACY_POLICY_URL:-https://pakhniuk.github.io/pixora-app/privacy/}
[ "$PRIVACY_POLICY_URL" = none ] && PRIVACY_POLICY_URL=""
BUILD_NUMBER=${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}
OUT=ios/build-archive
ARCHIVE="$OUT/Pixora-$BUILD_NUMBER.xcarchive"
mkdir -p "$OUT"

xcodebuild -project ios/Pixora.xcodeproj -scheme Pixora -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" -allowProvisioningUpdates \
    DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    PRIVACY_POLICY_URL="$PRIVACY_POLICY_URL" archive

DESTINATION=upload
[ "${UPLOAD:-1}" = 0 ] && DESTINATION=export
OPTIONS="$OUT/ExportOptions-$BUILD_NUMBER.plist"
cat > "$OPTIONS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$DESTINATION</string>
<key>teamID</key><string>$DEVELOPMENT_TEAM</string>
<key>signingStyle</key><string>automatic</string>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST

xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$OPTIONS" \
    -exportPath "$OUT/export-$BUILD_NUMBER" -allowProvisioningUpdates

echo "Build $BUILD_NUMBER: $DESTINATION done. Archive: $ARCHIVE"
