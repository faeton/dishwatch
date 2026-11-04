package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"text/tabwriter"

	"github.com/faeton/dishwatch/internal/dish"
)

// runClients implements `sl clients`: who the Starlink router can see, and what
// its per-client counters say.
//
// CLI only. The bundled helper does not dispatch this, so its "talks to the dish
// and nothing else" claim (docs/macos-ui.md, Info.plist) stays true until the app
// has a surface for this and that wording has been changed on purpose.
func runClients(ctx context.Context) error {
	addr := envOr("STARLINK_ROUTER", dish.DefaultRouterAddr)
	c, err := dish.New(ctx, addr)
	if err != nil {
		// Not die()'s unreachable hint: that one names the dish's address and
		// suggests pinging it, and the dish may be perfectly fine here.
		if errors.Is(err, dish.ErrUnreachable) {
			return fmt.Errorf("no Starlink router at %s — in bypass mode, or with no Starlink router, this list isn't available (set STARLINK_ROUTER if it has another address)", addr)
		}
		return err
	}
	defer c.Close()

	clients, err := c.GetWifiClients(ctx)
	if err != nil {
		return err
	}
	renderClients(os.Stdout, addr, clients)
	return nil
}

func renderClients(w io.Writer, addr string, clients []dish.WifiClient) {
	if len(clients) == 0 {
		fmt.Fprintf(w, "Router %s reports no connected clients.\n", addr)
		return
	}
	noun := "clients"
	if len(clients) == 1 {
		noun = "client"
	}
	fmt.Fprintf(w, "Router %s — %d %s\n\n", addr, len(clients), noun)

	tw := tabwriter.NewWriter(w, 0, 0, 2, ' ', 0)
	fmt.Fprintln(tw, "NAME\tIP\tLINK\tSIGNAL\tNOW ↓\tNOW ↑\tDOWN\tUP\tMAC")
	for _, cl := range clients {
		fmt.Fprintf(tw, "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n",
			clientText(cl.DisplayName()), clientText(cl.IPAddress), clientText(cl.Iface),
			clientSignal(cl.SignalStrength),
			clientRate(dish.Rate(cl.RxStatsValid, cl.RxStats)),
			clientRate(dish.Rate(cl.TxStatsValid, cl.TxStats)),
			clientUsage(cl.Down()), clientUsage(cl.Up()), clientText(cl.MacAddress))
	}
	tw.Flush()

	// Said every time because the table invites exactly the wrong reading: a
	// second router behind this one is a single row however many devices it has.
	fmt.Fprintln(w, "\nNOW is a 15-second average. Wi-Fi totals restart from zero each time a device reconnects.")
	fmt.Fprintln(w, "~ is the router's rough total, all it reports for wired clients: it can be well off.")
	fmt.Fprintln(w, "Devices behind another router count as that router, on one row.")
}

// clientText is "—" for a field the router left empty, matching the number
// columns. A wired client commonly has no name at all.
func clientText(s string) string {
	if s == "" {
		return "—"
	}
	return s
}

// clientUsage renders a total, with "—" for one the router did not report and
// "~" for one from its rough MB counters. humanBytes for the same SI units the
// rest of the CLI quotes.
func clientUsage(u dish.Usage) string {
	switch {
	case !u.Known:
		return "—"
	case u.Exact:
		return humanBytes(u.Bytes)
	default:
		return "~" + humanBytes(u.Bytes)
	}
}

func clientRate(mbps float64, ok bool) string {
	if !ok {
		return "—"
	}
	return fmt.Sprintf("%.1f Mbps", mbps)
}

// clientSignal is blank-as-dash because wired clients have no signal, and 0 dBm
// would read as an implausibly perfect one.
func clientSignal(dbm float64) string {
	if dbm == 0 {
		return "—"
	}
	return fmt.Sprintf("%.0f dBm", dbm)
}
