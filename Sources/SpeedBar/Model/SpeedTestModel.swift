import AppKit
import Observation

struct TestResult: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var download: Double
    var upload: Double?
    var ping: Double
    var jitter: Double
    var server: ServerInfo?
}

struct SpeedSample: Identifiable, Equatable {
    let id: Int
    let value: Double
    /// Position within its phase, 0…1 (elapsed / duration).
    let progress: Double
}

enum TestPhase: Equatable {
    case idle, connecting, latency, download, upload, finished
    case failed(String)

    var isRunning: Bool {
        switch self {
        case .connecting, .latency, .download, .upload: true
        default: false
        }
    }

    var title: String {
        switch self {
        case .idle: "Ready"
        case .connecting: "Connecting…"
        case .latency: "Measuring latency…"
        case .download: "Testing download…"
        case .upload: "Testing upload…"
        case .finished: "Complete"
        case .failed: "Test failed"
        }
    }
}

@MainActor
@Observable
final class SpeedTestModel {
    static let shared = SpeedTestModel()

    private(set) var phase: TestPhase = .idle
    /// Current value shown on the gauge, in Mbps.
    private(set) var gaugeValue: Double = 0
    private(set) var phaseProgress: Double = 0

    private(set) var download: Double?
    private(set) var upload: Double?
    private(set) var ping: Double?
    private(set) var jitter: Double?
    private(set) var server: ServerInfo?

    private(set) var downloadSamples: [SpeedSample] = []
    private(set) var uploadSamples: [SpeedSample] = []

    private(set) var history: [TestResult] = []
    var lastResult: TestResult? { history.first }

    /// Called whenever something the menu bar shows changes.
    var onDisplayChange: (() -> Void)?

    private var task: Task<Void, Never>?
    private let engine = SpeedTestEngine()
    private let prefs = Preferences.shared
    private let historyKey = "history.v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: historyKey),
           let saved = try? JSONDecoder().decode([TestResult].self, from: data) {
            history = saved
            if let last = saved.first {
                download = last.download
                upload = last.upload
                ping = last.ping
                jitter = last.jitter
                server = last.server
            }
        }
    }

    var isRunning: Bool { phase.isRunning }

    func toggle() { isRunning ? stop() : start() }

    func start() {
        guard !isRunning else { return }
        task?.cancel()
        resetForRun()
        phase = .connecting
        notify()

        let duration = prefs.testDuration
        let connections = prefs.connections
        let samples = prefs.latencySamples
        let includeUpload = prefs.includeUpload

        task = Task { [weak self] in
            guard let self else { return }
            do {
                server = try? await engine.fetchServerInfo()
                try Task.checkCancellation()

                phase = .latency
                let latency = try await engine.measureLatency(samples: samples) { rtt in
                    await self.reportLatency(rtt, total: samples)
                }
                ping = latency.ping
                jitter = latency.jitter

                phase = .download
                phaseProgress = 0
                notify()
                download = try await engine.measureThroughput(.download, duration: duration, connections: connections) { mbps, fraction in
                    await self.report(mbps: mbps, fraction: fraction, upload: false)
                }
                gaugeValue = download ?? 0

                if includeUpload {
                    try await Task.sleep(for: .milliseconds(400))
                    phase = .upload
                    phaseProgress = 0
                    gaugeValue = 0
                    notify()
                    upload = try await engine.measureThroughput(.upload, duration: duration, connections: connections) { mbps, fraction in
                        await self.report(mbps: mbps, fraction: fraction, upload: true)
                    }
                    gaugeValue = upload ?? 0
                }

                finish()
            } catch is CancellationError {
                phase = .idle
                gaugeValue = 0
                notify()
            } catch {
                if Task.isCancelled {
                    phase = .idle
                } else {
                    phase = .failed(error.localizedDescription)
                }
                gaugeValue = 0
                notify()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        phase = .idle
        gaugeValue = 0
        phaseProgress = 0
        restoreLastResult()
        notify()
    }

    /// Called when the popover opens without auto-start: show a fresh Start button.
    func prepareForOpen() {
        guard !isRunning else { return }
        phase = .idle
        gaugeValue = 0
        restoreLastResult()
    }

    func clearHistory() {
        history = []
        persistHistory()
        notify()
    }

    func deleteResults(_ ids: Set<TestResult.ID>) {
        history.removeAll { ids.contains($0.id) }
        persistHistory()
        notify()
    }

    func debugSet(phase: TestPhase, gauge: Double, down: Double?, up: Double?, ping: Double?, jitter: Double?,
                  server: ServerInfo?, dl: [SpeedSample], ul: [SpeedSample]) {
        self.phase = phase
        gaugeValue = gauge
        download = down
        upload = up
        self.ping = ping
        self.jitter = jitter
        self.server = server
        downloadSamples = dl
        uploadSamples = ul
    }

    // MARK: Private

    private var latencyCount = 0
    private var latencyValues: [Double] = []

    private func reportLatency(_ rtt: Double, total: Int) {
        latencyCount += 1
        latencyValues.append(rtt)
        let sorted = latencyValues.sorted()
        ping = sorted[sorted.count / 2]
        phaseProgress = Double(latencyCount) / Double(max(1, total))
    }

    private func report(mbps: Double, fraction: Double, upload: Bool) {
        gaugeValue = mbps
        phaseProgress = fraction
        if upload {
            uploadSamples.append(SpeedSample(id: uploadSamples.count, value: mbps, progress: fraction))
            self.upload = mbps
        } else {
            downloadSamples.append(SpeedSample(id: downloadSamples.count, value: mbps, progress: fraction))
            self.download = mbps
        }
        notify()
    }

    private func finish() {
        phase = .finished
        phaseProgress = 1
        let result = TestResult(date: .now, download: download ?? 0, upload: upload,
                                ping: ping ?? 0, jitter: jitter ?? 0, server: server)
        if prefs.keepHistory {
            history.insert(result, at: 0)
            if history.count > 500 { history.removeLast(history.count - 500) }
        } else {
            history = [result]
        }
        persistHistory()
        if prefs.playSound { NSSound(named: "Glass")?.play() }
        notify()
    }

    private func resetForRun() {
        latencyCount = 0
        latencyValues = []
        download = nil
        upload = nil
        ping = nil
        jitter = nil
        gaugeValue = 0
        phaseProgress = 0
        downloadSamples = []
        uploadSamples = []
    }

    private func restoreLastResult() {
        guard let last = lastResult else {
            resetForRun()
            return
        }
        download = last.download
        upload = last.upload
        ping = last.ping
        jitter = last.jitter
        server = last.server ?? server
        downloadSamples = []
        uploadSamples = []
    }

    private func persistHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    private func notify() { onDisplayChange?() }
}
