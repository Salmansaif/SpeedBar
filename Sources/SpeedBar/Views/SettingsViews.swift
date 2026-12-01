import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: General

struct GeneralSettingsView: View {
    @Bindable var prefs = Preferences.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $prefs.autoStartOnOpen) {
                    Text("Start test automatically")
                    Text("Clicking the menu bar icon starts a test right away. When off, you get a Start button instead.")
                }
                Picker(selection: $prefs.autoTestInterval) {
                    ForEach(AutoTestInterval.allCases) { Text($0.label).tag($0) }
                } label: {
                    Text("Background tests")
                    Text("Run tests on a schedule and save them to History.")
                }
            } header: {
                Text("Testing")
            }

            Section("Menu Bar") {
                Picker("Show in menu bar", selection: $prefs.menuBarDisplay) {
                    ForEach(MenuBarDisplay.allCases) { Text($0.label).tag($0) }
                }
            }

            Section("Behavior") {
                Toggle("Launch at login", isOn: Binding(
                    get: { _ = prefs.launchAtLoginToken; return prefs.launchAtLogin },
                    set: { prefs.launchAtLogin = $0 }
                ))
                Toggle("Play sound when a test finishes", isOn: $prefs.playSound)
                Toggle("Show public IP address", isOn: $prefs.showIPAddress)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 440)
    }
}

// MARK: Test

struct TestSettingsView: View {
    @Bindable var prefs = Preferences.shared

    var body: some View {
        Form {
            Section("Display") {
                Picker("Speed unit", selection: $prefs.unit) {
                    ForEach(SpeedUnit.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker(selection: $prefs.gaugeScale) {
                    ForEach(GaugeScale.allCases) { Text($0.label).tag($0) }
                } label: {
                    Text("Speedometer scale")
                    Text("Pick the range closest to your plan's top speed.")
                }
            }

            Section {
                Picker("Duration per phase", selection: $prefs.testDuration) {
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                    Text("15 seconds").tag(15.0)
                    Text("20 seconds").tag(20.0)
                }
                Stepper(value: $prefs.connections, in: 1...16) {
                    HStack {
                        Text("Parallel connections")
                        Spacer()
                        Text("\(prefs.connections)").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Stepper(value: $prefs.latencySamples, in: 5...50, step: 5) {
                    HStack {
                        Text("Latency samples")
                        Spacer()
                        Text("\(prefs.latencySamples)").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Toggle("Include upload test", isOn: $prefs.includeUpload)
            } header: {
                Text("Measurement")
            } footer: {
                Text("More connections and longer tests are more accurate on fast lines but use more data. Tests run against Cloudflare's global speed test network.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Spacer()
                    Button("Restore Defaults") { prefs.resetToDefaults() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 440)
    }
}

// MARK: History

struct HistorySettingsView: View {
    var model = SpeedTestModel.shared
    @Bindable var prefs = Preferences.shared
    @State private var selection = Set<TestResult.ID>()
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 0) {
            if model.history.isEmpty {
                ContentUnavailableView("No Tests Yet", systemImage: "gauge.with.dots.needle.33percent",
                                       description: Text("Results from your speed tests will appear here."))
                    .frame(maxHeight: .infinity)
            } else {
                summary
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                Table(model.history, selection: $selection) {
                    TableColumn("Date") { r in
                        Text(r.date.formatted(date: .abbreviated, time: .shortened))
                    }
                    .width(min: 120, ideal: 140)
                    TableColumn("Download") { r in Text("\(prefs.unit.format(r.download)) \(prefs.unit.label)").monospacedDigit() }
                    TableColumn("Upload") { r in
                        Text(r.upload.map { "\(prefs.unit.format($0)) \(prefs.unit.label)" } ?? "—").monospacedDigit()
                    }
                    TableColumn("Ping") { r in Text(String(format: "%.0f ms", r.ping)).monospacedDigit() }
                        .width(60)
                    TableColumn("Network") { r in Text(r.server?.isp ?? "—") }
                }
                .contextMenu(forSelectionType: TestResult.ID.self) { ids in
                    Button("Delete", role: .destructive) { model.deleteResults(ids) }
                }
                .onDeleteCommand { model.deleteResults(selection) }
            }

            Divider()
            HStack {
                Toggle("Keep history", isOn: $prefs.keepHistory)
                    .toggleStyle(.checkbox)
                Spacer()
                Button("Export CSV…", action: exportCSV)
                    .disabled(model.history.isEmpty)
                Button("Clear History…") { confirmClear = true }
                    .disabled(model.history.isEmpty)
            }
            .padding(12)
        }
        .frame(width: 620, height: 440)
        .confirmationDialog("Clear all saved results?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { model.clearHistory() }
        } message: {
            Text("This removes \(model.history.count) saved results and can't be undone.")
        }
    }

    private var summary: some View {
        let h = model.history
        let avgDown = h.map(\.download).reduce(0, +) / Double(h.count)
        let ups = h.compactMap(\.upload)
        let avgUp = ups.isEmpty ? nil : ups.reduce(0, +) / Double(ups.count)
        let avgPing = h.map(\.ping).reduce(0, +) / Double(h.count)
        return HStack(spacing: 12) {
            SummaryCard(title: "Avg. Download", value: prefs.unit.format(avgDown), unit: prefs.unit.label, tint: Theme.downloadTint)
            SummaryCard(title: "Avg. Upload", value: avgUp.map { prefs.unit.format($0) } ?? "—", unit: prefs.unit.label, tint: Theme.uploadTint)
            SummaryCard(title: "Avg. Ping", value: String(format: "%.0f", avgPing), unit: "ms", tint: .green)
            SummaryCard(title: "Tests", value: "\(h.count)", unit: "", tint: .secondary)
        }
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "SpeedBar History.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let iso = ISO8601DateFormatter()
        var csv = "date,download_mbps,upload_mbps,ping_ms,jitter_ms,isp,server\n"
        for r in model.history {
            let isp = (r.server?.isp ?? "").replacingOccurrences(of: "\"", with: "\"\"")
            let server = (r.server?.serverLabel ?? "").replacingOccurrences(of: "\"", with: "\"\"")
            csv += "\(iso.string(from: r.date)),\(String(format: "%.2f", r.download)),\(r.upload.map { String(format: "%.2f", $0) } ?? ""),\(String(format: "%.1f", r.ping)),\(String(format: "%.1f", r.jitter)),\"\(isp)\",\"\(server)\"\n"
        }
        try? csv.write(to: url, atomically: true, encoding: .utf8)
    }
}

private struct SummaryCard: View {
    var title: String
    var value: String
    var unit: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(unit)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(tint.opacity(0.12)), in: .rect(cornerRadius: 14))
    }
}

// MARK: About

struct AboutSettingsView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "gauge.with.needle.fill")
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(LinearGradient(colors: Theme.download, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 104, height: 104)
                .glassEffect(.regular, in: .rect(cornerRadius: 26))
            VStack(spacing: 4) {
                Text("SpeedBar").font(.system(size: 22, weight: .bold, design: .rounded))
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                    .foregroundStyle(.secondary)
            }
            Text("A minimal menu bar speed test. Measurements use Cloudflare's public speed test endpoints (speed.cloudflare.com).")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(width: 360)
        }
        .frame(width: 520, height: 340)
    }
}
