#!/bin/sh
# Builds release/YouTubeDownloader-Setup.exe  (bundles yt-dlp, ffmpeg and the phone server - about 60 MB).
# Needs: makensis, Go, curl, and the picture files (python3 + pillow, only the first time).
set -e
cd "$(dirname "$0")"
[ -f ../assets/app.ico ] || python3 make_assets.py
[ -f ../bundle/cache/yt-dlp.exe ] && [ -f ../bundle/cache/ffmpeg-win32-x64 ] || sh ../bundle/fetch-tools.sh
sh ../mobile/server-go/build.sh windows >/dev/null
mkdir -p ../release
makensis -V2 installer.nsi
echo "Built: $(cd .. && pwd)/release/YouTubeDownloader-Setup.exe"
