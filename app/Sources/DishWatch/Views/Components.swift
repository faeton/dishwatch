import SwiftUI
import AppKit

/// Gear menu in popover headers: Settings, refresh, Quit. Centralizes the app
/// commands an accessory app can't put in a (nonexistent) main menu.
struct AppMenuButton: View {
    @Binding var showSettings: Bool
    var refresh: () -> Void = {}
    /// Reboot, for the screens that offer it. `nil` leaves the item out.
    ///
    /// It lives in this menu rather than in the footer, where it spent several
    /// releases as a button the same size as Pin. That weighting was backwards
    /// on both axes that matter: Pin is a daily toggle that costs nothing to
    /// press by accident, and a reboot is a once-in-a-while troubleshooting act
    /// that costs one to two minutes of outage — on a moving dish, at whatever
    /// moment you happened to misclick. Rare and destructive is what a menu is
    /// for, which is where Quit already sits.
    ///
    /// The ellipsis is load-bearing in the macOS sense: it promises the press
    /// opens a confirmation rather than rebooting on the spot.
    var reboot: (() -> Void)? = nil
    /// Opens the power-bank setup. `nil` leaves the item out.
    ///
    /// Before this, the setup screen's only entrance was "Adjust bank…" on the
    /// battery view — and the battery view only appears once a bank is
    /// anchored. Nothing in the app could create the first anchor.
    var powerBank: (() -> Void)? = nil

    var body: some View {
        Menu {
            Button("Settings…") { showSettings = true }
            if let powerBank {
                Button("Power bank…", action: powerBank)
            }
            Button("Refresh now", action: refresh)
            if let reboot {
                Divider()
                Button("Reboot dish…", action: reboot)
            }
            Divider()
            Button("Quit DishWatch") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 12)).foregroundStyle(DW.textA(0.6))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 28, height: 28)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
        // Names the destructive item too. Tooltips do not reliably fire in this
        // panel (docs/macos-ui.md), so this is not where anyone learns what the
        // menu holds — but a label that lists half the commands and omits the
        // one that drops the connection is wrong in the direction that matters.
        .help("Settings, refresh, reboot & quit")
    }
}

