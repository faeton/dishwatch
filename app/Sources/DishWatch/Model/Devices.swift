import Foundation

/// The helper's `clients` answer: who is on the Starlink router. See devices.go
/// and docs/macos-ui.md.
///
/// Not part of `DishData`, because it is a separate source on a separate cadence.
/// A missing router hides the section and says nothing about the dish.
struct DeviceReport: Decodable, Equatable {
    /// When counting began. Every total here is "since then", never a lifetime
    /// figure: the router's own counters restart when a device reconnects.
    var since: Int64
    var devices: [DeviceRow]

    /// Who the collapsed row names. Nobody when everyone is idle, because naming
    /// whoever is highest at 0.0 Mbps would imply that device is doing something.
    var busiest: DeviceRow? {
        devices.filter { $0.isActive }.max { $0.liveMbps < $1.liveMbps }
    }

    var hasWired: Bool { devices.contains { $0.online && $0.isWired } }
    var hasApprox: Bool { devices.contains { $0.approx || $0.rateApprox } }

    /// The stats bar: each device's share of download.
    ///
    /// Live speed when anyone is downloading, otherwise the totals, so an idle
    /// network still answers "who has used the most". nil with fewer than two
    /// devices to compare: one device filling the whole bar says nothing.
    var share: DeviceShare? {
        let now = devices.compactMap { d -> (String, Double)? in
            guard d.online, let v = d.downMbps, v >= DeviceRow.idleBelowMbps else { return nil }
            return (d.id, v)
        }
        if let bar = DeviceShare(values: now, isLive: true) { return bar }
        if !now.isEmpty { return nil } // one device busy: comparing totals would mislead
        return DeviceShare(values: devices.map { ($0.id, $0.downBytes) }, isLive: false)
    }
}

/// Fractions for the stats bar, largest first, each at most one segment. Past
/// `maxNamed` the rest merge into one neutral segment, since a dozen slivers in a
/// bar this size cannot be told apart.
struct DeviceShare: Equatable {
    struct Segment: Equatable {
        var id: String? // nil for "everyone else"
        var fraction: Double
    }
    static let maxNamed = 4

    var isLive: Bool
    var segments: [Segment]

    init?(values: [(String, Double)], isLive: Bool) {
        let used = values.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        guard used.count >= 2 else { return nil }
        let total = used.reduce(0) { $0 + $1.1 }
        var out = used.prefix(Self.maxNamed).map { Segment(id: $0.0, fraction: $0.1 / total) }
        let rest = used.dropFirst(Self.maxNamed).reduce(0) { $0 + $1.1 }
        if rest > 0 { out.append(Segment(id: nil, fraction: rest / total)) }
        self.isLive = isLive
        self.segments = out
    }
}

struct DeviceRow: Decodable, Equatable, Identifiable {
    /// Below this a device is idle. Background chatter sits well under it, and
    /// idle clients report values as small as 1e-10.
    static let idleBelowMbps = 0.05

    var id: String
    var name: String
    var ip: String
    var mac: String
    var iface: String
    var online: Bool
    var downMbps: Double?
    var upMbps: Double?
    /// From the router's rough MB totals, averaged over minutes. Wired clients only.
    var rateApprox: Bool
    var downBytes: Double
    var upBytes: Double
    var approx: Bool

    /// A wired client often reports no name, and an address beats a blank row.
    var label: String {
        if !name.isEmpty { return name }
        return ip.isEmpty ? "Unnamed device" : ip
    }

    /// The names phones and watches announce are generic, so two can read the same.
    /// At or under this length a row adds its MAC to tell them apart.
    static let shortNameLimit = 8

    /// The MAC beside a short name, without the groups the router masks: `22:fd:ac`,
    /// not `22:fd:ac:XX:XX:XX`. Empty when the row has a longer name, or shows its IP
    /// for lack of one, since either already identifies it.
    ///
    /// An iPhone normally reports a private address for this network, so this matches
    /// its Wi-Fi settings rather than the hardware address on its About screen.
    var macHint: String {
        guard !name.isEmpty, name.count <= Self.shortNameLimit else { return "" }
        return mac.split(separator: ":")
            .filter { $0.uppercased() != "XX" }
            .joined(separator: ":")
    }

    var isWired: Bool { iface == "ETH" }

    /// Our own words for the router's enum, so a rename there cannot reach the UI.
    /// Unknown values read as nothing rather than as a guess.
    var linkLabel: String {
        switch iface {
        case "ETH": return "Wired"
        case "RF_2GHZ": return "2.4 GHz"
        case "RF_5GHZ", "RF_5GHZ_HIGH": return "5 GHz"
        default: return ""
        }
    }

    var liveMbps: Double { (downMbps ?? 0) + (upMbps ?? 0) }
    var isActive: Bool { online && liveMbps >= Self.idleBelowMbps }

    /// `↓ 1.1  ↑ 0.2 Mbps`, or a word when there is no speed to state. `—` means
    /// the router gave no reading, which a wired device has for its first minutes
    /// and is not the same thing as idle.
    var rateText: String {
        if !online { return "away" }
        guard downMbps != nil || upMbps != nil else { return "—" }
        guard isActive else { return "idle" }
        let mark = rateApprox ? "~" : ""
        return "↓ \(mark)\(Self.mbps(downMbps ?? 0))  ↑ \(mark)\(Self.mbps(upMbps ?? 0)) Mbps"
    }

    private static func mbps(_ v: Double) -> String {
        v >= 100 ? String(format: "%.0f", v) : String(format: "%.1f", v)
    }
}

extension DeviceReport {
    /// Design numbers for the render harness and for tests.
    static let sample = DeviceReport(since: 1_793_750_400, devices: [
        DeviceRow(id: "1", name: "iPhone", ip: "192.168.1.27", mac: "22:fd:ac:XX:XX:XX", iface: "RF_5GHZ", online: true,
                  downMbps: 41.2, upMbps: 3.4, rateApprox: false,
                  downBytes: 506_000_000, upBytes: 35_700_000, approx: false),
        DeviceRow(id: "2", name: "", ip: "192.168.1.211", mac: "fa:96:34:XX:XX:XX", iface: "ETH", online: true,
                  downMbps: 13.1, upMbps: 2.2, rateApprox: true,
                  downBytes: 2_300_000_000, upBytes: 410_000_000, approx: true),
        DeviceRow(id: "3", name: "Watch", ip: "192.168.1.210", mac: "6a:bb:f4:XX:XX:XX", iface: "RF_2GHZ", online: true,
                  downMbps: 0, upMbps: 0, rateApprox: false,
                  downBytes: 33_000, upBytes: 18_000, approx: false),
        DeviceRow(id: "4", name: "iPad", ip: "192.168.1.31", mac: "3e:10:7a:XX:XX:XX", iface: "RF_5GHZ", online: false,
                  downMbps: nil, upMbps: nil, rateApprox: false,
                  downBytes: 120_000_000, upBytes: 9_000_000, approx: false),
    ])
}
