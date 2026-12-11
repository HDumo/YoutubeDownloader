#!/bin/sh
# Downloads the programs that are bundled into the Windows installer and the Mac app, and CHECKS them:
#   yt-dlp  - newest release, verified against the SHA2-256SUMS file published with it
#   ffmpeg  - FFmpeg 6.0 static builds (release b6.0 of eugeneware/ffmpeg-static), pinned by SHA-256 in ffmpeg-b6.0.sha256
# Result: bundle/cache/{yt-dlp.exe, yt-dlp_macos, ffmpeg-win32-x64, ffmpeg-darwin-arm64, ffmpeg-darwin-x64}
set -e
cd "$(dirname "$0")"
mkdir -p cache && cd cache
YT=https://github.com/yt-dlp/yt-dlp/releases/latest/download
FF=https://github.com/eugeneware/ffmpeg-static/releases/download/b6.0

curl -fsSL --retry 3 -o SHA2-256SUMS "$YT/SHA2-256SUMS"
for f in yt-dlp.exe yt-dlp_macos; do
  curl -fsSL --retry 3 -o "$f" "$YT/$f"
  grep " $f\$" SHA2-256SUMS | sha256sum -c -
done

for f in ffmpeg-win32-x64 ffmpeg-darwin-arm64 ffmpeg-darwin-x64; do
  if [ ! -s "$f" ]; then
    curl -fsSL --retry 3 -o "$f.gz" "$FF/$f.gz"
    gunzip -f "$f.gz"
  fi
done
sha256sum -c ../ffmpeg-b6.0.sha256
echo "Bundled tools are in $(pwd)"
