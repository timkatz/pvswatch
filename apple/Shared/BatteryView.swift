import Charts
import SwiftUI

// The SunVault screen, sized to the window: a drawing of the Hub+ and
// battery cabinets, the numbers, the mode and the backup reserve. The
// last 24 h and each unit are one tap away. All from /api/v1/battery.
struct BatteryView: View {
    @Environment(Store.self) private var store
    @State private var details = false

    var body: some View {
        GeometryReader { g in
            if let d = store.battery, details {
                BatteryDetails(doc: d) { details = false }
            } else if let d = store.battery {
                Group {
                    if g.size.width >= 700 { wide(d, g.size) } else { narrow(d) }
                }
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
                .frame(maxWidth: 1100)
                .frame(width: g.size.width, height: g.size.height)
            } else {
                EmptyState().frame(width: g.size.width, height: g.size.height)
            }
        }
        .background(Theme.bg)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    // One column, nothing to scroll: the drawing takes the spare height.
    private func narrow(_ d: BatteryDoc) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SunVaultIllustration(doc: d).frame(maxWidth: 560).frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(minHeight: 120)
            Summary(doc: d, sides: store.now?.houseSides)
                .environment(\.statTileHeight, 62).environment(\.tileMinWidth, 96)
            ModeCards(doc: d)
            ReserveCard(doc: d, compact: true)
            DetailsLink(doc: d, showing: $details)
        }
    }

    // Drawing (and the day, when it's tall enough) left; controls right.
    private func wide(_ d: BatteryDoc, _ size: CGSize) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 10) {
                Card { SunVaultIllustration(doc: d).frame(maxWidth: 560).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    .frame(maxHeight: .infinity)
                if size.height >= 640, !d.day.isEmpty { DayCharts(doc: d) }
            }
            VStack(alignment: .leading, spacing: 10) {
                Summary(doc: d, sides: store.now?.houseSides)
                    .environment(\.statTileHeight, 66).environment(\.tileMinWidth, 96)
                ModeCards(doc: d, forceCompact: true)
                ReserveCard(doc: d, compact: size.height < 600)
                DetailsLink(doc: d, showing: $details)
                Spacer(minLength: 0)
            }
            .frame(width: min(400, max(300, size.width * 0.4)))
        }
    }
}

// Opens the last 24 hours and each unit's numbers: pushed on iPhone, shown
// in place on the Mac (its window has no navigation bar).
private struct DetailsLink: View {
    let doc: BatteryDoc
    @Binding var showing: Bool
    var body: some View {
        #if os(iOS)
        NavigationLink { BatteryDetails(doc: doc).navigationTitle("SunVault details") } label: { label }
            .buttonStyle(.plain)
        #else
        Button { showing = true } label: { label }.buttonStyle(.plain)
        #endif
    }
    private var label: some View {
        HStack(spacing: 12) {
            Image(systemName: "chart.bar.xaxis").foregroundStyle(Theme.dim).frame(width: 24)
            Text("Last 24 hours & units").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.dim.opacity(0.7))
        }
        .padding(.horizontal, 14).frame(height: 46)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius))
        .contentShape(Rectangle())
    }
}

