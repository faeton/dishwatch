import Foundation

/// Link state drives the status dot + menu-bar icon color.
enum LinkState: String, Decodable, Sendable {
    case connected = "Connected"
    case weak      = "Weak"
    case disabled  = "Disabled"
    case offline   = "Offline"

    var isOnline: Bool { self == .connected || self == .weak }
}

/// How the dish gets pointed at the sky — see `hardwareAim` in dashboard.go,
/// which derives it from the model because the dish itself will not say.
///
/// `.unknown` is a real case and the default, not a bug state: an unrecognised
/// model, an older helper that does not emit the field, and an offline snapshot
/// all land here, and all three render as *nothing*. The alternative is telling
/// someone their motorized dish needs turning by hand, which is a wrong answer
/// to the one question this exists to answer.
enum DishAim: String, Decodable, Sendable {
    case motorized
    case manual
    case unknown = ""

    /// Said as what the owner does, not as what the hardware contains:
    /// "actuators" is the vendor's word for it and answers a question nobody
    /// asked.
    var label: String {
        switch self {
        case .motorized: return "Self-aiming"
        case .manual:    return "Aim by hand"
        case .unknown:   return ""
        }
    }

    /// A symbol, never the sole carrier of the meaning — the label rides beside
    /// it. Both are SF Symbols available since macOS 11, which the drawn dish
    /// glyph beside them is not required to be.
    var symbol: String {
        switch self {
        case .motorized: return "gearshape.fill"
        case .manual:    return "hand.point.up.left.fill"
        case .unknown:   return "questionmark"
        }
    }
}

/// The service class the dish is provisioned under — `classOfService` on the
/// wire, normalized by dashboard.go.
///
/// This is the nearest thing the dish has to "what plan am I on", and it is not
/// that. It says which tier of service the hardware is cleared to operate under;
/// the plan *name*, its price and its renewal date live in Starlink's account
/// API, which is not reachable from the dish at all. So the labels here are the
/// class, said plainly, and never a SKU — no "Roam", no "Residential". Naming a
/// product from two enums would be inventing a fact about someone's billing,
/// which is the one thing this app has no business guessing at.
///
/// `.unknown` is a real case and the default: the dish's own UNKNOWN value, an
/// offline snapshot, and a class added to the enum after this build shipped all
/// land here and all render as nothing.
enum ServiceClass: String, Decodable, Sendable {
    case consumer
    case business
    case businessPlus
    case aviation
    case unknown = ""

    var label: String {
        switch self {
        case .consumer:     return "Consumer"
        case .business:     return "Business"
        case .businessPlus: return "Business Plus"
        case .aviation:     return "Aviation"
        case .unknown:      return ""
        }
    }
}

/// Where the dish is cleared to be used — `mobilityClass` on the wire.
///
/// Said as a permission rather than as a state, because that is what it is: a
/// `.fixed` dish is not "currently stationary", it is *only allowed* to be at
/// its service address. Getting that backwards would turn a provisioning fact
/// into a live reading, and the panel already has plenty of those.
///
/// `.unknown` is both "firmware too old to say" and, unavoidably, "STATIONARY" —
/// that is the zero value of the dish's enum and the field is dropped when
/// unset, so the two are indistinguishable by the time it reaches here. See the
/// `ServiceMobility` note in dashboard.go. Both render as nothing.
enum ServiceMobility: String, Decodable, Sendable {
    case fixed
    case nomadic
    case mobile
    case unknown = ""

    /// Lower case: these are read as a clause after the class ("Consumer ·
    /// cleared to move"), not as standalone titles.
    var label: String {
        switch self {
        case .fixed:   return "one fixed address"
        case .nomadic: return "cleared to move"
        case .mobile:  return "cleared to use in motion"
        case .unknown: return ""
        }
    }

    /// The sentence the detail row prints under the value. Says what the
    /// permission means in terms of what the owner may do, since "nomadic" and
    /// "mobile" are a distinction almost nobody knows they have.
    var explanation: String {
        switch self {
        // Each names its subject rather than opening on "it". The sentence sits
        // under a label/value row, not inside a paragraph, so there is no
        // antecedent in front of it to carry a pronoun.
        case .fixed:
            return "The dish is registered to a single service address; using it elsewhere needs a change on the account."
        case .nomadic:
            return "The dish may be set up at other locations, but not used while the vehicle is moving."
        case .mobile:
            return "The dish may be used while the vehicle, boat or aircraft is moving."
        case .unknown:
            return ""
        }
    }
}

/// Why the dish is refusing to carry traffic — `serviceDisable` on the wire,
/// normalized from `UtDisablementCode` by dashboard.go.
///
/// Separate from `LinkState.disabled`, which says only *that* service stopped.
/// The distinction is the whole value of this type: a dish blocked because the
/// boat crossed into open ocean and one blocked because the card on the account
/// expired are the same `LinkState` and require opposite responses from the
/// owner.
///
/// `.none` is "no reason to give", which covers a healthy dish, an offline one,
/// and a code newer than this build — dashboard.go maps all three to "" rather
/// than guessing at a cause. See its `serviceDisable` note for why an
/// unrecognized code is better shown as nothing than as the wrong reason.
enum ServiceDisable: String, Decodable, Sendable {
    case none = ""
    case noAccount
    case accountDisabled
    case tooFarFromServiceAddress
    case inOcean
    case roamRestricted
    case blockedCountry
    case blockedArea
    case cellDisabled
    case dataOverage
    case movingTooFast
    case aviationFlyoverLimit
    case unsupportedVersion
    case unknownLocation

