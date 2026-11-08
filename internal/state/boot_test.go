package state

import (
	"strings"
	"testing"
)

const (
	oldSW = "2026.10.09.mr88722"
	newSW = "2026.10.21.mr89603.2"
)

// prevCtx is a context for boot 236, last polled at t=10_000 with 9_000 s up.
func prevCtx(alerts string) *BootContext {
	return &BootContext{
		Version: BootVersion, DeviceID: "ut1", Boots: 236, BootTs: 1_000,
		LastUptimeS: 9_000, LastTs: 10_000, Software: oldSW, Alerts: alerts,
	}
}

// obs is a poll at t=10_100 that finds the dish 50 s into a new boot.
func obs(boots int, sw string) BootObservation {
	return BootObservation{DeviceID: "ut1", Boots: boots, UptimeS: 50, Software: sw, Alerts: "none", Now: 10_100}
}

func TestAdvanceBootCauses(t *testing.T) {
	cases := []struct {
		name      string
		prev      *BootContext
		o         BootObservation
		cause     string
		fromSW    string
		firmwareE bool // a FIRMWARE event is logged
	}{
		{"version changed across one boot", prevCtx("none"), obs(237, newSW), CauseFirmware, oldSW, true},
		{"version changed and install was pending", prevCtx("installPending"), obs(237, newSW), CauseFirmware, oldSW, true},
		{"pending only", prevCtx("installPending, lowerSignalThanPredicted"), obs(237, oldSW), CauseLikelyFirmware, "", false},
		{"alert matched as a whole token", prevCtx("installPendingSoon"), obs(237, oldSW), CauseUnknown, "", false},
		{"nothing to go on", prevCtx("none"), obs(237, oldSW), CauseUnknown, "", false},
		// Two boots unseen: the update happened in the gap, but may not be what
		// started *this* boot.
		{"multiple boots unseen", prevCtx("installPending"), obs(238, newSW), CauseUnknown, "", true},
		{"same bootcount, uptime reset", prevCtx("none"), obs(236, newSW), CauseFirmware, oldSW, true},
		// A missing old version is a baseline, never "" → new.
		{"old version unrecorded", func() *BootContext { p := prevCtx("installPending"); p.Software = ""; return p }(),
			obs(237, newSW), CauseLikelyFirmware, "", false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			next, ev := AdvanceBoot(c.prev, c.o)
			if next.Cause != c.cause || next.FromSoftware != c.fromSW {
				t.Errorf("cause = %q from %q, want %q from %q", next.Cause, next.FromSoftware, c.cause, c.fromSW)
			}
			if next.BootTs != c.o.Now-c.o.UptimeS {
				t.Errorf("BootTs = %d, want now − uptime = %d", next.BootTs, c.o.Now-c.o.UptimeS)
			}
			gotE := len(ev) == 1 && ev[0].Tag == "FIRMWARE" && strings.Contains(ev[0].Msg, oldSW+" → "+newSW)
			if gotE != c.firmwareE {
				t.Errorf("events = %v, want FIRMWARE event: %v", ev, c.firmwareE)
			}
		})
	}
}

func TestAdvanceBootRequested(t *testing.T) {
	boot := int64(10_100 - 50)
	for _, c := range []struct {
		name  string
		reqTs int64
		sw    string
		want  string
	}{
		{"request just before the boot", boot - 20, oldSW, CauseRequested},
		{"request long before the boot", boot - rebootRequestWindowS - 1, oldSW, CauseUnknown},
		{"request after the boot", boot + 120, oldSW, CauseUnknown},
		{"request just after the boot", boot + 20, oldSW, CauseUnknown},
		// A requested reboot that also applied an update: the version change is
		// the stronger fact.
		{"request plus version change", boot - 20, newSW, CauseFirmware},
	} {
		t.Run(c.name, func(t *testing.T) {
			o := obs(237, c.sw)
			o.RequestedTs = c.reqTs
			if next, _ := AdvanceBoot(prevCtx("none"), o); next.Cause != c.want {
				t.Errorf("cause = %q, want %q", next.Cause, c.want)
			}
		})
	}
}

func TestAdvanceBootSameBootCarries(t *testing.T) {
	p := prevCtx("none")
	p.Cause, p.FromSoftware = CauseFirmware, "x"
	// Uptime jitter of a couple of seconds is not a reboot.
	o := BootObservation{DeviceID: "ut1", Boots: 236, UptimeS: 8_998, Software: oldSW, Alerts: "none", Now: 10_005}
	next, ev := AdvanceBoot(p, o)
	if next.BootTs != p.BootTs || next.Cause != CauseFirmware || next.FromSoftware != "x" || len(ev) != 0 {
		t.Errorf("same boot should carry the context unchanged, got %+v, %v", next, ev)
	}
}

