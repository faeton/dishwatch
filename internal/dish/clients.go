package dish

import (
	"context"
	"encoding/json"
	"fmt"
)

// DefaultRouterAddr is the Starlink router's gRPC endpoint. On a Mini the router
// is built into the dish, but it is a separate server with its own API: the same
// `wifi_get_clients` request answers Unimplemented at 192.168.100.1:9200 and
// answers with no authentication here. Measured on a Mini running
// 2026.10.20.mr88891.
const DefaultRouterAddr = "192.168.1.1:9000"

// Router's own entry in the client list. It is not a device using the network.
const wifiRoleController = "CONTROLLER"

// WifiLinkStats is one direction of a Wi-Fi client's link, as the router sees it.
type WifiLinkStats struct {
	Bytes          uint64  `json:"bytes,string"`
	ThroughputMbps float64 `json:"throughputMbpsLast15sAvg"`
}

// WifiClient is a trimmed view of SpaceX.API.Device.WifiClient.
//
// A client carries up to two sets of counters, and they disagree. Over one phone
// speed test, against the dish's own throughput history (about 470 MB down):
//
//	rxStats.bytes  ~495 MB down, ~32 MB up (txStats)
//	downloadMb     ~360 MB down, ~55 MB up (uploadMb)
//
// So the byte counters win when a client has them. Wired clients have only the
// MB totals, which also update in steps rather than continuously; see Usage.
//
// The two also last differently. When a phone left Wi-Fi and rejoined, its byte
// counters restarted from zero while its MB totals, clientId, IP and masked MAC
// all carried over. It is absent from the list while disconnected. What resets
// the MB totals is not known.
//
// DownloadMb and UploadMb are pointers because "absent" and "zero" are both
// omitted on the wire (EmitUnpopulated:false, see Client.Call). A client that has
// moved nothing and firmware without the field look the same, so neither may be
// shown as a measured zero.
type WifiClient struct {
	Name           string        `json:"name"`
	GivenName      string        `json:"givenName"`
	MacAddress     string        `json:"macAddress"`
	IPAddress      string        `json:"ipAddress"`
	Iface          string        `json:"iface"`
	Role           string        `json:"role"`
	ClientID       uint32        `json:"clientId"`
	SignalStrength float64       `json:"signalStrength"`
	RxStats        WifiLinkStats `json:"rxStats"`
	TxStats        WifiLinkStats `json:"txStats"`
	RxStatsValid   bool          `json:"rxStatsValid"`
	TxStatsValid   bool          `json:"txStatsValid"`
	DownloadMb     *uint32       `json:"downloadMb"`
	UploadMb       *uint32       `json:"uploadMb"`
}

// Usage is one direction of a client's traffic. Exact is false for a figure from
// the rough MB totals. Known is false when the router reported nothing to use.
type Usage struct {
	Bytes float64
	Exact bool
	Known bool
}

// Down is what the device has downloaded. rx is the device's download, not the
// router's receive: rxStats rose through the download phase of a phone speed test
// and txStats through the upload phase.
func (w WifiClient) Down() Usage { return usage(w.RxStatsValid, w.RxStats, w.DownloadMb) }

// Up is what the device has uploaded. See Down for the direction.
func (w WifiClient) Up() Usage { return usage(w.TxStatsValid, w.TxStats, w.UploadMb) }

func usage(valid bool, st WifiLinkStats, mb *uint32) Usage {
	switch {
	case valid:
		return Usage{Bytes: float64(st.Bytes), Exact: true, Known: true}
	case mb != nil:
		return Usage{Bytes: float64(*mb) * 1e6, Known: true}
	default:
		return Usage{}
	}
}

// Rate returns the 15-second average in Mbps for a direction, and whether the
// router reports one. Wired clients do not. An idle client can report tiny
// negative values (-7e-10 was seen), so those floor at zero.
func Rate(valid bool, st WifiLinkStats) (float64, bool) {
	if !valid {
		return 0, false
	}
	if st.ThroughputMbps < 0 {
		return 0, true
	}
	return st.ThroughputMbps, true
}

// DisplayName prefers the name the owner gave the device over the one it
// announced for itself. Empty is a real case: a wired client often has neither.
func (w WifiClient) DisplayName() string {
	if w.GivenName != "" {
		return w.GivenName
	}
	return w.Name
}

// GetWifiClients returns the devices connected to the router, leaving out the
// router itself. Call it on a Client dialed at the router's address, not the
// dish's: the dish does not implement this request.
func (c *Client) GetWifiClients(ctx context.Context) ([]WifiClient, error) {
	raw, err := c.Call(ctx, []byte(`{"wifi_get_clients":{}}`))
	if err != nil {
		return nil, err
	}
	return decodeWifiClients(raw)
}

func decodeWifiClients(raw []byte) ([]WifiClient, error) {
	var wrap struct {
		WifiGetClients struct {
			Clients []WifiClient `json:"clients"`
		} `json:"wifiGetClients"`
	}
	if err := json.Unmarshal(raw, &wrap); err != nil {
		return nil, fmt.Errorf("decode clients: %w", err)
	}
	out := make([]WifiClient, 0, len(wrap.WifiGetClients.Clients))
	for _, cl := range wrap.WifiGetClients.Clients {
		if cl.Role != wifiRoleController {
			out = append(out, cl)
		}
	}
	return out, nil
}