    /// A short phrase for the line under the hero. Written as the *cause*, not
    /// as an instruction: the panel cannot know whether the fix is to buy data,
    /// sail back inshore, or wait, and inventing an imperative would send some
    /// owners the wrong way.
    var label: String {
        switch self {
        case .none:                     return ""
        case .noAccount:                return "no active account"
        case .accountDisabled:          return "account disabled"
        case .tooFarFromServiceAddress: return "too far from the service address"
        case .inOcean:                  return "over open ocean, which this plan does not cover"
        case .roamRestricted:           return "roaming is not permitted at this location"
        case .blockedCountry:           return "service is not licensed in this country"
        case .blockedArea:              return "this area is blocked"
        case .cellDisabled:             return "this cell is switched off"
        case .dataOverage:              return "the data allowance on this plan is spent"
        case .movingTooFast:            return "moving faster than the plan allows"
        case .aviationFlyoverLimit:     return "under aviation flyover limits"
        case .unsupportedVersion:       return "the dish firmware is not supported"
        case .unknownLocation:          return "the dish cannot establish where it is"
        }
    }
}

/// One snapshot of dish + power state. Mirrors the Go `Dashboard` DTO emitted by
/// `dishwatch json` — see dashboard.go.
///
/// **The memberwise defaults are deliberately neutral**, not the design's
/// numbers. They are what a missing field decodes to (see `init(from:)` below),
/// so anything plausible here would be indistinguishable from live data. The
/// mockup figures live in `DishData.sample` instead, which only `SampleProvider`
/// and the render harness construct. Sample data and decode fallbacks are two
/// different jobs; conflating them is how a dropped field ends up rendering
/// "142.5 Mbps" under a footer that reads "live".
// Equatable so AppState can skip republishing an identical snapshot, and so the
// menu-bar glyph cache has something to compare against. Without it every poll
// fired objectWillChange whether or not a single field had moved.
struct DishData: Decodable, Sendable, Equatable {
    var state: LinkState = .offline
    var signalScore: Int = 0

    // identity
    var uptimeHours: Double = 0

    /// Uptime in seconds. The wire carries hours as an unrounded float
    /// (`float64(UptimeS) / 3600` in dashboard.go), so seconds come back intact
    /// and the readout can resolve a dish that booted a minute ago — no schema
    /// widening needed, which matters because the app rejects any snapshot whose
    /// `schemaVersion` isn't an exact match.
    var uptimeSeconds: Int64 { Int64((uptimeHours * 3600).rounded()) }
    var boots: Int = 0
    var hardwareShort: String = "?"
    var hardwareAim: DishAim = .unknown
    var deviceId: String = ""
    var firmware: String = ""
    /// ISO 3166-1 alpha-2 code the dish reports for itself (`countryCode` on
    /// the wire), verbatim and uninterpreted.
    ///
    /// "" is the ordinary "did not say" case — firmware that omits the field,
    /// and every offline snapshot — and it is why nothing here forces a
    /// two-letter shape. See `countryBadge` for what survives to the panel.
    var countryCode: String = ""
    var serviceClass: ServiceClass = .unknown
    var serviceMobility: ServiceMobility = .unknown
    /// Whether the dish reports the link as capped. `false` is also "firmware
    /// too old to say" — see the Go `Dashboard.Metered` note. Never render it
    /// as a promise that the connection is uncapped.
    var metered: Bool = false
    var serviceDisable: ServiceDisable = .none

    // throughput / link
    var downMbps: Double = 0
    var upMbps: Double = 0
    var pingMs: Double = 0
    var dropPct: Double = 0
    var noiseOK: Bool = false
    var downBarFrac: Double = 0  // vs nominal
    var upBarFrac: Double = 0

    // aim / gps / link
    var azimuthDeg: Double = 0
    var elevationDeg: Double = 0
    var gpsValid: Bool = false
    var gpsSats: Int = 0
    var ethMbps: Int = 0

    // power
    var powerW: Double = 0
    var energyWhSinceBoot: Double = 0
    /// Whether the samples behind `energyWhSinceBoot` actually cover this boot.
    /// The accumulator only integrates samples it retrieved, so after any gap
    /// the total is an under-count — and calling it "since boot" regardless is
    /// how a dish that had drawn ~900 Wh displayed "90.3 Wh since boot".
    var energyCoversBoot: Bool = false
    /// Seconds of samples integrated into the total, 0 when unknown.
    var energySeconds: Int64 = 0
    /// Mean draw across those samples, or 0 when no honest one exists — nothing
    /// counted yet, or a count and a total that cannot both be true.
    var energyAvgW: Double = 0

    // sparkline series (oldest → newest)
    var pingSeries: [Double] = []
    var pingAvg: Double = 0
    var downSeries: [Double] = []
    var downMax: Double = 0
    var upSeries: [Double] = []
    var upAvg: Double = 0
    var downAvg: Double = 0
    var powerSeries: [Double] = []
    var powerAvg: Double = 0
    /// How many samples the series above actually carry, straight from the
    /// helper. **Not** the window that was requested: the dish's ring is only as
    /// deep as the dish has been up, so a 15-minute request two minutes after a
    /// reboot comes back with 120 points. Every caption over a sparkline reads
    /// this, never `historyWindow`, or a freshly-booted dish gets a two-minute
    /// trace labelled "15 m".
    var seriesSeconds: Int = 0

    var dishAddr: String = ""

    /// Observed-session aggregates, or `nil` when the footer must not render.
    /// Decoded as one block — see `ObservedStats`.
    var observed: ObservedStats? = nil

    /// When this dish boot began (unix seconds, poll time − uptime) and why.
    /// Decoded leniently and outside `ObservedStats`, so a helper too old to
    /// send them costs only this line, never the footer. 0 / "" = unknown.
    var bootTs: Int64 = 0
    var bootCause: String = ""
    var bootFromFirmware: String = ""

