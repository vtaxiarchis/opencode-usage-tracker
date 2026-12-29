import AppKit
import Charts
import SwiftUI
import OpenCodeUsageCore

/// The OpenCode logo mark, rendered as a template image so the system tints
/// it like the rest of the menu bar. With a progress value its inner square
/// fills from the bottom, so the mark doubles as an allowance gauge.
private struct OpenCodeMark: View {
    var progress: Double?
    var size: CGFloat = 14

    var body: some View {
        Image(nsImage: OpenCodeIcon.mark(progress: progress, size: size))
            .renderingMode(.template)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

@MainActor
enum OpenCodeIcon {
    private static var cache: [String: NSImage] = [:]

    /// The favicon's 512pt artwork: a square frame with a cut-out that fills
    /// with `progress`. A template image only carries alpha, so the fill color
    /// is irrelevant.
    static func mark(progress: Double?, size: CGFloat) -> NSImage {
        let percent = Int(((progress ?? 0) * 100).rounded())
        let key = "\(Int(size))|\(percent)"
        if let cached = cache[key] { return cached }

        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            // Scale the artwork's own bounds (x 128…384, y 96…416) rather than
            // the full 512 canvas, so the mark fills the menu bar height.
            let scale = size / 320
            let dx = (size - 256 * scale) / 2
            func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> NSRect {
                NSRect(
                    x: dx + (x - 128) * scale,
                    y: (y - 96) * scale,
                    width: width * scale,
                    height: height * scale
                )
            }

            NSColor.black.setFill()

            let frame = NSBezierPath()
            frame.windingRule = .evenOdd
            frame.appendRect(rect(128, 96, 256, 320))
            frame.appendRect(rect(192, 160, 128, 192))
            frame.fill()

            if percent > 0 {
                let height = 192 * Double(percent) / 100
                NSBezierPath(rect: rect(192, 352 - height, 128, height)).fill()
            }
            return true
        }
        image.isTemplate = true
        cache[key] = image
        return image
    }
}

struct UsageMenuView: View {
    @ObservedObject var store: UsageStore
    @AppStorage(MenuBarSetting.periodKey) private var menuBarPeriod = "7d"
    @AppStorage(MenuBarSetting.unitKey) private var menuBarUnit = "usd"
    @AppStorage("refreshMinutes") private var refreshMinutes = 5
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("chartRangeDays") private var chartRangeDays = 14
    @Environment(\.colorScheme) private var systemScheme

    private var palette: Palette {
        Palette.resolved(appearance: appearance, systemScheme: systemScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            palette.separator()

            if let snapshot = store.snapshot {
                if let go = snapshot.limits?.go {
                    goSection(go)
                }
                if let budgets = snapshot.limits?.budgets, !budgets.isEmpty {
                    budgetSection(budgets)
                }
                statsSection(snapshot)
                chartSection(snapshot)
                modelsSection(snapshot)
            } else if store.isLoading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(palette.accent)
                    Text("Loading usage…").foregroundStyle(palette.muted)
                }
            }

            if let error = store.error {
                errorSection(error)
            }

            palette.separator()
            footer
        }
        .padding(16)
        .frame(width: 380)
        .background(palette.background)
        .tint(palette.accent)
        .preferredColorScheme(colorScheme)
        .task {
            if !store.isPreview {
                store.refreshLoginItemState()
                await store.refreshIfStale()
            }
        }
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            OpenCodeMark(progress: nil, size: 20)
                .foregroundStyle(palette.accent)

            VStack(alignment: .leading, spacing: 2) {
                Text(store.snapshot?.workspace.name ?? "OpenCode Usage")
                    .font(.headline)
                    .foregroundStyle(palette.text)
                if let account = store.snapshot?.account {
                    let detail = [account.email, account.role].compactMap { $0 }.joined(separator: " · ")
                    Text(detail.isEmpty ? "Signed-in workspace" : detail)
                        .font(.caption)
                        .foregroundStyle(palette.muted)
                } else {
                    Text("Signed-in workspace")
                        .font(.caption)
                        .foregroundStyle(palette.muted)
                }
            }

