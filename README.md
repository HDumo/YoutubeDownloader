# YouTube Downloader - Windows, Mac, Android and iPhone

Paste YouTube links, choose **MP3 (audio)** and/or **MP4 (video)**, pick an **album**, and download. **Free to download and use, with everything
included** - nothing else to install, no extra downloads on first start. **Premium ($0.99, one-time)** adds a download queue.

| | **Free** | **Premium** |
|---|---|---|
| Price | $0 | $0.99, one-time code |
| Everything included (yt-dlp, ffmpeg MP3 converter) | yes | yes |
| MP3 and MP4, quality cap, own file names, folders | yes | yes |
| Albums (pick one or create a new one for each download) | yes | yes |
| Downloads | **3 files per hour, one link at a time, no queue** | **queue up to 500 links**, downloaded **3 files per hour** (limit can be changed) |
| Timed pauses, background / tray mode | yes | yes |

Premium is unlocked by typing an **activation code** (Settings -> Premium on the phone/Mac web app, **Premium** button on the Windows app).
The code works offline and on every edition. Selling the codes: see [licensing/README.md](licensing/README.md).

| You have | Download | Guide |
|---|---|---|
| **Windows PC** | [YouTubeDownloader-Setup.exe](https://github.com/HDumo/YoutubeDownloader/releases/latest/download/YouTubeDownloader-Setup.exe) | [docs/WINDOWS.md](docs/WINDOWS.md) |
| **Mac** (Intel or Apple Silicon) | [YouTubeDownloader-macOS.zip](https://github.com/HDumo/YoutubeDownloader/releases/latest/download/YouTubeDownloader-macOS.zip) | [docs/MACOS.md](docs/MACOS.md) |
| **Android phone** | [YouTubeDownloader.apk](https://github.com/HDumo/YoutubeDownloader/releases/latest/download/YouTubeDownloader.apk) | [docs/ANDROID.md](docs/ANDROID.md) |
| **iPhone / iPad** | nothing to install - use Safari (no App Store app exists) | [docs/IOS.md](docs/IOS.md) |
| Linux / Raspberry Pi / NAS (as the server) | [YouTubeDownloader-PhoneServer.zip](https://github.com/HDumo/YoutubeDownloader/releases/latest/download/YouTubeDownloader-PhoneServer.zip) | [docs/ANDROID.md](docs/ANDROID.md#option-c---any-other-computer-as-the-server) |

## How the pieces fit

```
 Windows desktop app  ---------------------------- downloads on the PC (queue, MP3/MP4, limits, pauses, tray icon)
 Mac app  ---------------------------------------- same web app in your browser + menu-bar icon, runs in the background

 Phone edition  = small server + mobile web app (same features, big touch buttons, dark mode)
      server runs on:  your Windows PC  |  your Mac  |  the Android phone itself (Termux)  |  Linux / Raspberry Pi
      used from:       Android app (APK) | Chrome | iPhone Safari / "Add to Home Screen" | any browser
```

* **Everything is included**: the Windows installer and the Mac app contain `yt-dlp` and `ffmpeg` (with the MP3 encoder), so there is no
  "first start download" and no Python/Homebrew to install. The yt-dlp part refreshes itself about once a week when you are online
  (YouTube changes often); nothing else ever needs updating. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
* The Android app is a window onto a server (your PC, your Mac, or Termux on the phone) - see the Android guide for what that means.
* The phone edition is protected by a **PIN** shown when the server starts, and only works on your own network.
* The **Mac app** needs nothing installed first and can also serve your iPhone/Android on the same Wi-Fi.
* **iPhone/iPad cannot run the downloader themselves** (iOS does not allow it); they use a server running on a PC, Mac or an
  Android phone and save the finished files to the Files app.

## What it does

* **Albums**: a drop-down next to each download - choose an existing album, "No album", or **+ Create a new album**. The file goes into that
  album's folder and gets the album name in its tags as soon as it finishes. The Files tab is grouped by album.
* **Free: 3 files per hour**, one link at a time. **Premium: queue** (in the order you add links, one download at a time, 3 files per hour).
* **MP3 and/or MP4** per link (tick both for audio *and* video). MP4 quality cap: Best, 1080p, 720p, 480p, 360p.
* **Save as** - keep the original title or type your own name; choose the folder.
* **Limit** (Premium): *max N downloads per A [unit] + B [smaller unit]* (default 3 per 1 hour). Extra links wait and start by themselves. Failed downloads do not use up your allowance.
* **Pause** now, *resume in* A [unit] + B [smaller unit], or *pause until* a date and time.
* Remove / cancel / retry any item; the queue survives closing the app.
* Windows: closing the window keeps it running in the system tray. Mac: it runs in the background with a menu-bar icon and can start at login.

Only download audio and video you have the right to (your own uploads, Creative Commons, or with the owner's permission);
downloading can break YouTube's Terms of Service.

## Screenshots (mobile web app)

<img src="docs/screenshots/iphone-add.png" width="220"> <img src="docs/screenshots/iphone-queue.png" width="220"> <img src="docs/screenshots/iphone-dark-queue.png" width="220">

Mac app first start and settings:

<img src="docs/screenshots/mac-first-run.png" width="360"> <img src="docs/screenshots/mac-settings.png" width="220">

## For developers

| Path | What |
|---|---|
| `YouTubeMP3.ps1` | Windows desktop app (PowerShell + WinForms) |
| `PhoneServer.ps1`, `Start Phone Server.bat` | Windows launcher for the phone server (fetches a private Python) |
| `mobile/server/ytdl_server.py`, `mobile/server/web/` | Phone server (Python standard library only) + the web app all editions share |
| `mobile/server-go/` | The same server written in Go - one self-contained binary; powers the Mac app (also first-run download of yt-dlp/ffmpeg, start at login) |
| `mobile/macos/` | Mac app: launcher, menu-bar helper, `build-app.sh` |
| `mobile/android/` | Android app source, `build-apk.sh`, `termux-setup.sh` |
| `installer/` | NSIS installer script and artwork generator |
| `bundle/`, `licenses/`, `THIRD-PARTY-NOTICES.md` | Fetches/verifies the bundled yt-dlp + ffmpeg; their licences |
| `licensing/`, `tools/license/make_code.py` | Premium: public key, seller guide, activation-code generator |
| `tests/`, `mobile/tests/` | All automated tests - run `sh tests/run-all.sh` (see [docs/TESTING.md](docs/TESTING.md)) |
| `build-release.sh` | Rebuilds everything in `release/` (git-ignored; the files are published as GitHub Release downloads) |
