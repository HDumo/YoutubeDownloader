package main

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// ---- licence (Free / Premium) -----------------------------------------------------------------

func (m *Manager) loadLicense() {
	if id, ok := checkLicenseCode(m.cfg.License); ok {
		m.premium, m.licenseID = true, id
	}
}

func (m *Manager) activate(code string) error {
	id, ok := checkLicenseCode(code)
	if !ok {
		return fmt.Errorf("That code is not valid. Check it and try again (paste the whole code).")
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	m.cfg.License = normalizeLicenseCode(code)
	m.premium, m.licenseID = true, id
	return m.saveConfigLocked()
}

func (m *Manager) deactivate() error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.cfg.License = ""
	m.premium, m.licenseID = false, ""
	return m.saveConfigLocked()
}

func (m *Manager) effectiveLimitLocked() Limit {
	if m.premium {
		return m.limit
	}
	return freeLimit
}

// checkFreeLocked: the Free version has no queue and allows 3 files per hour.
func (m *Manager) checkFreeLocked(newFiles int) error {
	if m.premium {
		return nil
	}
	if newFiles > 1 {
		return &TierError{Msg: "The Free version downloads one file at a time. Pick MP3 or MP4 (not both) and paste one link - or get Premium to queue as many as you like."}
	}
	for _, j := range m.jobs {
		if j.Status == "queued" || j.Status == "downloading" {
			return &TierError{Msg: "The Free version has no queue: wait for the current download to finish, or get Premium to queue links."}
		}
	}
	if n := nextAllowed(m.startTimes, freeLimit, now()); n != 0 {
		return &TierError{Msg: fmt.Sprintf("The Free version allows %d files per hour and that is used up. Get Premium to queue links that then download automatically.", freePerHour), NextAt: &n}
	}
	return nil
}

// refundLocked: a download that failed does not count against the hourly limit.
func (m *Manager) refundLocked(j *Job) {
	for i, t := range m.startTimes {
		if t == j.started {
			m.startTimes = append(m.startTimes[:i], m.startTimes[i+1:]...)
			return
		}
	}
}

// ---- albums ----------------------------------------------------------------------------------

func (m *Manager) registerAlbumLocked(name string) {
	for _, a := range m.albums {
		if strings.EqualFold(a, name) {
			return
		}
	}
	m.albums = append(m.albums, name)
}

func (m *Manager) folderToAlbumLocked() map[string]string {
	out := map[string]string{}
	for _, a := range m.albums {
		f := cleanSubfolder(a)
		if f == "" {
			f = a
		}
		out[strings.ToLower(f)] = a
	}
	return out
}

func (m *Manager) albumNamesLocked() []string {
	names := append([]string{}, m.albums...)
	seen := map[string]bool{}
	for _, a := range names {
		seen[strings.ToLower(a)] = true
	}
	for f := range m.folderToAlbumLocked() {
		seen[f] = true
	}
	if entries, err := os.ReadDir(m.outDir); err == nil {
		for _, e := range entries {
			if e.IsDir() && !strings.HasPrefix(e.Name(), ".") && !seen[strings.ToLower(e.Name())] {
				names = append(names, e.Name())
				seen[strings.ToLower(e.Name())] = true
			}
		}
	}
	sort.Slice(names, func(i, j int) bool { return strings.ToLower(names[i]) < strings.ToLower(names[j]) })
	return names
}

type albumInfo struct {
	Name  string `json:"name"`
	Count int    `json:"count"`
}

func (m *Manager) listAlbums() []albumInfo {
	m.mu.Lock()
	names := m.albumNamesLocked()
	out := m.outDir
	m.mu.Unlock()
	res := []albumInfo{}
	for _, n := range names {
		folder := cleanSubfolder(n)
		if folder == "" {
			folder = n
		}
		count := 0
		if entries, err := os.ReadDir(filepath.Join(out, folder)); err == nil {
			for _, e := range entries {
				low := strings.ToLower(e.Name())
				for _, ext := range mediaExt {
					if !e.IsDir() && strings.HasSuffix(low, ext) {
						count++
						break
					}
				}
			}
		}
		res = append(res, albumInfo{n, count})
	}
	return res
}

func (m *Manager) createAlbum(name string) (string, error) {
	a := cleanAlbum(name)
	folder := cleanSubfolder(a)
	if a == "" || folder == "" {
		return "", fmt.Errorf("Type a name for the album.")
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := os.MkdirAll(filepath.Join(m.outDir, folder), 0o755); err != nil {
		return "", err
	}
	m.registerAlbumLocked(a)
	m.saveLocked()
	return a, nil
}