    // ---- power-bank mode ----
    // Off unless the CLI has an anchor set (`sl pb`). With pb disabled the dish
    // is treated as on mains and no battery UI appears.
    var onBattery: Bool = false
    var bankAnchored: Bool = false   // a bank capacity/charge has been set
    var bankPct: Double = 0
    var bankWh: Double = 0           // full capacity
    var bankWhLeft: Double = 0
    var bankSecondsLeft: Int = 0
    /// The percentage the anchor was set at, and the Wh measured since. What
    /// Calibrate divides; see `BatterySetupSheet.calibratedCapacity`.
    var bankAnchorPct: Double = 0
    var bankUsedWh: Double = 0
    var anchoredAgoText: String = ""

    var stateLabel: String { state.rawValue }

    /// The reported country, as a flag and its code — "🇬🇱 GL" — for the line
    /// under the hardware chip. `nil` only when the dish named nothing a place
    /// could be read out of.
    ///
    /// The code rides along with the flag rather than being replaced by it.
    /// Flags are the one glyph on this panel a reader can genuinely fail to
    /// resolve: they render at text size, several are two colours apart from a
    /// neighbour, and a handful of regions have no flag glyph at all on macOS
    /// and fall back to the bare letters anyway. Two letters beside it costs a
    /// few points of a column with room to spare and makes the reading
    /// unambiguous for everyone, which a 12.5 pt tricolour does not.
    ///
    /// A code with no glyph still draws — as the bare letters. The dish having
    /// named a place is the fact; the picture beside it is decoration, and
    /// dropping the line because Unicode has no flag for "XZ" would throw away
    /// the reading to protect the ornament.
    var countryBadge: String? {
        let code = countryCode.uppercased()
        guard DishData.isCodeShaped(code) else { return nil }
        guard let glyph = DishData.glyph(for: code) else { return code }
        return "\(glyph) \(code)"
    }

    /// What that badge means, for the detail row.
    ///
    /// The disclaimer is the point, and it is the same shape as the one
    /// `serviceExplanation` carries: this is the dish's own report about
    /// itself, and people will reasonably assume otherwise. Every other way an
    /// app shows you a country — an IP geolocation, a GPS fix — answers "where
    /// are you", and this one answers "what does the terminal believe it is
    /// licensed under", which can differ while a dish is moving and can differ
    /// from the exit country of your traffic at any time.
    ///
    /// **On screen, not in a `.help`.** This shipped as a tooltip first, which
    /// made it the exact mistake docs/macos-ui.md records under *Tooltips are
    /// not a place to put information*: `.help()` does not reliably fire inside
    /// a non-activating `MenuBarExtra(.window)` panel, so a carefully written
    /// caveat was invisible to every user. A disclaimer nobody can read is
    /// worse than none, because the bare flag still makes its claim.
    ///
    /// Only read when `countryBadge` is non-nil, so it may assume a code.
    var countryHelp: String {
        let code = countryCode.uppercased()
        let provenance = "It is the terminal's own reading, not a lookup of your IP address and not derived from GPS, so it need not match where your traffic leaves the network."
        // A non-country code has to say so before anything else. "International
        // waters — the country the dish reports for itself" is a sentence that
        // argues with itself, and the reader is left holding the contradiction.
        if let place = DishData.nonCountries[code] {
            return "\(place.name) (\(code)) — \(place.what). \(provenance)"
        }
        let named = DishData.regionName(code).map { "\($0) (\(code))" } ?? code
        return "\(named) — the country the dish reports for itself. \(provenance)"
    }

    /// The localized country name for a code, or `nil` for one Foundation does
    /// not recognise.
    ///
    /// The membership check is the whole point of this existing.
    /// `localizedString(forRegionCode:)` does not answer nil for an unassigned
    /// code — it answers the localized placeholder, so "ZZ" came back as
    /// "Unknown Region" and the tooltip read "Unknown Region (ZZ) — the country
    /// the dish reports for itself", naming a country that does not exist. Ask
    /// the ISO list first and the fallback is the bare code, which at least
    /// says only what we know.
    static func regionName(_ code: String) -> String? {
        guard isoRegionCodes.contains(code) else { return nil }
        return Locale.current.localizedString(forRegionCode: code)
    }

    /// Cached: `Locale.Region.isoRegions` builds ~290 values on every access,
    /// and this is read from a tooltip on a panel that redraws per poll.
    private static let isoRegionCodes: Set<String> =
        Set(Locale.Region.isoRegions.map(\.identifier))

    /// What the two aim angles are, and — the load-bearing half — what they
    /// are not.
    ///
    /// They sit one row above a GPS line, in degrees, as a pair. That is a
    /// coordinate's exact shape, and readers have said so unprompted. Nothing
    /// on this wire carries the dish's position: `get_status` reports only
    /// whether GPS has a fix and how many satellites it can see, and the
    /// coordinates live behind a separate `get_location` call the dish refuses
    /// unless location access is enabled in the Starlink app.
    ///
    /// So the sentence has to do two jobs: say what the angles describe, and
    /// close off the reading it invites. `SkyPlot` does the first job better
    /// than any wording; this is mostly here for the second.
    var aimExplanation: String {
        "Where the dish is pointing its beam, not where it is. Azimuth is the compass bearing and elevation is the angle above the horizon; neither is a coordinate — the dish reports only that GPS has a fix, never the position itself."
    }