/// The outcome of a command — reboot, anchor, stop — with a dismiss button.
///
/// Shared because every screen a command can return to has to be able to say
/// it failed. It lived only on the mains view, so a failed Stop from Settings
/// or a failed Calibrate from the battery view said nothing at all.
struct ActionResultBanner: View {
    var text: String
    var dismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(DW.text.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(DW.textA(0.6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
    }
}

// MARK: - Dish glyph + hardware chip

/// The dish itself, drawn as vectors.
///
/// Drawn rather than shipped as an image asset, and deliberately: SpaceX's
/// product renders and the Starlink marks are theirs, and a Store submission is
/// the wrong place to be carrying someone else's product photography. A
/// silhouette we own is also the only version that takes a tint, scales from a
/// chip to a menu-bar glyph, and diffs as text.
///
/// **One outline covers every current model, and honestly.** The Mini and both
/// Standards are all flat rectangular panels on a stem — they differ in size,
/// not in shape — so a single silhouette is a true picture of any of them. The
/// generation is written beside it in words rather than mimed in geometry a
/// reader would have to already know the product line to decode.
struct DishGlyph: View {
    var color: Color = DW.cyan
    /// Height of the glyph. Every dimension below is a fraction of it, so the
    /// shape is the same picture at 14 points and at 40.
    var size: CGFloat = 18
    var glow: Bool = true

    var body: some View {
        // Flat and wide, with a small corner radius. The panel is the whole
        // silhouette — a taller box on a thicker stem reads as a lollipop at
        // chip size, which is what the first pass of this drew.
        let u = size / 18
        ZStack {
            RoundedRectangle(cornerRadius: 1.8 * u, style: .continuous)
                .fill(color)
                .frame(width: 16 * u, height: 6 * u)
                .overlay(RoundedRectangle(cornerRadius: 1.8 * u, style: .continuous)
                    .strokeBorder(.white.opacity(0.3), lineWidth: 0.5 * u))
                .rotationEffect(.degrees(-22))
                .offset(y: -3.5 * u)
            Capsule().fill(color).frame(width: 1.6 * u, height: 8 * u).offset(x: 0.5 * u, y: 3.5 * u)
            Capsule().fill(color).frame(width: 8 * u, height: 1.6 * u).offset(y: 7.8 * u)
        }
        .frame(width: 20 * u, height: 18 * u)
        .shadow(color: glow ? color.opacity(0.45) : .clear, radius: 1.3 * u)
        .accessibilityHidden(true) // the chip beside it says all of this in words
    }
}

/// Which dish this is, and who points it — a picture, the model, and the answer
/// in words.
///
/// The aim half is the reason the chip exists. "Standard" was the whole of what
/// the app ever said about the hardware, and it is the one label that cannot
/// answer *do I have to go out and turn this thing myself* — Gen2 and Gen3 are
/// both "Standard" and only one of them aims itself. Nothing else on any screen
/// answered it either.
///
/// Renders nothing when there is no model to name (`"?"`, or an offline
/// snapshot with no reading at all), and drops the aim half alone when the
/// model is one the helper's table cannot place. A shrug is a better answer
/// than a guess when the guess sends someone up a mast.
struct HardwareChip: View {
    var model: String
    var aim: DishAim

    /// Whether there is a model to draw at all.
    ///
    /// Static and internal because callers need it *before* they lay the chip
    /// out: an `if` inside this view makes the chip draw nothing, but padding
    /// applied to it at the call site is still padding, so an unknown dish left
    /// a blank band where the chip would have been. The rule has to be asked
    /// once and answered the same way in both places — `"?"` is what
    /// `DishData` defaults to and what an offline snapshot carries.
    static func hasModel(_ model: String) -> Bool { !model.isEmpty && model != "?" }

    private var hasModel: Bool { Self.hasModel(model) }

    var body: some View {
        if hasModel {
            HStack(spacing: 6) {
                DishGlyph(size: 15)
                Text(model)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DW.textA(0.8))
                if aim != .unknown {
                    Text("·").foregroundStyle(DW.textA(0.3))
                    HStack(spacing: 3.5) {
                        Image(systemName: aim.symbol).font(.system(size: 8.5))
                        Text(aim.label).font(.system(size: 11))
                    }
                    .foregroundStyle(DW.textA(0.55))
                }
            }
            // Shrinks before it truncates. Not a guarantee that it *never*
            // truncates — the model is whatever string the dish reports, and a
            // long enough one runs out of column even at 82%. It is a
            // guarantee that the ordinary long case (`Standard Gen3 ·
            // Self-aiming`, ~185 pt against the hero's ~270) stays whole, which
            // is what the header placement could not manage.
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .padding(.horizontal, 8).padding(.vertical, 3.5)
            .background(Color.white.opacity(0.05), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Dish")
            .accessibilityValue(aim == .unknown ? model : "\(model), \(aim.label)")
        }
    }
}

// MARK: - Sparkline

/// One plotted series inside a `Spark`.
struct SparkTrace {
    /// Prefix the row uses in its legend and its scrub readout — `↓`, `↑`, or
    /// nothing for a chart with only one line. It lives here so a row that
    /// drops an absent series cannot label the traces it still draws wrongly.
    var symbol: String = ""
    var values: [Double]
    var color: Color
    /// Whether this trace gets the gradient under it. The second trace of a
    /// pair does not: a low line inside another trace's fill dissolves into it,
    /// which is how a real 14 Mbps upload comes to read as *no upload*.
    var filled: Bool = true
    /// Stroke width override. The unfilled trace of a pair carries a little
    /// more, since the fill is no longer there to say it exists.
    var width: CGFloat? = nil
    /// How strongly the gradient under a filled trace starts.
    ///
    /// The filled trace of a *pair* wants more than a lone one does, and this
    /// is the knob that makes two crossing series readable. Hue alone does not:
    /// when download and upload run at similar rates the two lines cross a
    /// dozen times across 24 points of height, and at that size "the blue one"
    /// and "the violet one" are a colour-matching exercise. With a body under
    /// one of them they stop being two lines of different colours and become an
    /// area and a line — a difference in *kind*, which survives the crossings,
    /// small sizes, and a reader who cannot separate the hues at all.
    var fillOpacity: Double = 0.33
}

/// Area + line sparkline, auto-ranged to its values. Matches the SVG polylines
/// in the design.
///
/// Plots one *or more* traces. Two rules make the multi-trace case honest, and
/// both are the whole reason it isn't just two `Spark`s stacked:
///
/// - **One vertical range across every trace.** Per-trace auto-ranging would
///   draw a 14 Mbps upload at the same height as a 143 Mbps download, which is
///   the exact class of true-number/false-impression defect docs/macos-ui.md
///   opens with.
/// - **Traces are right-aligned, never stretched.** `LastN` clamps each of the
///   dish's rings independently, so two series that describe the same window
///   can arrive with different lengths. Both end at *now* on the right edge and
///   a shorter one simply starts further in; scaling it to the full width would
///   silently relabel its samples as older than they are.
struct Spark: View {
    /// Where the bottom of the chart sits.
    ///
    /// `auto` is the sparkline default and is right for ping and power, whose
    /// news *is* the variation: a 20–36 ms ping is worth a full-height trace.
    ///
    /// `zero` is for quantities with a true zero, where the news is magnitude.
    /// Auto-ranging throughput draws a rock-steady 140–143 Mbps link as a
    /// rollercoaster, and — worse on a shared axis — a download and upload that
    /// happen to sit close together become two full-height traces of noise,
    /// which is utilization drawn as if it were amplitude. That is the reading
    /// this row exists to avoid.
    enum Baseline { case auto, zero }

    var traces: [SparkTrace]
    var fill: Bool = true
    var lineWidth: CGFloat = 1.4
    var baseline: Baseline = .auto
    /// Column to mark with a rule and a dot per trace, or nil for none. See
    /// `span` for what a column is.
    var marker: Int? = nil

    init(values: [Double], color: Color, fill: Bool = true, lineWidth: CGFloat = 1.4) {
        self.init(traces: [SparkTrace(values: values, color: color)], fill: fill, lineWidth: lineWidth)
    }

    init(traces: [SparkTrace], fill: Bool = true, lineWidth: CGFloat = 1.4,
         baseline: Baseline = .auto, marker: Int? = nil) {
        self.traces = traces
        self.fill = fill
        self.lineWidth = lineWidth
        self.baseline = baseline
        self.marker = marker
    }

    private static let pad: CGFloat = 3

    /// Columns are one-second steps across the chart: column 0 is the oldest
    /// sample the *widest* trace carries and `span` is the newest, i.e. now.
    /// The dish records one sample per second, so a column distance is also an
    /// age in seconds — which is what the scrub readout quotes.
    static func span(_ traces: [SparkTrace]) -> Int {
        max(0, (traces.map(\.values.count).max() ?? 0) - 1)
    }

    /// The sample a trace shows at `column`, or nil when its ring does not
    /// reach that far back.
    ///
    /// A non-finite value is *not a sample*, and this is the one choke point
    /// every reader goes through — the marker dot, the scrub readout, and its
    /// `Int` conversion, which would trap on one. Unreachable through JSON,
    /// which cannot carry a NaN at all; kept for the same reason
    /// `ObservedStats.isPresentable` keeps its finiteness check, which is the
    /// in-process provider that replaces the subprocess, where these numbers
    /// arrive from a division rather than from a parsed document.
    static func sample(_ t: SparkTrace, at column: Int, span: Int) -> Double? {
        let i = t.values.count - 1 - (span - column)
        guard t.values.indices.contains(i), t.values[i].isFinite else { return nil }
        return t.values[i]
    }

    /// The mean of the samples a trace carries, or nil when it carries none.
    ///
    /// Finite samples only, on the same grounds as `sample` and for a sharper
    /// reason: one infinity does not merely render badly in a sum, it takes the
    /// whole average with it. Nil rather than 0 for a trace with nothing finite
    /// in it, so a caller can tell "nothing to say" from "the link moved no
    /// data", which are different facts.
    ///
    /// Zeros count. For ping and power a zero means *not measured* and the Go
    /// side drops it (`nonzeroMean`, `meanPositive`); for throughput a zero is a
    /// real second in which nothing moved, and excluding those would turn the
    /// figure into "mean while busy" — a number about traffic shape presented as
    /// one about the window.
    static func mean(_ t: SparkTrace) -> Double? {
        var sum = 0.0, n = 0
        for v in t.values where v.isFinite { sum += v; n += 1 }
        return n > 0 ? sum / Double(n) : nil
    }

    /// The column nearest a horizontal position, clamped to the chart.
    static func column(atX x: CGFloat, width: CGFloat, span: Int) -> Int {
        guard span > 0, width > 0 else { return 0 }
        let c = (x / width * CGFloat(span)).rounded()
        return min(span, max(0, Int(c)))
    }

    var body: some View {
        let span = Self.span(traces)
        let bounds = self.bounds
        GeometryReader { geo in
            ZStack {
                ForEach(traces.indices, id: \.self) { i in
                    trace(traces[i], in: geo.size, span: span, bounds: bounds)
                }
                if let marker, span > 0 {
                    markerLayer(marker, in: geo.size, span: span, bounds: bounds)
                }
            }
        }
    }

    /// The shared vertical range. Every trace is measured against this, which
    /// is only meaningful because the traces a row combines share a unit.
    /// Non-finite values are excluded rather than clamped: one NaN in the range
    /// makes every coordinate derived from it NaN, which is a whole chart of
    /// invalid geometry from a single bad sample.
    private var bounds: (min: Double, max: Double) {
        let all = traces.flatMap(\.values).filter(\.isFinite)
        guard let mn = all.min(), let mx = all.max() else { return (0, 1) }
        // `min(0, mn)` rather than a flat 0: pinning the floor above a value
        // would draw it below the frame, which is a worse failure than a
        // baseline that is not quite zero.
        return baseline == .zero ? (Swift.min(0, mn), mx) : (mn, mx)
    }

    @ViewBuilder
    private func trace(_ t: SparkTrace, in size: CGSize, span: Int, bounds: (min: Double, max: Double)) -> some View {
        let pts = points(t, in: size, span: span, bounds: bounds)
        if pts.count > 1 {
            ZStack {
                if fill, t.filled {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [t.color.opacity(t.fillOpacity), t.color.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                }
                Path { p in
                    for (i, pt) in pts.enumerated() {
                        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                    }
                }
                .stroke(t.color, style: StrokeStyle(lineWidth: t.width ?? lineWidth,
                                                    lineCap: .round, lineJoin: .round))
            }
        }
    }

    /// The scrub rule, plus a dot on each trace that has a sample there.
    private func markerLayer(_ marked: Int, in size: CGSize, span: Int, bounds: (min: Double, max: Double)) -> some View {
        // Clamped, because the column outlives the span it was measured
        // against: a poll landing mid-drag can hand back a shorter ring, and an
        // unclamped rule would then be drawn outside the chart, over the
        // trailing figure that describes it.
        let column = min(span, max(0, marked))
        let x = CGFloat(column) / CGFloat(span) * size.width
        return ZStack {
            Path { p in
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: size.height))
            }
            .stroke(DW.text.opacity(0.3), lineWidth: 1)
            ForEach(traces.indices, id: \.self) { i in
                if let v = Self.sample(traces[i], at: column, span: span) {
                    Circle()
                        .fill(traces[i].color)
                        .frame(width: 5, height: 5)
                        .position(x: x, y: y(v, in: size, bounds: bounds))
                }
            }
        }
    }

    private func points(_ t: SparkTrace, in size: CGSize, span: Int, bounds: (min: Double, max: Double)) -> [CGPoint] {
        guard t.values.count > 1, span > 0 else { return [] }
        let stepX = size.width / CGFloat(span)
        let first = span - (t.values.count - 1)
        // A non-finite sample is skipped, not plotted at some substitute
        // height: the line bridges the gap, which is what a sparkline already
        // does for a second the dish never recorded.
        return t.values.enumerated().compactMap { i, v in
            guard v.isFinite else { return nil }
            return CGPoint(x: CGFloat(first + i) * stepX, y: y(v, in: size, bounds: bounds))
        }
    }

    private func y(_ v: Double, in size: CGSize, bounds: (min: Double, max: Double)) -> CGFloat {
        let rng = max(bounds.max - bounds.min, 0.0001)
        let t = (v - bounds.min) / rng
        return size.height - Self.pad - CGFloat(t) * (size.height - 2 * Self.pad)
    }
}

// MARK: - Signal gauge

/// Circular score gauge — a true stroked arc (no annulus seam) filling to
/// `score`, over a neutral track, with the number + label in the well.
struct SignalGauge: View {
    var score: Int
    var size: CGFloat = 78

