package main

import (
	"bytes"
	"encoding/binary"
	"testing"
)

func TestNode(t *testing.T) {
	for _, s := range []string{"trojan://example@example.org:443?sni=example.org#test", "proxies:\n - {name: test, type: trojan, server: example.org, port: 443, password: example, udp: true, sni: example.org}"} {
		a := parse(s)
		if len(a) != 1 || a[0].Sni != "example.org" || a[0].Name != "test" {
			t.Fatal("import")
		}
	}
	if len(parse("trojan://example@example.org:443?type=ws")) != 0 || allowed("example.org:443") || !allowed("chatgpt.com:443") {
		t.Fatal("policy")
	}
}
func TestPackets(t *testing.T) {
	for _, h := range []string{"192.0.2.1", "2001:db8::1", "example.org"} {
		a := binary.BigEndian.AppendUint16(target(h, 443), 3)
		b, e := readPacket(bytes.NewReader(append(a, 13, 10, 1, 2, 3)))
		if e != nil || !bytes.Equal(b, []byte{1, 2, 3}) {
			t.Fatal("udp")
		}
	}
}
