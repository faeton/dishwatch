package main

import (
	"context"
	"fmt"
	"os"
	"sort"
	"strconv"
	"sync"
	"time"

	"github.com/faeton/dishwatch/internal/dish"
	"github.com/faeton/dishwatch/internal/state"
)

// The Devices section's engine: the helper's second data source, kept apart from
// the dish poll on purpose. It has a different address, cadence and failure mode,
// so a router that is missing or stalled must never slow the 1 Hz dish poll or make
// a working dish read as offline. Hence a goroutine that owns its own connection,
// and a helper op that only hands over the latest result. See docs/macos-ui.md.

const (
	// Traffic after the last reading before a disconnect is lost with the counter,
	// so a shorter tick loses less. At 230 Mbps, 15 s is about 430 MB at worst.
	deviceTick       = 15 * time.Second
	deviceMaxBackoff = 5 * time.Minute
	// A read after a lost write catches up from the router's counter, so the file
	// need not be written every tick.
	deviceSaveEvery = time.Minute
	// A single failed read should not make the section flicker away.
	deviceFailLimit = 2

	// Wired clients report no rate and their MB totals move in jumps, so their rate
	// is only an average over minutes. Nothing shown until a span this long exists.
	wiredRateWindow  = 5 * 60
	wiredRateMinSpan = 2 * 60
)

// DeviceReport is the helper's `clients` answer. Since is when counting began.
type DeviceReport struct {
	Since   int64       `json:"since"`
	Devices []DeviceRow `json:"devices"`
}

// DeviceRow is one device. A nil rate means no reading, which is not the same as
// idle. RateApprox and Approx mark figures from the router's rough MB totals.
type DeviceRow struct {
	ID         string   `json:"id"`
	Name       string   `json:"name"`
	IP         string   `json:"ip"`
	MAC        string   `json:"mac"`
	Iface      string   `json:"iface"`
	Online     bool     `json:"online"`
	DownMbps   *float64 `json:"downMbps,omitempty"`
	UpMbps     *float64 `json:"upMbps,omitempty"`
	RateApprox bool     `json:"rateApprox"`
	DownBytes  float64  `json:"downBytes"`
	UpBytes    float64  `json:"upBytes"`
	Approx     bool     `json:"approx"`
}

type mbSample struct {
	at       int64
	down, up float64
}

// deviceTracker turns client lists into reports. No I/O, so it can be tested.
type deviceTracker struct {
	ledger *state.DeviceLedger
	wired  map[string][]mbSample
}

func newDeviceTracker(l *state.DeviceLedger) *deviceTracker {
	return &deviceTracker{ledger: l, wired: map[string][]mbSample{}}
}

// deviceKey is the router's client ID, which held across a reconnect. MACs are
// masked in the response and an iPhone's private address can change anyway, so the
// masked MAC is only a fallback for a client reporting no ID.
func deviceKey(c dish.WifiClient) string {
	if c.ClientID != 0 {
		return strconv.FormatUint(uint64(c.ClientID), 10)
	}
	if c.MacAddress != "" {
		return "mac:" + c.MacAddress
	}
	return ""
}

func counterReading(u dish.Usage) state.CounterReading {
	return state.CounterReading{Bytes: u.Bytes, Exact: u.Exact, Known: u.Known}
}

func (t *deviceTracker) observe(clients []dish.WifiClient, now int64) DeviceReport {
	readings := make([]state.DeviceReading, 0, len(clients))
	type live struct {
		down, up *float64
		approx   bool
	}
	rates := make(map[string]live, len(clients))
	for _, c := range clients {
		key := deviceKey(c)
		if key == "" {
			continue
		}
		readings = append(readings, state.DeviceReading{
			Key: key, Name: c.DisplayName(), IP: c.IPAddress, MAC: c.MacAddress, Iface: c.Iface,
			Down: counterReading(c.Down()), Up: counterReading(c.Up()),
		})

		var r live
		if v, ok := dish.Rate(c.RxStatsValid, c.RxStats); ok {
			r.down = &v
		}
		if v, ok := dish.Rate(c.TxStatsValid, c.TxStats); ok {
			r.up = &v
		}
		if r.down == nil && r.up == nil {
			r.down, r.up = t.wiredRate(key, c, now)
			r.approx = r.down != nil || r.up != nil
		}
		rates[key] = r
	}
	t.ledger.Observe(readings, now)

	rows := make([]DeviceRow, 0, len(t.ledger.Devices))
	for key, e := range t.ledger.Devices {
		r, online := rates[key]
		rows = append(rows, DeviceRow{
			ID: key, Name: e.Name, IP: e.IP, MAC: e.MAC, Iface: e.Iface, Online: online,
			DownMbps: r.down, UpMbps: r.up, RateApprox: r.approx,
			DownBytes: e.Down.Total, UpBytes: e.Up.Total,
			Approx: e.Down.Approx || e.Up.Approx,
		})
	}
	sortDeviceRows(rows)
	return DeviceReport{Since: t.ledger.Since, Devices: rows}
}

