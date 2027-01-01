import SwiftUI

enum PopoverTab: String {
    case usage, farm
}

struct PopoverView: View {
    @ObservedObject var usageService: UsageService
    @ObservedObject var historyService: UsageHistoryService
    @ObservedObject var farmService: RepoFarmService
    @ObservedObject var paceCoachService: PaceCoachService
    @State private var selectedTab: PopoverTab = .usage
    @State private var farmExpanded = false

    private var viewWidth: CGFloat {
        (selectedTab == .farm && farmExpanded) ? 440 : 320
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(selectedTab == .farm ? "Repo Farm" : "Claude Usage")
                .font(.headline)

            if usageService.isAuthenticated {
                Picker("View", selection: $selectedTab) {
                    Text("Usage").tag(PopoverTab.usage)
                    Text("Farm").tag(PopoverTab.farm)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                switch selectedTab {
                case .usage:
                    authenticatedContent
                case .farm:
                    let weather = FarmWeather.compute(
                        utilization: usageService.currentUsage?.fiveHour?.utilization ?? 0
                    )
                    FarmSceneView(farmService: farmService, isExpanded: $farmExpanded, weather: weather)
                }
            } else {
                signInContent
            }
        }
        .padding()
        .frame(width: viewWidth)
        .animation(.spring(duration: 0.35), value: viewWidth)
    }

    // MARK: - Authenticated

    @ViewBuilder
    private var authenticatedContent: some View {
        if let usage = usageService.currentUsage {
            HStack(spacing: 0) {
                UsageGaugeView(
                    value: usage.fiveHour?.measuredPercent,
                    label: "5-Hour",
                    resetDate: usage.fiveHour?.resetDate
                )
                UsageGaugeView(
                    value: usage.sevenDay?.measuredPercent,
                    label: "7-Day",
                    resetDate: usage.sevenDay?.resetDate
                )
            }

            ModelBreakdownRow(
                opus: usage.sevenDayOpus,
                sonnet: usage.sevenDaySonnet
            )

            if let extra = usage.extraUsage, extra.isEnabled {
                ExtraUsageRow(extra: extra)
            }

            paceAdvisoryRow
        } else if let error = usageService.lastError {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        } else {
            ProgressView("Loading usage...")
        }

        UsageChartView(historyService: historyService)

        Divider()

        footerView
    }

    // MARK: - Pace Advisory

