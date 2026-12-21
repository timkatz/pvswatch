import SceneKit
import SwiftUI

extension EnvironmentValues {
    /// Jumps to another section (the tab bar, sidebar or Duo detail leaf).
    @Entry var openSection: (AppSection) -> Void = { _ in }
}

// Now never scrolls: everything is sized to the screen, folded or open.
// The house takes whatever height is left after the fixed rows.
struct NowView: View {
    @Environment(Store.self) private var store

    var body: some View {
        GeometryReader { g in
            if let n = store.now {
                Group {
                    if g.size.width >= 700 { wide(n, g.size) }
                    // Side by side only when too short to stack (folded Duo in landscape).
                    else if g.size.width > g.size.height && g.size.height < 460 { short(n, g.size) }
                    else { narrow(n, g.size) }
                }
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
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

    // Folded Duo, open portrait, a Duo half: one column.
    private func narrow(_ n: Now, _ size: CGSize) -> some View {
        VStack(spacing: 10) {
            StatusStrip(now: n)
            HouseHero(now: n).frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(n.flow.headline).font(.footnote).foregroundStyle(Theme.dim)
                .lineLimit(2).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            // Rows need ~230 pt; a short leaf gets the one-line strip instead.
            if size.height >= 560 { TodayRows(now: n, t: store.today, y: store.yesterday) }
            else if let t = store.today { TodayStrip(t: t, y: store.yesterday) }
        }
    }

    // Small and wide (folded Duo in landscape): house left; status and today right.
    private func short(_ n: Now, _ size: CGSize) -> some View {
        HStack(alignment: .top, spacing: 12) {
            HouseHero(now: n).frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 8) {
                StatusStrip(now: n, compact: true)
                if let t = store.today { TodayGrid(t: t, y: store.yesterday, compact: true).frame(maxHeight: .infinity) } else { Spacer(minLength: 0) }
            }
            .frame(width: size.width * 0.42)
        }
    }

    // Open landscape, Mac: house left; status, today and the breakdown right.
    // What the right column shows depends on how tall the window is.
    private func wide(_ n: Now, _ size: CGSize) -> some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(spacing: 8) {
                HouseHero(now: n).frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(n.flow.headline).font(.footnote).foregroundStyle(Theme.dim).lineLimit(1)
            }
            VStack(spacing: 10) {
                StatusStrip(now: n, compact: size.height < 420)
                if size.height >= 420 {
                    TodayRows(now: n, t: store.today, y: store.yesterday)
                    if size.height >= 640 { Card { FlowLegend(now: n, compact: true) } }
                    Spacer(minLength: 0)
                } else if let t = store.today {
                    TodayGrid(t: t, y: store.yesterday, compact: true).frame(maxHeight: .infinity)
                } else { Spacer(minLength: 0) }
            }
            .frame(width: min(400, max(290, size.width * 0.36)))
        }
    }
}

// The house, with each power reading pinned to where it happens: solar on
// the back wing's roof, the battery behind the house, home at the front
// door, and the grid at the street. A dot runs along a reading's line while
// power is moving. Drag (or swipe) sideways to walk around the house.
struct HouseHero: View {
    let now: Now
    /// The orbit angle, kept between launches. 0.6 = front, a little from the left.
    @AppStorage("houseYaw") private var savedYaw = -0.6
    @State private var house = HouseScene(yaw: -0.6)
    @State private var dragStart: Double?
    @State private var coast: Task<Void, Never>?

    /// Light the model for a moment and the current weather.
    private func relight(_ date: Date) {
        // `-weather <kind>` launch argument (development) pins the weather.
        let pinned: String? = UserDefaults.standard.string(forKey: "weather")
        let kind: String = pinned ?? now.weather?.kind ?? "clear"
        let floors: [String: Double] = ["cloudy": 0.4, "overcast": 0.85, "fog": 0.9, "rain": 0.9, "storm": 1, "snow": 0.9]
        let live: Double = pinned == nil ? (now.weather?.cloudPct ?? 0) / 100 : 0
        HouseModel.light(house.scene, at: date, cloud: max(floors[kind] ?? 0, live), wet: kind)
    }
    /// Changes when the weather does, so the light is redone at once.
    private var weatherKey: String {
        let w = now.weather
        return (w?.kind ?? "") + String(Int((w?.cloudPct ?? 0) / 10))
    }
    private static let fade: [Gradient.Stop] = [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                                .init(color: .black, location: 0.9), .init(color: .clear, location: 1)]

