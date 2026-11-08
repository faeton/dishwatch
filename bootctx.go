package main

import (
	"fmt"
	"strings"
	"time"

	"github.com/faeton/dishwatch/internal/dish"
	"github.com/faeton/dishwatch/internal/state"
)

// bootText is the Observed block's Boot line: when this boot began and, if the
// evidence supports one, why. The app renders the same string from the same
// fields (DishData.bootText); docs/macos-ui.md holds both to it.
//
// The time is an estimate (poll time − uptime), hence the ≈. A boot before
// today carries its date, or "02:39" would read as this morning.
func bootText(b *state.BootContext, now time.Time) string {
	t := time.Unix(b.BootTs, 0).In(now.Location())
	when := "≈" + t.Format("15:04")
	if y, m, d := t.Date(); y != now.Year() || m != now.Month() || d != now.Day() {
		when = "≈" + t.Format("Jan 2 15:04")
	}
	if c := bootCauseText(b.Cause, b.FromSoftware, b.Software); c != "" {
		return when + " · " + c
	}
	return when
}

// bootCauseText words a cause. "" for unknown, so the line is the time alone —
// a power cut, an unplug and a crash all look the same from here, and naming
// one would be a guess.
func bootCauseText(cause, from, to string) string {
	switch cause {
	case state.CauseFirmware:
		f, t := trimFirmware(from), trimFirmware(to)
		if f == t { // same-day rebuild: the short form would read "X → X"
			return fmt.Sprintf("firmware update %s (rebuild)", t)
		}
		return fmt.Sprintf("firmware update %s → %s", f, t)
	case state.CauseLikelyFirmware:
		return "likely firmware update (one was pending)"
	case state.CauseRequested:
		return "restart requested via DishWatch"
	}
	return ""
}

// firmwareCell is the Link panel's Firmware value: the version, plus the
// update state only while it says something. "update IDLE" was the whole cell
// before, which answered nothing; an unrecognized state is still shown.
func firmwareCell(s *dish.Status) string {
	v := dashIf(trimFirmware(s.DeviceInfo.SoftwareVersion))
	if st := s.SoftwareUpdateState; st != "" && st != "IDLE" {
		v += " · update " + strings.ToLower(strings.ReplaceAll(st, "_", " "))
	}
	return v
}
