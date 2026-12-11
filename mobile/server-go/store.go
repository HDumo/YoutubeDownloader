package main

import (
	"encoding/json"
	"io"
	"net/http"
	"os"
	"strings"
	"sync"
	"time"
)

// Price and buy link. The copy inside the app is used first; a newer copy from the project page is fetched in the background.
type StoreInfo struct {
	Name    string `json:"name"`
	Price   string `json:"price"`
	URL     string `json:"url"`
	Message string `json:"message"`
}

func storeURL() string {
	if u := os.Getenv("YTDL_STORE_URL"); u != "" {
		return u
	}
	return "https://raw.githubusercontent.com/HDumo/YoutubeDownloader/main/mobile/server/web/store.json"
}

func capStr(s string, n int) string {
	r := []rune(s)
	if len(r) > n {
		return string(r[:n])
	}
	return s
}

func sanitizeStore(in StoreInfo) StoreInfo {
	out := StoreInfo{Name: capStr(in.Name, 80), Price: capStr(in.Price, 20), URL: capStr(in.URL, 500), Message: capStr(in.Message, 300)}
	if out.Name == "" {
		out.Name = "YouTube Downloader Premium"
	}
	if out.Price == "" {
		out.Price = "$0.99"
	}
	if !strings.HasPrefix(out.URL, "https://") {
		out.URL = ""
	}
	return out
}

type storeCache struct {
	mu      sync.Mutex
	info    *StoreInfo
	fetched time.Time
}

var store storeCache

func localStore() StoreInfo {
	var in StoreInfo
	if b, err := webFS.ReadFile("web/store.json"); err == nil {
		_ = json.Unmarshal(b, &in)
	}
	return sanitizeStore(in)
}

func getStore() StoreInfo {
	store.mu.Lock()
	defer store.mu.Unlock()
	if store.info == nil {
		l := localStore()
		store.info = &l
	}
	if time.Since(store.fetched) > time.Hour {
		store.fetched = time.Now()
		go refreshStore()
	}
	return *store.info
}

func refreshStore() {
	c := &http.Client{Timeout: 4 * time.Second}
	resp, err := c.Get(storeURL())
	if err != nil {
		return
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, 20000))
	if err != nil {
		return
	}
	var in StoreInfo
	if json.Unmarshal(b, &in) != nil {
		return
	}
	s := sanitizeStore(in)
	store.mu.Lock()
	store.info = &s
	store.mu.Unlock()
}
