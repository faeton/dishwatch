package main

import (
	"testing"

	"github.com/faeton/dishwatch/internal/dish"
)

func TestSignalScore(t *testing.T) {
	for _, tc := range []struct {
		name       string
		ping       float64
		drop       float64
		obstructed float64
		belowNoise bool
		persistLow bool
		notReady   bool
		disabled   bool
		want       int
	}{
		{name: "clean link", ping: 20, want: 100},
		// Ping has its own readout and must not move the score: these used to read 39 and 0.
		{name: "clean link far from the PoP", ping: 90.7, obstructed: 0.0123, want: 99},
		{name: "ping beyond the old 150 ms floor", ping: 400, want: 100},
		{name: "1% drops is a dent", ping: 20, drop: 0.01, want: 94},
		{name: "5% drops is amber", ping: 20, drop: 0.05, want: 70},
		{name: "10% drops is red", ping: 20, drop: 0.10, want: 40},
		// Any working connection is at least 1; only no internet is 0.
		{name: "heavy drops floor at one", ping: 20, drop: 0.2, want: 1},
		{name: "99% drops is still a connection", ping: 20, drop: 0.99, want: 1},
		{name: "heavy drops, bad SNR and obstruction floor at one", ping: 20, drop: 0.5, obstructed: 0.9, belowNoise: true, want: 1},
		{name: "not connected", ping: 20, notReady: true, want: 0},
		{name: "service disabled", ping: 20, disabled: true, want: 0},
		{name: "obstruction counts", ping: 20, obstructed: 0.3, want: 70},
		{name: "drops and obstruction compound", ping: 20, drop: 0.05, obstructed: 0.5, want: 35},
		{name: "below the noise floor halves", ping: 20, belowNoise: true, want: 50},
		{name: "persistently low SNR halves", ping: 20, persistLow: true, want: 50},
		{name: "halved before rounding, once", ping: 20, drop: 0.002, belowNoise: true, want: 49},
		{name: "total loss", ping: 20, drop: 1, want: 0},
		{name: "out-of-range drop rate clamps", ping: 20, drop: 1.5, want: 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s := &dish.Status{
				PopPingLatencyMs:     tc.ping,
				PopPingDropRate:      tc.drop,
				IsSnrAboveNoiseFloor: !tc.belowNoise,
				IsSnrPersistentlyLow: tc.persistLow,
			}
			s.ObstructionStats.FractionObstructed = tc.obstructed
			s.ReadyStates = map[string]bool{"rf": !tc.notReady}
			if tc.disabled {
				s.DisablementCode = "ACCOUNT_DISABLED"
			}
			if got := signalScore(s); got != tc.want {
				t.Errorf("signalScore = %d, want %d", got, tc.want)
			}
		})
	}
}
