package state

import (
	"fmt"
	"testing"
)

func exact(b float64) CounterReading { return CounterReading{Bytes: b, Exact: true, Known: true} }
func rough(b float64) CounterReading { return CounterReading{Bytes: b, Known: true} }

func TestLedgerCountsAcrossAReconnect(t *testing.T) {
	l := NewDeviceLedger(100)
	see := func(now int64, down float64) {
		l.Observe([]DeviceReading{{Key: "1", Name: "iPhone", Down: exact(down), Up: exact(0)}}, now)
	}
	see(100, 500e6) // first reading is a starting point, not traffic
	if got := l.Devices["1"].Down.Total; got != 0 {
		t.Fatalf("first reading counted %v bytes", got)
	}
	see(115, 506e6)
	l.Observe(nil, 130) // away: absent from the list
	see(145, 5e6)       // back, counter restarted
	see(160, 6e6)
	if got, want := l.Devices["1"].Down.Total, 12e6; got != want {
		t.Errorf("Total = %v, want %v (6 MB, then 5 MB after the restart, then 1 MB)", got, want)
	}
	if l.Devices["1"].Down.Approx {
		t.Error("byte counters must not mark a total as approximate")
	}
	if got := l.Devices["1"].LastSeen; got != 160 {
		t.Errorf("LastSeen = %d", got)
	}
}

func TestLedgerRoughTotalsAreMarked(t *testing.T) {
	l := NewDeviceLedger(100)
	l.Observe([]DeviceReading{{Key: "1", Down: rough(49000e6)}}, 100)
	if l.Devices["1"].Down.Approx {
		t.Error("nothing has been counted yet")
	}
	l.Observe([]DeviceReading{{Key: "1", Down: rough(49010e6)}}, 115)
	c := l.Devices["1"].Down
	if c.Total != 10e6 || !c.Approx {
		t.Errorf("got %+v, want 10 MB marked approximate", c)
	}
}

// Bytes and rough MB totals disagree by hundreds of MB, so a switch between them
// must not read as that much traffic.
func TestLedgerSourceChangeIsNotTraffic(t *testing.T) {
	l := NewDeviceLedger(100)
	l.Observe([]DeviceReading{{Key: "1", Down: rough(370e6)}}, 100)
	l.Observe([]DeviceReading{{Key: "1", Down: exact(500e6)}}, 115)
	l.Observe([]DeviceReading{{Key: "1", Down: exact(501e6)}}, 130)
	if got := l.Devices["1"].Down.Total; got != 1e6 {
		t.Errorf("Total = %v, want only the 1 MB after the switch", got)
	}
}

func TestLedgerUnknownReadingHoldsItsPlace(t *testing.T) {
	l := NewDeviceLedger(100)
	l.Observe([]DeviceReading{{Key: "1", Down: exact(10e6)}}, 100)
	l.Observe([]DeviceReading{{Key: "1"}}, 115)
	l.Observe([]DeviceReading{{Key: "1", Down: exact(11e6)}}, 130)
	if got := l.Devices["1"].Down.Total; got != 1e6 {
		t.Errorf("Total = %v, want 1 MB", got)
	}
}

func TestLedgerKeepsKnownNameAndIP(t *testing.T) {
	l := NewDeviceLedger(100)
	l.Observe([]DeviceReading{{Key: "1", Name: "iPhone", IP: "192.168.1.27"}}, 100)
	l.Observe([]DeviceReading{{Key: "1"}}, 115)
	e := l.Devices["1"]
	if e.Name != "iPhone" || e.IP != "192.168.1.27" {
		t.Errorf("got %+v", e)
	}
}

func TestLedgerForgets(t *testing.T) {
	l := NewDeviceLedger(100)
	l.Observe([]DeviceReading{{Key: "old"}}, 100)
	l.Observe([]DeviceReading{{Key: "new"}}, 100+deviceForgetAfter+1)
	if l.Devices["old"] != nil {
		t.Error("a device unseen past the limit should be forgotten")
	}
	if l.Devices["new"] == nil {
		t.Error("a current device was dropped")
	}

	l = NewDeviceLedger(100)
	for i := 0; i < deviceMaxEntries+5; i++ {
		l.Observe([]DeviceReading{{Key: fmt.Sprint(i)}}, int64(100+i))
	}
	if len(l.Devices) != deviceMaxEntries {
		t.Errorf("kept %d devices, want %d", len(l.Devices), deviceMaxEntries)
	}
	if l.Devices["0"] != nil {
		t.Error("the oldest device should go first")
	}
}

func TestDeviceLedgerRoundTrip(t *testing.T) {
	SetDir(t.TempDir())
	defer SetDir("")

	if l := LoadDeviceLedger(100); l.Since != 100 || len(l.Devices) != 0 {
		t.Fatalf("missing file: got %+v", l)
	}
	l := NewDeviceLedger(100)
	l.Observe([]DeviceReading{{Key: "1", Name: "iPhone", Down: exact(10e6)}}, 100)
	l.Observe([]DeviceReading{{Key: "1", Down: exact(12e6)}}, 115)
	if err := SaveDeviceLedger(l); err != nil {
		t.Fatal(err)
	}

	got := LoadDeviceLedger(999)
	if got.Since != 100 {
		t.Errorf("Since = %d, want the original start", got.Since)
	}
	c := got.Devices["1"].Down
	if c.Total != 2e6 || c.Last != 12e6 || !c.HasLast || !c.LastExact {
		t.Errorf("counter did not survive: %+v", c)
	}

	// Traffic while nothing was watching still counts, since the counter kept running.
	got.Observe([]DeviceReading{{Key: "1", Down: exact(20e6)}}, 2000)
	if c := got.Devices["1"].Down.Total; c != 10e6 {
		t.Errorf("Total = %v, want 10 MB", c)
	}
}
