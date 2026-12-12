#!/bin/sh
# Archives the iPhone and iPad app and uploads it to App Store Connect for TestFlight.
#
#   scripts/testflight.sh            archive, then upload
#   scripts/testflight.sh --no-upload  archive and export only, to check signing
#
# Needs: a paid Apple Developer Program team set in Config/Local.xcconfig (run
# scripts/setup-mac.sh after choosing the team in Xcode), that team's Apple Account signed in
# under Xcode, Settings, Accounts, and an app in App Store Connect with the bundle id
# com.thisnamespace.inglenook. Xcode creates certificates and profiles as needed.
set -eu
cd "$(dirname "$0")/.."

UPLOAD=1
[ "${1:-}" = "--no-upload" ] && UPLOAD=0

TEAM="$(sed -n 's/^DEVELOPMENT_TEAM *= *\([A-Z0-9]*\).*/\1/p' Config/Local.xcconfig 2>/dev/null | head -1)"
if [ -z "$TEAM" ]; then
  echo "No team in Config/Local.xcconfig. Choose your team in Xcode, then run scripts/setup-mac.sh." >&2
  exit 1
fi

# Each upload needs a higher build number than the last. The time does that without a counter
# in the repository. The version people see stays MARKETING_VERSION from project.yml.
BUILD="$(date -u +%Y%m%d%H%M)"
OUT="build/testflight"
rm -rf "$OUT"
mkdir -p "$OUT"

xcodegen generate --quiet

echo "Archiving build $BUILD"
xcodebuild archive \
  -project Inglenook.xcodeproj -scheme Inglenook -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$OUT/Inglenook.xcarchive" \
  -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION="$BUILD" \
  -quiet

DESTINATION=upload
[ "$UPLOAD" = 0 ] && DESTINATION=export

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>app-store-connect</string>
	<key>destination</key><string>$DESTINATION</string>
	<key>teamID</key><string>$TEAM</string>
	<key>signingStyle</key><string>automatic</string>
	<key>manageAppVersionAndBuildNumber</key><false/>
	<key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

echo "Exporting ($DESTINATION)"
xcodebuild -exportArchive \
  -archivePath "$OUT/Inglenook.xcarchive" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export" \
  -allowProvisioningUpdates \
  -quiet

if [ "$UPLOAD" = 1 ]; then
  echo "Uploaded build $BUILD. App Store Connect takes a few minutes to process it before TestFlight shows it."
else
  echo "Exported to $OUT/export. Nothing was uploaded."
fi
