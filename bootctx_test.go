package main

import (
	"testing"
	"time"

	"github.com/faeton/dishwatch/internal/dish"
	"github.com/faeton/dishwatch/internal/state"
)

func TestBootText(t *testing.T) {
	loc := time.FixedZone("PF", -10*3600)
	now := time.Date(2026, 11, 8, 11, 47, 0, 0, loc)
	today := time.Date(2026, 11, 8, 2, 39, 0, 0, loc).Unix()
	earlier := time.Date(2026, 11, 6, 14, 2, 0, 0, loc).Unix()

	for _, c := range []struct {
		b    state.BootContext
		want string
	}{
		{state.BootContext{BootTs: today, Cause: state.CauseFirmware, FromSoftware: "2026.10.09.mr88722", Software: "2026.10.21.mr89603.2"},
			"≈02:39 · firmware update 2026.10.09 → 2026.10.21"},
		{state.BootContext{BootTs: today, Cause: state.CauseFirmware, FromSoftware: "2026.10.21.mr89603.1", Software: "2026.10.21.mr89603.2"},
			"≈02:39 · firmware update 2026.10.21 (rebuild)"},
		{state.BootContext{BootTs: today, Cause: state.CauseLikelyFirmware}, "≈02:39 · likely firmware update (one was pending)"},
		{state.BootContext{BootTs: today, Cause: state.CauseRequested}, "≈02:39 · restart requested via DishWatch"},
		{state.BootContext{BootTs: today}, "≈02:39"},
		{state.BootContext{BootTs: earlier}, "≈Nov 6 14:02"},
	} {
		if got := bootText(&c.b, now); got != c.want {
			t.Errorf("bootText(%+v) = %q, want %q", c.b, got, c.want)
		}
	}
}

func TestFirmwareCell(t *testing.T) {
	var s dish.Status
	s.DeviceInfo.SoftwareVersion = "2026.10.21.mr89603.2"
	for state, want := range map[string]string{
		"":                "2026.10.21",
		"IDLE":            "2026.10.21",
		"REBOOT_REQUIRED": "2026.10.21 · update reboot required",
		"SOMETHING_NEW":   "2026.10.21 · update something new",
	} {
		s.SoftwareUpdateState = state
		if got := firmwareCell(&s); got != want {
			t.Errorf("firmwareCell(%q) = %q, want %q", state, got, want)
		}
	}
}