    private struct Callout: Identifiable {
        let id: String
        let label: String
        let value: String
        let color: Color
        let point: SIMD3<Double>
        /// +1 = toward the house, −1 = away from it, 0 = nothing moving.
        let flow: Double
    }

    private var callouts: [Callout] {
        let b = now.battery
        let exporting = now.grid.direction == "exporting", balanced = now.grid.direction == "balanced"
        return [
            Callout(id: "solar", label: "SOLAR", value: Fmt.kw(now.solarKw), color: Theme.solar,
                    point: HouseModel.Anchor.solar, flow: now.solarKw > 0.01 ? 1 : 0),
            Callout(id: "battery", label: b?.soc == nil ? "BATTERY" : "BATTERY · \(Fmt.pct(b?.soc))", value: Fmt.kw(b?.kw),
                    color: Theme.battery, point: HouseModel.Anchor.battery,
                    flow: b?.state == "discharging" ? 1 : b?.state == "charging" ? -1 : 0),
            Callout(id: "grid", label: balanced ? "GRID" : "GRID · \(exporting ? "OUT" : "IN")",
                    value: balanced ? "0.00 kW" : Fmt.kw(now.grid.kw), color: exporting ? Theme.green : Theme.grid,
                    point: HouseModel.Anchor.grid, flow: balanced ? 0 : exporting ? -1 : 1),
            Callout(id: "home", label: "HOME", value: Fmt.kw(now.homeKw), color: Theme.home,
                    point: HouseModel.Anchor.home, flow: now.homeKw > 0.01 ? 1 : 0),
        ]
    }

    /// Power on the move, drawn on the house: each source's run to the
    /// home, with how much is flowing and which way.
    private var streams: [HouseModel.Stream] {
        let b = now.battery
        let exporting = now.grid.direction == "exporting", balanced = now.grid.direction == "balanced"
        let bat: Double = b?.state == "discharging" ? 1 : b?.state == "charging" ? -1 : 0
        func cg(_ c: Color) -> CGColor { c.resolve(in: EnvironmentValues()).cgColor }
        return [
            .init(id: "solar", route: HouseModel.Route.solar, color: cg(Theme.solar), kw: abs(now.solarKw), dir: now.solarKw > 0.01 ? 1 : 0),
            .init(id: "battery", route: HouseModel.Route.battery, color: cg(Theme.battery), kw: abs(b?.kw ?? 0), dir: bat),
            .init(id: "grid", route: HouseModel.Route.grid, color: cg(exporting ? Theme.green : Theme.grid), kw: abs(now.grid.kw),
                  dir: balanced ? 0 : exporting ? -1 : 1),
        ]
    }
    /// Changes when a stream's direction or size does, so they are redrawn.
    private var flowKey: String {
        streams.map { "\($0.id)\(Int($0.dir))\(Int(($0.kw * 4).rounded()))" }.joined() + (now.grid.direction)
    }

    /// Keep spinning after a flick, slowing to a stop.
    private func glide(_ velocity: Double) {
        coast?.cancel()
        coast = Task { @MainActor in
            var v = velocity
            while abs(v) > 0.02, !Task.isCancelled {
                house.yaw += v / 60
                v *= 0.94
                try? await Task.sleep(for: .milliseconds(16))
            }
            savedYaw = house.yaw
        }
    }

