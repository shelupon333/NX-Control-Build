#!/bin/sh
set -eu
work=$1
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
all_devices=json.load(sys.stdin)["devices"]
available=[d for runtime,devices in all_devices.items() if "iOS-" in runtime for d in devices if d["name"].startswith("iPhone") and d["state"]=="Shutdown"]
print(available[-1]["udid"])')
echo "Starting simulator $device"
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl boot "$device"
cp -R NX NX.xcodeproj "$work/"
python3 - "$work/NX/App.swift" <<'PY'
import pathlib,sys
source=pathlib.Path(sys.argv[1])
content=source.read_text()
needle="Dashboard(r:reader).preferredColorScheme"
assert content.count(needle)==1
source.write_text(content.replace(needle,"Dashboard(r:reader).onAppear { simulatorSmoke(reader) }.preferredColorScheme")+"\n"+pathlib.Path("Tests/Simulator/Smoke.swift").read_text())
PY
cd "$work"
xcodebuild -project NX.xcodeproj -target LexusControl -sdk iphonesimulator -configuration Debug CODE_SIGNING_ALLOWED=NO CONFIGURATION_BUILD_DIR="$work/out" -quiet build
xcrun simctl bootstatus "$device" -b
app="$work/out/LexusControl.app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
xcrun simctl install "$device" "$app"
xcrun simctl launch "$device" "$bundle"
folder=$(xcrun simctl get_app_container "$device" "$bundle" data)
for n in $(seq 1 60); do
    if [ -f "$folder/tmp/nx-smoke.txt" ]; then
        cat "$folder/tmp/nx-smoke.txt"
        echo
        grep -q '^PASS:' "$folder/tmp/nx-smoke.txt"
        exit 0
    fi
    sleep 1
done
echo 'Simulator app did not return a result'
exit 1
