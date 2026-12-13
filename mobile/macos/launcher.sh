#!/bin/sh
# YouTube Downloader (macOS) - starts the background server if it is not running, then opens the app in your browser.
# The server keeps running after this launcher exits (menu bar icon -> Quit to stop it).
HERE="$(cd "$(dirname "$0")" && pwd)"
RES="$HERE/../Resources"
DATA="$HOME/Library/Application Support/YouTube Downloader"
mkdir -p "$DATA/bin"

if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ]; then
  SRC="$RES/bin/ytdl-server-arm64"      # Apple Silicon
else
  SRC="$RES/bin/ytdl-server-amd64"      # Intel
fi

# The programs that do the work (yt-dlp, ffmpeg) are INCLUDED in this app. Put them next to the settings once per app version,
# so they keep working if the app is moved, and so yt-dlp can update itself there.
TOOLS="$DATA/tools"
BUNDLE_ID="$(cat "$RES/tools/.bundle" 2>/dev/null)"
if [ -n "$BUNDLE_ID" ] && [ "$(cat "$TOOLS/.bundle" 2>/dev/null)" != "$BUNDLE_ID" ]; then
  if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ]; then FFSRC="$RES/tools/ffmpeg-arm64"; else FFSRC="$RES/tools/ffmpeg-x64"; fi
  mkdir -p "$TOOLS"
  copy_tool() {  # source destination   (cp -c = instant copy-on-write clone on APFS)
    { cp -c "$1" "$2.new" 2>/dev/null || cp "$1" "$2.new"; } && chmod +x "$2.new" && mv -f "$2.new" "$2"
  }
  if copy_tool "$RES/tools/yt-dlp" "$TOOLS/yt-dlp" && copy_tool "$FFSRC" "$TOOLS/ffmpeg"; then
    echo "$BUNDLE_ID" > "$TOOLS/.bundle"
  fi
fi

# Run from a fixed place, not from the (possibly temporary) spot the app was opened from.
# That keeps "Start when I log in" working after you move the app or restart.
BIN="$DATA/bin/ytdl-server"
if ! cmp -s "$SRC" "$BIN" 2>/dev/null; then
  cp "$SRC" "$BIN.new" && mv -f "$BIN.new" "$BIN"
fi
cp "$RES/menubar.js" "$DATA/menubar.js" 2>/dev/null
chmod +x "$BIN" 2>/dev/null
# Files from the internet are "quarantined"; clear that flag on our own copies so macOS does not block them.
xattr -d com.apple.quarantine "$BIN" "$DATA/menubar.js" 2>/dev/null

# --open: show the app (signed in) once the server is up - or, if it is already running, just show that one.
( nohup "$BIN" --open --menubar "$DATA/menubar.js" </dev/null >>"$DATA/server.log" 2>&1 & )
exit 0