    var body: some View {
        GeometryReader { g in
            // A 4:3 stage; the lot stays inside it at every angle.
            let w = min(g.size.width, g.size.height * 4 / 3), h = w * 3 / 4
            let ox = (g.size.width - w) / 2, oy = (g.size.height - h) / 2
            let big = w >= 560
            let yaw = house.yaw
            // Each label goes above or below, whichever its spot is nearer;
            // then they're spread so no two sit on top of each other.
            let placed: [(c: Callout, a: CGPoint, above: Bool, x: CGFloat)] = {
                let pts = callouts.map { c -> (Callout, CGPoint) in
                    let p = HouseModel.project(c.point, yaw: yaw, size: CGSize(width: w, height: h))
                    return (c, CGPoint(x: ox + p.x, y: oy + p.y))
                }
                // Each reading keeps its row whatever the angle, so a number
                // never changes owner as the house turns: what makes power
                // above, what uses or trades it below.
                func row(_ ids: [String]) -> [(Callout, CGPoint)] { pts.filter { ids.contains($0.0.id) } }
                var out: [(c: Callout, a: CGPoint, above: Bool, x: CGFloat)] = []
                for (row, above) in [(row(["solar", "battery"]), true), (row(["home", "grid"]), false)] {
                    let r = row.sorted { $0.1.x < $1.1.x }
                    let gap: CGFloat = big ? 150 : 108
                    var xs = r.map { min(max($0.1.x, 50), g.size.width - 50) }
                    if xs.count == 2, xs[1] - xs[0] < gap {
                        let mid = min(max((xs[0] + xs[1]) / 2, 50 + gap / 2), g.size.width - 50 - gap / 2)
                        xs = [mid - gap / 2, mid + gap / 2]
                    }
                    for (i, e) in r.enumerated() { out.append((e.0, e.1, above, xs[i])) }
                }
                return out
            }()
            let topY = max(22, oy + h * 0.06), botY = min(g.size.height - 22, oy + h * 0.94)
            ZStack {
                SceneView(scene: house.scene, pointOfView: house.camera, options: [.rendersContinuously], preferredFramesPerSecond: 30,
                          antialiasingMode: .multisampling4X)
                    .frame(width: w, height: h)
                    // Soft edges, so the lot's corners melt away as it turns.
                    .mask(LinearGradient(stops: Self.fade, startPoint: .leading, endPoint: .trailing))
                    .mask(LinearGradient(stops: Self.fade, startPoint: .top, endPoint: .bottom))
                    .position(x: g.size.width / 2, y: g.size.height / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                // Sunshine coming down onto the array, and the home's glow.
                FlowLines(sun: now.solarKw > 0.01 && HouseModel.orbit.isSun ? {
                              let a = placed.first { $0.c.id == "solar" }?.a ?? .zero
                              let q = HouseModel.sunRayStart(yaw: yaw, to: CGPoint(x: a.x - ox, y: a.y - oy), size: CGSize(width: w, height: h))
                              return CGPoint(x: ox + q.x, y: oy + q.y)
                          }() : nil,
                          array: placed.first { $0.c.id == "solar" }?.a ?? .zero,
                          home: placed.first { $0.c.id == "home" }?.a ?? .zero,
                          solarKw: now.solarKw, homeKw: now.homeKw)
                ForEach(placed, id: \.c.id) { e in
                    let half: CGFloat = big ? 26 : 21
                    let y = e.above ? topY : botY
                    Leader(from: CGPoint(x: e.x, y: e.above ? y + half : y - half), to: e.a, color: e.c.color, flow: e.c.flow)
                    VStack(spacing: 1) {
                        let value = Text(e.c.value).font(.system(size: big ? 22 : 17, weight: .medium)).monospacedDigit()
                            .foregroundStyle(Theme.text)
                        // Top row: name above the number, so it stays on the dark part of the sky.
                        if !e.above { value }
                        HStack(spacing: 4) {
                            Circle().fill(e.c.color).frame(width: 6, height: 6)
                            Text(e.c.label).font(.system(size: big ? 10.5 : 9, weight: .semibold)).tracking(0.8)
                                .foregroundStyle(Theme.text.opacity(0.85))
                        }
                        if e.above { value }
                    }
                    .lineLimit(1).fixedSize()
                    .shadow(color: .black.opacity(0.9), radius: 4, y: 1)
                    .position(x: e.x, y: y)
                    .accessibilityElement(children: .combine)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { v in
                        coast?.cancel()
                        if dragStart == nil { dragStart = house.yaw }
                        // Dragging right turns the house to the right, like a turntable.
                        house.yaw = (dragStart ?? 0) - Double(v.translation.width) / Double(w) * 3.2
                    }
                    .onEnded { v in
                        dragStart = nil
                        glide(-Double(v.velocity.width) / Double(w) * 3.2)
                    }
            )
            .accessibilityAction(named: "Turn right") { withAnimation { house.yaw -= .pi / 4 }; savedYaw = house.yaw }
            .accessibilityAction(named: "Turn left") { withAnimation { house.yaw += .pi / 4 }; savedYaw = house.yaw }
            .help("Drag to spin the house")
        }
        // The light follows the clock and the weather: check every minute,
        // and at once when the weather changes.
        .task(id: weatherKey) {
            // `-hour <0–24>` launch argument (development) pins the time of day.
            let pinned = UserDefaults.standard.string(forKey: "hour").flatMap(Double.init)
            while !Task.isCancelled {
                let date = pinned.map { Calendar.current.startOfDay(for: .now).addingTimeInterval($0 * 3600) } ?? .now
                SCNTransaction.begin(); SCNTransaction.animationDuration = 1.5
                relight(date)
                SCNTransaction.commit()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task(id: flowKey) { HouseModel.flows(house.scene, streams) }
        // `-yaw <radians>` launch argument (development) picks the starting angle.
        .onAppear { house.yaw = UserDefaults.standard.string(forKey: "yaw").flatMap(Double.init) ?? savedYaw }
    }
}

// What is drawn over the picture: sunshine streaming down from the sun to
// the array while it is making power, and a glow where the home uses it.
// (The runs across the house itself are in the 3D scene.)
private struct FlowLines: View {
    let sun: CGPoint?
    let array: CGPoint
    let home: CGPoint
    let solarKw: Double
    let homeKw: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { tl in
            Canvas { ctx, _ in
                let t = tl.date.timeIntervalSinceReferenceDate
                if let sun {
                    let k = min(1, solarKw / 5)
                    // Three rays fanning a little, so it reads as light, not a wire.
                    for i in -1...1 {
                        let dx = CGFloat(i) * 9
                        var ray = Path(); ray.move(to: CGPoint(x: sun.x + dx * 0.3, y: sun.y)); ray.addLine(to: CGPoint(x: array.x + dx, y: array.y))
                        ctx.stroke(ray, with: .linearGradient(Gradient(colors: [Theme.solar.opacity(0), Theme.solar.opacity(0.16 + 0.2 * k)]),
                                                              startPoint: sun, endPoint: array),
                                   style: StrokeStyle(lineWidth: 5 + 5 * k, lineCap: .round))
                        let phase = reduceMotion ? 0 : -(t * (30 + 70 * k)).truncatingRemainder(dividingBy: 26) + Double(i) * 8
                        ctx.stroke(ray, with: .color(Theme.solar.opacity(0.9)),
                                   style: StrokeStyle(lineWidth: 1.4 + 1.6 * k, lineCap: .round, dash: [4, 22], dashPhase: phase))
                    }
                }
                // The home breathes where it all arrives.
                if homeKw > 0.01 {
                    let k = min(1, homeKw / 5), beat = reduceMotion ? 0.5 : 0.5 + 0.5 * sin(t * 2.2)
                    let r = 9 + 12 * k + 4 * beat
                    ctx.fill(Path(ellipseIn: CGRect(x: home.x - r, y: home.y - r, width: 2 * r, height: 2 * r)),
                             with: .radialGradient(Gradient(colors: [Theme.home.opacity(0.55), Theme.home.opacity(0)]),
                                                   center: home, startRadius: 0, endRadius: r))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// A thin line from a label to its spot on the house, a dot where it lands,
// and a bead that travels the way the power is going.
private struct Leader: View {
    let from: CGPoint
    let to: CGPoint
    let color: Color
    let flow: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Path { $0.move(to: from); $0.addLine(to: to) }
                .stroke(LinearGradient(colors: [Color.white.opacity(0.5), color.opacity(flow == 0 ? 0.35 : 0.9)],
                                       startPoint: UnitPoint(x: 0.5, y: from.y < to.y ? 0 : 1),
                                       endPoint: UnitPoint(x: 0.5, y: from.y < to.y ? 1 : 0)),
                        lineWidth: 1)
            Circle().fill(color).frame(width: 7, height: 7)
                .shadow(color: color.opacity(flow == 0 ? 0 : 0.9), radius: 5)
                .position(to)
            if flow != 0, !reduceMotion {
                TimelineView(.animation) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    let f = (t * 0.45).truncatingRemainder(dividingBy: 1)
                    let p = flow > 0 ? f : 1 - f
                    Circle().fill(color).frame(width: 4, height: 4)
                        .shadow(color: color, radius: 3)
                        .opacity(min(1, min(f, 1 - f) * 5))
                        .position(x: from.x + (to.x - from.x) * p, y: from.y + (to.y - from.y) * p)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// Today as a short list, each row opening the screen with the detail.
struct TodayRows: View {
    @Environment(\.openSection) private var open
    let now: Now
    let t: History.Totals?
    let y: History.Totals?

    var body: some View {
        VStack(spacing: 0) {
            row("chart.xyaxis.line", "Energy", t.map { "\(Fmt.kwh($0.solarKwh)) made · \(Fmt.kwh($0.homeKwh)) used today" }, .history)
            line
            row("leaf", "Impact", t.map { "\(pct($0)) self-powered today" + (y.map { " · \(pct($0)) yesterday" } ?? "") }, .history)
            line
            row("dollarsign.circle", "Savings", t.map { "\(Fmt.money($0.savingsDollars, cents: true)) saved today" + (y.map { " · \(Fmt.money($0.savingsDollars, cents: true)) yesterday" } ?? "") }, .money)
            line
            row("battery.75percent", "SunVault", battery, .battery)
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius))
    }

    private var battery: String? {
        guard let b = now.battery else { return nil }
        return [Fmt.pct(b.soc), b.modeLabel, b.backupMin.map { Fmt.backup($0) + " backup" }].compactMap { $0 }.joined(separator: " · ")
    }
    private func pct(_ t: History.Totals) -> String { t.independencePct.map { "\(Int($0.rounded()))%" } ?? "—" }
    private var line: some View { Rectangle().fill(Theme.border).frame(height: 1).padding(.leading, 50) }

    private func row(_ icon: String, _ title: String, _ sub: String?, _ to: AppSection) -> some View {
        Button { open(to) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Theme.dim).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.text)
                    Text(sub ?? "—").font(.caption).foregroundStyle(Theme.dim).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.dim.opacity(0.7))
            }
            .padding(.horizontal, 14).frame(height: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// Today as a 2×2 card that fills spare height, each value with
// yesterday's underneath.
struct TodayGrid: View {
    let t: History.Totals
    let y: History.Totals?
    /// Short screens: no title, smaller numbers.
    var compact = false
    var body: some View {
        Card(title: compact ? nil : "Today") {
            Grid(horizontalSpacing: compact ? 6 : 12, verticalSpacing: compact ? 6 : 12) {
                GridRow {
                    item("Solar", Fmt.kwh(t.solarKwh), y.map { Fmt.kwh($0.solarKwh) }, Theme.text)
                    item("Home", Fmt.kwh(t.homeKwh), y.map { Fmt.kwh($0.homeKwh) }, Theme.text)
                }
                GridRow {
                    item("Self-powered", pct(t), y.map(pct), Theme.text)
                    item("Saved", Fmt.money(t.savingsDollars, cents: true), y.map { Fmt.money($0.savingsDollars, cents: true) }, Theme.green)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private func pct(_ t: History.Totals) -> String { t.independencePct.map { "\(Int($0.rounded()))%" } ?? "—" }
    private func item(_ label: String, _ value: String, _ yesterday: String?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(.system(size: compact ? 8.5 : 9.5, weight: .semibold)).tracking(0.5).foregroundStyle(Theme.dim)
            Text(value).font(.system(size: compact ? 17 : 26, weight: .medium)).monospacedDigit()
                .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            if let yesterday {
                Text("Yesterday " + yesterday).font(.system(size: compact ? 9 : 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(compact ? 7 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.raised.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
    }
}

// Today in one slim row: solar, home, self-powered, saved, with
// yesterday's numbers in small type underneath.
struct TodayStrip: View {
    let t: History.Totals
    let y: History.Totals?
    var body: some View {
        HStack(spacing: 0) {
            item("Solar today", Fmt.kwh(t.solarKwh), y.map { Fmt.kwh($0.solarKwh) }, Theme.text)
            divider
            item("Home today", Fmt.kwh(t.homeKwh), y.map { Fmt.kwh($0.homeKwh) }, Theme.text)
            divider
            item("Self-powered", pct(t), y.map(pct), Theme.text)
            divider
            item("Saved", Fmt.money(t.savingsDollars, cents: true), y.map { Fmt.money($0.savingsDollars, cents: true) }, Theme.green)
        }
        .padding(.vertical, 10)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius))
    }
    private var divider: some View { Rectangle().fill(Theme.border).frame(width: 1, height: y == nil ? 26 : 38) }
    private func pct(_ t: History.Totals) -> String { t.independencePct.map { "\(Int($0.rounded()))%" } ?? "—" }
    private func item(_ label: String, _ value: String, _ yesterday: String?, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label.uppercased()).font(.system(size: 8.5, weight: .semibold)).tracking(0.5).foregroundStyle(Theme.dim)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.system(size: 15, weight: .medium)).monospacedDigit()
                .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            if let yesterday {
                Text("yday " + yesterday).font(.system(size: 9, weight: .medium)).monospacedDigit()
                    .foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct EmptyState: View {
    @Environment(Store.self) private var store
    var body: some View {
        VStack(spacing: 10) {
            if store.api == nil {
                Image(systemName: "sun.max").font(.largeTitle).foregroundStyle(Theme.accent)
                Text("Add your pvswatch server in Settings").foregroundStyle(Theme.dim)
            } else if let e = store.error {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(Theme.red)
                Text(e).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
            } else {
                ProgressView()
                Text("Loading…").foregroundStyle(Theme.dim)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// Grid/backup state and the rate right now, as plain text over the page.
struct StatusStrip: View {
    @Environment(Store.self) private var store
    let now: Now
    /// One line only (short screens).
    var compact = false

    var body: some View {
        let kind = store.sunvault?.kind ?? now.gridState.kind
        let color = kind == "backup" ? Theme.red : kind == "on_grid" ? Theme.green : Theme.dim
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Circle().fill(color).frame(width: 8, height: 8).shadow(color: color.opacity(0.8), radius: 4)
                Text(kind == "backup" ? "On backup power" : kind == "on_grid" ? "On grid" : "Grid state unknown")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(kind == "backup" ? Theme.red : Theme.text)
                Spacer()
                if let e = store.error {
                    Label(e, systemImage: "wifi.exclamationmark").font(.caption2).foregroundStyle(Theme.red).lineLimit(1)
                } else if let t = now.dataTime {
                    // The reading's own time (the PVS scans every few minutes).
                    Text("PVS \(Fmt.time(t))").font(.caption2).foregroundStyle(Theme.dim)
                }
            }
            if let p = store.tou?.now {
                Text("\(p.name) · \(Int((p.rate * 100).rounded()))¢/kWh"
                     + ((compact ? nil : p.next).map { " · \($0.name) at \(Fmt.hour($0.start))" } ?? ""))
                    .font(.caption).foregroundStyle(Theme.dim).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Tile: View {
    let icon: String
    let label: String
    let value: String
    var sub: String?
    var color: Color

    var body: some View {
        StatTile(icon: icon, label: label, value: value, sub: sub?.uppercased(), color: color, subColor: color)
    }
}

// Where the home's power comes from, and where the rest goes.
struct FlowLegend: View {
    let now: Now
    /// Dashboard column: skip the headline caption to save height.
    var compact = false

    var body: some View {
        let p = now.flow.paths
        let sources: [(String, Double, Color)] = [("Solar", p["solar_home"] ?? 0, Theme.solar),
                                                  ("Battery", p["battery_home"] ?? 0, Theme.green),
                                                  ("Grid", p["grid_home"] ?? 0, Theme.grid)]
        let total = max(0.001, sources.reduce(0) { $0 + $1.1 })
        let elsewhere: [(String, Double, Color)] = [
            ("Charging the battery", (p["solar_battery"] ?? 0) + (p["grid_battery"] ?? 0), Theme.green),
            ("Sent to the grid", (p["solar_grid"] ?? 0) + (p["battery_grid"] ?? 0), Theme.solar),
        ].filter { $0.1 > 0.05 }
        VStack(alignment: .leading, spacing: compact ? 7 : 10) {
            CardLabel("Your home is using")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Fmt.kw(now.homeKw)).font(.system(size: 28, weight: .medium)).monospacedDigit()
                if let sp = now.flow.selfPoweredPct {
                    Text("\(Int(sp))% self-powered").font(.caption.weight(.semibold)).foregroundStyle(Theme.green)
                }
            }
            ForEach(sources, id: \.0) { name, kw, color in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Circle().fill(color).frame(width: 8, height: 8)
                        Text("From \(name.lowercased())").font(.footnote)
                        Spacer()
                        Text(kw > 0.005 ? Fmt.kw(kw) : "—").font(.footnote.weight(.semibold)).monospacedDigit()
                        Text("\(Int((kw / total * 100).rounded()))%").font(.caption).foregroundStyle(Theme.dim)
                            .frame(width: 38, alignment: .trailing)
                    }
                    GeometryReader { g in
                        Capsule().fill(Color.white.opacity(0.06))
                            .overlay(alignment: .leading) {
                                Capsule().fill(color).frame(width: g.size.width * min(1, kw / total))
                            }
                    }
                    .frame(height: 5)
                }
            }
            if !elsewhere.isEmpty {
                Divider().overlay(Theme.border)
                ForEach(elsewhere, id: \.0) { name, kw, color in
                    HStack {
                        Image(systemName: "arrow.turn.down.right").font(.caption).foregroundStyle(color)
                        Text(name).font(.footnote)
                        Spacer()
                        Text(Fmt.kw(kw)).font(.footnote.weight(.semibold)).monospacedDigit()
                    }
                }
            }
            if !compact {
                Text(now.flow.headline).font(.caption).foregroundStyle(Theme.dim)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.white.opacity(0.04), in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.border))
            }
        }
    }
}
