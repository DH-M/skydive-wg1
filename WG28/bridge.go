package main

/*
#include <stdlib.h>
*/
import "C"
import (
	"bufio"
	"context"
	"crypto/sha256"
	"crypto/tls"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"gopkg.in/yaml.v3"
	"io"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

func main() {}

type node struct {
	Name     string
	Server   string
	Port     int
	Password string
	Sni      string
	Type     string
	Network  string
	Skip     bool `yaml:"skip-cert-verify"`
}

func (n node) valid() bool {
	return n.Type == "trojan" && n.Password != "" && n.Server != "" && n.Port > 0 && n.Port < 65536 && !n.Skip && (n.Network == "" || n.Network == "tcp")
}
func parse(s string) []node {
	out := []node{}
	var cfg struct{ Proxies []node }
	if !strings.Contains(s, ":") {
		clean := strings.Join(strings.Fields(s), "")
		if b, e := base64.RawStdEncoding.DecodeString(strings.TrimRight(clean, "=")); e == nil {
			s = string(b)
		}
	}
	if strings.Contains(s, "proxies:") {
		_ = yaml.Unmarshal([]byte(s), &cfg)
	} else {
		for _, l := range strings.Fields(s) {
			u, e := url.Parse(l)
			if e != nil || u.Scheme != "trojan" || u.User == nil {
				continue
			}
			q := u.Query()
			p, _ := strconv.Atoi(u.Port())
			if q.Get("security") != "" && q.Get("security") != "tls" {
				continue
			}
			cfg.Proxies = append(cfg.Proxies, node{u.Fragment, u.Hostname(), p, u.User.Username(), q.Get("sni"), "trojan", q.Get("type"), q.Get("allowInsecure") == "1"})
		}
	}
	for _, n := range cfg.Proxies {
		if n.valid() {
			if n.Name == "" {
				n.Name = fmt.Sprintf("Trojan %d", len(out)+1)
			}
			out = append(out, n)
		}
	}
	return out
}

//export wg28Parse
func wg28Parse(input *C.char) *C.char {
	b, _ := json.Marshal(parse(C.GoString(input)))
	return C.CString(string(b))
}
func target(host string, port int) []byte {
	a := []byte{3, byte(len(host))}
	if ip := net.ParseIP(host); ip != nil {
		if v := ip.To4(); v != nil {
			a = append([]byte{1}, v...)
		} else {
			a = append([]byte{4}, ip...)
		}
	} else {
		a = append(a, host...)
	}
	return binary.BigEndian.AppendUint16(a, uint16(port))
}
func (n node) dial(ctx context.Context, cmd byte, addr []byte) (net.Conn, error) {
	sni := n.Sni
	if sni == "" {
		sni = n.Server
	}
	d := tls.Dialer{NetDialer: &net.Dialer{Timeout: 10 * time.Second}, Config: &tls.Config{MinVersion: tls.VersionTLS12, ServerName: sni}}
	c, e := d.DialContext(ctx, "tcp", net.JoinHostPort(n.Server, strconv.Itoa(n.Port)))
	if e != nil {
		return nil, e
	}
	h := sha256.Sum224([]byte(n.Password))
	b := append([]byte(hex.EncodeToString(h[:])+"\r\n"), cmd)
	b = append(b, addr...)
	b = append(b, 13, 10)
	c.SetWriteDeadline(time.Now().Add(10 * time.Second))
	if _, e = c.Write(b); e != nil {
		c.Close()
		return nil, e
	}
	c.SetWriteDeadline(time.Time{})
	return c, nil
}

var mu sync.Mutex
var stop, stopMedia context.CancelFunc
var current node
var sent, rcvd, success atomic.Int64

func allowed(dest string) bool {
	h, p, e := net.SplitHostPort(dest)
	return e == nil && p == "443" && (h == "chatgpt.com" || h == "auth.openai.com" || h == "api.openai.com")
}
func serve(ctx context.Context, n node, c net.Conn) {
	defer c.Close()
	done := context.AfterFunc(ctx, func() { c.Close() })
	defer done()
	c.SetDeadline(time.Now().Add(12 * time.Second))
	r := bufio.NewReader(io.LimitReader(c, 16384))
	req, e := http.ReadRequest(r)
	if e != nil || req.Method != "CONNECT" || !allowed(req.Host) {
		return
	}
	h, _, _ := net.SplitHostPort(req.Host)
	remote, e := n.dial(ctx, 1, target(h, 443))
	if e != nil {
		return
	}
	defer remote.Close()
	if _, e = io.WriteString(c, "HTTP/1.1 200 Connection Established\r\n\r\n"); e != nil {
		return
	}
	c.SetDeadline(time.Now().Add(10 * time.Minute))
	success.Add(1)
	go func() {
		if k := r.Buffered(); k > 0 {
			io.CopyN(remote, r, int64(k))
		}
		io.Copy(remote, c)
		remote.Close()
	}()
	io.Copy(c, remote)
}

//export wg28Start
func wg28Start(raw *C.char) C.int {
	mu.Lock()
	defer mu.Unlock()
	if stop != nil {
		stop()
		stop = nil
	}
	resetMedia()
	current = node{}
	success.Store(0)
	var n node
	if json.Unmarshal([]byte(C.GoString(raw)), &n) != nil || !n.valid() {
		return 0
	}
	l, e := net.Listen("tcp4", "127.0.0.1:0")
	if e != nil {
		return 0
	}
	ctx, cancel := context.WithCancel(context.Background())
	stop = cancel
	current = n
	context.AfterFunc(ctx, func() { l.Close() })
	go func() {
		for {
			c, e := l.Accept()
			if e != nil {
				return
			}
			go serve(ctx, n, c)
		}
	}()
	return C.int(l.Addr().(*net.TCPAddr).Port)
}
func resetMedia() {
	if stopMedia != nil {
		stopMedia()
		stopMedia = nil
	}
}

var mediaCtx context.Context

//export wg28Reset
func wg28Reset() {
	mu.Lock()
	defer mu.Unlock()
	resetMedia()
	mediaCtx, stopMedia = context.WithCancel(context.Background())
	sent.Store(0)
	rcvd.Store(0)
}

//export wg28StopMedia
func wg28StopMedia() { mu.Lock(); defer mu.Unlock(); resetMedia(); mediaCtx = nil }

//export wg28Stats
func wg28Stats() *C.char {
	return C.CString(fmt.Sprintf("HTTPS %d · UDP ↑%d ↓%d", success.Load(), sent.Load(), rcvd.Load()))
}
func readPacket(r io.Reader) ([]byte, error) {
	var a [1]byte
	if _, e := io.ReadFull(r, a[:]); e != nil {
		return nil, e
	}
	size := 0
	switch a[0] {
	case 1:
		size = 4
	case 4:
		size = 16
	case 3:
		if _, e := io.ReadFull(r, a[:]); e != nil {
			return nil, e
		}
		size = int(a[0])
	default:
		return nil, io.ErrUnexpectedEOF
	}
	header := make([]byte, size+6)
	if _, e := io.ReadFull(r, header); e != nil {
		return nil, e
	}
	if header[size+4] != 13 || header[size+5] != 10 {
		return nil, io.ErrUnexpectedEOF
	}
	b := make([]byte, int(binary.BigEndian.Uint16(header[size+2:])))
	_, e := io.ReadFull(r, b)
	return b, e
}
func forward(ctx context.Context, n node, u *net.UDPConn, dst []byte, ufrag string) {
	defer u.Close()
	defer context.AfterFunc(ctx, func() { u.Close() })()
	buf := make([]byte, 65535)
	u.SetReadDeadline(time.Now().Add(30 * time.Second))
	var peer *net.UDPAddr
	first := 0
	for {
		k, p, e := u.ReadFromUDP(buf)
		if e != nil {
			return
		}
		if k >= 20 && binary.BigEndian.Uint32(buf[4:8]) == 0x2112a442 && strings.Contains(string(buf[:k]), ufrag) {
			peer = p
			first = k
			break
		}
	}

	c, e := n.dial(ctx, 3, dst)
	if e != nil {
		return
	}
	defer c.Close()
	go func() {
		defer u.Close()
		for {
			b, e := readPacket(c)
			if e != nil {
				return
			}
			if _, e = u.WriteToUDP(b, peer); e != nil {
				return
			}
			rcvd.Add(1)
		}
	}()
	for {
		u.SetReadDeadline(time.Now().Add(60 * time.Second))
		k := first
		if first > 0 {
			first = 0
		} else {
			var p *net.UDPAddr
			k, p, e = u.ReadFromUDP(buf)
			if e != nil {
				return
			}
			if p.Port != peer.Port {
				continue
			}
		}
		b := binary.BigEndian.AppendUint16(dst, uint16(k))
		b = append(b, 13, 10)
		b = append(b, buf[:k]...)
		c.SetWriteDeadline(time.Now().Add(10 * time.Second))
		if _, e = c.Write(b); e != nil {
			return
		}
		sent.Add(1)
	}
}

//export wg28UDP
func wg28UDP(host *C.char, port C.int, user *C.char) C.int {
	mu.Lock()
	defer mu.Unlock()
	h := C.GoString(host)
	ip := net.ParseIP(h)
	uf := C.GoString(user)
	if !current.valid() || mediaCtx == nil || len(uf) < 4 || !ip.IsGlobalUnicast() || ip.IsPrivate() || port < 1 || port > 65535 {
		return 0
	}
	u, e := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if e != nil {
		return 0
	}
	go forward(mediaCtx, current, u, target(h, int(port)), uf)
	return C.int(u.LocalAddr().(*net.UDPAddr).Port)
}