private struct BatteryDetails: View {
    let doc: BatteryDoc
    var back: (() -> Void)?
    var body: some View {
        Page {
            if let back {
                Button(action: back) {
                    Label("SunVault", systemImage: "chevron.left").font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(Theme.card, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            if !doc.day.isEmpty { DayCharts(doc: doc) }
            UnitsCard(doc: doc)
        }
    }
}

// The real boxes on the wall, left to right: the PVS gateway, the Hub+, and
// one SunVault cabinet per unit. All are pale grey enclosures with a darker
// band and a slim status light near the top. Each cabinet carries a charge
// gauge with the reserve line; arrows show which way energy is moving.
private struct SunVaultIllustration: View {
    let doc: BatteryDoc
    @State private var flow: CGFloat = 0

    var body: some View {
        let b = doc.battery
        let units = doc.units.isEmpty ? [nil] : doc.units.map(Optional.some)
        let state = b?.state ?? "idle"
        let gridColor = doc.gridState.kind == "backup" ? Theme.red : doc.gridState.kind == "on_grid" ? Theme.green : Theme.dim
        GeometryReader { g in
            // Real proportions (a SunVault cabinet is about 26 in wide by 63 in
            // tall), scaled to fit; never stretched to fill the card.
            let showPvs = g.size.width >= 380 + CGFloat(units.count) * 40
            let side: CGFloat = showPvs ? 190 : 130
            let maxW = min(150, (g.size.width - side) / CGFloat(units.count) - 14)
            let shellH = max(60, min(g.size.height - 38, maxW / 0.42))
            let unitW = shellH * 0.42
            let hubH = shellH * 0.5, pvsH = shellH * 0.27
            HStack(alignment: .bottom, spacing: 14) {
                if showPvs {
                    Enclosure(label: "PVS", sub: "gateway", light: Theme.blue)
                        .frame(width: max(30, pvsH * 0.62), height: pvsH + 38)
                        .padding(.bottom, shellH * 0.36)
                }
                Enclosure(label: "Hub+", sub: doc.gridState.kind == "backup" ? "backup" : doc.gridState.kind == "on_grid" ? "on grid" : "unknown",
                          light: gridColor)
                    .frame(width: max(40, hubH * 0.56), height: hubH + 38)
                    .padding(.bottom, shellH * 0.25)
                FlowArrows(state: state, phase: flow)
                    .frame(width: 34, height: shellH + 38)
                ForEach(Array(units.enumerated()), id: \.offset) { i, u in
                    Cabinet(soc: u?.soc ?? b?.soc ?? 0, reserve: doc.reserve.value, state: state,
                            label: units.count > 1 ? "Unit \(i + 1)" : "SunVault",
                            sub: u.map { "\(Fmt.kw($0.kw)) · \($0.tempC.map { "\(Int($0))°C" } ?? "")" })
                        .frame(width: unitW, height: shellH + 38)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { flow = 1 } }
    }
}

// The shared look of the wall boxes: pale body, darker band, status light.
private struct Shell: View {
    let light: Color
    var body: some View {
        GeometryReader { g in
            let r = min(12, g.size.width * 0.16)
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: r)
                    .fill(LinearGradient(colors: [Color(hex: 0xD9DCE1), Color(hex: 0xB4B8BF)], startPoint: .top, endPoint: .bottom))
                // Status light, in the pale cap above the band.
                Capsule().fill(Color(hex: 0x2A2C30)).frame(width: g.size.width * 0.34, height: 5)
                    .overlay(Capsule().fill(light).frame(width: g.size.width * 0.2, height: 2.5).shadow(color: light, radius: 3))
                    .padding(.top, max(6, g.size.height * 0.045))
                Rectangle().fill(Color(hex: 0x8B9098))
                    .frame(height: max(10, g.size.height * 0.085))
                    .padding(.top, max(16, g.size.height * 0.11))
            }
            .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
        }
    }
}

private struct Enclosure: View {
    let label: String
    let sub: String
    let light: Color
    var body: some View {
        VStack(spacing: 5) {
            Shell(light: light)
            Text(label).font(.caption.weight(.semibold)).lineLimit(1).fixedSize()
            Text(sub).font(.caption2).foregroundStyle(Theme.dim).lineLimit(1).fixedSize()
        }
    }
}

private struct Cabinet: View {
    let soc: Double
    let reserve: Double?
    let state: String
    let label: String
    let sub: String?

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { g in
                let h = g.size.height
                // The gauge sits in the body, below the band.
                let top = max(34, h * 0.24), inner = max(10, h - top - 12)
                ZStack(alignment: .bottom) {
                    Shell(light: state == "idle" ? Theme.dim : fillColor)
                    RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x1A1B1E))
                        .frame(height: inner).padding(.horizontal, 10).padding(.bottom, 10)
                    RoundedRectangle(cornerRadius: 5)
                        .fill(LinearGradient(colors: [fillColor, fillColor.opacity(0.6)], startPoint: .bottom, endPoint: .top))
                        .frame(height: max(3, (inner - 6) * min(1, max(0, soc))))
                        .padding(.horizontal, 13).padding(.bottom, 13)
                        .animation(.easeInOut(duration: 0.8), value: soc)
                    if let r = reserve, r > 0 {
                        VStack(spacing: 1) {
                            // Short cabinets: just the line, so it doesn't sit on the percentage.
                            if h >= 150 { Text("reserve \(Int((r * 100).rounded()))%").font(.system(size: 8, weight: .semibold)).foregroundStyle(.white.opacity(0.85)) }
                            Rectangle().fill(.white.opacity(0.85)).frame(height: 1.5).padding(.horizontal, 10)
                        }
                        .padding(.bottom, 13 + (inner - 6) * r - 1)
                    }
                    Text(Fmt.pct(soc)).font(.system(size: min(22, max(13, inner * 0.3)), weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 3)
                        .padding(.bottom, 10 + inner / 2 - 11)
                }
            }
            Text(label).font(.caption.weight(.semibold)).lineLimit(1)
            Text(sub ?? " ").font(.caption2).foregroundStyle(Theme.dim).lineLimit(1)
        }
    }

    private var fillColor: Color { soc < 0.2 ? Theme.red : soc < 0.5 ? Theme.accent : Theme.green }
}

