import SwiftUI

/// Who is using the internet: the devices on the Starlink router, a share bar, and
/// totals since counting began. Collapsed by default, because the panel is already
/// tall and this answers an occasional question rather than a constant one.
///
/// Only what the router can see. Everything behind a second router is one row,
/// which the footnote says whenever a wired device is present.
struct DevicesSection: View {
    var report: DeviceReport
    @Binding var expanded: Bool

    /// Colours by position in the bar, with grey for "everyone else" and for rows
    /// the bar leaves out.
    private static let palette: [Color] = [DW.down, DW.up, DW.cyan, DW.amber]
    private static let neutral = DW.textA(0.25)

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text("Devices \(report.devices.filter(\.online).count)")
                        .foregroundStyle(DW.textA(0.6))
                    if !expanded, let top = report.busiest {
                        Text("\(top.label) · \(top.rateText)")
                            .foregroundStyle(DW.textA(0.42))
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(DW.textA(0.35))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
                .font(.system(size: 11.5)).monospacedDigit()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 9) {
                    if let share = report.share { bar(share) }
                    ForEach(report.devices) { row($0) }
                    Text(footnote)
                        .font(.system(size: 11)).foregroundStyle(DW.textA(0.45))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func bar(_ share: DeviceShare) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { g in
                let gaps = CGFloat(share.segments.count - 1) * 2
                HStack(spacing: 2) {
                    ForEach(Array(share.segments.enumerated()), id: \.offset) { i, s in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(s.id == nil ? Self.neutral : Self.palette[i % Self.palette.count])
                            .frame(width: max(2, (g.size.width - gaps) * s.fraction))
                    }
                }
            }
            .frame(height: 6)
            Text(share.isLive ? "Share of download now" : "Share of download \(sinceText)")
                .font(.system(size: 10.5)).foregroundStyle(DW.textA(0.42))
        }
    }

    private func row(_ d: DeviceRow) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(color(d)).frame(width: 7, height: 7)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(d.label)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1).truncationMode(.middle)
                    if !d.macHint.isEmpty {
                        Text(d.macHint)
                            .font(.system(size: 10.5)).monospacedDigit()
                            .foregroundStyle(DW.textA(0.42))
                            .lineLimit(1).fixedSize()
                    }
                    Spacer(minLength: 4)
                    Text(d.rateText)
                        .font(.system(size: 11.5)).monospacedDigit()
                        .foregroundStyle(DW.textA(d.isActive ? 0.8 : 0.42))
                        .lineLimit(1).fixedSize()
                }
                Text(detail(d))
                    .font(.system(size: 11)).monospacedDigit()
                    .foregroundStyle(DW.textA(0.45))
                    .lineLimit(1)
            }
        }
        .opacity(d.online ? 1 : 0.55)
    }

    private func color(_ d: DeviceRow) -> Color {
        guard let i = report.share?.segments.firstIndex(where: { $0.id == d.id }) else {
            return Self.neutral
        }
        return Self.palette[i % Self.palette.count]
    }

    private func detail(_ d: DeviceRow) -> String {
        let mark = d.approx ? "~" : ""
        let totals = "\(mark)\(ConnectedPopover.bytes(d.downBytes)) ↓ · \(mark)\(ConnectedPopover.bytes(d.upBytes)) ↑"
        return d.linkLabel.isEmpty ? totals : "\(d.linkLabel) · \(totals)"
    }

    private var sinceText: String {
        "since " + Date(timeIntervalSince1970: TimeInterval(report.since))
            .formatted(.dateTime.month(.abbreviated).day())
    }

    private var footnote: String {
        var parts = ["Totals \(sinceText)."]
        if report.hasWired { parts.append("Devices behind another router count as one.") }
        if report.hasApprox { parts.append("~ is the router's rough figure and can be well off.") }
        return parts.joined(separator: " ")
    }
}
