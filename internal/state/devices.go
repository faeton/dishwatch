package state

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"sort"
)

// The router's per-client counters cannot be shown as totals directly: a Wi-Fi
// client's byte counters restart from zero every time it reconnects, and the
// client vanishes from the list while it is away. This ledger adds them up per
// device so a phone leaving and rejoining does not lose what it used.
//
// The result runs low, never high. Traffic between the last reading and a
// disconnect is gone with the old counter, and a device's first reading is only a
// starting point. Gaps while the app is closed are counted if the counter kept
// running, because that traffic is real.

const (
	deviceForgetAfter = 30 * 24 * 3600 // seconds unseen before a device is dropped
	deviceMaxEntries  = 64             // a café's worth; the file must stay small
)

// CounterReading is one direction of one device at one moment. Exact is false for
// the router's rough MB totals, which is all it gives for wired clients.
type CounterReading struct {
	Bytes float64
	Exact bool
	Known bool
}

// DeviceReading is what the router said about a device just now.
type DeviceReading struct {
	Key   string
	Name  string
	IP    string
	MAC   string
	Iface string
	Down  CounterReading
	Up    CounterReading
}

// DeviceCounter accumulates one direction of one device.
type DeviceCounter struct {
	Total float64 `json:"total"`
	// Approx is true once anything from the rough MB totals went into Total.
	Approx    bool    `json:"approx,omitempty"`
	Last      float64 `json:"last"`
	LastExact bool    `json:"lastExact,omitempty"`
	HasLast   bool    `json:"hasLast,omitempty"`
}

// observe folds one reading in. A counter below its last value has restarted, so
// everything it now holds is new. A change of source only sets a new starting
// point, because bytes and rough MB totals disagree enough that their difference
// would be invented traffic.
func (c *DeviceCounter) observe(r CounterReading) {
	if !r.Known {
		return
	}
	if c.HasLast && c.LastExact == r.Exact {
		delta := r.Bytes - c.Last
		if delta < 0 {
			delta = r.Bytes
		}
		if delta > 0 {
			c.Total += delta
			c.Approx = c.Approx || !r.Exact
		}
	}
	c.Last, c.LastExact, c.HasLast = r.Bytes, r.Exact, true
}

// DeviceEntry is one device's running totals.
type DeviceEntry struct {
	Name      string        `json:"name,omitempty"`
	IP        string        `json:"ip,omitempty"`
	MAC       string        `json:"mac,omitempty"`
	Iface     string        `json:"iface,omitempty"`
	FirstSeen int64         `json:"firstSeen"`
	LastSeen  int64         `json:"lastSeen"`
	Down      DeviceCounter `json:"down"`
	Up        DeviceCounter `json:"up"`
}

// DeviceLedger is every device seen, keyed by the router's client ID. Since is when
// counting began, which is what any total shown from it has to be labelled with.
type DeviceLedger struct {
	Since   int64                   `json:"since"`
	Devices map[string]*DeviceEntry `json:"devices"`
}

// NewDeviceLedger returns an empty ledger that started counting at now.
func NewDeviceLedger(now int64) *DeviceLedger {
	return &DeviceLedger{Since: now, Devices: map[string]*DeviceEntry{}}
}

// Observe folds a reading of the whole client list into the ledger. Devices not in
// the list keep their totals, and their last counter values, for when they return.
func (l *DeviceLedger) Observe(readings []DeviceReading, now int64) {
	for _, r := range readings {
		if r.Key == "" {
			continue
		}
		e := l.Devices[r.Key]
		if e == nil {
			e = &DeviceEntry{FirstSeen: now}
			l.Devices[r.Key] = e
		}
		// Keep a name once known: a device can answer with none on a later read.
		if r.Name != "" {
			e.Name = r.Name
		}
		if r.IP != "" {
			e.IP = r.IP
		}
		if r.MAC != "" {
			e.MAC = r.MAC
		}
		e.Iface = r.Iface
		e.LastSeen = now
		e.Down.observe(r.Down)
		e.Up.observe(r.Up)
	}
	l.prune(now)
}

func (l *DeviceLedger) prune(now int64) {
	keys := make([]string, 0, len(l.Devices))
	for k, e := range l.Devices {
		if now-e.LastSeen > deviceForgetAfter {
			delete(l.Devices, k)
			continue
		}
		keys = append(keys, k)
	}
	if len(keys) <= deviceMaxEntries {
		return
	}
	sort.Slice(keys, func(i, j int) bool {
		a, b := l.Devices[keys[i]], l.Devices[keys[j]]
		if a.LastSeen != b.LastSeen {
			return a.LastSeen > b.LastSeen
		}
		return keys[i] < keys[j]
	})
	for _, k := range keys[deviceMaxEntries:] {
		delete(l.Devices, k)
	}
}

func devicesPath() (string, error) {
	d, err := CacheDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(d, "devices.json"), nil
}

// LoadDeviceLedger reads the saved ledger. A missing or unreadable file starts a
// new one from now: losing totals is better than refusing to count, and the "since"
// date it resets makes the loss visible.
func LoadDeviceLedger(now int64) *DeviceLedger {
	fresh := NewDeviceLedger(now)
	p, err := devicesPath()
	if err != nil {
		return fresh
	}
	b, err := os.ReadFile(p)
	if err != nil {
		return fresh
	}
	var l DeviceLedger
	if json.Unmarshal(b, &l) != nil || l.Since == 0 {
		return fresh
	}
	if l.Devices == nil {
		l.Devices = map[string]*DeviceEntry{}
	}
	for k, e := range l.Devices {
		if e == nil {
			delete(l.Devices, k)
		}
	}
	return &l
}

// SaveDeviceLedger writes the ledger atomically. Owner-only, because it lists the
// names and addresses of devices on someone's network.
func SaveDeviceLedger(l *DeviceLedger) error {
	if l == nil {
		return errors.New("nil device ledger")
	}
	p, err := devicesPath()
	if err != nil {
		return err
	}
	b, err := json.Marshal(l)
	if err != nil {
		return err
	}
	return WriteFileAtomic(p, b, 0o600)
}
