package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/netip"
	"os"
	"os/signal"
	"slices"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

const (
	defaultFDName     = "ai"
	allowedPort       = "443"
	listenFDsStart    = 3
	dialTimeout       = 10 * time.Second
	readHeaderTimeout = 10 * time.Second
	maxHeaderBytes    = 16 << 10
	maxDomainLength   = 253
	maxLabelLength    = 63
)

var (
	errBlockedIP = errors.New("destination IP is forbidden")

	forbiddenPrefixes = mustParsePrefixes([]string{
		"0.0.0.0/8",
		"10.0.0.0/8",
		"100.64.0.0/10",
		"127.0.0.0/8",
		"169.254.0.0/16",
		"172.16.0.0/12",
		"192.168.0.0/16",
		"224.0.0.0/4",
		"240.0.0.0/4",
		"::/96",
		"::ffff:0:0/96",
		"64:ff9b::/96",
		"64:ff9b:1::/48",
		"100::/64",
		"fc00::/7",
		"fe80::/10",
		"ff00::/8",
	})
)

type config struct {
	FDName         string   `json:"fdName"`
	AllowedDomains []string `json:"allowedDomains"`
}

type policy struct {
	exact    map[string]struct{}
	suffixes []string
}

func mustParsePrefixes(cidrs []string) []netip.Prefix {
	out := make([]netip.Prefix, len(cidrs))
	for i, s := range cidrs {
		out[i] = netip.MustParsePrefix(s)
	}
	return out
}

func newPolicy(domains []string) (*policy, error) {
	p := &policy{exact: make(map[string]struct{}, len(domains))}
	for _, raw := range domains {
		d := strings.ToLower(raw)
		if rest, ok := strings.CutPrefix(d, "*."); ok {
			if !isValidDomain(rest) {
				return nil, fmt.Errorf("invalid wildcard domain %q", raw)
			}
			p.suffixes = append(p.suffixes, "."+rest)
			continue
		}
		if !isValidDomain(d) {
			return nil, fmt.Errorf("invalid domain %q", raw)
		}
		p.exact[d] = struct{}{}
	}
	return p, nil
}

func isValidDomain(host string) bool {
	if host == "" || len(host) > maxDomainLength {
		return false
	}
	if _, err := netip.ParseAddr(host); err == nil {
		return false
	}
	for label := range strings.SplitSeq(host, ".") {
		if label == "" || len(label) > maxLabelLength {
			return false
		}
		if label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for i := range len(label) {
			c := label[i]
			if !((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-') {
				return false
			}
		}
	}
	return true
}

func (p *policy) allowHost(host string) bool {
	h := strings.ToLower(host)
	if !isValidDomain(h) {
		return false
	}
	if _, ok := p.exact[h]; ok {
		return true
	}
	return slices.ContainsFunc(p.suffixes, func(suffix string) bool {
		return len(h) > len(suffix) && strings.HasSuffix(h, suffix)
	})
}

func isForbiddenIP(addr netip.Addr) bool {
	if !addr.IsValid() || addr.Zone() != "" {
		return true
	}
	contains := func(a netip.Addr) bool {
		return slices.ContainsFunc(forbiddenPrefixes, func(p netip.Prefix) bool {
			return p.Contains(a)
		})
	}
	return contains(addr) || (addr.Is4In6() && contains(addr.Unmap()))
}

type connectProxy struct {
	policy *policy
	dialer *net.Dialer
}

func newConnectProxy(p *policy) *connectProxy {
	return &connectProxy{
		policy: p,
		dialer: &net.Dialer{
			Timeout: dialTimeout,
			// Validate the exact IP passed to connect(2) so DNS rebinding cannot bypass the filter.
			Control: func(_, address string, _ syscall.RawConn) error {
				addrPort, err := netip.ParseAddrPort(address)
				if err != nil || isForbiddenIP(addrPort.Addr()) {
					return errBlockedIP
				}
				return nil
			},
		},
	}
}

func writeError(w http.ResponseWriter, status int, msg string) {
	w.Header().Set("Connection", "close")
	http.Error(w, msg, status)
}

func (cp *connectProxy) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodConnect {
		w.Header().Set("Allow", http.MethodConnect)
		writeError(w, http.StatusMethodNotAllowed, "CONNECT only")
		return
	}

	target := r.URL.Host
	host, port, err := net.SplitHostPort(target)
	if err != nil || port != allowedPort || !cp.policy.allowHost(host) {
		writeError(w, http.StatusForbidden, "forbidden")
		return
	}
	if r.Host != "" && !strings.EqualFold(r.Host, target) && !strings.EqualFold(r.Host, host) {
		writeError(w, http.StatusForbidden, "forbidden")
		return
	}

	upstream, err := cp.dialer.DialContext(r.Context(), "tcp", net.JoinHostPort(host, allowedPort))
	if err != nil {
		if errors.Is(err, errBlockedIP) {
			writeError(w, http.StatusForbidden, "forbidden")
			return
		}
		writeError(w, http.StatusBadGateway, "bad gateway")
		return
	}

	clientConn, clientBuf, err := http.NewResponseController(w).Hijack()
	if err != nil {
		_ = upstream.Close()
		writeError(w, http.StatusInternalServerError, "hijacking unsupported")
		return
	}
	defer clientConn.Close()
	defer upstream.Close()

	if _, err := io.WriteString(clientConn, "HTTP/1.1 200 Connection Established\r\n\r\n"); err != nil {
		return
	}

	tunnel(clientConn, clientBuf.Reader, upstream)
}

