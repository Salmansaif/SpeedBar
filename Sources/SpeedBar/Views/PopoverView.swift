import Charts
import SwiftUI

struct PopoverView: View {
    var model = SpeedTestModel.shared
    var prefs = Preferences.shared
    var openSettings: () -> Void
    var quit: () -> Void

    static let width: CGFloat = 664
    private static let margin: CGFloat = 20
    private static let gaugeSize: CGFloat = 240
    /// The arc's end caps sit at 45° below centre; the action button lives level with them.
    private static let actionOffset: CGFloat = (gaugeSize / 2 - 7) * 0.7071
    /// Visible bottom of the gauge (end caps / action button) measured from its top.
    private static let gaugeVisibleHeight: CGFloat = gaugeSize / 2 + actionOffset + 12

    var body: some View {
        VStack(spacing: 14) {
            header
            HStack(alignment: .top, spacing: 18) {
                gaugeSection
                    .frame(width: Self.gaugeSize, height: Self.gaugeSize)
                    .frame(height: Self.gaugeVisibleHeight, alignment: .top)
                detailsColumn
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Self.margin)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "gauge.with.needle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LinearGradient(colors: Theme.download, startPoint: .topLeading, endPoint: .bottomTrailing))
            Text("SpeedBar")
                .font(.system(size: 14, weight: .semibold, design: .rounded))

            statusPill

            Spacer()

            HStack(spacing: 6) {
                headerButton("arrow.clockwise", help: "Run test again") { model.stop(); model.start() }
                    .disabled(model.isRunning)
                headerButton("gearshape", help: "Settings…", action: openSettings)
                headerButton("power", help: "Quit SpeedBar", action: quit)
            }
        }
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            if model.isRunning {
                ProgressView().controlSize(.mini)
            } else if case .failed = model.phase {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            } else if model.phase == .finished {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            Text(statusText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(.primary.opacity(0.06), in: .capsule)
        .animation(.smooth, value: model.phase)
    }

    private var statusText: String {
        if model.phase == .idle, let last = model.lastResult {
            return "Last test " + last.date.formatted(.relative(presentation: .named))
        }
        return model.phase.title
    }

    private func headerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 18, height: 18)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .help(help)
    }

    // MARK: Gauge

    private var gaugeColors: [Color] {
        switch model.phase {
        case .upload: Theme.upload
        case .download, .finished: Theme.download
        default: Theme.download
        }
    }

    private var gaugeDisplayValue: Double {
        switch model.phase {
        case .download, .upload: model.gaugeValue
        case .finished: model.download ?? 0
        default: 0
        }
    }

    private var showsStartButton: Bool {
        switch model.phase {
        case .idle: true
        default: false
        }
    }

    private var gaugeSection: some View {
        ZStack {
            GaugeView(value: gaugeDisplayValue, scale: prefs.gaugeScale, unit: prefs.unit,
                      colors: gaugeColors, active: !showsStartButton)

            if showsStartButton {
                startButton
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            } else if case .failed(let message) = model.phase {
                failedCenter(message)
                    .transition(.opacity)
            } else {
                readout
                    .transition(.opacity)
            }

            // Action in the gap between the arc's end caps
            bottomAction
                .offset(y: Self.actionOffset)
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: showsStartButton)
    }

    private var startButton: some View {
        Button {
            model.start()
        } label: {
            Image(systemName: "bolt.fill")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                .frame(width: 96, height: 96)
        }
        .buttonStyle(OrbButtonStyle(colors: Theme.download))
        .help("Start test")
        .accessibilityLabel("Start test")
        .keyboardShortcut(.defaultAction)
    }

    private var readout: some View {
        VStack(spacing: 2) {
            Text(model.phase == .latency || model.phase == .connecting ? "—" : prefs.unit.format(gaugeDisplayValue))
                .font(.system(size: 38, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(model.isRunning ? .identity : .numericText(value: gaugeDisplayValue))
                .animation(.smooth(duration: 0.25), value: gaugeDisplayValue)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 4) {
                Image(systemName: model.phase == .upload ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                    .foregroundStyle(model.phase == .upload ? Theme.uploadTint : Theme.downloadTint)
                Text(prefs.unit.label)
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 12, weight: .semibold))
        }
        .frame(width: 140)
    }

    private func failedCenter(_ message: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(width: 130)
        }
    }