// wiredRate averages a client's MB totals over the window. It starts again if a
// counter drops, and stays nil until it has enough span to mean anything.
func (t *deviceTracker) wiredRate(key string, c dish.WifiClient, now int64) (down, up *float64) {
	if c.DownloadMb == nil && c.UploadMb == nil {
		delete(t.wired, key)
		return nil, nil
	}
	var cur mbSample
	cur.at = now
	if c.DownloadMb != nil {
		cur.down = float64(*c.DownloadMb)
	}
	if c.UploadMb != nil {
		cur.up = float64(*c.UploadMb)
	}
	hist := t.wired[key]
	if n := len(hist); n > 0 && (cur.down < hist[n-1].down || cur.up < hist[n-1].up) {
		hist = nil
	}
	hist = append(hist, cur)
	for len(hist) > 1 && now-hist[0].at > wiredRateWindow {
		hist = hist[1:]
	}
	t.wired[key] = hist

	span := now - hist[0].at
	if span < wiredRateMinSpan {
		return nil, nil
	}
	mbps := func(delta float64) *float64 {
		v := delta * 8 / float64(span)
		return &v
	}
	if c.DownloadMb != nil {
		down = mbps(cur.down - hist[0].down)
	}
	if c.UploadMb != nil {
		up = mbps(cur.up - hist[0].up)
	}
	return down, up
}

// sortDeviceRows puts who is using the link now first, then who has used it most,
// with devices that have left at the end. The ID breaks ties so rows do not swap
// places between reads.
func sortDeviceRows(rows []DeviceRow) {
	rate := func(r DeviceRow) float64 {
		v := 0.0
		if r.DownMbps != nil {
			v += *r.DownMbps
		}
		if r.UpMbps != nil {
			v += *r.UpMbps
		}
		return v
	}
	sort.Slice(rows, func(i, j int) bool {
		a, b := rows[i], rows[j]
		if a.Online != b.Online {
			return a.Online
		}
		if ra, rb := rate(a), rate(b); ra != rb {
			return ra > rb
		}
		if ta, tb := a.DownBytes+a.UpBytes, b.DownBytes+b.UpBytes; ta != tb {
			return ta > tb
		}
		return a.ID < b.ID
	})
}

// deviceWatcher reads the router in the background once something asks for it.
type deviceWatcher struct {
	addr string
	once sync.Once

	mu     sync.Mutex
	latest *DeviceReport
}

func newDeviceWatcher(addr string) *deviceWatcher { return &deviceWatcher{addr: addr} }

// report starts the watcher if needed and returns the newest report. nil means
// nothing to show: no reading yet, or no router answering.
func (w *deviceWatcher) report(ctx context.Context) *DeviceReport {
	w.once.Do(func() { go w.run(ctx) })
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.latest
}

func (w *deviceWatcher) set(r *DeviceReport) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.latest = r
}

// run reads until the process exits. A panic here would otherwise take down the
// helper and the dish poll with it, which is what keeping this apart prevents.
func (w *deviceWatcher) run(ctx context.Context) {
	defer func() {
		if r := recover(); r != nil {
			fmt.Fprintf(os.Stderr, "helper: device watcher stopped: %v\n", r)
			w.set(nil)
		}
	}()

	tracker := newDeviceTracker(state.LoadDeviceLedger(time.Now().Unix()))
	var c *dish.Client
	defer func() {
		if c != nil {
			c.Close()
		}
	}()

	var lastSave time.Time
	failures := 0
	for {
		clients, err := func() ([]dish.WifiClient, error) {
			if c == nil {
				nc, err := dish.New(ctx, w.addr)
				if err != nil {
					return nil, err
				}
				c = nc
			}
			return c.GetWifiClients(ctx)
		}()

		delay := deviceTick
		if err != nil {
			if c != nil {
				c.Close()
				c = nil
			}
			failures++
			if failures == deviceFailLimit {
				fmt.Fprintf(os.Stderr, "helper: no device list from %s: %v\n", w.addr, err)
			}
			if failures >= deviceFailLimit {
				w.set(nil)
			}
			delay = deviceBackoff(failures)
		} else {
			failures = 0
			rep := tracker.observe(clients, time.Now().Unix())
			w.set(&rep)
			if time.Since(lastSave) >= deviceSaveEvery {
				if serr := state.SaveDeviceLedger(tracker.ledger); serr != nil {
					fmt.Fprintf(os.Stderr, "helper: device totals not saved: %v\n", serr)
				}
				lastSave = time.Now()
			}
		}

		select {
		case <-ctx.Done():
			return
		case <-time.After(delay):
		}
	}
}

// deviceBackoff doubles from the normal tick up to the ceiling, so a network with
// no Starlink router is asked about once every five minutes.
func deviceBackoff(failures int) time.Duration {
	d := deviceTick
	for i := 0; i < failures && d < deviceMaxBackoff; i++ {
		d *= 2
	}
	if d > deviceMaxBackoff {
		return deviceMaxBackoff
	}
	return d
}