func tunnel(clientConn net.Conn, clientReader *bufio.Reader, upstream net.Conn) {
	if buffered := clientReader.Buffered(); buffered > 0 {
		if _, err := io.CopyN(upstream, clientReader, int64(buffered)); err != nil {
			return
		}
	}

	var wg sync.WaitGroup
	wg.Go(func() {
		_, _ = io.Copy(upstream, clientConn)
		closeWrite(upstream)
	})
	wg.Go(func() {
		_, _ = io.Copy(clientConn, upstream)
		closeWrite(clientConn)
	})
	wg.Wait()
}

func closeWrite(c net.Conn) {
	if cw, ok := c.(interface{ CloseWrite() error }); ok {
		_ = cw.CloseWrite()
	}
}

func activatedUnixListener(fdName string) (*net.UnixListener, error) {
	pidStr := os.Getenv("LISTEN_PID")
	fdsStr := os.Getenv("LISTEN_FDS")
	namesStr := os.Getenv("LISTEN_FDNAMES")
	_ = os.Unsetenv("LISTEN_PID")
	_ = os.Unsetenv("LISTEN_FDS")
	_ = os.Unsetenv("LISTEN_FDNAMES")

	pid, err := strconv.Atoi(pidStr)
	if err != nil || pid != os.Getpid() {
		return nil, fmt.Errorf("LISTEN_PID %q does not match current pid %d", pidStr, os.Getpid())
	}
	count, err := strconv.Atoi(fdsStr)
	if err != nil || count < 1 {
		return nil, fmt.Errorf("invalid LISTEN_FDS %q", fdsStr)
	}

	var names []string
	if namesStr != "" {
		names = strings.Split(namesStr, ":")
		if len(names) != count {
			return nil, fmt.Errorf("LISTEN_FDNAMES count %d does not match LISTEN_FDS %d", len(names), count)
		}
	}

	matched := -1
	for i := range count {
		fd := listenFDsStart + i
		syscall.CloseOnExec(fd)
		if len(names) == 0 || names[i] == fdName {
			if matched != -1 {
				return nil, fmt.Errorf("multiple activation sockets named %q", fdName)
			}
			matched = fd
		}
	}
	if matched == -1 {
		return nil, fmt.Errorf("no activation socket named %q", fdName)
	}

	file := os.NewFile(uintptr(matched), fdName)
	defer file.Close()

	ln, err := net.FileListener(file)
	if err != nil {
		return nil, fmt.Errorf("adopt activation socket %q: %w", fdName, err)
	}
	unixLn, ok := ln.(*net.UnixListener)
	if !ok {
		_ = ln.Close()
		return nil, fmt.Errorf("activation socket %q is not AF_UNIX", fdName)
	}
	// Systemd owns the socket path lifecycle via RemoveOnStop.
	unixLn.SetUnlinkOnClose(false)
	return unixLn, nil
}

func notifyReady() error {
	addr := os.Getenv("NOTIFY_SOCKET")
	_ = os.Unsetenv("NOTIFY_SOCKET")
	if addr == "" {
		return nil
	}
	if abstract, ok := strings.CutPrefix(addr, "@"); ok {
		addr = "\x00" + abstract
	}
	conn, err := net.DialUnix("unixgram", nil, &net.UnixAddr{Name: addr, Net: "unixgram"})
	if err != nil {
		return err
	}
	defer conn.Close()
	_, err = conn.Write([]byte("READY=1\n"))
	return err
}

func loadConfig(path string) (config, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return config{}, err
	}
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.DisallowUnknownFields()

	var cfg config
	if err := dec.Decode(&cfg); err != nil {
		return config{}, err
	}
	if cfg.FDName == "" {
		cfg.FDName = defaultFDName
	}
	return cfg, nil
}

func run(ctx context.Context, configPath string) error {
	if configPath == "" {
		return errors.New("-config is required")
	}

	cfg, err := loadConfig(configPath)
	if err != nil {
		return fmt.Errorf("load config: %w", err)
	}
	pol, err := newPolicy(cfg.AllowedDomains)
	if err != nil {
		return fmt.Errorf("invalid policy: %w", err)
	}
	ln, err := activatedUnixListener(cfg.FDName)
	if err != nil {
		return fmt.Errorf("socket activation: %w", err)
	}
	defer ln.Close()

	srv := &http.Server{
		Handler:           newConnectProxy(pol),
		ReadHeaderTimeout: readHeaderTimeout,
		MaxHeaderBytes:    maxHeaderBytes,
		ErrorLog:          log.New(io.Discard, "", 0),
		BaseContext:       func(net.Listener) context.Context { return ctx },
	}

	stop := context.AfterFunc(ctx, func() {
		_ = srv.Close()
	})
	defer stop()

	if err := notifyReady(); err != nil {
		return fmt.Errorf("sd_notify: %w", err)
	}

	if err := srv.Serve(ln); err != nil && !errors.Is(err, http.ErrServerClosed) {
		return fmt.Errorf("serve: %w", err)
	}
	return nil
}

func main() {
	configPath := flag.String("config", "", "path to JSON config file")
	flag.Parse()

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
	defer stop()

	if err := run(ctx, *configPath); err != nil {
		fmt.Fprintf(os.Stderr, "ai-proxy: %v\n", err)
		os.Exit(1)
	}
}
