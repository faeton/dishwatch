package state

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// BootContext records when the dish's current boot began and, where the
// evidence supports it, why. The dish's API has no boot reason — only a
// bootcount, an uptime, the software version and an `installPending` alert —
// so the cause is inferred from what the previous poll saw, and abstains
// whenever that is not enough.
//
// Its own file (boot.json), for the reason stats.json is: the bash `sl`
// rewrites state.json wholesale and drops fields it does not know. It is not
// folded into stats.json either, because that accumulator resets whenever
// sampling restarts and is skipped when history is missing, while this has to
// advance on every successful status read.
type BootContext struct {
	Version     int    `json:"version"`
	DeviceID    string `json:"deviceId"`
	Boots       int    `json:"boots"`
	BootTs      int64  `json:"bootTs"` // poll time − uptime at the first poll of this boot
	LastUptimeS int64  `json:"lastUptimeS"`
	LastTs      int64  `json:"lastTs"`
	Software    string `json:"software"` // last version seen
	Alerts      string `json:"alerts"`   // last active alerts, as joinActiveAlerts writes them
	Cause       string `json:"cause"`
	// FromSoftware is the version before the update, set only with
	// CauseFirmware.
	FromSoftware string `json:"fromSoftware,omitempty"`
	// Attributable is true when this boot was entered from the one before it
	// with nothing unseen between — the condition every cause needs. Kept so
	// a version that reaches the API a poll after the bootcount can still
	// upgrade the cause to firmware.
	Attributable bool `json:"attributable,omitempty"`
}

const BootVersion = 1

// Boot causes. Unknown is the empty string so a missing field reads as it.
const (
	CauseUnknown = ""
	// CauseFirmware: the version changed across exactly one boot.
	CauseFirmware = "firmware"
	// CauseLikelyFirmware: an install was pending when the dish went down, but
	// the version did not visibly move. A power cut while an update is queued
	// looks identical, hence "likely".
	CauseLikelyFirmware = "likelyFirmware"
	// CauseRequested: sl or the app sent a reboot shortly before this boot.
	CauseRequested = "requested"
)

// rebootRequestWindowS bounds how long after a reboot request the dish's
// estimated boot instant may fall and still be attributed to it. A Mini comes
// back in well under a minute; the slack covers slower hardware and the
// rounding in poll time − uptime.
const rebootRequestWindowS = 300

// bootTsSlackS absorbs the rounding in poll time − uptime: whole seconds on
// both sides, sampled a moment apart. A request genuinely precedes the boot it
// caused, so anything later than this is a request the boot did not answer.
const bootTsSlackS = 5

// bootTsMatchS is how far a live poll's implied boot instant may drift from the
// stored one and still be the same boot. Generous, because a clock correction
// on this Mac moves "now" without moving uptime; a real same-counter restart
// moves it by the whole previous uptime.
const bootTsMatchS = 120

// Describes reports whether b is about the boot a live status shows — the same
// dish, bootcount and, give or take bootTsMatchS, boot instant. Readers check
// this rather than trusting the file, because a failed save after a reboot
// leaves the previous boot's context behind, and a restart that keeps the
// bootcount would otherwise slip past a count comparison.
func (b *BootContext) Describes(deviceID string, boots int, uptimeS, now int64) bool {
	if b == nil || b.BootTs <= 0 || b.DeviceID != deviceID || b.Boots != boots {
		return false
	}
	d := (now - uptimeS) - b.BootTs
	return d <= bootTsMatchS && d >= -bootTsMatchS
}

// RequestAnswered reports whether a reboot request at reqTs has been
// accounted for: a boot that began after it has been observed (whether or not
// it was attributed to the request), or it is too old to explain any boot.
// Until then it is kept, including across a first-run baseline.
func RequestAnswered(reqTs int64, b BootContext, now int64) bool {
	if reqTs <= 0 {
		return false
	}
	return b.BootTs+bootTsSlackS >= reqTs || now-reqTs > 2*rebootRequestWindowS
}

// BootObservation is one poll's worth of what AdvanceBoot needs.
type BootObservation struct {
	DeviceID string
	Boots    int
	UptimeS  int64
	Software string
	Alerts   string
	Now      int64
	// RequestedTs is when sl or the app last sent a reboot, 0 if never.
	RequestedTs int64
}

// BootEvent is an events.log line AdvanceBoot wants written. Returned rather
// than logged so the caller can write it only after boot.json is saved — a
// failed save would otherwise log the same transition again next poll.
type BootEvent struct{ Tag, Msg string }