    var body: some View {
        let frac = Double(min(100, max(0, score))) / 100
        let color = DW.scoreColor(score)
        let lw = size * 0.09
        ZStack {
            Circle()
                .stroke(DW.text.opacity(0.09), lineWidth: lw)
            Circle()
                .trim(from: 0, to: frac)
                .stroke(color, style: StrokeStyle(lineWidth: lw, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 3) {
                Text("\(score)")
                    .font(.system(size: size * 0.31, weight: .bold)).monospacedDigit()
                    .foregroundStyle(DW.text)
                Text("LINK")
                    .font(.system(size: size * 0.11, weight: .semibold)).tracking(1.4)
                    .foregroundStyle(DW.textA(0.45))
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Link health")
        .accessibilityValue("\(score) out of 100")
    }
}

// MARK: - Status dot

struct StatusDot: View {
    var color: Color
    var size: CGFloat = 9
    var pulse: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = true

    private var animating: Bool { pulse && !reduceMotion }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: color.opacity(0.7), radius: size * 0.6)
            .opacity(animating && on ? 1 : (animating ? 0.35 : 1))
            .animation(animating ? .easeInOut(duration: 1.2).repeatForever(autoreverses: true) : nil, value: on)
            .onAppear { if animating { on.toggle() } }
    }
}

// MARK: - Signal bars glyph (icon + popover header)

struct SignalBars: View {
    var color: Color = DW.cyan
    var height: CGFloat = 13
    var barWidth: CGFloat = 2.5
    /// 0–1 fraction of bars lit; remaining drawn faint.
    var fraction: Double = 0.78
    var bars: Int = 4

