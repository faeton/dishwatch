package dish

import "testing"

// Trimmed from real wifi_get_clients responses on a Mini, with invented names and
// addresses: the router's own entry, a wired client with counters, and a Wi-Fi
// client that has reported none yet (live, a watch stayed in this state).
const clientsResponse = `{
  "apiVersion": "134",
  "wifiGetClients": {
    "clients": [
      {"name": "Controller", "macAddress": "74:24:9f:00:00:00", "iface": "ETH", "role": "CONTROLLER"},
      {"macAddress": "fa:96:34:XX:XX:XX", "ipAddress": "192.168.1.211", "iface": "ETH",
       "role": "CLIENT", "uploadMb": 30217, "downloadMb": 47513},
      {"name": "iPhone", "ipAddress": "192.168.1.27", "iface": "RF_5GHZ", "role": "CLIENT",
       "signalStrength": -62, "rxStatsValid": true, "txStatsValid": true,
       "rxStats": {"bytes": "500300000", "throughputMbpsLast15sAvg": 229.9},
       "txStats": {"bytes": "34500000", "throughputMbpsLast15sAvg": -7.2e-10},
       "downloadMb": 370, "uploadMb": 64},
      {"name": "phone", "givenName": "Ann's phone", "ipAddress": "192.168.1.50",
       "iface": "RF_5GHZ", "role": "CLIENT", "signalStrength": -61}
    ],
    "hasClientIndex": true,
    "clientIndex": 1
  }
}`

func TestDecodeWifiClients(t *testing.T) {
	got, err := decodeWifiClients([]byte(clientsResponse))
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 3 {
		t.Fatalf("got %d clients, want 3 (the router is not a client): %+v", len(got), got)
	}

	wired := got[0]
	if wired.DownloadMb == nil || *wired.DownloadMb != 47513 {
		t.Errorf("DownloadMb = %v, want 47513", wired.DownloadMb)
	}
	if wired.UploadMb == nil || *wired.UploadMb != 30217 {
		t.Errorf("UploadMb = %v, want 30217", wired.UploadMb)
	}
	if wired.DisplayName() != "" {
		t.Errorf("DisplayName = %q, want empty for an unnamed client", wired.DisplayName())
	}

	if d := wired.Down(); !d.Known || d.Exact || d.Bytes != 47513e6 {
		t.Errorf("wired Down = %+v, want a rough figure from the MB total", d)
	}

	phone := got[1]
	if d := phone.Down(); !d.Exact || d.Bytes != 500300000 {
		t.Errorf("phone Down = %+v, want the byte counter over downloadMb", d)
	}
	if u := phone.Up(); !u.Exact || u.Bytes != 34500000 {
		t.Errorf("phone Up = %+v, want the byte counter over uploadMb", u)
	}
	if r, ok := Rate(phone.RxStatsValid, phone.RxStats); !ok || r != 229.9 {
		t.Errorf("down rate = %v, %v", r, ok)
	}
	if r, ok := Rate(phone.TxStatsValid, phone.TxStats); !ok || r != 0 {
		t.Errorf("up rate = %v, %v, want a negative reading floored at 0", r, ok)
	}
	if _, ok := Rate(wired.RxStatsValid, wired.RxStats); ok {
		t.Error("a wired client has no rate to report")
	}

	wifi := got[2]
	if wifi.Down().Known || wifi.Up().Known {
		t.Errorf("no counters must mean unknown, not zero: %+v", wifi)
	}
	if wifi.DownloadMb != nil || wifi.UploadMb != nil {
		t.Errorf("absent counters must stay nil, not become a measured zero: %+v", wifi)
	}
	if wifi.DisplayName() != "Ann's phone" {
		t.Errorf("DisplayName = %q, want the owner's name over the device's", wifi.DisplayName())
	}
}

func TestDecodeWifiClientsEmpty(t *testing.T) {
	got, err := decodeWifiClients([]byte(`{"apiVersion":"134","wifiGetClients":{}}`))
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 0 {
		t.Errorf("got %+v, want none", got)
	}
}