// AdvanceBoot folds one observation into the previous context. It is pure, so
// the attribution rules can be tested without a dish or a clock.
func AdvanceBoot(prev *BootContext, o BootObservation) (next BootContext, events []BootEvent) {
	next = BootContext{
		Version:     BootVersion,
		DeviceID:    o.DeviceID,
		Boots:       o.Boots,
		LastUptimeS: o.UptimeS,
		LastTs:      o.Now,
		Software:    o.Software,
		Alerts:      o.Alerts,
		BootTs:      o.Now - o.UptimeS,
	}

	// No baseline to compare against: a first run, a format change, or a
	// different dish. Record the boot time and claim nothing about its cause.
	if prev == nil || prev.Version != BootVersion || prev.DeviceID != o.DeviceID {
		return next, nil
	}

	// A poll that comes back without a version must not erase the one to
	// compare against — that is the only record of what the dish ran before.
	if o.Software == "" {
		next.Software = prev.Software
	}

	swChanged := prev.Software != "" && o.Software != "" && prev.Software != o.Software
	newBoot := o.Boots != prev.Boots || IsRestart(o.UptimeS, prev.LastUptimeS)

	if !newBoot {
		next.BootTs = prev.BootTs
		next.Cause = prev.Cause
		next.FromSoftware = prev.FromSoftware
		next.Attributable = prev.Attributable
		if swChanged && prev.Attributable {
			// The version caught up a poll after the bootcount did. It is still
			// this boot's update, and outranks whatever the first poll decided.
			next.Cause = CauseFirmware
			next.FromSoftware = prev.Software
			events = append(events, BootEvent{"FIRMWARE", fmt.Sprintf("%s → %s · dish booted ≈%s", prev.Software, o.Software, clock(next.BootTs))})
		} else if swChanged {
			// Not expected — the dish applies updates by rebooting — but a
			// version change is worth a line however it arrives.
			events = append(events, BootEvent{"FIRMWARE", fmt.Sprintf("%s → %s (no restart seen)", prev.Software, o.Software)})
		}
		return next, events
	}

	// With more than one boot unseen, the evidence explains *a* boot inside the
	// gap, not necessarily this one. Abstain, and say so in the log too.
	single := o.Boots == prev.Boots || o.Boots == prev.Boots+1
	if !single {
		if swChanged {
			events = append(events, BootEvent{"FIRMWARE", fmt.Sprintf("%s → %s · during %d unseen boots", prev.Software, o.Software, o.Boots-prev.Boots)})
		}
		return next, events
	}
	next.Attributable = true
	if swChanged {
		events = append(events, BootEvent{"FIRMWARE", fmt.Sprintf("%s → %s · dish booted ≈%s", prev.Software, o.Software, clock(next.BootTs))})
	}

	requested := o.RequestedTs > 0 &&
		o.RequestedTs <= next.BootTs+bootTsSlackS &&
		next.BootTs-o.RequestedTs <= rebootRequestWindowS

	switch {
	case swChanged:
		next.Cause = CauseFirmware
		next.FromSoftware = prev.Software
	case requested:
		next.Cause = CauseRequested
	case hasAlert(prev.Alerts, "installPending"):
		next.Cause = CauseLikelyFirmware
	}
	return next, events
}

func clock(ts int64) string { return time.Unix(ts, 0).Format("15:04") }

// hasAlert reports whether key is one of the comma-separated tokens in list.
// Whole-token, because the list holds every active alert at once.
func hasAlert(list, key string) bool {
	for _, a := range strings.Split(list, ",") {
		if strings.TrimSpace(a) == key {
			return true
		}
	}
	return false
}

func bootPath() (string, error) {
	d, err := CacheDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(d, "boot.json"), nil
}

// LoadBoot reads boot.json. Returns (nil, nil) when there is none, or when it
// was written under a different format.
func LoadBoot() (*BootContext, error) {
	p, err := bootPath()
	if err != nil {
		return nil, err
	}
	var b BootContext
	if ok, err := readJSON(p, &b); !ok || err != nil {
		return nil, err
	}
	if b.Version != BootVersion {
		return nil, nil
	}
	return &b, nil
}

// SaveBoot writes boot.json atomically.
func SaveBoot(b *BootContext) error {
	p, err := bootPath()
	if err != nil {
		return err
	}
	data, err := json.Marshal(b)
	if err != nil {
		return err
	}
	return writeFileAtomic(p, data, 0o644)
}

// ----- reboot requests -----

type rebootRequest struct {
	Ts int64 `json:"ts"`
}

func rebootRequestPath() (string, error) {
	d, err := CacheDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(d, "reboot-request.json"), nil
}

// MarkRebootRequested records that a reboot is about to be sent. Written
// before the request rather than after it succeeds: a dish that accepts a
// reboot routinely drops the connection before answering, so the reply looks
// like a failure. A request that truly failed is harmless — no boot follows,
// and the marker ages out of the attribution window.
func MarkRebootRequested(now int64) error {
	p, err := rebootRequestPath()
	if err != nil {
		return err
	}
	data, _ := json.Marshal(rebootRequest{Ts: now})
	return writeFileAtomic(p, data, 0o644)
}

// LoadRebootRequest returns the time of the last reboot request, 0 if none.
func LoadRebootRequest() int64 {
	p, err := rebootRequestPath()
	if err != nil {
		return 0
	}
	var r rebootRequest
	if ok, _ := readJSON(p, &r); !ok {
		return 0
	}
	return r.Ts
}

// ClearRebootRequest removes the marker if it still holds the request read as
// ts, so one request explains one boot. The re-read is what keeps a newer
// request — `sl reboot` landing between a poll's read and this call, which the
// state lock does not cover — from being deleted unseen.
func ClearRebootRequest(ts int64) {
	if LoadRebootRequest() != ts {
		return
	}
	if p, err := rebootRequestPath(); err == nil {
		_ = os.Remove(p)
	}
}

// readJSON decodes path into v. ok is false when the file is missing or empty.
func readJSON(path string, v any) (ok bool, err error) {
	b, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return false, nil
		}
		return false, err
	}
	if len(b) == 0 {
		return false, nil
	}
	if err := json.Unmarshal(b, v); err != nil {
		return false, fmt.Errorf("parse %s: %w", filepath.Base(path), err)
	}
	return true, nil
}
