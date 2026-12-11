# Curated: dev commands

Three separate git repos live under `~/codes/curated`:

| App | Folder | Notes |
|---|---|---|
| Mac | `Curated/` | SwiftPM, no Xcode project |
| Android | `CuratedAndroid/` | Kotlin / Compose / Media3, package `local.curated.phone` |
| iOS | `CuratediOS/` | SwiftUI + XcodeGen; iPhone, iPad and iPhone Duo |

The version (X.Y) moves together on all three apps (currently **2.4**); each app has its own build number, raised on every build (Mac 36, iOS 51, Android 34 as of 2026-11-29).

## Commit

```sh
cd ~/codes/curated/Curated          # or CuratedAndroid / CuratediOS
git status --short                 # check nothing unrelated is sneaking in
git add <files>
git commit -m "Short summary"
```

Every commit also appends an entry to that repo's `CHANGELOG.md` (oldest first, newest at the bottom):
`## YYYY-MM-DD · Short title` with user-facing bullets, or `## X.Y · YYYY-MM-DD` for a release.

### Release "as X.Y"

1. Bump the version in all three apps:
   - Mac: `VERSION` and `BUILD_NUMBER` at the top of `Curated/build.sh`
   - Android: `versionName` and `versionCode` in `CuratedAndroid/app/build.gradle.kts`
   - iOS: `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `CuratediOS/project.yml`, then `xcodegen generate`
2. Commit and tag each repo:

```sh
cd ~/codes/curated/Curated        && git commit -am "Curated X.Y"             && git tag vX.Y
cd ~/codes/curated/CuratedAndroid && git commit -am "Curated for Android X.Y" && git tag vX.Y
cd ~/codes/curated/CuratediOS     && git commit -am "Curated for iOS X.Y"     && git tag vX.Y
```

## Install the Mac app

Quit Curated first (the install replaces `/Applications/Curated.app`):

```sh
pgrep -x Curated && echo "Curated is running, quit it first"
cd ~/codes/curated/Curated && ./build.sh --install
open /Applications/Curated.app
```

`./build.sh` without `--install` only builds `./Curated.app`. The Liquid Glass icon needs Xcode's `actool`, which the script finds automatically.

## Install on an Android phone (over USB)

```sh
cd ~/codes/curated/CuratedAndroid
./install.sh          # release build, installs, sets up USB sync (adb reverse 8765)
./install.sh --debug  # quicker unoptimized build
```

- Keep USB debugging on and the phone unlocked. Only one device should be connected: if the emulator or the other phone is plugged in too, pick one with `adb -s <serial> ...` (`adb devices -l` lists them).
- Your synced videos and watch history stay on the phone across installs.
- Just build without installing: `JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home ./gradlew assembleDebug`
- USB sync: the Mac app runs `adb reverse tcp:8765 tcp:8765` itself every few seconds while sync is on (toggle "USB Sync" in the Phone Sync popover; on at every launch), so it recovers on its own after the cable is reconnected.

## iOS (iPhone, iPad, simulator)

```sh
cd ~/codes/curated/CuratediOS
xcodegen generate
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
# Simulator: use the "(Curated test)" simulators; the plain ones are paired with this Mac and would sync with it
xcodebuild -project Curated.xcodeproj -scheme Curated -destination 'platform=iOS Simulator,name=iPhone Duo (Curated test)' build
```

Install on the iPhone, iPad or iPhone Duo (paired with this Mac, Developer Mode on, unlocked):

```sh
cd ~/codes/curated/CuratediOS
./install.sh            # the iPhone; also: ipad, duo, all, or part of a device's name; --list to see them
./install.sh --open     # and open Curated afterwards
```

It builds Release, raises the build number by one (`--same-build` keeps it), and prints the version it installed. Add simulator runtimes through Xcode → Settings → Components (`xcodebuild -downloadPlatform` hangs).

## Testing without touching real data

Never test against the real library or port 8765: the everyday Curated uses both.

```sh
# Mac: a debug build with its own data folder, sync port and a fixed pairing code
cd ~/codes/curated/Curated && swift build
CURATED_DATA_DIR=/tmp/curated-test CURATED_SYNC_PORT=18765 CURATED_TEST_PAIRING_CODE=123456 .build/debug/Curated

# Android emulator, pointed at the test Mac app
~/Library/Android/sdk/emulator/emulator -avd Pixel_4_XL -read-only -no-window &
adb -e reverse tcp:8765 tcp:18765
adb -e install -r CuratedAndroid/app/build/outputs/apk/debug/app-debug.apk
```

Use `adb -e` for the emulator so nothing lands on a real phone by accident. A test copy on its own port sets up USB sync only on emulators (or `ANDROID_SERIAL` if set), never a real phone; it needs `"syncEnabled": true` in its `config.json`. The test Mac app auto-plays Automix, so use silent test videos.

## Downloads and logs

| What | Where / how |
|---|---|
| Videos | `~/Movies/Curated/<username>/` (YouTube: `youtube@<handle>/`) |
| Config, played list | `~/Library/Application Support/Curated/` |
| Overnight download log | `tail -f ~/Library/Application\ Support/Curated/logs/scheduled.log` |
| Run the overnight download now | `launchctl kickstart gui/$(id -u)/local.curated.download` |
| Update the downloader | `brew upgrade yt-dlp` (do this when TikTok downloads start failing) |
| Android logs | `adb logcat --pid=$(adb shell pidof local.curated.phone)` |
