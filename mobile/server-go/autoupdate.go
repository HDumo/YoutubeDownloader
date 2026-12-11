package main

import (
	"os"
	"strings"
	"time"
)

// autoUpdateYtdlp keeps the bundled yt-dlp fresh (YouTube changes often): about once a week, in the background.
// Only a copy we manage is touched - the one in our tools folder, or one given with --yt-dlp - never a package-manager install.
func (m *Manager) autoUpdateYtdlp() {
	m.mu.Lock()
	managed := m.ytdlpFlag != "" || strings.HasPrefix(m.findYtdlp(), m.toolsDir)
	last, _ := time.Parse(time.RFC3339, m.cfg.LastUpdate)
	m.mu.Unlock()
	if !managed || time.Since(last) < 7*24*time.Hour || os.Getenv("YTDL_NO_AUTOUPDATE") != "" {
		return
	}
	for i := 0; i < 600; i++ { // wait (up to ~10 minutes) for a first-run download to finish
		m.mu.Lock()
		_, _, ok := m.resolveTools()
		m.mu.Unlock()
		if ok {
			break
		}
		select {
		case <-m.stop:
			return
		case <-time.After(time.Second):
		}
	}
	m.updateYtdlp()
	m.mu.Lock()
	m.cfg.LastUpdate = time.Now().UTC().Format(time.RFC3339)
	_ = m.saveConfigLocked()
	m.mu.Unlock()
}