    @ViewBuilder
    private var paceAdvisoryRow: some View {
        if let advisory = paceCoachService.advisory {
            HStack(spacing: 6) {
                switch advisory {
                case .onTrack(let remainingPercent):
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(.green)
                    Text("On track — \(Int(remainingPercent))% budget remaining")
                        .foregroundStyle(.green)
                case .hitsLimit(let hours, let minutes):
                    Image(systemName: "clock")
                        .foregroundStyle(.orange)
                    Text("Hits limit in ~\(hours)h \(minutes)m at this pace")
                        .foregroundStyle(.orange)
                case .slowDown:
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Text("Slow down — faster than usual")
                        .foregroundStyle(.red)
                }
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(.gray.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    // MARK: - Sign In

    @ViewBuilder
    private var signInContent: some View {
        if usageService.isAwaitingCode {
            codeEntryView
        } else {
            VStack(spacing: 8) {
                Text("Sign in to view your usage")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Sign in with Claude") {
                    usageService.startOAuthFlow()
                }
                .buttonStyle(.borderedProminent)
            }
        }

        if let error = usageService.lastError {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
        }

        Divider()

        HStack {
            Spacer()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
        }
    }

    // MARK: - Code Entry

    @State private var codeInput = ""

    @ViewBuilder
    private var codeEntryView: some View {
        VStack(spacing: 8) {
            Text("Paste the code from your browser:")
                .font(.subheadline)
            TextField("code#state", text: $codeInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit { submitCode() }
            HStack {
                Button("Cancel") {
                    usageService.cancelOAuthFlow()
                    codeInput = ""
                }
                .buttonStyle(.borderless)
                Spacer()
                Button("Submit") { submitCode() }
                    .buttonStyle(.borderedProminent)
                    .disabled(codeInput.isEmpty)
            }
        }
    }

    private func submitCode() {
        let code = codeInput
        codeInput = ""
        Task { await usageService.submitOAuthCode(code) }
    }

    // MARK: - Footer

    private var footerView: some View {
        HStack {
            if let updated = usageService.lastUpdated {
                Text(relativeTime(since: updated))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Refresh") {
                Task { await usageService.fetchUsage() }
            }
            .buttonStyle(.borderless)
            .font(.caption)
            Button("Sign Out") {
                usageService.signOut()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
    }

    private func relativeTime(since date: Date) -> String {
        "Updated \(relativeDate(date))"
    }
}

// MARK: - Arc Gauge

struct UsageGaugeView: View {
    let value: Double?
    let label: String
    let resetDate: Date?
    @State private var fillAmount: Double = 0

    private var gaugeColor: Color {
        guard let value else { return .secondary }
        return HealthTier.utilizationColor(for: value)
    }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                // Background track
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(.gray.opacity(0.15), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(135))

                // Animated value fill
                Circle()
                    .trim(from: 0, to: 0.75 * min(max(fillAmount, 0), 100) / 100)
                    .stroke(gaugeColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(135))

                // Value text
                VStack(spacing: -2) {
                    Text(value.map { String(format: "%.0f", $0) } ?? "—")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(gaugeColor)
                    Text(value == nil ? "No reading" : "%")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .offset(y: -4)
            }
            .frame(width: 70, height: 55)
            .onAppear {
                withAnimation(.easeOut(duration: 0.8).delay(0.15)) {
                    fillAmount = value ?? 0
                }
            }
            .onChange(of: value) { _, newValue in
                withAnimation(.easeOut(duration: 0.5)) {
                    fillAmount = newValue ?? 0
                }
            }

            Text(label)
                .font(.caption.weight(.medium))

            if let resetDate {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let remaining = resetDate.timeIntervalSince(context.date)
                    VStack(spacing: 2) {
                        Text(countdownText(remaining))
                        if let pace = SessionPace(usedPercent: value, secondsToReset: remaining) {
                            Text(pace.reachesReset
                                 ? "To reset · \(pace.pointsLabel) pts"
                                 : "Next hour · \(pace.pointsLabel) pts")
                                .monospacedDigit()
                                .help("An even share of remaining percentage points, up to the next reset. Actual usage varies.")
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func countdownText(_ remaining: TimeInterval) -> String {
        guard remaining.isFinite, remaining < Double(Int.max) else { return "Reset unavailable" }
        guard remaining > 0 else { return "Reset due" }
        if remaining < 60 { return "Resets in <1m" }
        let hours = Int(remaining) / 3600
        let minutes = (Int(remaining) % 3600) / 60
        if hours >= 24 {
            let days = hours / 24
            let remHours = hours % 24
            return "Resets \(days)d \(remHours)h"
        }
        return "Resets \(hours)h \(minutes)m"
    }
}

// MARK: - Model Breakdown Row

struct ModelBreakdownRow: View {
    let opus: UsageBucket?
    let sonnet: UsageBucket?

    @ViewBuilder
    var body: some View {
        let opusPct = opus?.utilization ?? 0
        let sonnetPct = sonnet?.utilization ?? 0
        if opusPct > 0 || sonnetPct > 0 {
            HStack(spacing: 12) {
                modelBar(label: "Opus", pct: opusPct, color: .indigo)
                modelBar(label: "Sonnet", pct: sonnetPct, color: .teal)
            }
        }
    }

    private func modelBar(label: String, pct: Double, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.gray.opacity(0.15))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [color, color.opacity(0.6)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(2, geo.size.width * min(pct / 100, 1.0)))
                }
            }
            .frame(height: 5)
            .clipShape(Capsule())

            Text(String(format: "%.0f%%", pct))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .trailing)
        }
    }
}

// MARK: - Extra Usage Row

struct ExtraUsageRow: View {
    let extra: ExtraUsage

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Extra Usage")
                    .font(.subheadline.weight(.medium))
                Spacer()
                if let used = extra.usedCredits, let limit = extra.monthlyLimit, limit > 0 {
                    Text(String(format: "$%.2f / $%.2f", used / 100, limit / 100))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if let util = extra.utilization {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.gray.opacity(0.15))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [.purple, .purple.opacity(0.6)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geo.size.width * min(util / 100, 1.0))
                    }
                }
                .frame(height: 6)
                .clipShape(Capsule())
            }
        }
    }
}
