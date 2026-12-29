package main

// Ping signé : GET /api/v1/ping?nonce=<32 à 64 caractères hexadécimaux>.
// Sans nonce valide, la réponse reste {"app":"nasbox"}.

import (
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io/fs"
	"net/http"
	"os"
)

// loadPingKey lit la graine dans path, ou la crée (0600) au premier démarrage.
func loadPingKey(path string) (ed25519.PrivateKey, error) {
	seed, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		seed = make([]byte, ed25519.SeedSize)
		if _, err = rand.Read(seed); err != nil {
			return nil, err
		}
		f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
		if err != nil {
			return nil, err
		}
		_, err = f.Write(seed)
		if cerr := f.Close(); err == nil {
			err = cerr
		}
		if err != nil {
			return nil, err
		}
	} else if err != nil {
		return nil, err
	}
	if len(seed) != ed25519.SeedSize {
		return nil, errors.New("clé de ping invalide : " + path)
	}
	return ed25519.NewKeyFromSeed(seed), nil
}

func pingHandler(key ed25519.PrivateKey) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		out := map[string]string{"app": "nasbox"}
		nonce := r.URL.Query().Get("nonce")
		if len(nonce) >= 32 && len(nonce) <= 64 {
			if _, err := hex.DecodeString(nonce); err == nil {
				pub := key.Public().(ed25519.PublicKey)
				sig := ed25519.Sign(key, []byte("nasbox-ping:"+nonce))
				out["key"] = base64.StdEncoding.EncodeToString(pub)
				out["sig"] = base64.StdEncoding.EncodeToString(sig)
			}
		}
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Cache-Control", "no-store")
		_ = json.NewEncoder(w).Encode(out)
	}
}