private struct FlowArrows: View {
    let state: String
    let phase: CGFloat
    var body: some View {
        let charging = state == "charging", active = state != "idle"
        HStack(spacing: 2) {
            ForEach(0..<3) { i in
                Image(systemName: charging ? "chevron.right" : "chevron.left")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(active ? (charging ? Theme.green : Theme.accent) : Theme.border)
                    .opacity(active ? 0.35 + 0.65 * Double((phase * 3 + CGFloat(charging ? i : 2 - i)).truncatingRemainder(dividingBy: 3) / 2) : 1)
            }
        }
    }
}

private struct Summary: View {
    let doc: BatteryDoc
    let sides: Now.HouseSides?
    var body: some View {
        let b = doc.battery
        TileGrid(wide: sides == nil ? 3 : 4) {
            StatTile(label: "Charge", value: Fmt.pct(b?.soc),
                     sub: b.map { $0.stale ? "last reading \(Fmt.time($0.fetchedAt))" : "updated \(Fmt.time($0.fetchedAt))" })
            StatTile(label: b?.state == "charging" ? "↓ Charging" : b?.state == "discharging" ? "↑ Discharging" : "· Idle",
                     value: Fmt.kw(b?.kw), sub: source(b))
            StatTile(label: "Backup time", value: Fmt.backup(b?.backupMin), sub: "at current load")
            if let s = sides {
                StatTile(label: "House sides", value: String(format: "%.1f · %.1f kW", s.l1Kw, s.l2Kw),
                         sub: s.balanced ? "balanced" : String(format: "uneven by %.1f kW · battery covers ~%.1f kW", s.gapKw, s.batteryCoverKw))
            }
        }
    }

    private func source(_ b: Now.Battery?) -> String {
        guard let b else { return " " }
        switch b.state {
        case "charging": return ["solar": "storing solar", "solar+grid": "from solar + grid", "grid": "from grid"][b.chargeSource ?? ""] ?? " "
        case "discharging": return "powering home"
        default: return "standby"
        }
    }
}

struct ModeCards: View {
    @Environment(Store.self) private var store
    let doc: BatteryDoc
    // Cards need ~240 pt each for their descriptions; below that, the picker.
    /// A side column: always the three buttons.
    var forceCompact = false
    @State private var width: CGFloat = 0
    private var compact: Bool { forceCompact || (width > 0 && width < 740) }

