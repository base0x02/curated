#!/bin/sh
# Fetches what downloading on the phone (PhoneDownloader) bundles but git doesn't keep:
#   Vendor/Python.xcframework  BeeWare's Python for iOS (~134 MB)
#   app_packages/              yt-dlp, its challenge solver scripts and certifi, byte-compiled for Python 3.14
# Needs python3.14 on the Mac (Homebrew), to match the framework's Python.
set -eu
cd "$(dirname "$0")"
PY_TAG=3.14-b15
YTDLP=2026.11.23
EJS='0.8.*'

if [ ! -d Vendor/Python.xcframework ]; then
    mkdir -p Vendor && cd Vendor
    gh release download "$PY_TAG" -R beeware/Python-Apple-support -p "Python-3.14-iOS-support.*.tar.gz" --clobber
    tar -xzf Python-3.14-iOS-support.*.tar.gz Python.xcframework VERSIONS
    rm Python-3.14-iOS-support.*.tar.gz
    cd ..
fi

rm -rf app_packages
python3.14 -m pip -q install --no-compile --no-deps --target app_packages "yt-dlp==$YTDLP" "yt-dlp-ejs==$EJS" certifi
rm -rf app_packages/bin app_packages/share
# Bytecode the app can't write itself (the bundle is read-only); hash-checked, so file dates don't matter.
python3.14 -m compileall -q --invalidation-mode unchecked-hash app_packages app
echo "Ready: $(cat Vendor/VERSIONS | head -1), yt-dlp $YTDLP"
