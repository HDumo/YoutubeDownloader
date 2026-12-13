# Third-party software included in YouTube Downloader

The Windows installer and the Mac app contain these programs so that nothing has to be downloaded or installed
separately. They are separate programs that YouTube Downloader runs; they are not modified.

## yt-dlp  -  The Unlicense (public domain)
Downloads the video/audio from YouTube. https://github.com/yt-dlp/yt-dlp  -  license text: `licenses/yt-dlp-UNLICENSE.txt`

## FFmpeg 6.0  -  GNU General Public License, version 3
Converts the audio to MP3 and joins video and audio into MP4. The bundled FFmpeg programs are static builds of FFmpeg 6.0
from release `b6.0` of https://github.com/eugeneware/ffmpeg-static (Windows x64, macOS Apple Silicon and macOS Intel);
they are licensed under the GPL v3 (the builds enable GPL components such as libx264 and the LAME MP3 encoder, libmp3lame).
The exact files are pinned by SHA-256 in `bundle/ffmpeg-b6.0.sha256`.

* License text: `licenses/GPL-3.0.txt`
* **Corresponding source code:** the FFmpeg 6.0 source is at https://ffmpeg.org/releases/ffmpeg-6.0.tar.xz and
  https://git.ffmpeg.org/ffmpeg.git (tag `n6.0`); the build scripts used for these binaries are in
  https://github.com/eugeneware/ffmpeg-static . If you received these binaries from us and want a copy of the source code,
  open an issue at https://github.com/HDumo/YoutubeDownloader/issues and we will provide it (this offer is valid for at least three years).
* FFmpeg is run as a separate command-line program; the rest of YouTube Downloader is not part of FFmpeg.

## Go standard library  -  BSD 3-Clause
The Mac app and the Windows phone server are written in Go (https://go.dev/LICENSE).

## NSIS  -  zlib/libpng license
Used to build the Windows installer (https://nsis.sourceforge.io).

---
YouTube Downloader is meant for audio and video you have the right to download (your own uploads, Creative Commons, or with the
owner's permission). Downloading can break YouTube's Terms of Service.
