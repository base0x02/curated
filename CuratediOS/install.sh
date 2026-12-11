#!/bin/zsh
# Builds Curated for iOS (Release) and installs it on your iPhone, iPad or iPhone Duo.
#
#   ./install.sh               the iPhone (asks which, if more than one is paired)
#   ./install.sh ipad          the iPad
#   ./install.sh duo           a device with "duo" in its name or model
#   ./install.sh all           every paired iPhone and iPad, one build
#   ./install.sh <name|UDID>   any device whose name or UDID contains this
#   ./install.sh --list        the paired devices, without building
#
# Options: --open launches Curated once it's installed; --same-build keeps the build number (it's raised by one
# otherwise, so the new build can be told apart in Settings).
#
# The device has to be paired with this Mac (Developer Mode on), unlocked, and on USB or the same network.
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

TEAM="${TEAM:-}"  # set your own Apple team ID (or pass TEAM=... in the environment)
BUNDLE=local.curated.ios
DERIVED=build/device
LOG=build/install.log
mkdir -p build

open_after=false
bump=true
target=""
for arg in "$@"; do
    case "$arg" in
        --open) open_after=true ;;
        --same-build) bump=false ;;
        --list) target="--list" ;;
        -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) echo "Unknown option $arg (see --help)"; exit 1 ;;
        *) target="$arg" ;;
    esac
done

# The real (not simulated) iPhones and iPads paired with this Mac: "UDID<tab>type<tab>name<tab>model<tab>iOS".
devices_json=build/devices.json
xcrun devicectl list devices --json-output "$devices_json" >/dev/null 2>&1 || { echo "devicectl couldn't list devices"; exit 1; }
devices=("${(@f)$(/usr/bin/python3 - "$devices_json" <<'EOF'
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    h, p = d["hardwareProperties"], d["deviceProperties"]
    if h.get("reality") == "physical" and h.get("platform") == "iOS":
        print("\t".join([h["udid"], h.get("deviceType", ""), p.get("name", ""), h.get("marketingName") or h.get("productType", ""),
                         p.get("osVersionNumber", "")]))
EOF
)}")
devices=(${devices:#})  # drop an empty line when there are none

if (( ${#devices} == 0 )); then
    echo "No paired iPhone or iPad. Pair one in Xcode (Window → Devices and Simulators) with Developer Mode on."
    exit 1
fi

list_devices() {
    local i=1
    for line in "${devices[@]}"; do
        local fields=("${(@ps:\t:)line}")
        printf "  %d. %s — %s, %s, iOS %s\n     %s\n" $i "${fields[3]}" "${fields[2]}" "${fields[4]}" "${fields[5]}" "${fields[1]}"
        (( i++ ))
    done
}

if [[ "$target" == "--list" ]]; then
    echo "Paired devices:"
    list_devices
    exit 0
fi

# Picks the devices to install on.
chosen=()
case "${target:l}" in
    all) chosen=("${devices[@]}") ;;
    ""|iphone) for line in "${devices[@]}"; do [[ "${line}" == *$'\t'iPhone$'\t'* ]] && chosen+=("$line"); done ;;
    ipad) for line in "${devices[@]}"; do [[ "${line}" == *$'\t'iPad$'\t'* ]] && chosen+=("$line"); done ;;
    *) for line in "${devices[@]}"; do [[ "${line:l}" == *"${target:l}"* ]] && chosen+=("$line"); done ;;
esac

if (( ${#chosen} == 0 )); then
    echo "No paired device matches \"${target:-iphone}\". Paired devices:"
    list_devices
    exit 1
fi
if (( ${#chosen} > 1 )) && [[ "${target:l}" != all ]]; then
    echo "More than one device matches \"${target:-iphone}\":"
    devices=("${chosen[@]}")
    list_devices
    echo -n "Install on which (number, or a for all)? "
    read answer
    if [[ "$answer" == a ]]; then
        :
    elif [[ "$answer" == <-> ]] && (( answer >= 1 && answer <= ${#chosen} )); then
        chosen=("${chosen[$answer]}")
    else
        echo "Nothing installed."
        exit 1
    fi
fi

# A new build number, so Settings shows which build is on the device.
if $bump; then
    current=$(sed -n 's/^ *CURRENT_PROJECT_VERSION: "\([0-9]*\)"/\1/p' project.yml)
    next=$(( current + 1 ))
    sed -i '' "s/CURRENT_PROJECT_VERSION: \"$current\"/CURRENT_PROJECT_VERSION: \"$next\"/" project.yml
    echo "Build number $current → $next (project.yml)"
fi
xcodegen generate --quiet

# Built for the first device itself (not generic/platform=iOS), which is what puts it in the provisioning profile.
first_udid="${chosen[1]%%$'\t'*}"
echo "Building (Release)… log in $LOG"
if ! xcodebuild -project Curated.xcodeproj -scheme Curated -configuration Release \
        -destination "id=$first_udid" -derivedDataPath "$DERIVED" \
        DEVELOPMENT_TEAM=$TEAM -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
        build > "$LOG" 2>&1; then
    grep -E 'error:|BUILD FAILED' "$LOG" | head -20
    echo "Build failed; the whole log is in $LOG"
    exit 1
fi
APP="$DERIVED/Build/Products/Release-iphoneos/Curated.app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Info.plist")
build=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$APP/Info.plist")
echo "Built Curated $version ($build)"

failed=0
for line in "${chosen[@]}"; do
    fields=("${(@ps:\t:)line}")
    udid="${fields[1]}"; name="${fields[3]}"
    echo "Installing on $name…"
    if xcrun devicectl device install app --device "$udid" "$APP" > build/install-device.log 2>&1; then
        echo "  Installed Curated $version ($build) on $name"
        if $open_after; then
            xcrun devicectl device process launch --device "$udid" $BUNDLE >/dev/null 2>&1 \
                && echo "  Opened it" || echo "  Couldn't open it (is the device unlocked?)"
        fi
    else
        echo "  Couldn't install on $name. Is it unlocked, and on USB or the same network?"
        grep -iE 'error|reason' build/install-device.log | head -5 | sed 's/^/    /'
        failed=1
    fi
done
exit $failed