    var body: some View {
        SectionHead(title: "Battery mode", trailing: store.modeMessage)
        Group { if compact { picker } else { cards } }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    // Narrow screens (folded Duo): three buttons, the chosen mode explained below.
    private var picker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(doc.mode.options, id: \.self) { o in
                    let on = doc.mode.value == o.value
                    Button {
                        if !on { Task { await store.setBatteryMode(o.value, label: o.label) } }
                    } label: {
                        Text(o.label).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(on ? Theme.tint : Theme.card, in: Capsule())
                            .foregroundStyle(on ? Color.black : Theme.text)
                    }
                    .buttonStyle(.plain)
                    .disabled(store.modeBusy)
                }
            }
            if let sel = doc.mode.options.first(where: { $0.value == doc.mode.value }) {
                Text(sel.description).font(.caption).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var cards: some View {
        TileGrid(wide: 3) {
            ForEach(doc.mode.options, id: \.self) { o in
                let on = doc.mode.value == o.value
                Button {
                    // The current mode isn't disabled (that greys it out); a tap just does nothing.
                    if !on { Task { await store.setBatteryMode(o.value, label: o.label) } }
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: on ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(on ? Theme.tint : Theme.dim).font(.title3)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(o.label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                            Text(o.description).font(.caption).foregroundStyle(Theme.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 84, maxHeight: 84, alignment: .topLeading)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(on ? Theme.tint : Theme.border, lineWidth: on ? 1.5 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.modeBusy)
            }
        }
    }
}

struct ReserveCard: View {
    @Environment(Store.self) private var store
    let doc: BatteryDoc
    /// Fit-to-screen layouts: no explanation under the slider.
    var compact = false
    @State private var draft: Double?

    var body: some View {
        let current = (doc.reserve.value ?? 0) * 100
        let value = draft ?? current
        Card(title: compact ? nil : "Backup reserve", trailing: compact ? nil : store.reserveMessage) {
            HStack(alignment: .firstTextBaseline) {
                if compact {
                    // One row: label, what it's for (or the last result), and the number.
                    CardLabel("Backup reserve")
                    Text(store.reserveMessage ?? "kept for outages").font(.caption).foregroundStyle(Theme.dim).lineLimit(1)
                    Spacer()
                    Text("\(Int(value.rounded()))%").font(.system(size: 20, weight: .medium)).monospacedDigit()
                } else {
                    Text("\(Int(value.rounded()))%").font(.system(size: 26, weight: .medium))
                    Text("kept for outages").font(.caption).foregroundStyle(Theme.dim)
                    Spacer()
                }
                if let draft, Int(draft.rounded()) != Int(current.rounded()) {
                    Button("Set \(Int(draft.rounded()))%") {
                        Task { await store.setReserve(pct: Int(draft.rounded())); self.draft = nil }
                    }
                    .buttonStyle(.borderedProminent).tint(Theme.tint).foregroundStyle(.black)
                    .controlSize(compact ? .small : .regular)
                    .disabled(store.reserveBusy)
                }
            }
            Slider(value: Binding(get: { value }, set: { draft = $0 }),
                   in: doc.reserve.min * 100...doc.reserve.max * 100, step: 5)
            if !compact {
                Text("In Self-Supply and Cost Savings the battery stops discharging at this level, so it's there when the grid goes down.")
                    .font(.caption).foregroundStyle(Theme.dim)
            }
        }
    }
}

private struct DayCharts: View {
    let doc: BatteryDoc
    @State private var sel: Date?
    var body: some View {
        let hit = nearest(doc.day, to: sel, by: \.date)
        Card(title: "Last 24 hours") {
            Chart {
                ForEach(doc.day.filter { $0.soc != nil }) { p in
                    AreaMark(x: .value("t", p.date), y: .value("%", (p.soc ?? 0) * 100))
                        .foregroundStyle(Theme.green.opacity(0.22))
                    LineMark(x: .value("t", p.date), y: .value("%", (p.soc ?? 0) * 100))
                        .foregroundStyle(Theme.green)
                }
                if let r = doc.reserve.value {
                    RuleMark(y: .value("reserve", r * 100))
                        .foregroundStyle(Theme.accent).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                if let p = hit {
                    RuleMark(x: .value("t", p.date)).foregroundStyle(Theme.dim.opacity(0.6))
                        .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            ChartTip(title: p.date.tipLabel, rows: [
                                ("Charge", Fmt.pct(p.soc), Theme.green),
                                ("Battery", flowText(p.kw, plus: "discharging", minus: "charging"), (p.kw ?? 0) < 0 ? Theme.green : Theme.accent),
                            ])
                        }
                }
            }
            .chartXSelection(value: $sel)
            .chartYScale(domain: 0...100)
            .chartYAxisLabel("charge %")
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour()) } }
            .frame(height: 130)
            Chart {
                ForEach(doc.day.filter { $0.kw != nil }) { p in
                    BarMark(x: .value("t", p.date), y: .value("kW", -(p.kw ?? 0)))
                        .foregroundStyle((p.kw ?? 0) < 0 ? Theme.green : Theme.accent)
                }
                if let p = hit { RuleMark(x: .value("t", p.date)).foregroundStyle(Theme.dim.opacity(0.6)) }
            }
            .chartXSelection(value: $sel)
            .chartYAxisLabel("kW  (+ charging)")
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour()) } }
            .frame(height: 110)
        }
    }
}

private struct UnitsCard: View {
    let doc: BatteryDoc
    var body: some View {
        if !doc.units.isEmpty {
            SectionHead(title: "Units")
            TileGrid(wide: 2) {
                ForEach(Array(doc.units.enumerated()), id: \.offset) { i, u in
                    Card(title: "Unit \(i + 1)", trailing: u.serial.map { String($0.suffix(6)) }) {
                        Row("Charge", Fmt.pct(u.soc))
                        Row("Power", Fmt.kw(u.kw))
                        Row("Health", u.health.map { Fmt.pct($0) } ?? "not reported")
                        Row("Cell / inverter temp", "\(u.tempC.map { "\(Int($0))°C" } ?? "—") / \(u.inverterTempC.map { "\(Int($0))°C" } ?? "—")")
                        Row("Voltage", u.voltage.map { String(format: "%.1f V", $0) })
                        Row("Limits (charge / discharge)", "\(Fmt.kw(u.chargeLimitKw)) / \(Fmt.kw(u.dischargeLimitKw))")
                        Row("Lifetime in / out", "\(Fmt.kwh(u.chargedKwh)) / \(Fmt.kwh(u.dischargedKwh))")
                    }
                }
            }
            if let rt = doc.lifetime.roundTripPct {
                Card(title: "Lifetime") {
                    Row("Charged", Fmt.kwh(doc.lifetime.chargedKwh))
                    Row("Discharged", Fmt.kwh(doc.lifetime.dischargedKwh))
                    Row("Round trip", String(format: "%.0f%%", rt))
                }
            }
        }
    }
}