    /// The compass point for a bearing — "N", "SSW" — or "" for a bearing that
    /// is not a number.
    ///
    /// Sixteen points rather than eight: eight puts 22° of slop on a label
    /// beside a figure quoted to the degree, and the two disagreeing on screen
    /// reads as a bug. It exists to make the number legible as a *direction*,
    /// which is the whole confusion being fixed.
    static func compassPoint(_ degrees: Double) -> String {
        guard degrees.isFinite else { return "" }
        let points = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
                      "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        var b = degrees.truncatingRemainder(dividingBy: 360)
        if b < 0 { b += 360 }
        let i = Int((b / 22.5).rounded()) % points.count
        return points[i]
    }

    /// Whether a wire value has the shape of an alpha-2 code at all.
    ///
    /// The wire field is a free string, so "" — the ordinary "did not say" —
    /// and any longer token firmware might put there ("UNKNOWN") have to be
    /// turned away before anything treats them as a place.
    static func isCodeShaped(_ code: String) -> Bool {
        let letters = Array(code.uppercased().unicodeScalars)
        return letters.count == 2 && letters.allSatisfy { $0.value >= 65 && $0.value <= 90 }
    }

    /// Codes that are shaped like countries, are reported by real dishes, and
    /// are not countries.
    ///
    /// XZ is the user-assigned alpha-2 code UN/LOCODE gives installations in
    /// international waters, and it is what a maritime terminal reports the
    /// moment it leaves every country's territorial sea. Being user-assigned it
    /// is not in ISO 3166-1, so Foundation has no name for it and Unicode has
    /// no flag: the panel composed 🇽🇿 and macOS drew two letters in boxes —
    /// the "row of indicator glyphs nobody can read" this badge exists to
    /// avoid, on the one reading a boat owner most wants to see.
    static let nonCountries: [String: (name: String, glyph: String, what: String)] = [
        "XZ": ("International waters", "🌊",
               "not a country — it is what a terminal reports for itself once it is outside every country's waters"),
    ]

    /// The picture for a code: a flag where one exists, the stand-in where the
    /// place is real but flagless, `nil` where there is nothing to draw.
    static func glyph(for code: String) -> String? {
        flag(for: code) ?? nonCountries[code.uppercased()]?.glyph
    }

    /// The regional-indicator flag for a two-letter country code, or `nil`.
    ///
    /// Unicode composes flags from pairs of regional indicator symbols, one per
    /// letter, at a fixed offset from ASCII 'A'. Two guards, for two different
    /// failures. The shape guard keeps free-text junk from mapping to a run of
    /// stray indicator glyphs, or worse, silently pairing into the flag of a
    /// country nobody is in. The ISO guard is the one that matters on screen:
    /// the pairing arithmetic succeeds for every letter pair, but a font only
    /// has a glyph for assigned codes, so "XZ" and "ZZ" composed into a
    /// sequence macOS renders as boxed letters. Asking the ISO list first means
    /// a code either gets a flag that draws or gets no flag at all.
    static func flag(for code: String) -> String? {
        guard isCodeShaped(code), isoRegionCodes.contains(code.uppercased()) else { return nil }
        let letters = Array(code.uppercased().unicodeScalars)
        var out = ""
        for l in letters {
            // 0x1F1E6 is REGIONAL INDICATOR SYMBOL LETTER A; the range is
            // contiguous through Z, so the offset from 'A' carries across.
            guard let scalar = Unicode.Scalar(l.value + (0x1F1E6 - 65)) else { return nil }
            out.unicodeScalars.append(scalar)
        }
        return out
    }

    /// The identity block's service reading: the class, then what the dish is
    /// cleared to do under it.
    ///
    /// `nil` when the dish said neither — an offline snapshot, and also a
    /// stationary dish, because STATIONARY is the wire enum's zero value and is
    /// dropped before it ever reaches us. Nothing renders, which is the right
    /// answer to "we do not know" and the only one available for "we cannot
    /// tell those two apart".
    var serviceLine: String? {
        var parts = [serviceClass.label, serviceMobility.label].filter { !$0.isEmpty }
        // Lower case, and last, because it is the same kind of clause the
        // mobility labels are — and because it is the half most likely to be
        // true when the other two are not: a dish can report a cap without
        // reporting a class, and "Metered" alone is still worth a line.
        if metered { parts.append("metered") }
        guard let first = parts.first else { return nil }
        // The mobility labels are written lower case, as a clause trailing the
        // class. Firmware that reports mobility and no class leaves one leading
        // the line instead, where a lower-case start reads as a fragment.
        let head = first.prefix(1).uppercased() + first.dropFirst()
        return ([head] + parts.dropFirst()).joined(separator: " · ")
    }

