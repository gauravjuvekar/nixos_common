package main

import (
	"bufio"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestPolicyAllowHost(t *testing.T) {
	t.Parallel()

	p, err := newPolicy([]string{"exact.test", "*.wildcard.test"})
	if err != nil {
		t.Fatalf("newPolicy: %v", err)
	}

	allowed := []string{
		"exact.test",
		"EXACT.TEST",
		"sub.wildcard.test",
		"nested.sub.wildcard.test",
		"SUB.Wildcard.Test",
	}
	for _, host := range allowed {
		if !p.allowHost(host) {
			t.Errorf("expected %q to be allowed", host)
		}
	}

	blocked := []string{
		"",
		"wildcard.test",
		"notwildcard.test",
		"sub.wildcard.test.evil.test",
		"sub.exact.test",
		"exact.test.",
		".wildcard.test",
		"a..wildcard.test",
		"-bad.wildcard.test",
		"bad-.wildcard.test",
		strings.Repeat("a", 64) + ".wildcard.test",
		strings.Repeat("a.", 128) + "wildcard.test",
		"127.0.0.1",
		"::1",
		"192.0.2.1",
	}
	for _, host := range blocked {
		if p.allowHost(host) {
			t.Errorf("expected %q to be blocked", host)
		}
	}
}

func TestPolicyRejectsInvalidPatterns(t *testing.T) {
	t.Parallel()

	invalid := []string{
		"",
		"*.",
		"*.*.example.com",
		"foo.*.example.com",
		"example.*",
		"-bad.example.com",
		"192.0.2.1",
	}
	for _, pattern := range invalid {
		if _, err := newPolicy([]string{pattern}); err == nil {
			t.Errorf("expected pattern %q to be rejected", pattern)
		}
	}
}

func TestIsForbiddenIP(t *testing.T) {
	t.Parallel()

	forbidden := []string{
		"0.0.0.0",
		"10.0.0.1",
		"100.64.0.1",
		"127.0.0.1",
		"169.254.169.254",
		"172.16.0.1",
		"192.168.1.1",
		"224.0.0.1",
		"240.0.0.1",
		"255.255.255.255",
		"::",
		"::1",
		"::ffff:127.0.0.1",
		"::ffff:192.0.2.1",
		"64:ff9b::192.0.2.1",
		"64:ff9b:1::1",
		"100::1",
		"fc00::1",
		"fd12:3456::1",
		"fe80::1",
		"fe80::1%eth0",
		"ff02::1",
	}
	for _, s := range forbidden {
		if !isForbiddenIP(netip.MustParseAddr(s)) {
			t.Errorf("expected %s to be forbidden", s)
		}
	}

	allowed := []string{
		"192.0.2.1",
		"1.1.1.1",
		"2001:db8::1",
		"2606:4700:4700::1111",
	}
	for _, s := range allowed {
		if isForbiddenIP(netip.MustParseAddr(s)) {
			t.Errorf("expected %s to be allowed", s)
		}
	}
}

func TestServeHTTPRejectsPolicyViolations(t *testing.T) {
	t.Parallel()

	p, err := newPolicy([]string{"exact.test"})
	if err != nil {
		t.Fatalf("newPolicy: %v", err)
	}
	proxy := newConnectProxy(p)

	cases := []struct {
		name      string
		raw       string
		wantCode  int
		wantAllow string
	}{
		{
			name:      "plain HTTP GET",
			raw:       "GET http://exact.test:443/ HTTP/1.1\r\nHost: exact.test:443\r\n\r\n",
			wantCode:  http.StatusMethodNotAllowed,
			wantAllow: http.MethodConnect,
		},
		{
			name:     "CONNECT port 80",
			raw:      "CONNECT exact.test:80 HTTP/1.1\r\nHost: exact.test:80\r\n\r\n",
			wantCode: http.StatusForbidden,
		},
		{
			name:     "CONNECT disallowed host",
			raw:      "CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n",
			wantCode: http.StatusForbidden,
		},
		{
			name:     "CONNECT raw IP",
			raw:      "CONNECT 192.0.2.1:443 HTTP/1.1\r\nHost: 192.0.2.1:443\r\n\r\n",
			wantCode: http.StatusForbidden,
		},
		{
			name:     "CONNECT spoofed Host header",
			raw:      "CONNECT evil.test:443 HTTP/1.1\r\nHost: exact.test:443\r\n\r\n",
			wantCode: http.StatusForbidden,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()

			req, err := http.ReadRequest(bufio.NewReader(strings.NewReader(tc.raw)))
			if err != nil {
				t.Fatalf("ReadRequest: %v", err)
			}
			rec := httptest.NewRecorder()
			proxy.ServeHTTP(rec, req)
			if rec.Code != tc.wantCode {
				t.Fatalf("got status %d, want %d", rec.Code, tc.wantCode)
			}
			if tc.wantAllow != "" && rec.Header().Get("Allow") != tc.wantAllow {
				t.Fatalf("got Allow %q, want %q", rec.Header().Get("Allow"), tc.wantAllow)
			}
		})
	}

	t.Run("CONNECT mismatched Request.Host", func(t *testing.T) {
		t.Parallel()

		req, err := http.ReadRequest(bufio.NewReader(strings.NewReader(
			"CONNECT exact.test:443 HTTP/1.1\r\nHost: exact.test:443\r\n\r\n",
		)))
		if err != nil {
			t.Fatalf("ReadRequest: %v", err)
		}
		req.Host = "evil.test:443"
		rec := httptest.NewRecorder()
		proxy.ServeHTTP(rec, req)
		if rec.Code != http.StatusForbidden {
			t.Fatalf("got status %d, want %d", rec.Code, http.StatusForbidden)
		}
	})
}

