package main

import (
	"bytes"
	"strings"
	"testing"

	"github.com/faeton/dishwatch/internal/dish"
)

func u32(v uint32) *uint32 { return &v }

func TestRenderClients(t *testing.T) {
	var b bytes.Buffer
	renderClients(&b, "192.168.1.1:9000", []dish.WifiClient{
		{IPAddress: "192.168.1.211", Iface: "ETH", MacAddress: "fa:96:34:XX:XX:XX",
			DownloadMb: u32(47513), UploadMb: u32(30217)},
		{GivenName: "laptop", IPAddress: "192.168.1.50", SignalStrength: -61},
		{Name: "iPhone", RxStatsValid: true, TxStatsValid: true,
			RxStats:    dish.WifiLinkStats{Bytes: 500300000, ThroughputMbps: 229.9},
			TxStats:    dish.WifiLinkStats{Bytes: 34500000, ThroughputMbps: 10.3},
			DownloadMb: u32(370), UploadMb: u32(64)},
	})
	out := b.String()
	for _, want := range []string{
		"3 clients", "~47.51 GB", "~30.22 GB", "laptop", "-61 dBm",
		"500.3 MB", "34.5 MB", "229.9 Mbps", "10.3 Mbps",
		"Devices behind another router",
	} {
		if !strings.Contains(out, want) {
			t.Errorf("output missing %q:\n%s", want, out)
		}
	}
	if strings.Contains(out, "?") {
		t.Errorf("empty fields should render as a dash:\n%s", out)
	}
	// The second client reported no counters: dashes, never "0 B".
	if strings.Contains(out, "0 B") {
		t.Errorf("an absent counter rendered as a measured zero:\n%s", out)
	}
}

func TestRenderClientsEmpty(t *testing.T) {
	var b bytes.Buffer
	renderClients(&b, "192.168.1.1:9000", nil)
	if !strings.Contains(b.String(), "no connected clients") {
		t.Errorf("got %q", b.String())
	}
}