    /// What that line means, spelled out for the detail row — including the
    /// thing it is most likely to be mistaken for.
    ///
    /// The caveat is the load-bearing half. "Consumer · cleared to use in
    /// motion" reads exactly like a plan name, and a plan name is the one thing
    /// not on this wire: `dish_get_status` carries no SKU, price or renewal
    /// date, and the account API that does is unreachable from the dish. Anyone
    /// holding this up against their bill is owed the reason the two need not
    /// use the same words.
    var serviceExplanation: String? {
        guard serviceLine != nil else { return nil }
        let caveat = "This is the service class the dish reports for itself, not the plan name on your bill — the dish is never told that."
        // Stated before the caveat because it is the actionable half, and
        // stated as a bare fact: the dish reports *that* the link is metered
        // and never how much allowance is left, so any figure here would be
        // invented. Someone watching a data budget is owed that limit up front.
        let cap = metered
            ? "The dish reports this connection as metered, so traffic on it is counted against an allowance. It does not report how much of that allowance remains."
            : ""
        let what = serviceMobility.explanation
        return [what, cap, caveat].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Why service stopped, for the line under the hero — `nil` whenever the
    /// dish is carrying traffic, or is disabled for a reason this build cannot
    /// name.
    ///
    /// Deliberately not folded into `stateLabel`. The hero is a glanceable word
    /// that other views (`CompactWidget`, the menu-bar tooltip) reuse verbatim,
    /// and a cause is a sentence; concatenating them would push a phrase like
    /// "over open ocean, which this plan does not cover" into a 15 pt bold slot
    /// sized for "Disabled".
    var serviceBlockedReason: String? {
        let label = serviceDisable.label
        return label.isEmpty ? nil : label
    }

    /// Compact "Xh Ym" / "Ym" string for time-to-empty, or "—" when there is
    /// none. Zero is the sentinel `dashboard.go` writes when no honest average
    /// exists to divide by; printing it as "0m" states an imminent death that
    /// nothing measured.
    var bankTimeLeftText: String {
        guard bankSecondsLeft > 0 else { return "—" }
        let h = bankSecondsLeft / 3600
        let m = (bankSecondsLeft % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}

// MARK: - Observed session

/// The `Observed` footer's data, decoded **all or nothing**.
///
/// Every other field on `DishData` degrades individually to a neutral default,
/// which is right for a metric grid where a zero reads as "no reading". It is
/// wrong here, and the reason is what the word "Observed" is for: the footer is
/// the app's honesty claim about long-window link quality (docs/macos-ui.md), so
/// a partially-decoded one states figures it cannot support. Per-field zero
/// defaults are not enough either — they handle a payload with none of these
/// keys, but a payload missing only `sessDownPeak` would still render
/// `peak ↓0 · 0 W` beside a real duration and a real ping.
///
/// This is not hypothetical version skew. `app/README.md` already warns that a
/// Homebrew `dishwatch` predating the `json` command won't work, and an older
/// CLI that emits the `sess*` block incompletely is exactly the expected shape
/// of that drift.
///
/// So: stored properties are non-optional `let`s with no defaults, which makes
/// the synthesised `Decodable` strict. Any missing or wrong-typed key throws,
/// `decode(from:)` maps that to `nil`, and the view hides the whole row. The
/// keys are flat in the payload rather than nested, so this decodes from the
/// same top-level container as `DishData` (see its `init(from:)`).
struct ObservedStats: Decodable, Sendable, Equatable {
    /// Below this the CLI has not collected enough samples to summarise, and
    /// emits zeros across the block. Mirrors `Stats.Ready()` in the Go side —
    /// if that threshold moves, this moves with it.
    static let minSeconds: Int64 = 120

    let seconds: Int64
    let coverage: Double
    let pingAvg: Double
    let cleanPct: Double
    let degradedPct: Double
    let darkPct: Double
    let outages: Int
    let outageSeconds: Int64
    let longestOutage: Int64
    let downPeak: Double
    let upPeak: Double
    let downBytes: Double
    let upBytes: Double
    let powerAvg: Double
    let powerPeak: Double
    /// Energy across exactly the samples this block describes. Not
    /// `DishData.energyWhSinceBoot`, which is a separate accumulator over a
    /// separate window — putting *that* on this block's line would state a
    /// total for a span it does not cover.
    let energyWh: Double

    enum CodingKeys: String, CodingKey {
        case seconds       = "obsSeconds"
        case coverage      = "obsCoverage"
        case pingAvg       = "sessPingAvg"
        case cleanPct      = "sessCleanPct"
        case degradedPct   = "sessDegradedPct"
        case darkPct       = "sessDarkPct"
        case outages       = "sessOutages"
        case outageSeconds = "sessOutageSeconds"
        case longestOutage = "sessLongestOutage"
        case downPeak      = "sessDownPeak"
        case upPeak        = "sessUpPeak"
        case downBytes     = "sessDownBytes"
        case upBytes       = "sessUpBytes"
        case powerAvg      = "sessPowerAvg"
        case powerPeak     = "sessPowerPeak"
        case energyWh      = "sessEnergyWh"
    }

    // `sessDropAvg` is deliberately absent. The Go side emits it, but
    // docs/macos-ui.md rules it out of the UI — a mean loss figure names a
    // state a moving dish is rarely in. Not decoding it means no view can
    // reach for it by accident.

    /// Returns `nil` rather than throwing, because every reason to fail here —
    /// old CLI, short session, garbage number — has the same correct response:
    /// don't draw the row.
    static func decode(from decoder: Decoder) -> ObservedStats? {
        guard let o = try? ObservedStats(from: decoder), o.isPresentable else { return nil }
        return o
    }

    /// A decoded block still has to be worth showing.
    ///
    /// The readiness check is the load-bearing half: zeros across the block are
    /// the CLI's "fewer than 120 samples" contract, not statistics, and nothing
    /// in the decode itself distinguishes them from a real all-zero session.
    ///
    /// The finiteness check is defence in depth and, measured, currently
    /// unreachable through JSON — `JSONDecoder` rejects an out-of-range literal
    /// before this ever runs. It is here for the in-process provider the
    /// roadmap's Phase 3 replaces the subprocess with, which will build this
    /// struct directly from a division that can produce a NaN rather than from
    /// a parsed document. Kept as a predicate on the value, not on the decode,
    /// so that path can use it too.
    var isPresentable: Bool {
        guard seconds >= Self.minSeconds else { return false }
        return [coverage, pingAvg, cleanPct, degradedPct, darkPct,
                downPeak, upPeak, downBytes, upBytes, powerAvg, powerPeak, energyWh]
            .allSatisfy(\.isFinite)
    }
}

// MARK: - Design sample

extension DishData {
    /// The design mockup's numbers, matching DishWatch.dc.html. Used by
    /// `SampleProvider` and the headless render harness so the app is
    /// demonstrable without a dish — never as a decode fallback.
    static let sample: DishData = {
        var d = DishData()
        d.state = .connected
        d.signalScore = 86
        d.uptimeHours = 7.3
        d.boots = 4
        d.hardwareShort = "Mini"
        d.hardwareAim = .manual
        d.deviceId = "mini1_panda"
        d.firmware = "2026.04.07"
        // Not in the mockup, which predates the field. Present here anyway so
        // the render harness exercises the badge — a sample that omits it
        // screenshots the one layout the code no longer takes.
        d.countryCode = "US"
        d.serviceClass = .consumer
        d.serviceMobility = .mobile
        d.downMbps = 142.5
        d.upMbps = 14.2
        d.pingMs = 31
        d.dropPct = 0.2
        d.noiseOK = true
        d.downBarFrac = 0.71
        d.upBarFrac = 0.36
        d.azimuthDeg = 178
        d.elevationDeg = 62
        d.gpsValid = true
        d.gpsSats = 12
        d.ethMbps = 1000
        d.powerW = 23.4
        d.energyWhSinceBoot = 71.2
        d.pingSeries = [33, 30, 36, 24, 31, 20, 29, 18, 26, 22, 33, 25, 16, 28, 19, 24]
        d.pingAvg = 33
        d.downSeries = [120, 150, 96, 188, 135, 198, 150, 205, 110, 170, 198, 130, 175, 120, 205, 160]
        d.downMax = 198
        d.downAvg = 96
        d.upSeries = [10, 12, 9, 14, 8, 13, 7, 12, 9, 11, 13, 8, 12, 10, 14, 11]
        d.upAvg = 11
        d.powerSeries = [22.6, 23.1, 22.2, 24.0, 21.8, 23.0, 21.2, 24.1, 22.5, 21.9, 23.0, 21.4, 22.6, 20.9, 23.4, 22.3]
        d.powerAvg = 22.8
        d.seriesSeconds = d.pingSeries.count
        d.dishAddr = "192.168.100.1"
        // Built explicitly, never decoded — the whole point of splitting sample
        // data from decode fallbacks.
        d.observed = ObservedStats(
            seconds: 8040, coverage: 0.94, pingAvg: 29,
            cleanPct: 92, degradedPct: 6, darkPct: 2,
            outages: 11, outageSeconds: 143, longestOutage: 58,
            downPeak: 186, upPeak: 41,
            downBytes: 4.2e9, upBytes: 0.6e9,
            powerAvg: 23.8, powerPeak: 48.1, energyWh: 53.2)
        d.bankPct = 78
        d.bankWh = 67
        d.bankWhLeft = 52.3
        d.bankSecondsLeft = 2 * 3600 + 18 * 60
        d.anchoredAgoText = "12 m ago"
        return d
    }()
}

// MARK: - Decoding

// Missing keys fall back to the neutral defaults above, so a firmware or DTO
// change degrades a field to "no reading" instead of crashing the app — and,
// critically, instead of silently substituting a plausible number. `hasLoaded`
// and the offline state are what the UI gates on; a zero here is visibly a
// zero.
extension DishData {
    /// Contract version the app understands. Must match `DashboardSchemaVersion`
    /// in dashboard.go; scripts/check-contract.sh enforces it.
    static let expectedSchema = 1

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case state, signalScore, uptimeHours, boots, hardwareShort, hardwareAim, deviceId, firmware
        case countryCode
        case serviceClass, serviceMobility, metered, serviceDisable
        case downMbps, upMbps, pingMs, dropPct, noiseOK, downBarFrac, upBarFrac
        case azimuthDeg, elevationDeg, gpsValid, gpsSats, ethMbps, powerW, energyWhSinceBoot
        case energyCoversBoot, energySeconds, energyAvgW
        case pingSeries, pingAvg, downSeries, downMax, downAvg, upSeries, upAvg, powerSeries, powerAvg
        case seriesSeconds
        case dishAddr, onBattery, bankAnchored, bankPct, bankWh, bankWhLeft, bankSecondsLeft, anchoredAgoText
        case bankAnchorPct, bankUsedWh
        case bootTs, bootCause, bootFromFirmware
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var d = DishData()

        // Two keys are strict; everything else is lenient. The split is not
        // arbitrary.
        //
        // `schemaVersion` and `state` are the ones where a wrong value corrupts
        // meaning rather than detail. A missing or unknown `state` used to fall
        // back to `.offline` inside a `try?`, so a Go side that renamed a case
        // or added one — "Booting", say — rendered fresh, correct metrics under
        // an Offline header with a footer reading live, and nothing anywhere
        // reported a problem. Failing the decode makes AppState keep its last
        // good snapshot and say why.
        //
        // The metrics stay lenient because zero genuinely means "no reading"
        // for them, and because an additive change must not break an older app.
        let version = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 0
        guard version == DishData.expectedSchema else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion, in: c,
                debugDescription: "helper speaks dashboard schema \(version), this app expects \(DishData.expectedSchema)")
        }

        func s<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: k)) .flatMap { $0 } ?? fallback
        }
        d.state = try c.decode(LinkState.self, forKey: .state)
        d.signalScore = s(.signalScore, d.signalScore)
        d.uptimeHours = s(.uptimeHours, d.uptimeHours)
        d.boots = s(.boots, d.boots)
        d.hardwareShort = s(.hardwareShort, d.hardwareShort)
        // Lenient like the rest: an aim value this build has never heard of
        // fails its `RawRepresentable` init, and falls back to `.unknown`
        // rather than failing the whole snapshot.
        d.hardwareAim = s(.hardwareAim, d.hardwareAim)
        d.deviceId = s(.deviceId, d.deviceId)
        d.firmware = s(.firmware, d.firmware)
        d.countryCode = s(.countryCode, d.countryCode)
        // Lenient for the same reason `hardwareAim` is: a class or mobility
        // value this build has never heard of — SpaceX adds to both enums —
        // fails its `RawRepresentable` init and falls back to `.unknown`, which
        // renders as nothing. A tier we cannot name is not a reason to drop the
        // whole snapshot, and it is certainly not a reason to name it wrongly.
        d.serviceClass = s(.serviceClass, d.serviceClass)
        d.serviceMobility = s(.serviceMobility, d.serviceMobility)
        d.metered = s(.metered, d.metered)
        // Lenient for the third time and the same reason: SpaceX extends
        // `UtDisablementCode`, so a cause this build cannot name falls back to
        // `.none` and renders nothing. The state still reads "Disabled", so the
        // outage is never hidden — only its reason goes unstated, which is the
        // honest outcome when we do not have one.
        d.serviceDisable = s(.serviceDisable, d.serviceDisable)
        d.downMbps = s(.downMbps, d.downMbps)
        d.upMbps = s(.upMbps, d.upMbps)
        d.pingMs = s(.pingMs, d.pingMs)
        d.dropPct = s(.dropPct, d.dropPct)
        d.noiseOK = s(.noiseOK, d.noiseOK)
        d.downBarFrac = s(.downBarFrac, d.downBarFrac)
        d.upBarFrac = s(.upBarFrac, d.upBarFrac)
        d.azimuthDeg = s(.azimuthDeg, d.azimuthDeg)
        d.elevationDeg = s(.elevationDeg, d.elevationDeg)
        d.gpsValid = s(.gpsValid, d.gpsValid)
        d.gpsSats = s(.gpsSats, d.gpsSats)
        d.ethMbps = s(.ethMbps, d.ethMbps)
        d.powerW = s(.powerW, d.powerW)
        d.energyWhSinceBoot = s(.energyWhSinceBoot, d.energyWhSinceBoot)
        d.energyCoversBoot = s(.energyCoversBoot, d.energyCoversBoot)
        d.energySeconds = s(.energySeconds, d.energySeconds)
        d.energyAvgW = s(.energyAvgW, d.energyAvgW)
        d.pingSeries = s(.pingSeries, d.pingSeries)
        d.pingAvg = s(.pingAvg, d.pingAvg)
        d.downSeries = s(.downSeries, d.downSeries)
        d.downMax = s(.downMax, d.downMax)
        d.downAvg = s(.downAvg, d.downAvg)
        d.upSeries = s(.upSeries, d.upSeries)
        d.upAvg = s(.upAvg, d.upAvg)
        d.powerSeries = s(.powerSeries, d.powerSeries)
        d.powerAvg = s(.powerAvg, d.powerAvg)
        // Lenient like its neighbours, but with a fallback that stays true: a
        // helper too old to send this still returns *some* series, and their
        // length is what it observed. Zero here would caption a real trace "0 s".
        d.seriesSeconds = s(.seriesSeconds, d.pingSeries.count)
        d.dishAddr = s(.dishAddr, d.dishAddr)
        // Same decoder, not a nested container: the sess*/obs* keys are flat in
        // the payload. All-or-nothing, unlike every line above it.
        d.observed = ObservedStats.decode(from: decoder)
        d.bootTs = s(.bootTs, d.bootTs)
        d.bootCause = s(.bootCause, d.bootCause)
        d.bootFromFirmware = s(.bootFromFirmware, d.bootFromFirmware)
        d.onBattery = s(.onBattery, d.onBattery)
        d.bankAnchored = s(.bankAnchored, d.bankAnchored)
        d.bankPct = s(.bankPct, d.bankPct)
        d.bankWh = s(.bankWh, d.bankWh)
        d.bankWhLeft = s(.bankWhLeft, d.bankWhLeft)
        d.bankSecondsLeft = s(.bankSecondsLeft, d.bankSecondsLeft)
        d.bankAnchorPct = s(.bankAnchorPct, d.bankAnchorPct)
        d.bankUsedWh = s(.bankUsedWh, d.bankUsedWh)
        d.anchoredAgoText = s(.anchoredAgoText, d.anchoredAgoText)
        self = d
    }
}

