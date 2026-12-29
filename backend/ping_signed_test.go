package main

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
)

func call(t *testing.T, key ed25519.PrivateKey, query string) map[string]string {
	w := httptest.NewRecorder()
	pingHandler(key)(w, httptest.NewRequest("GET", "/api/v1/ping"+query, nil))
	var out map[string]string
	if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil {
		t.Fatal(err)
	}
	return out
}

func TestPing(t *testing.T) {
	path := filepath.Join(t.TempDir(), "ping.key")
	key, err := loadPingKey(path)
	if err != nil {
		t.Fatal(err)
	}
	again, err := loadPingKey(path)
	if err != nil || !key.Equal(again) {
		t.Fatal("la clé doit persister", err)
	}
	for _, q := range []string{"", "?nonce=abc", "?nonce=" + strings.Repeat("z", 32), "?nonce=" + strings.Repeat("a", 66)} {
		if out := call(t, key, q); len(out) != 1 || out["app"] != "nasbox" {
			t.Fatalf("%q : %v", q, out)
		}
	}
	nonce := strings.Repeat("0f", 16)
	out := call(t, key, "?nonce="+nonce)
	pub, _ := base64.StdEncoding.DecodeString(out["key"])
	sig, _ := base64.StdEncoding.DecodeString(out["sig"])
	if !ed25519.Verify(pub, []byte("nasbox-ping:"+nonce), sig) {
		t.Fatal("signature invalide")
	}
}

// Vecteur repris par le test Dart (graine = 32 octets à 0x07).
func TestVector(t *testing.T) {
	seed := []byte(strings.Repeat("\x07", 32))
	out := call(t, ed25519.NewKeyFromSeed(seed), "?nonce="+strings.Repeat("0f", 16))
	t.Log("key", out["key"])
	t.Log("sig", out["sig"])
}