func TestAdvanceBootBaseline(t *testing.T) {
	o := obs(237, newSW)
	for name, prev := range map[string]*BootContext{
		"first run":    nil,
		"other dish":   func() *BootContext { p := prevCtx("installPending"); p.DeviceID = "ut2"; return p }(),
		"older format": func() *BootContext { p := prevCtx("installPending"); p.Version = 0; return p }(),
	} {
		next, ev := AdvanceBoot(prev, o)
		if next.Cause != CauseUnknown || len(ev) != 0 || next.BootTs != o.Now-o.UptimeS {
			t.Errorf("%s: want a quiet baseline with a boot time, got %+v, %v", name, next, ev)
		}
	}
}

func TestBootRoundTripAndRequestMarker(t *testing.T) {
	tempDir(t)
	if b, err := LoadBoot(); b != nil || err != nil {
		t.Fatalf("LoadBoot on empty dir = %v, %v", b, err)
	}
	want := prevCtx("installPending")
	want.Cause = CauseLikelyFirmware
	if err := SaveBoot(want); err != nil {
		t.Fatal(err)
	}
	if got, _ := LoadBoot(); got == nil || *got != *want {
		t.Errorf("round trip = %+v, want %+v", got, want)
	}

	if LoadRebootRequest() != 0 {
		t.Fatal("no marker yet")
	}
	if err := MarkRebootRequested(1234); err != nil {
		t.Fatal(err)
	}
	if got := LoadRebootRequest(); got != 1234 {
		t.Errorf("marker = %d", got)
	}
	// A newer request written since the poll read 1234 must survive.
	_ = MarkRebootRequested(5678)
	ClearRebootRequest(1234)
	if LoadRebootRequest() != 5678 {
		t.Error("clear deleted a request it never read")
	}
	ClearRebootRequest(5678)
	if LoadRebootRequest() != 0 {
		t.Error("marker survived clear")
	}
}

// The version can reach the API a poll after the bootcount does. The update is
// still this boot's, and the version must survive a poll that reports none.
func TestAdvanceBootVersionLagsBootcount(t *testing.T) {
	o := obs(237, "")
	first, _ := AdvanceBoot(prevCtx("none"), o)
	if first.Software != oldSW {
		t.Fatalf("empty version erased the old one: %q", first.Software)
	}
	o2 := BootObservation{DeviceID: "ut1", Boots: 237, UptimeS: 80, Software: newSW, Alerts: "none", Now: 10_130}
	second, ev := AdvanceBoot(&first, o2)
	if second.Cause != CauseFirmware || second.FromSoftware != oldSW || second.BootTs != first.BootTs {
		t.Errorf("late version should upgrade to firmware on the same boot, got %+v", second)
	}
	if len(ev) != 1 || !strings.Contains(ev[0].Msg, "dish booted") {
		t.Errorf("events = %v", ev)
	}

	// Not after a gap of several boots: that boot was never attributable.
	multi, _ := AdvanceBoot(prevCtx("none"), obs(239, oldSW))
	later, _ := AdvanceBoot(&multi, BootObservation{DeviceID: "ut1", Boots: 239, UptimeS: 80, Software: newSW, Now: 10_130})
	if later.Cause != CauseUnknown {
		t.Errorf("unattributable boot got cause %q", later.Cause)
	}
}

func TestAdvanceBootMultiBootEventSaysSo(t *testing.T) {
	_, ev := AdvanceBoot(prevCtx("none"), obs(239, newSW))
	if len(ev) != 1 || !strings.Contains(ev[0].Msg, "during 3 unseen boots") {
		t.Errorf("events = %v", ev)
	}
}

func TestRequestAnswered(t *testing.T) {
	b := BootContext{BootTs: 10_000}
	for _, c := range []struct {
		name    string
		req, at int64
		want    bool
	}{
		{"boot began after the request", 9_990, 10_050, true},
		// First run with the dish not yet down: the request has not been
		// answered, and must survive the baseline to explain the coming boot.
		{"request after the current boot", 10_500, 10_510, false},
		{"too old to explain anything", 10_500, 10_500 + 2*rebootRequestWindowS + 1, true},
		{"no request", 0, 10_050, false},
	} {
		if got := RequestAnswered(c.req, b, c.at); got != c.want {
			t.Errorf("%s: RequestAnswered = %v, want %v", c.name, got, c.want)
		}
	}
}

func TestDescribes(t *testing.T) {
	b := &BootContext{DeviceID: "ut1", Boots: 237, BootTs: 10_000}
	if !b.Describes("ut1", 237, 5_000, 15_003) {
		t.Error("same boot, a few seconds of rounding: should match")
	}
	// A restart that kept the bootcount: same count, boot instant hours later.
	if b.Describes("ut1", 237, 30, 15_000) {
		t.Error("same-count restart must not match the old context")
	}
	if b.Describes("ut1", 238, 5_000, 15_000) || b.Describes("ut2", 237, 5_000, 15_000) {
		t.Error("other boot or other dish must not match")
	}
	var nilB *BootContext
	if nilB.Describes("ut1", 237, 5_000, 15_000) {
		t.Error("nil must not match")
	}
}