    /// How many bars this fraction lights. Exposed because the menu-bar glyph
    /// cache has to key on what is *drawn*: the bar count is the only thing the
    /// score affects here, and any key coarser or finer than it is wrong in one
    /// direction or the other.
    ///
    /// Zero lit bars is reserved for a score of 0, which means no internet, so
    /// any score above that lights at least one.
    static func litBars(fraction: Double, bars: Int = 4) -> Int {
        guard fraction > 0 else { return 0 }
        return max(1, Int((Double(bars) * fraction).rounded()))
    }

    var body: some View {
        let lit = Self.litBars(fraction: fraction, bars: bars)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<bars, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < lit ? color : DW.text.opacity(0.28))
                    .frame(width: barWidth, height: barHeight(i))
            }
        }
        .frame(height: height)
    }

    private func barHeight(_ i: Int) -> CGFloat {
        let t = CGFloat(i + 1) / CGFloat(bars)
        return height * (0.38 + 0.62 * t)
    }
}

// MARK: - Section label

struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold)).tracking(0.6)
            .foregroundStyle(DW.textA(0.42))
    }
}

// MARK: - Pills / buttons

struct DWButton: View {
    var title: String
    var prominent: Bool = false
    /// Red variant, for the one action in this app that costs something to get
    /// wrong. Never the sole carrier of that meaning — it only ever appears
    /// under a sentence naming the consequence — but next to a Cancel at
    /// 11.5 pt it is the difference between reading the pair and scanning it.
    var destructive: Bool = false
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: prominent || destructive ? .semibold : .medium))
                .foregroundStyle(foreground)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // Tinted rather than filled: a solid red block beside a grey Cancel reads
    // as the default action, and this one should never be the easy press.
    private var foreground: Color {
        if destructive { return DW.red }
        return prominent ? Color(hex: 0x04121B) : DW.text
    }

    private var background: Color {
        if destructive { return DW.red.opacity(0.16) }
        return prominent ? DW.cyan : Color.white.opacity(0.08)
    }
}