            Spacer()

            HStack(spacing: 12) {
                Button {
                    store.showSettings.toggle()
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundStyle(palette.muted)
                        .overlay(alignment: .topTrailing) {
                            if store.settingsNeedAttention {
                                Circle()
                                    .fill(palette.warning)
                                    .frame(width: 6, height: 6)
                                    .offset(x: 3, y: -2)
                            }
                        }
                }
                .buttonStyle(.borderless)
                .help(store.settingsNeedAttention ? "Settings — attention needed" : "Settings")
                .popover(isPresented: $store.showSettings, arrowEdge: .bottom) {
                    SettingsPopover(store: store)
                }

                Button {
                    store.refreshAnimated()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .rotationEffect(.degrees(store.isSpinning ? 360 : 0))
                        .animation(
                            store.isSpinning ? .easeInOut(duration: 0.6) : nil,
                            value: store.isSpinning
                        )
                }
                .buttonStyle(.borderless)
                .disabled(store.isLoading || store.isSpinning)
                .help("Refresh now")
            }
        }
    }

    private func goSection(_ go: GoLimits) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            monthlyHero(go.monthly)
            VStack(spacing: 6) {
                meter("5 hours", go.rolling)
                meter("Weekly", go.weekly)
            }
        }
    }

    private func monthlyHero(_ meter: GoMeter) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text("Monthly allowance")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.muted)
                Spacer()
                if let reset = resetText(meter) {
                    Text(reset)
                        .font(.caption2)
                        .foregroundStyle(palette.faint)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(Int(meter.percent.rounded()))%")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color(for: meter))
                Text("used")
                    .font(.caption)
                    .foregroundStyle(palette.muted)
                Spacer()
            }

            bar(meter.percent, tint: color(for: meter), height: 8)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }

    private func resetText(_ meter: GoMeter) -> String? {
        guard let milliseconds = meter.resetsAt, milliseconds > 0 else { return nil }
        let date = Date(timeIntervalSince1970: milliseconds / 1000)
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return "resets " + formatter.localizedString(for: date, relativeTo: Date())
    }

    private func meter(_ title: String, _ meter: GoMeter) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(palette.muted)
                .frame(width: 52, alignment: .leading)
            bar(meter.percent, tint: color(for: meter), height: 5)
            Text("\(Int(meter.percent.rounded()))%")
                .font(.caption)
                .monospacedDigit()
                .frame(width: 38, alignment: .trailing)
                .foregroundStyle(palette.muted)
        }
    }

    private func bar(_ percent: Double, tint: Color, height: CGFloat) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(palette.overlay)
                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * CGFloat(min(max(percent / 100, 0), 1)))
            }
        }
        .frame(height: height)
    }

    private func color(for meter: GoMeter) -> Color {
        if meter.limited || meter.percent >= 90 { return palette.danger }
        if meter.percent >= 70 { return palette.warning }
        return palette.go
    }

    @ViewBuilder
    private func budgetSection(_ budgets: [Budget]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Budgets")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.muted)
            ForEach(budgets) { budget in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(budget.id)
                            .font(.caption)
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                        Spacer()
                        Text("\(Format.usd(budget.spent)) / \(Format.usd(budget.limit))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(palette.muted)
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(Int(budget.percent.rounded()))% used")
                            .font(.caption2)
                            .foregroundStyle(budgetTint(budget))
                        Spacer()
                        if let reset = budgetResetText(budget) {
                            Text(reset)
                                .font(.caption2)
                                .foregroundStyle(palette.faint)
                        }
                    }
                    bar(budget.percent, tint: budgetTint(budget), height: 4)
                }
            }
        }
    }

    private func budgetTint(_ budget: Budget) -> Color {
        if budget.percent >= 100 { return palette.danger }
        if budget.percent >= 90 { return palette.warning }
        return palette.go
    }

    private func budgetResetText(_ budget: Budget) -> String? {
        guard let milliseconds = budget.resetsAt, milliseconds > 0 else { return nil }
        let date = Date(timeIntervalSince1970: milliseconds / 1000)
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return "resets " + formatter.localizedString(for: date, relativeTo: Date())
    }

    private func statsSection(_ snapshot: Snapshot) -> some View {
        HStack(spacing: 8) {
            stat("Today", snapshot.today)
            stat("7 days", snapshot.last7)
            stat("30 days", snapshot.last30)
        }
    }

    @ViewBuilder
    private func chartSection(_ snapshot: Snapshot) -> some View {
        let days = chartRangeDays == 30 ? 30 : 14
        let series = spendSeries(snapshot, days: days)
        if !series.points.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Daily spend · \(days) days")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.muted)
                    Spacer()
                    Text(Format.usd(series.total))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.text)
                    rangeToggle
                }

                Chart(series.points) { point in
                    BarMark(
                        x: .value("Day", point.date, unit: .day),
                        y: .value("Spend", point.cost)
                    )
                    .foregroundStyle(by: .value("Model", point.model))
                    .cornerRadius(2)
                }
                .chartForegroundStyleScale(
                    domain: series.models,
                    range: series.models.indices.map { palette.chart[$0 % palette.chart.count] }
                )
                .chartLegend(.hidden)
                .chartXScale(domain: series.start...series.end)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: days == 30 ? 5 : 3)) { value in
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(date, format: .dateTime.month(.abbreviated).day())
                                    .font(.caption2)
                                    .foregroundStyle(palette.faint)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine().foregroundStyle(palette.border)
                        AxisValueLabel {
                            if let amount = value.as(Double.self) {
                                Text(Format.usd(amount))
                                    .font(.caption2)
                                    .foregroundStyle(palette.faint)
                            }
                        }
                    }
                }
                .frame(height: 92)
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle()
                            .fill(.clear)
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    let plotFrame: Anchor<CGRect>?
                                    if #available(macOS 14.0, *) {
                                        plotFrame = proxy.plotFrame
                                    } else {
                                        plotFrame = proxy.plotAreaFrame
                                    }
                                    guard let plotFrame else {
                                        store.hoveredChartDate = nil
                                        store.hoveredChartLocation = nil
                                        return
                                    }
                                    let x = location.x - geometry[plotFrame].origin.x
                                    if let date: Date = proxy.value(atX: x) {
                                        store.hoveredChartDate = Self.dayFormatter.date(
                                            from: Self.dayFormatter.string(from: date)
                                        )
                                        store.hoveredChartLocation = location
                                    } else {
                                        store.hoveredChartDate = nil
                                        store.hoveredChartLocation = nil
                                    }
                                case .ended:
                                    store.hoveredChartDate = nil
                                    store.hoveredChartLocation = nil
                                }
                            }
                    }
                }
                .overlay(alignment: .topLeading) {
                    GeometryReader { geometry in
                        if let location = store.hoveredChartLocation,
                           let hoveredDate = store.hoveredChartDate,
                           let details = hoverDetails(for: hoveredDate, in: series) {
                            let cardWidth: CGFloat = 158
                            let pad: CGFloat = 4
                            let x = location.x + 12 + cardWidth + pad <= geometry.size.width
                                ? location.x + 12
                                : max(pad, location.x - cardWidth - 12)
                            let y = min(max(pad, location.y - 24), max(pad, geometry.size.height - 40))
                            hoverCard(details, models: series.models)
                                .offset(x: x, y: y)
                        }
                    }
                    .allowsHitTesting(false)
                }
                .onChange(of: chartRangeDays) { _ in
                    store.hoveredChartDate = nil
                    store.hoveredChartLocation = nil
                }

                chartLegend(series.models)
            }
        }
    }

    private var rangeToggle: some View {
        let selectedDays = chartRangeDays == 30 ? 30 : 14
        return HStack(spacing: 2) {
            rangeOption("14d", days: 14, selected: selectedDays == 14)
            rangeOption("30d", days: 30, selected: selectedDays == 30)
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(palette.overlay)
        )
    }

    private func rangeOption(_ title: String, days: Int, selected: Bool) -> some View {
        Button {
            chartRangeDays = days
            store.hoveredChartDate = nil
            store.hoveredChartLocation = nil
        } label: {
            Text(title)
                .font(.caption2.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? palette.text : palette.muted)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(selected ? palette.surface : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help("Show \(days) days")
    }

    private func hoverDetails(for date: Date, in series: SpendSeries) -> ChartHoverDetails? {
        let key = Self.dayFormatter.string(from: date)
        let dayPoints = series.points.filter { Self.dayFormatter.string(from: $0.date) == key }
        guard let first = dayPoints.first else { return nil }
        let items = series.models.compactMap { model -> ChartHoverItem? in
            let cost = dayPoints.filter { $0.model == model }.reduce(0) { $0 + $1.cost }
            return cost > 0 ? ChartHoverItem(id: model, model: model, cost: cost) : nil
        }
        let total = dayPoints.reduce(0) { $0 + $1.cost }
        return ChartHoverDetails(date: first.date, items: items, total: total)
    }

    private func hoverCard(_ details: ChartHoverDetails, models: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(details.date, format: .dateTime.month(.abbreviated).day())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.text)
            ForEach(details.items) { item in
                HStack(spacing: 5) {
                    Circle()
                        .fill(palette.chart[(models.firstIndex(of: item.model) ?? 0) % palette.chart.count])
                        .frame(width: 5, height: 5)
                    Text(item.model)
                        .font(.caption2)
                        .foregroundStyle(palette.muted)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(Format.usd(item.cost))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(palette.text)
                }
            }
            Divider().overlay(palette.border)
            HStack {
                Text("Total")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.muted)
                Spacer(minLength: 8)
                Text(Format.usd(details.total))
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.text)
            }
        }
        .padding(6)
        .frame(width: 150)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
        .padding(4)
        .allowsHitTesting(false)
    }

    private func chartLegend(_ models: [String]) -> some View {
        HStack(spacing: 10) {
            ForEach(Array(models.enumerated()), id: \.element) { index, model in
                HStack(spacing: 4) {
                    Circle()
                        .fill(palette.chart[index % palette.chart.count])
                        .frame(width: 6, height: 6)
                    Text(model)
                        .font(.caption2)
                        .foregroundStyle(palette.muted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func spendSeries(_ snapshot: Snapshot, days: Int) -> SpendSeries {
        let last = Self.dayFormatter.date(from: Snapshot.utcDay(offset: 0)) ?? Date()
        let start = Self.dayFormatter.date(from: Snapshot.utcDay(offset: -(days - 1))) ?? last
        let end = Calendar.current.date(byAdding: .day, value: 1, to: last) ?? last
        let cutoff = Snapshot.utcDay(offset: -(days - 1))

        let recent = snapshot.rows.filter { $0.day >= cutoff }
        let ranked = Dictionary(grouping: recent, by: { $0.model.isEmpty ? "unknown" : $0.model })
            .map { (model: $0.key, cost: $0.value.reduce(0) { $0 + $1.cost }) }
            .filter { $0.cost > 0 }
            .sorted { $0.cost > $1.cost }
        let top = ranked.prefix(4).map(\.model)

        var buckets: [String: SpendPoint] = [:]
        var hasOther = false

        for row in recent where row.cost > 0 {
            let model = top.contains(row.model) ? row.model : "Other"
            if model == "Other" { hasOther = true }
            let key = "\(row.day)|\(model)"
            let date = Self.dayFormatter.date(from: row.day) ?? last
            if let existing = buckets[key] {
                buckets[key] = SpendPoint(
                    id: key,
                    model: model,
                    date: existing.date,
                    cost: existing.cost + row.cost
                )
            } else {
                buckets[key] = SpendPoint(id: key, model: model, date: date, cost: row.cost)
            }
        }

        let points = buckets.values.sorted { $0.date < $1.date }
        let models = top + (hasOther ? ["Other"] : [])
        let total = points.reduce(0) { $0 + $1.cost }
        return SpendSeries(points: points, models: models, start: start, end: end, total: total)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = .current
        return formatter
    }()

    private func stat(_ title: String, _ totals: Totals) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(palette.muted)
            Text(Format.usd(totals.cost))
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .foregroundStyle(palette.text)
            Text("\(Format.int(totals.requests)) req · \(Format.tokens(totals.tokens)) tok")
                .font(.caption2)
                .foregroundStyle(palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func modelsSection(_ snapshot: Snapshot) -> some View {
        let models = Array(snapshot.topModels.prefix(5))
        if !models.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Top models · 30 days")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.muted)
                ForEach(models) { item in
                    HStack(spacing: 8) {
                        Text(item.model)
                            .font(.caption)
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 6)
                        Text(Format.usd(item.totals.cost))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(palette.muted)
                    }
                }
            }
        }
    }

    private func errorSection(_ error: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(palette.warning)
            Text(error)
                .font(.caption)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let snapshot = store.snapshot {
                Text(snapshot.fetchedAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(palette.faint)
            }

            Spacer()

            Button { store.openConsole() } label: {
                Text("Open Console")
                    .font(.caption)
                    .foregroundStyle(palette.accent)
            }
            .buttonStyle(.plain)

            Button { store.quit() } label: {
                Text("Quit")
                    .font(.caption)
                    .foregroundStyle(palette.muted)
            }
            .buttonStyle(.plain)
        }
    }
}

private enum MenuOptions {
    static let period = [
        MenuOption(id: "today", title: "Daily"),
        MenuOption(id: "7d", title: "Weekly"),
        MenuOption(id: "30d", title: "Monthly"),
    ]
    static let unit = [
        MenuOption(id: "usd", title: "$"),
        MenuOption(id: "percent", title: "%"),
    ]
    static let refresh = [
        MenuOption(id: "1", title: "1 min"),
        MenuOption(id: "5", title: "5 min"),
        MenuOption(id: "15", title: "15 min"),
        MenuOption(id: "30", title: "30 min"),
    ]
    static let appearance = [
        MenuOption(id: "system", title: "System"),
        MenuOption(id: "light", title: "Light"),
        MenuOption(id: "dark", title: "Dark"),
    ]
    static let alerts = [
        MenuOption(id: "off", title: "Alerts: off"),
        MenuOption(id: "on", title: "Alerts: on"),
    ]
    static let login = [
        MenuOption(id: "off", title: "Login: off"),
        MenuOption(id: "on", title: "Login: on"),
    ]
    static let updateNotifications = [
        MenuOption(id: "off", title: "Notify: off"),
        MenuOption(id: "on", title: "Notify: on"),
    ]

    static func label(for value: String, in options: [MenuOption]) -> String {
        options.first { $0.id == value }?.title ?? value
    }
}

private struct PaletteMenu: View {
    let title: String
    let value: String
    let options: [MenuOption]
    let palette: Palette
    let select: (String) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(value)
                .font(.caption)
                .foregroundStyle(palette.text)
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(palette.faint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(palette.raised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
        .overlay {
            // Draw the label ourselves so it always uses the panel palette;
            // a plain `Menu` label is tinted by the system appearance and can
            // disappear when the panel mode and the menu bar mode differ.
            Menu {
                ForEach(options) { option in
                    Button(option.title) { select(option.id) }
                }
            } label: {
                Color.clear
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        }
        .fixedSize()
        .help(title)
    }
}

struct SettingsPopover: View {
    @ObservedObject var store: UsageStore
    @AppStorage(MenuBarSetting.periodKey) private var menuBarPeriod = "7d"
    @AppStorage(MenuBarSetting.unitKey) private var menuBarUnit = "usd"
    @AppStorage("refreshMinutes") private var refreshMinutes = 5
    @AppStorage("appearance") private var appearance = "system"
    @Environment(\.colorScheme) private var systemScheme

    private var palette: Palette {
        Palette.resolved(appearance: appearance, systemScheme: systemScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings")
                .font(.headline)
                .foregroundStyle(palette.text)

            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Menu bar")
                row("Period") {
                    PaletteMenu(
                        title: "Menu bar period",
                        value: MenuOptions.label(for: menuBarPeriod, in: MenuOptions.period),
                        options: MenuOptions.period,
                        palette: palette
                    ) { menuBarPeriod = $0 }
                }
                row("Unit") {
                    PaletteMenu(
                        title: "Menu bar unit",
                        value: MenuOptions.label(for: menuBarUnit, in: MenuOptions.unit),
                        options: MenuOptions.unit,
                        palette: palette
                    ) { menuBarUnit = $0 }
                }
                row("Refresh") {
                    PaletteMenu(
                        title: "Refresh interval",
                        value: MenuOptions.label(for: "\(refreshMinutes)", in: MenuOptions.refresh),
                        options: MenuOptions.refresh,
                        palette: palette
                    ) { refreshMinutes = Int($0) ?? 5 }
                }
                if menuBarUnit == "percent" {
                    Text("Percent uses a matching Console budget when defined; otherwise the Go 5-hour, weekly, or monthly window.")
                        .font(.caption2)
                        .foregroundStyle(palette.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            palette.separator()

            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Appearance")
                row("Theme") {
                    PaletteMenu(
                        title: "Appearance",
                        value: MenuOptions.label(for: appearance, in: MenuOptions.appearance),
                        options: MenuOptions.appearance,
                        palette: palette
                    ) { appearance = $0 }
                }
            }

            palette.separator()

            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Notifications & startup")
                row("Allowance alerts") {
                    PaletteMenu(
                        title: "Allowance alerts",
                        value: MenuOptions.label(for: store.alertsEnabled ? "on" : "off", in: MenuOptions.alerts),
                        options: MenuOptions.alerts,
                        palette: palette
                    ) { choice in
                        Task { await store.setAlertsEnabled(choice == "on") }
                    }
                }
                if let notice = store.alertNotice {
                    noticeText(notice, tint: palette.warning)
                }
                row("Alert thresholds") {
                    HStack(spacing: 6) {
                        TextField("80, 90, 100", text: $store.alertThresholdsDraft)
                            .textFieldStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(palette.text)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 84)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(palette.raised)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(palette.border, lineWidth: 1)
                            )
                            .onSubmit { store.applyAlertThresholds() }

                        Button {
                            store.applyAlertThresholds()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(palette.text)
                                .frame(width: 22, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(palette.raised)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(palette.border, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Apply alert thresholds")
                    }
                }
                Text("Comma-separated percentages for Go alerts (1–100).")
                    .font(.caption2)
                    .foregroundStyle(palette.faint)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button {
                        Task { await store.sendTestNotification() }
                    } label: {
                        pillLabel("Send test", icon: "bell")
                    }
                    .buttonStyle(.plain)
                    .help("Send a test notification")

                    Button {
                        store.resetAlertHistory()
                    } label: {
                        pillLabel("Reset alerts", icon: "arrow.counterclockwise")
                    }
                    .buttonStyle(.plain)
                    .help("Clear delivered-alert history so thresholds re-arm")
                }

                switch store.notificationDiagnostic {
                case .success(let message):
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(palette.success)
                        .fixedSize(horizontal: false, vertical: true)
                case .failure(let message):
                    noticeText(message, tint: palette.warning)
                case .none:
                    EmptyView()
                }

                row("Launch at login") {
                    PaletteMenu(
                        title: "Launch at login",
                        value: MenuOptions.label(for: store.launchAtLogin ? "on" : "off", in: MenuOptions.login),
                        options: MenuOptions.login,
                        palette: palette
                    ) { choice in
                        store.setLaunchAtLogin(choice == "on")
                    }
                }
                if let notice = store.loginNotice {
                    noticeText(notice, tint: palette.warning)
                }
            }

            palette.separator()

            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Updates")
                row("Update notifications") {
                    PaletteMenu(
                        title: "Update notifications",
                        value: MenuOptions.label(
                            for: store.updateNotificationsEnabled ? "on" : "off",
                            in: MenuOptions.updateNotifications
                        ),
                        options: MenuOptions.updateNotifications,
                        palette: palette
                    ) { choice in
                        Task { await store.setUpdateNotificationsEnabled(choice == "on") }
                    }
                }
                if let notice = store.updateNotificationNotice {
                    noticeText(notice, tint: palette.warning)
                }
                if let update = store.availableUpdate {
                    Button { store.openUpdate() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("Update available · \(update.tagName)")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accent)
                    }
                    .buttonStyle(.plain)
                    .help("Open the release page")

                    if store.homebrewInstalled {
                        homebrewUpgradeControls(update)
                    }
                } else {
                    HStack(spacing: 8) {
                        Button {
                            Task { await store.checkForUpdatesManually() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 9, weight: .semibold))
                                Text(store.updateCheckState == .checking ? "Checking for updates…" : "Check for updates")
                                    .font(.caption)
                            }
                            .foregroundStyle(palette.text)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(palette.raised)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(palette.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(store.updateCheckState == .checking)
                        .help("Check GitHub Releases for a newer version")

                        if store.updateCheckState == .upToDate {
                            Text("Up to date")
                                .font(.caption2)
                                .foregroundStyle(palette.faint)
                        } else if store.updateCheckState == .failed {
                            Text("Check failed")
                                .font(.caption2)
                                .foregroundStyle(palette.warning)
                        }
                    }
                }
                Text("OpenCode Usage \(UpdateChecker.currentVersion())")
                    .font(.caption2)
                    .foregroundStyle(palette.faint)
            }
        }
        .padding(16)
        .frame(width: 280)
        .background(palette.background)
        .tint(palette.accent)
        .preferredColorScheme(colorScheme)
    }

    @ViewBuilder
    private func homebrewUpgradeControls(_ update: AvailableUpdate) -> some View {
        switch store.homebrewUpgradeState {
        case .idle:
            Button {
                Task { await store.upgradeViaHomebrew() }
            } label: {
                pillLabel("Upgrade via Homebrew", icon: "arrow.down.circle", prominent: true)
            }
            .buttonStyle(.plain)
            .help("Runs brew upgrade --cask opencode-usage-tracker")
        case .running:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .tint(palette.accent)
                Text("Upgrading via Homebrew…")
                    .font(.caption2)
                    .foregroundStyle(palette.muted)
            }
        case .succeeded:
            VStack(alignment: .leading, spacing: 6) {
                Text("Upgraded via Homebrew — restart to use \(update.tagName).")
                    .font(.caption2)
                    .foregroundStyle(palette.success)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    store.restartApplication()
                } label: {
                    pillLabel("Restart OpenCode Usage", icon: "arrow.clockwise", prominent: true)
                }
                .buttonStyle(.plain)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text("Homebrew upgrade failed: \(message)")
                    .font(.caption2)
                    .foregroundStyle(palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await store.upgradeViaHomebrew() }
                } label: {
                    pillLabel("Retry via Homebrew", icon: "arrow.down.circle")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func pillLabel(_ title: String, icon: String, prominent: Bool = false) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
            Text(title)
                .font(.caption)
        }
        .foregroundStyle(prominent ? palette.background : palette.text)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(prominent ? palette.accent : palette.raised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(prominent ? Color.clear : palette.border, lineWidth: 1)
        )
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(palette.muted)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(palette.text)
            Spacer()
            content()
        }
    }

    private func noticeText(_ text: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(tint)
            Text(text)
                .font(.caption2)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SpendPoint: Identifiable {
    let id: String
    let model: String
    let date: Date
    let cost: Double
}

private struct MenuOption: Identifiable {
    let id: String
    let title: String
}

private struct SpendSeries {
    let points: [SpendPoint]
    let models: [String]
    let start: Date
    let end: Date
    let total: Double
}

private struct ChartHoverItem: Identifiable {
    let id: String
    let model: String
    let cost: Double
}

private struct ChartHoverDetails {
    let date: Date
    let items: [ChartHoverItem]
    let total: Double
}
