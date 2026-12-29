// Snapquill's optional upload service runs behind an HTTPS reverse proxy.
package main

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"io"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"time"
)

const lifetime = 7 * 24 * time.Hour
const maximum = 1 << 30

var pathPattern = regexp.MustCompile("^/s/([0-9a-f]{48}[.](mp4|png|gif))$")
var incoming = regexp.MustCompile("^\\.incoming-[0-9]+$")
var types = map[string]string{"image/png": "png", "video/mp4": "mp4", "image/gif": "gif"}

type service struct{ dir, token string }

func (s service) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Cache-Control", "private, no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("Content-Security-Policy", "default-src 'none'; media-src 'self'; img-src 'self'; sandbox")
	if r.Method == "POST" && r.URL.Path == "/upload" {
		if subtle.ConstantTimeCompare([]byte(r.Header.Get("Authorization")), []byte("Bearer "+s.token)) != 1 {
			w.WriteHeader(401)
			return
		}
		ext, ok := types[r.Header.Get("Content-Type")]
		if !ok {
			w.WriteHeader(415)
			return
		}
		var id [24]byte
		if _, err := rand.Read(id[:]); err != nil {
			w.WriteHeader(500)
			return
		}
		name := hex.EncodeToString(id[:]) + "." + ext
		file, err := os.CreateTemp(s.dir, ".incoming-")
		if err != nil {
			w.WriteHeader(500)
			return
		}
		defer os.Remove(file.Name())
		size, err := io.Copy(file, http.MaxBytesReader(w, r.Body, maximum))
		closeErr := file.Close()
		if err != nil || size == 0 {
			w.WriteHeader(400)
			return
		}
		if closeErr != nil || os.Rename(file.Name(), filepath.Join(s.dir, name)) != nil {
			w.WriteHeader(500)
			return
		}
		w.WriteHeader(http.StatusCreated)
		io.WriteString(w, name)
		return
	}
	match := pathPattern.FindStringSubmatch(r.URL.Path)
	if match == nil || (r.Method != "GET" && r.Method != "HEAD") {
		http.NotFound(w, r)
		return
	}
	f, err := os.Open(filepath.Join(s.dir, match[1]))
	if err != nil {
		http.NotFound(w, r)
		return
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil || time.Since(info.ModTime()) >= lifetime {
		http.NotFound(w, r)
		return
	}
	for mime, ext := range types {
		if ext == match[2] {
			w.Header().Set("Content-Type", mime)
		}
	}
	http.ServeContent(w, r, match[1], info.ModTime(), f)
}

func (s service) cleanup() {
	files, err := os.ReadDir(s.dir)
	if err != nil {
		log.Print(err)
		return
	}
	for _, f := range files {
		if !pathPattern.MatchString("/s/"+f.Name()) && !incoming.MatchString(f.Name()) {
			continue
		}
		if info, err := f.Info(); err == nil && time.Since(info.ModTime()) >= lifetime {
			os.Remove(filepath.Join(s.dir, f.Name()))
		}
	}
}

func main() {
	s := service{os.Getenv("SNAPQUILL_DIR"), os.Getenv("SNAPQUILL_TOKEN")}
	if s.dir == "" || len(s.token) < 32 {
		log.Fatal("Set SNAPQUILL_DIR and SNAPQUILL_TOKEN (32+ characters)")
	}
	if err := os.MkdirAll(s.dir, 0700); err != nil {
		log.Fatal(err)
	}
	s.cleanup()
	go func() {
		for range time.NewTicker(time.Hour).C {
			s.cleanup()
		}
	}()
	server := http.Server{Addr: "127.0.0.1:8412", Handler: s, ReadHeaderTimeout: 10 * time.Second, ReadTimeout: 30 * time.Minute, WriteTimeout: 30 * time.Minute, IdleTimeout: 60 * time.Second}
	log.Fatal(server.ListenAndServe())
}