/// A two-button confirmation, drawn *inside* the panel.
///
/// This exists because the obvious alternatives do not work here. `.sheet`,
/// `.alert` and `.confirmationDialog` all present AppKit-owned windows, and
/// `MenuBarExtra(.window)` is non-activating: those windows never become key,
/// so their buttons never receive a press, while the click that was aimed at
/// them makes the panel resign key and close. The failure is quiet and
/// asymmetric — a cancel button looks like it worked, because dismissal is
/// already the cancel outcome — which is how the reboot confirmation shipped
/// inert. PopoverView documents the same rule for `.sheet`.
///
/// So: panel content, plain SwiftUI buttons, clickable for the same reason
/// every other control in the popover is.
///
/// A separate view rather than a private block in the popover so the render
/// harness can snapshot it. It sits behind `@State`, and a state-gated view is
/// one no screenshot would otherwise ever show.
struct ConfirmStrip: View {
    var title: String
    /// The consequence, not a restatement of the verb. It is the reason the
    /// action is two steps instead of one.
    var message: String
    var confirmTitle: String
    var onCancel: () -> Void = {}
    var onConfirm: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(message)
                .font(.system(size: 11.5)).foregroundStyle(DW.textA(0.65))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 7) {
                Spacer(minLength: 0)
                DWButton(title: "Cancel", action: onCancel)
                DWButton(title: confirmTitle, destructive: true, action: onConfirm)
            }
            .padding(.top, 1)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(DW.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9)
            .strokeBorder(DW.red.opacity(0.28), lineWidth: 0.5))
    }
}

