package main

import (
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestShare(t *testing.T) {
	s := service{t.TempDir(), strings.Repeat("x", 40)}
	request := func(method, path, token, mime string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, strings.NewReader("snap"))
		req.Header.Set("Authorization", "Bearer "+token)
		req.Header.Set("Content-Type", mime)
		w := httptest.NewRecorder()
		s.ServeHTTP(w, req)
		return w
	}
	if request("POST", "/upload", "wrong", "image/png").Code != 401 {
		t.Fatal("missing authorization")
	}
	if request("POST", "/upload", s.token, "text/html").Code != 415 {
		t.Fatal("unexpected media type")
	}
	for mime, ext := range types {
		upload := request("POST", "/upload", s.token, mime)
		name := upload.Body.String()
		if upload.Code != 201 || !strings.HasSuffix(name, "."+ext) {
			t.Fatal(upload)
		}
		url := "/s/" + name
		r := request("GET", url, "", "")
		if r.Code != 200 || r.Body.String() != "snap" || r.Header().Get("Content-Type") != mime {
			t.Fatal(r)
		}
		p := filepath.Join(s.dir, name)
		old := time.Now().Add(-lifetime - time.Minute)
		if err := os.Chtimes(p, old, old); err != nil {
			t.Fatal(err)
		}
		if request("GET", url, "", "").Code != 404 {
			t.Fatal("expired link")
		}
		s.cleanup()
		if _, err := os.Stat(p); !os.IsNotExist(err) {
			t.Fatal("expired file present")
		}
	}
}
