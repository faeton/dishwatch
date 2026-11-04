package main

import (
	"testing"
	"time"

	"github.com/faeton/dishwatch/internal/dish"
	"github.com/faeton/dishwatch/internal/state"
)

func wifiClient(id uint32, name string, down, up uint64, rate float64) dish.WifiClient {
	return dish.WifiClient{
		ClientID: id, Name: name, IPAddress: "192.168.1.27", MacAddress: "22:fd:ac:XX:XX:XX", Iface: "RF_5GHZ",
		RxStatsValid: true, TxStatsValid: true,
		RxStats: dish.WifiLinkStats{Bytes: down, ThroughputMbps: rate},
		TxStats: dish.WifiLinkStats{Bytes: up},
	}
}

func wiredClient(id uint32, downMb, upMb uint32) dish.WifiClient {
	return dish.WifiClient{ClientID: id, IPAddress: "192.168.1.211", Iface: "ETH",
		DownloadMb: u32(downMb), UploadMb: u32(upMb)}
}

func rowByID(t *testing.T, r DeviceReport, id string) DeviceRow {
	t.Helper()
	for _, row := range r.Devices {
		if row.ID == id {
			return row
		}
	}
	t.Fatalf("no row %q in %+v", id, r.Devices)
	return DeviceRow{}
}

func TestTrackerKeepsTotalsAcrossAReconnect(t *testing.T) {
	tr := newDeviceTracker(state.NewDeviceLedger(100))
	tr.observe([]dish.WifiClient{wifiClient(7, "iPhone", 500e6, 30e6, 200)}, 100)
	tr.observe([]dish.WifiClient{wifiClient(7, "iPhone", 506e6, 31e6, 1)}, 115)

	away := tr.observe(nil, 130)
	row := rowByID(t, away, "7")
	if row.Online || row.DownMbps != nil {
		t.Errorf("a device that left should be offline with no rate: %+v", row)
	}
	if row.DownBytes != 6e6 {
		t.Errorf("DownBytes = %v, want the total kept while away", row.DownBytes)
	}
	if row.MAC != "22:fd:ac:XX:XX:XX" {
		t.Errorf("MAC = %q, want it kept while away", row.MAC)
	}

	back := tr.observe([]dish.WifiClient{wifiClient(7, "iPhone", 2e6, 1e6, 3)}, 145)
	row = rowByID(t, back, "7")
	if !row.Online || row.DownBytes != 8e6 || row.UpBytes != 2e6 {
		t.Errorf("after reconnect: %+v, want 8 MB down, 2 MB up", row)
	}
	if row.DownMbps == nil || *row.DownMbps != 3 || row.RateApprox {
		t.Errorf("a Wi-Fi client's rate is the router's own: %+v", row)
	}
	if row.Approx {
		t.Error("byte counters are not marked approximate")
	}
}

func TestTrackerWiredRateNeedsMinutes(t *testing.T) {
	tr := newDeviceTracker(state.NewDeviceLedger(100))
	r := tr.observe([]dish.WifiClient{wiredClient(1, 1000, 500)}, 100)
	if row := rowByID(t, r, "1"); row.DownMbps != nil {
		t.Errorf("no rate is possible from one reading: %+v", row)
	}
	r = tr.observe([]dish.WifiClient{wiredClient(1, 1100, 500)}, 160)
	if row := rowByID(t, r, "1"); row.DownMbps != nil {
		t.Errorf("a minute of jumpy totals is not a rate: %+v", row)
	}

	r = tr.observe([]dish.WifiClient{wiredClient(1, 1300, 530)}, 300) // 200 s: 300 MB, 30 MB
	row := rowByID(t, r, "1")
	if row.DownMbps == nil || *row.DownMbps != 12 {
		t.Fatalf("DownMbps = %v, want 12", row.DownMbps)
	}
	if row.UpMbps == nil || *row.UpMbps != 1.2 {
		t.Errorf("UpMbps = %v, want 1.2", row.UpMbps)
	}
	if !row.RateApprox || !row.Approx {
		t.Errorf("wired figures must be marked approximate: %+v", row)
	}

	// A counter that drops starts the average again.
	r = tr.observe([]dish.WifiClient{wiredClient(1, 5, 1)}, 315)
	if row := rowByID(t, r, "1"); row.DownMbps != nil {
		t.Errorf("rate survived a counter reset: %+v", row)
	}
}

func TestTrackerAverageSlidesOutOldSamples(t *testing.T) {
	tr := newDeviceTracker(state.NewDeviceLedger(100))
	tr.observe([]dish.WifiClient{wiredClient(1, 0, 0)}, 100)
	tr.observe([]dish.WifiClient{wiredClient(1, 10000, 0)}, 110) // a burst that should age out
	tr.observe([]dish.WifiClient{wiredClient(1, 10000, 0)}, 350)
	r := tr.observe([]dish.WifiClient{wiredClient(1, 10030, 0)}, 500)
	row := rowByID(t, r, "1")
	if row.DownMbps == nil || *row.DownMbps != 1.6 {
		t.Errorf("DownMbps = %v, want 1.6 from the last 150 s only", row.DownMbps)
	}
}

func TestDeviceRowOrder(t *testing.T) {
	f := func(v float64) *float64 { return &v }
	rows := []DeviceRow{
		{ID: "away", DownBytes: 9e9},
		{ID: "idle-big", Online: true, DownBytes: 5e9, DownMbps: f(0)},
		{ID: "idle-small", Online: true, DownBytes: 1e6, DownMbps: f(0)},
		{ID: "busy", Online: true, DownBytes: 1e3, DownMbps: f(40)},
	}
	sortDeviceRows(rows)
	want := []string{"busy", "idle-big", "idle-small", "away"}
	for i, id := range want {
		if rows[i].ID != id {
			t.Fatalf("order = %+v, want %v", rows, want)
		}
	}
}

func TestDeviceKey(t *testing.T) {
	if got := deviceKey(dish.WifiClient{ClientID: 7, MacAddress: "aa"}); got != "7" {
		t.Errorf("got %q, want the client ID", got)
	}
	if got := deviceKey(dish.WifiClient{MacAddress: "aa"}); got != "mac:aa" {
		t.Errorf("got %q", got)
	}
	if got := deviceKey(dish.WifiClient{}); got != "" {
		t.Errorf("got %q", got)
	}
}

func TestDeviceBackoff(t *testing.T) {
	if got := deviceBackoff(1); got != 30*time.Second {
		t.Errorf("first retry = %v", got)
	}
	if got := deviceBackoff(50); got != deviceMaxBackoff {
		t.Errorf("long failure = %v, want the ceiling", got)
	}
}