/// Top radial glow used at the top of popovers.
struct TopGlow: View {
    var color: Color
    var height: CGFloat = 80
    var body: some View {
        RadialGradient(colors: [color.opacity(0.16), .clear],
                       center: .top, startRadius: 0, endRadius: height * 1.6)
            .frame(height: height)
            .frame(maxWidth: .infinity, alignment: .top)
            .allowsHitTesting(false)
    }
}

// MARK: - Sky plot

/// Where the dish is looking, drawn as the sky seen from underneath it.
///
/// Azimuth and elevation are the panel's most mistakable pair. As two numbers
/// in a list they sit directly under a GPS row and read as a position — the
/// question "are you sure that gps is azi and elevation?" is the evidence, and
/// it is a reasonable reading of `-176° / 77°` when nothing on screen says
/// otherwise. A picture cannot be misread that way: a dot inside a compass
/// ring is obviously a *direction*, and no one mistakes it for a coordinate.
///
/// The projection is the standard sky plot, chosen because it makes the common
/// case legible rather than because it is pretty: elevation runs from the
/// horizon at the rim to the zenith at the centre, so a dish doing its job —
/// which means pointing steeply up — parks near the middle, and a low, awkward
/// aim falls visibly outward. North is up and east is right, the orientation
/// every compass rose uses.
///
/// Deliberately not a dial or a pair of bars. Those would restate the numbers
/// in a second visual encoding; this adds the thing the numbers cannot show,
/// which is the two angles *together* as one direction in the sky.
struct SkyPlot: View {
    /// Boresight azimuth in degrees. Any range is fine — the dish reports
    /// −180…180 and a compass wants 0…360, so this normalises rather than
    /// trusting the caller.
    var azimuthDeg: Double
    /// Boresight elevation in degrees, 0 (horizon) to 90 (straight up).
    var elevationDeg: Double
    var size: CGFloat = 96