    @ViewBuilder
    private var bottomAction: some View {
        if model.isRunning {
            Button(role: .cancel) { model.stop() } label: {
                Label("Stop", systemImage: "stop.fill").font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        } else if !showsStartButton {
            Button { model.start() } label: {
                Label(model.phase == .finished ? "Test Again" : "Try Again", systemImage: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
    }

    // MARK: Details

    private var detailsColumn: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                MetricTile(title: "Download", symbol: "arrow.down", tint: Theme.downloadTint,
                           value: model.download, unit: prefs.unit,
                           highlighted: model.phase == .download)
                MetricTile(title: "Upload", symbol: "arrow.up", tint: Theme.uploadTint,
                           value: prefs.includeUpload || model.upload != nil ? model.upload : nil, unit: prefs.unit,
                           highlighted: model.phase == .upload,
                           disabled: !prefs.includeUpload && model.upload == nil)
            }

            SpeedChart(download: model.downloadSamples, upload: model.uploadSamples, unit: prefs.unit,
                       phases: prefs.includeUpload || !model.uploadSamples.isEmpty ? 2 : 1)
                .frame(height: 58)
                .insetCard()

            HStack(spacing: 10) {
                StatChip(symbol: "dot.radiowaves.left.and.right", title: "Ping",
                         value: model.ping.map { String(format: "%.0f", $0) }, unit: "ms",
                         active: model.phase == .latency)
                StatChip(symbol: "waveform.path.ecg", title: "Jitter",
                         value: model.jitter.map { String(format: "%.1f", $0) }, unit: "ms",
                         active: model.phase == .latency)
            }

            HStack(spacing: 10) {
                InfoRow(symbol: "server.rack", title: model.server?.serverLabel ?? "Cloudflare",
                        subtitle: "Test server")
                InfoRow(symbol: "network", title: model.server?.isp ?? "—",
                        subtitle: networkSubtitle)
            }
        }
    }

    private var networkSubtitle: String {
        guard let s = model.server else { return "Your network" }
        if prefs.showIPAddress, !s.ip.isEmpty { return s.ip }
        return s.clientCity.isEmpty ? "Your network" : s.clientCity
    }
}

// MARK: - Components

/// Glowing gradient orb with a glass highlight; springs when pressed.
private struct OrbButtonStyle: ButtonStyle {
    var colors: [Color]
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                ZStack {
                    Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    Circle().fill(LinearGradient(colors: [.white.opacity(0.45), .clear], startPoint: .top, endPoint: .center))
                        .padding(3)
                        .blendMode(.plusLighter)
                    Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
                }
                .shadow(color: colors.last!.opacity(hovering ? 0.75 : 0.5), radius: hovering ? 22 : 14)
            }
            .glassEffect(.clear.interactive(), in: .circle)
            .scaleEffect(configuration.isPressed ? 0.94 : (hovering ? 1.04 : 1))
            .animation(.spring(duration: 0.3, bounce: 0.4), value: configuration.isPressed)
            .animation(.smooth(duration: 0.2), value: hovering)
            .onHover { hovering = $0 }
    }
}

private struct MetricTile: View {
    var title: String
    var symbol: String
    var tint: Color
    var value: Double?
    var unit: SpeedUnit
    var highlighted: Bool
    var disabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(tint.gradient, in: .circle)
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(unit.label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            Text(disabled ? "Off" : value.map { unit.format($0) } ?? "—")
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(disabled ? .tertiary : .primary)
                .contentTransition(highlighted ? .identity : .numericText(value: value ?? 0))
                .animation(.smooth(duration: 0.25), value: value)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .insetCard(highlight: highlighted ? tint : nil)
        .animation(.smooth, value: highlighted)
    }
}

private struct StatChip: View {
    var symbol: String
    var title: String
    var value: String?
    var unit: String
    var active: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .symbolEffect(.variableColor.iterative, isActive: active)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(value ?? "—")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(unit)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .insetCard()
    }
}

private struct InfoRow: View {
    var symbol: String
    var title: String
    var subtitle: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(.primary.opacity(0.06), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct SpeedChart: View {
    var download: [SpeedSample]
    var upload: [SpeedSample]
    var unit: SpeedUnit
    /// 1 = download only, 2 = download then upload.
    var phases: Int

    /// Same gap as between the Download and Upload cards, so each half sits under its card.
    private let gap: CGFloat = 10

    private struct Point: Identifiable {
        let id: Int
        let x: Double   // phase progress, 0…1
        let y: Double
    }

    private func points(_ samples: [SpeedSample]) -> [Point] {
        samples.map { Point(id: $0.id, x: $0.progress, y: unit.convert($0.value)) }
    }

    var body: some View {
        let d = points(download)
        let u = points(upload)
        // Shared y-scale so download and upload stay comparable.
        let maxY = max(1, (d + u).map(\.y).max() ?? 1) * 1.15
        ZStack {
            if d.isEmpty && u.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "chart.xyaxis.line")
                    Text("Live throughput appears here during a test")
                }
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            } else {
                HStack(spacing: gap) {
                    series(d, line: Theme.download[0], fill: Theme.downloadTint, maxY: maxY)
                    if phases > 1 {
                        series(u, line: Theme.upload[0], fill: Theme.uploadTint, maxY: maxY)
                    }
                }
                .padding(.vertical, 6)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
    }

    private func series(_ pts: [Point], line: Color, fill: Color, maxY: Double) -> some View {
        Chart(pts) { p in
            AreaMark(x: .value("t", p.x), y: .value("speed", p.y))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(LinearGradient(colors: [fill.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("t", p.x), y: .value("speed", p.y))
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                .foregroundStyle(line)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartYScale(domain: 0...maxY)
        .chartXScale(domain: 0...1, range: .plotDimension(padding: 0))
        .frame(maxWidth: .infinity)
    }
}
