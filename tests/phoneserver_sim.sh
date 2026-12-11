#!/bin/sh
# Runs PhoneServer.ps1 (the Windows launcher) under PowerShell with stand-in tools, for both server flavours:
#   go     = the bundled tools\ytdl-server.exe (what the installer ships)
#   python = the portable fallback (tools\python\python.exe + mobile\server\ytdl_server.py)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GOBIN="$ROOT/mobile/server-go/build/ytdl-server-linux"
FAILED=""
run_variant() {  # name port
  NAME="$1"; PORT="$2"; T="$(mktemp -d)"
  mkdir -p "$T/tools" "$T/mobile"
  cp "$ROOT/PhoneServer.ps1" "$ROOT/YouTubeMP3.ps1" "$T/"
  cp "$ROOT/mobile/tests/fake_ytdlp.py" "$T/tools/yt-dlp.exe"; chmod +x "$T/tools/yt-dlp.exe"; : > "$T/tools/ffmpeg.exe"
  if [ "$NAME" = go ]; then
    cp "$GOBIN" "$T/tools/ytdl-server.exe"; chmod +x "$T/tools/ytdl-server.exe"
    MARK="$T/tools/ytdl-server.exe"
  else
    mkdir -p "$T/tools/python"; cp -r "$ROOT/mobile/server" "$T/mobile/"
    printf '#!/bin/sh\nexec python3 -I "$@"\n' > "$T/tools/python/python.exe"; chmod +x "$T/tools/python/python.exe"
    MARK="$T/mobile/server/[y]tdl_server.py"
  fi
  (cd "$T" && LOCALAPPDATA="$T/appdata" pwsh -NoProfile -File PhoneServer.ps1 -Port $PORT -Out "$T/out" > "$T/server.log" 2>&1 &)
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do curl -sf "http://127.0.0.1:$PORT/api/health" >/dev/null 2>&1 && break; sleep 1; done
  PIN=$(grep -o 'PIN: [0-9]*' "$T/server.log" | cut -d' ' -f2)
  if [ -n "$PIN" ]; then echo "PASS  [$NAME] launcher started the server and printed a PIN"; else echo "FAIL  [$NAME] no PIN"; cat "$T/server.log"; FAILED=1; return; fi
  curl -sf -X POST -H 'Content-Type: application/json' -H "X-PIN: $PIN" -d '{"urls":["https://youtu.be/boot1"],"kinds":["mp3"],"album":"Sim Album"}' "http://127.0.0.1:$PORT/api/add" >/dev/null
  sleep 3
  OK=$(curl -sf -H "X-PIN: $PIN" "http://127.0.0.1:$PORT/api/state" | python3 -c "import sys,json; s=json.load(sys.stdin); print(len(s['jobs'])==1 and s['jobs'][0]['status']=='done' and s['license']['premium'] is False)")
  [ "$OK" = "True" ] && echo "PASS  [$NAME] launcher -> server -> download ran (Free version, one file)" || { echo "FAIL  [$NAME] queue"; FAILED=1; }
  [ -f "$T/out/Sim Album/Fake Title boot1.mp3" ] && echo "PASS  [$NAME] file saved in the album folder inside the folder passed with -Out" || { echo "FAIL  [$NAME] files"; FAILED=1; }
  # Free version: a 4th file in the hour is refused (3 per hour)
  for n in 2 3; do curl -sf -X POST -H 'Content-Type: application/json' -H "X-PIN: $PIN" -d "{\"urls\":[\"https://youtu.be/boot$n\"],\"kinds\":[\"mp3\"]}" "http://127.0.0.1:$PORT/api/add" >/dev/null; sleep 2; done
  CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST -H 'Content-Type: application/json' -H "X-PIN: $PIN" -d '{"urls":["https://youtu.be/boot4"],"kinds":["mp3"]}' "http://127.0.0.1:$PORT/api/add")
  [ "$CODE" = "402" ] && echo "PASS  [$NAME] Free version: the 4th file in an hour is refused (402)" || { echo "FAIL  [$NAME] expected 402, got $CODE"; FAILED=1; }
  pkill -f "$MARK" 2>/dev/null; sleep 1; rm -rf "$T"
}
run_variant go 8791
run_variant python 8793
[ -z "$FAILED" ]