    /// Compass bearing, 0..<360. `-176°` and `184°` are the same direction and
    /// must land on the same pixel.
    private var bearing: Double {
        let b = azimuthDeg.truncatingRemainder(dividingBy: 360)
        return b < 0 ? b + 360 : b
    }

    /// Clamped: the rim is the horizon. A dish reporting a negative elevation
    /// is pointing into the ground, which is a reading worth showing at the
    /// edge rather than off the edge.
    private var elevation: Double { min(90, max(0, elevationDeg)) }

    /// Distance from centre, 0 at the zenith and 1 at the horizon.
    private var radiusFrac: Double { 1 - elevation / 90 }

    var body: some View {
        let r = size / 2
        let markerR = r * 0.86   // leave the compass letters their own ring
        // Screen coordinates: bearing 0 is up, and bearing increases clockwise
        // (east is right), which is the opposite handedness to the maths.
        let theta = (bearing - 90) * .pi / 180
        let dot = CGPoint(x: r + cos(theta) * markerR * radiusFrac,
                          y: r + sin(theta) * markerR * radiusFrac)

        ZStack {
            // Horizon, then the 30° and 60° elevation rings. Three rings is
            // enough to read a position off; more turns the plot into a target.
            ForEach([1.0, 2.0 / 3.0, 1.0 / 3.0], id: \.self) { frac in
                Circle()
                    .stroke(DW.text.opacity(frac == 1.0 ? 0.22 : 0.11), lineWidth: 1)
                    .frame(width: markerR * 2 * frac, height: markerR * 2 * frac)
            }
            // Cardinal ticks, not a full rose: four letters is the most this
            // can carry at 96 pt and still leave the dot the brightest thing.
            //
            // Offset per letter rather than one offset spun by `rotationEffect`.
            // The rotation is the tidier expression and it is wrong: it turns
            // the glyph as well as its position, so E rendered lying on its
            // side (indistinguishable from a lower-case m), S upside down, and
            // only N — the one at zero degrees — came out right.
            ForEach(Array(["N", "E", "S", "W"].enumerated()), id: \.offset) { i, label in
                let d = r * 0.95
                let offsets: [CGSize] = [CGSize(width: 0, height: -d), CGSize(width: d, height: 0),
                                         CGSize(width: 0, height: d), CGSize(width: -d, height: 0)]
                Text(label)
                    .font(.system(size: size * 0.1, weight: .semibold))
                    .foregroundStyle(DW.textA(0.4))
                    .offset(offsets[i])
            }
            // The beam, as a soft halo rather than a hard cone: the dish's
            // actual beamwidth is not on the wire, so any drawn angle would be
            // invented. A glow says "roughly here" without claiming a width.
            Circle()
                .fill(DW.cyan.opacity(0.18))
                .frame(width: size * 0.22, height: size * 0.22)
                .position(dot)
                .blur(radius: size * 0.045)
            Circle()
                .fill(DW.cyan)
                .frame(width: size * 0.085, height: size * 0.085)
                .position(dot)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Aim")
        .accessibilityValue("bearing \(Int(bearing.rounded())) degrees, \(Int(elevation.rounded())) degrees above the horizon")
    }
}