// MARK: - Boot line

extension DishData {
    /// The Observed block's boot line — the CLI's `bootText` (bootctx.go),
    /// string for string; docs/macos-ui.md holds both to it. nil when the boot
    /// time is unknown.
    ///
    /// The time is an estimate, hence the ≈. A boot before today carries its
    /// date, or "02:39" would read as this morning. An unknown cause leaves the
    /// time alone: a power cut, an unplug and a crash look the same from here.
    func bootText(now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard bootTs > 0 else { return nil }
        let t = Date(timeIntervalSince1970: TimeInterval(bootTs))
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        f.dateFormat = calendar.isDate(t, inSameDayAs: now) ? "HH:mm" : "MMM d HH:mm"
        let when = "≈" + f.string(from: t)
        guard let cause = bootCauseText else { return when }
        return when + " · " + cause
    }

    private var bootCauseText: String? {
        switch bootCause {
        case "firmware":
            // `firmware` already arrives trimmed to its date (trimFirmware).
            let from = bootFromFirmware.split(separator: ".").prefix(3).joined(separator: ".")
            return from == firmware
                ? "firmware update \(firmware) (rebuild)"
                : "firmware update \(from) → \(firmware)"
        case "likelyFirmware": return "likely firmware update (one was pending)"
        case "requested": return "restart requested via DishWatch"
        default: return nil
        }
    }
}

