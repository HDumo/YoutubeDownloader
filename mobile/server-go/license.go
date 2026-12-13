package main

import (
	"crypto/ed25519"
	"encoding/hex"
	"os"
	"strings"
)

// Premium activation codes: Ed25519-signed (the private key stays with the seller). See licensing/README.md.
const (
	licenseDomain   = "YTDL-LICENSE-V1"
	licensePrefix   = "YTDP"
	licenseAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	freePerHour     = 3
	maxQueue        = 500
	defaultPubKey   = "78d56d3606abaeae798f7f013f54d2743e27665cca3225a1c252d49932c722e1"
)

// freeLimit is fixed for the Free version: 3 files per hour.
var freeLimit = Limit{Count: freePerHour, A: 1, U1: "hours", B: 0, U2: ""}

func licensePublicKey() []byte {
	h := os.Getenv("YTDL_LICENSE_PUBKEY") // for tests
	if h == "" {
		h = defaultPubKey
	}
	b, err := hex.DecodeString(h)
	if err != nil || len(b) != ed25519.PublicKeySize {
		return nil
	}
	return b
}

func cleanCodeChars(code string) string {
	var sb strings.Builder
	for _, r := range strings.ToUpper(code) {
		if (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') {
			sb.WriteRune(r)
		}
	}
	return sb.String()
}

func b32Decode(text string, nbytes int) []byte {
	bits := make([]byte, 0, len(text)*5)
	for _, ch := range text {
		i := strings.IndexRune(licenseAlphabet, ch)
		if i < 0 {
			return nil
		}
		for k := 4; k >= 0; k-- {
			bits = append(bits, byte((i>>uint(k))&1))
		}
	}
	if len(bits) < nbytes*8 {
		return nil
	}
	for _, b := range bits[nbytes*8:] {
		if b != 0 {
			return nil
		}
	}
	out := make([]byte, nbytes)
	for i := 0; i < nbytes; i++ {
		var v byte
		for k := 0; k < 8; k++ {
			v = v<<1 | bits[i*8+k]
		}
		out[i] = v
	}
	return out
}

// checkLicenseCode returns the code id for a valid Premium code.
func checkLicenseCode(code string) (string, bool) {
	pub := licensePublicKey()
	if pub == nil {
		return "", false
	}
	t := cleanCodeChars(code)
	if len(t) == 116+len(licensePrefix) && strings.HasPrefix(t, licensePrefix) {
		t = t[len(licensePrefix):]
	}
	if len(t) != 116 {
		return "", false
	}
	raw := b32Decode(t, 72)
	if raw == nil {
		return "", false
	}
	payload, sig := raw[:8], raw[8:]
	if payload[0] != 1 || payload[1] != 1 {
		return "", false
	}
	if !ed25519.Verify(pub, append([]byte(licenseDomain), payload...), sig) {
		return "", false
	}
	return hex.EncodeToString(payload[2:]), true
}

func normalizeLicenseCode(code string) string {
	t := cleanCodeChars(code)
	if strings.HasPrefix(t, licensePrefix) && len(t) == 116+len(licensePrefix) {
		t = t[len(licensePrefix):]
	}
	parts := []string{licensePrefix}
	for i := 0; i < len(t); i += 6 {
		e := i + 6
		if e > len(t) {
			e = len(t)
		}
		parts = append(parts, t[i:e])
	}
	return strings.Join(parts, "-")
}

// TierError means the Free version cannot do this; the app offers Premium.
type TierError struct {
	Msg    string
	NextAt *float64
}

func (e *TierError) Error() string { return e.Msg }
