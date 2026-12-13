#!/bin/sh
# Opens release/YouTubeDownloader-Setup.exe (without running it) and checks what is inside.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; EXE="$ROOT/release/YouTubeDownloader-Setup.exe"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
7z x -y -o"$T" "$EXE" >/dev/null || { echo "FAIL  cannot open installer"; exit 1; }
chk() { [ "$1" = "$2" ] && echo "PASS  $3" || { echo "FAIL  $3"; FAILED=1; }; }
sum() { sha256sum "$1" | cut -d' ' -f1; }
chk "$(sum "$T/tools/yt-dlp.exe")" "$(sum "$ROOT/bundle/cache/yt-dlp.exe")" "yt-dlp.exe is inside and matches the verified download"
chk "$(sum "$T/tools/ffmpeg.exe")" "$(grep ' ffmpeg-win32-x64$' "$ROOT/bundle/ffmpeg-b6.0.sha256" | cut -d' ' -f1)" "ffmpeg.exe is inside and matches the pinned SHA-256"
file "$T/tools/ytdl-server.exe" | grep -q "PE32+" && echo "PASS  Windows phone server (ytdl-server.exe) is inside" || { echo "FAIL  ytdl-server.exe"; FAILED=1; }
for f in YouTubeMP3.ps1 PhoneServer.ps1 "Start Phone Server.bat" stop-app.ps1 app.ico THIRD-PARTY-NOTICES.md licenses/GPL-3.0.txt licenses/yt-dlp-UNLICENSE.txt mobile/server/web/store.json; do
  [ -f "$T/$f" ] && echo "PASS  contains $f" || { echo "FAIL  missing $f"; FAILED=1; }
done
cmp -s "$T/YouTubeMP3.ps1" "$ROOT/YouTubeMP3.ps1" && echo "PASS  installer ships the current YouTubeMP3.ps1" || { echo "FAIL  stale YouTubeMP3.ps1"; FAILED=1; }
# the app looks for tools\yt-dlp.exe + tools\ffmpeg.exe next to itself, so no first-run download is needed
grep -q "Join-Path \$AppDir 'tools'" "$ROOT/YouTubeMP3.ps1" && echo "PASS  the app looks in its own tools folder (no first-run download)"
[ -z "$FAILED" ]