/// Which glyph the menu-bar status item draws.
///
/// `dataReadout` is gone. It was the only way to get a number into the bar, so
/// it had to masquerade as a glyph mode — choosing it meant giving up the signal
/// arc, and it could only ever show ping. Numbers are `MenuBarField`s now, which
/// makes "just the ping, no glyph" the ordinary combination `noGlyph` + `[.ping]`
/// rather than a special case. `AppState` migrates the stored value.
enum IconMode: String, CaseIterable, Identifiable {
    case signalBars = "Signal bars"
    case dishArc    = "Dish arc"
    case auto       = "Auto"   // battery on bank, else signal
    /// Numbers only. Spelled `noGlyph` rather than `none` so it never has to be
    /// disambiguated from `Optional.none` at a call site.
    case noGlyph    = "No glyph"
    var id: String { rawValue }
}

/// One value the status item can append after its glyph.
///
/// The order of `allCases` is the order they render in — left to right, most
/// asked-for first — so the bar layout does not depend on the order the user
/// happened to tick the boxes in, and does not jump around when one is toggled.
enum MenuBarField: String, CaseIterable, Identifiable, Codable {
    case pingSpark = "pingSpark"
    case ping      = "ping"
    case down      = "down"
    case up        = "up"
    case signal    = "signal"
    case power     = "power"
    case energy    = "energy"
    case battery   = "battery"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pingSpark: return "Ping graph"
        case .ping:      return "Ping"
        case .down:      return "Download"
        case .up:        return "Upload"
        case .signal:    return "Link health"
        case .power:     return "Power draw"
        case .energy:    return "Energy measured"
        case .battery:   return "Battery %"
        }
    }

    /// Shown beside the title in Settings so the width cost is visible before
    /// the box is ticked, not after.
    var note: String? {
        switch self {
        case .pingSpark: return "redraws every poll"
        case .energy:    return "measured total, no window"
        case .battery:   return "only on a power bank"
        default:         return nil
        }
    }

    /// Throughput for the menu bar: one decimal below 10 Mbps, whole Mbps above.
    ///
    /// A flat `Int` rounding read as broken on an idle link — a dish doing
    /// 0.3 ↓ and 0.4 ↑ rendered `↓0 ↑0`, which says *nothing is flowing* about a
    /// link that is fine. It is the same trap docs/macos-ui.md records for mean
    /// throughput, where an idle dish averaging ~0 Mbps reads as a fault. The
    /// decimal is only spent where it carries that meaning: past 10 Mbps nobody
    /// reads the tenths, and the menu bar is the one surface where two glyphs of
    /// width is a real cost.
    ///
    /// Rounds *before* choosing the format, so 9.96 renders `10` rather than the
    /// wider and self-contradicting `10.0`.
    ///
    /// `%.0f` of an already-rounded value rather than `Int(_:)`, which traps on
    /// anything too large to represent. That was unreachable while this only
    /// ever formatted `downMbps`; the sparkline scrub now feeds it individual
    /// ring samples.
    static func compactMbps(_ v: Double) -> String {
        guard v.isFinite else { return "—" }
        let r = (v * 10).rounded() / 10
        // `.rounded()` inside the format, not `%.0f` alone: printf rounds .5 to
        // even, so 142.5 would print as `142`.
        return r >= 10 ? String(format: "%.0f", r.rounded()) : String(format: "%.1f", r)
    }

    /// Whether this field is a reading of the link *right now*.
    ///
    /// The two that aren't are running totals, and a running total does not
    /// become false when the dish stops answering — it just stops growing.
    /// Energy is watt-hours already measured; the bank percentage comes from the
    /// CLI's own anchor rather than from anything the dish just said.
    var isLiveReading: Bool {
        switch self {
        case .energy, .battery: return false
        default:                return true
        }
    }

    /// What a live field shows when there is no current reading behind it.
    ///
    /// A dash, not a blank and not the last known number. Dropping the field
    /// would reflow the bar and could empty it entirely; keeping the number is
    /// the bug this exists for — an unreachable dish reports as a *successful*
    /// poll carrying `offlineDashboard`, which restores the last snapshot's ping
    /// and leaves throughput at zero, so the bar read `31ms ↓0.0 ↑0.0` while the
    /// popover beside it said Offline. Both halves of that were false in
    /// different directions: a stale ping presented as current, and a zero
    /// presented as a measurement of an idle link.
    ///
    /// The arrows stay so the bar keeps its shape and the dashes keep their
    /// identity: `↓— ↑—` is unmistakably *these two numbers are unavailable*.
    var placeholder: String? {
        switch self {
        case .pingSpark:          return nil
        case .down:               return "↓—"
        case .up:                 return "↑—"
        case .ping, .signal, .power, .energy, .battery: return "—"
        }
    }

    /// What this field renders as, or nil when it has nothing to say right now
    /// (battery off a bank) or is not text at all (the sparkline).
    ///
    /// `live` is the caller's answer to "may these numbers be quoted as
    /// current?" — see `AppState.Quality.showsLiveReadings`.
    func text(_ d: DishData, live: Bool = true) -> String? {
        guard live || !isLiveReading else { return placeholder }
        switch self {
        case .pingSpark: return nil
        case .ping:      return "\(Int(d.pingMs))ms"
        // Unit-less: the arrow already says which direction it is.
        case .down:      return "↓" + Self.compactMbps(d.downMbps)
        case .up:        return "↑" + Self.compactMbps(d.upMbps)
        case .signal:    return "\(d.signalScore)"
        case .power:     return "\(Int(d.powerW.rounded()))W"
        // Whole watt-hours: this is a running total, and its tenths change once
        // a minute at 30 W while costing width in the bar permanently.
        case .energy:    return d.energyWhSinceBoot > 0 ? "\(Int(d.energyWhSinceBoot.rounded()))Wh" : nil
        // Off a bank there is no percentage to show — and a 0% would read as a
        // flat battery rather than as "not on one".
        case .battery:   return d.bankAnchored ? "\(Int(d.bankPct))%" : nil
        }
    }
}