func TestTunnelPreservesBufferedData(t *testing.T) {
	t.Parallel()

	clientSide, proxyClient := net.Pipe()
	proxyUpstream, upstreamSide := net.Pipe()
	defer clientSide.Close()
	defer upstreamSide.Close()

	buffered := bufio.NewReader(io.MultiReader(strings.NewReader("pre-"), proxyClient))
	if _, err := buffered.Peek(4); err != nil {
		t.Fatalf("Peek: %v", err)
	}

	done := make(chan struct{})
	go func() {
		defer close(done)
		tunnel(proxyClient, buffered, proxyUpstream)
		_ = proxyClient.Close()
		_ = proxyUpstream.Close()
	}()

	go func() {
		_, _ = io.WriteString(clientSide, "stream")
		_ = clientSide.Close()
	}()

	gotUpstream := make([]byte, len("pre-stream"))
	if _, err := io.ReadFull(upstreamSide, gotUpstream); err != nil {
		t.Fatalf("read upstream: %v", err)
	}
	if string(gotUpstream) != "pre-stream" {
		t.Fatalf("got %q, want %q", gotUpstream, "pre-stream")
	}

	_ = upstreamSide.Close()
	<-done
}

func TestLoadConfig(t *testing.T) {
	t.Parallel()

	dir := t.TempDir()
	validPath := filepath.Join(dir, "valid.json")
	if err := os.WriteFile(validPath, []byte(`{"allowedDomains":["example.com"]}`), 0o600); err != nil {
		t.Fatalf("WriteFile: %v", err)
	}
	cfg, err := loadConfig(validPath)
	if err != nil {
		t.Fatalf("loadConfig: %v", err)
	}
	if cfg.FDName != defaultFDName {
		t.Fatalf("got fdName %q, want %q", cfg.FDName, defaultFDName)
	}

	unknownPath := filepath.Join(dir, "unknown.json")
	if err := os.WriteFile(unknownPath, []byte(`{"unexpected":true}`), 0o600); err != nil {
		t.Fatalf("WriteFile: %v", err)
	}
	if _, err := loadConfig(unknownPath); err == nil {
		t.Fatal("expected unknown config field to fail")
	}
}

func TestNotifyReady(t *testing.T) {
	sockPath := filepath.Join(t.TempDir(), "notify.sock")
	conn, err := net.ListenUnixgram("unixgram", &net.UnixAddr{Name: sockPath, Net: "unixgram"})
	if err != nil {
		t.Fatalf("ListenUnixgram: %v", err)
	}
	defer conn.Close()

	t.Setenv("NOTIFY_SOCKET", sockPath)
	if err := notifyReady(); err != nil {
		t.Fatalf("notifyReady: %v", err)
	}
	if os.Getenv("NOTIFY_SOCKET") != "" {
		t.Fatal("expected NOTIFY_SOCKET to be unset")
	}

	buf := make([]byte, 64)
	n, err := conn.Read(buf)
	if err != nil {
		t.Fatalf("Read: %v", err)
	}
	if string(buf[:n]) != "READY=1\n" {
		t.Fatalf("got %q, want %q", buf[:n], "READY=1\n")
	}
}
