import Foundation

/// Connection details reported by the test server.
struct ServerInfo: Codable, Equatable, Sendable {
    var isp: String
    var ip: String
    var clientCity: String
    var serverCity: String
    var serverCode: String
    var country: String
    var httpProtocol: String

    var serverLabel: String {
        serverCity.isEmpty ? "Cloudflare \(serverCode)" : "\(serverCity) (\(serverCode))"
    }
}

enum SpeedTestError: LocalizedError {
    case noConnection
    case serverUnreachable

    var errorDescription: String? {
        switch self {
        case .noConnection: "No data was transferred. Check your internet connection."
        case .serverUnreachable: "The test server could not be reached."
        }
    }
}

/// Speed test against Cloudflare's public speed test edge (speed.cloudflare.com).
/// Latency is time-to-first-byte on a warm connection minus server processing time;
/// throughput is measured over several parallel streams, ignoring a warm-up window.
struct SpeedTestEngine: Sendable {
    static let base = URL(string: "https://speed.cloudflare.com")!
    static let userAgent = "SpeedBar/1.0 (macOS)"

    private static func request(_ url: URL, method: String = "GET") -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
        r.httpMethod = method
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("https://speed.cloudflare.com/", forHTTPHeaderField: "Referer")
        return r
    }

    private static func makeSession(delegate: URLSessionDelegate? = nil, connections: Int = 1) -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        c.httpMaximumConnectionsPerHost = max(1, connections)
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: delegate, delegateQueue: nil)
    }

    // MARK: Server metadata

    func fetchServerInfo() async throws -> ServerInfo {
        let session = Self.makeSession()
        defer { session.finishTasksAndInvalidate() }
        let (data, _) = try await session.data(for: Self.request(Self.base.appending(path: "meta")))
        struct Meta: Decodable {
            struct Colo: Decodable { var iata: String?; var city: String? }
            var clientIp: String?
            var asOrganization: String?
            var city: String?
            var country: String?
            var httpProtocol: String?
            var colo: Colo?
        }
        let m = try JSONDecoder().decode(Meta.self, from: data)
        guard m.clientIp != nil else { throw SpeedTestError.serverUnreachable }
        return ServerInfo(
            isp: m.asOrganization ?? "Unknown network",
            ip: m.clientIp ?? "",
            clientCity: m.city ?? "",
            serverCity: (m.colo?.city ?? "").replacingOccurrences(of: "-", with: " "),
            serverCode: m.colo?.iata ?? "",
            country: m.country ?? "",
            httpProtocol: m.httpProtocol ?? ""
        )
    }

    // MARK: Latency

    struct LatencyResult: Sendable { var ping: Double; var jitter: Double }

    func measureLatency(samples: Int, onSample: @Sendable (Double) async -> Void) async throws -> LatencyResult {
        let session = Self.makeSession()
        defer { session.invalidateAndCancel() }
        let url = Self.base.appending(path: "__down").appending(queryItems: [URLQueryItem(name: "bytes", value: "0")])

        var values: [Double] = []
        let warmups = 2
        for i in 0..<(samples + warmups) {
            try Task.checkCancellation()
            let collector = MetricsCollector()
            let (_, response) = try await session.data(for: Self.request(url), delegate: collector)
            guard let ttfb = collector.ttfb else { continue }
            let server = Self.serverProcessingTime(response as? HTTPURLResponse)
            let rtt = max(0.3, ttfb * 1000 - server)
            if i >= warmups {
                values.append(rtt)
                await onSample(rtt)
            }
        }
        guard !values.isEmpty else { throw SpeedTestError.serverUnreachable }
        let sorted = values.sorted()
        let median = sorted[sorted.count / 2]
        var jitter = 0.0
        if values.count > 1 {
            jitter = zip(values.dropFirst(), values).map { abs($0 - $1) }.reduce(0, +) / Double(values.count - 1)
        }
        return LatencyResult(ping: median, jitter: jitter)
    }

    /// Sums `dur=` entries of the `Server-Timing` header (milliseconds).
    private static func serverProcessingTime(_ response: HTTPURLResponse?) -> Double {
        guard let header = response?.value(forHTTPHeaderField: "Server-Timing") else { return 0 }
        var total = 0.0
        for entry in header.split(separator: ",") where !entry.contains("cfL4") {
            for part in entry.split(separator: ";") {
                let p = part.trimmingCharacters(in: .whitespaces)
                if p.hasPrefix("dur="), let v = Double(p.dropFirst(4)) { total += v }
            }
        }
        return total
    }

    // MARK: Throughput

    enum Direction: Sendable { case download, upload }

    /// Runs a throughput phase for `duration` seconds. `onProgress(mbps, fraction)` is called ~10×/s.
    func measureThroughput(
        _ direction: Direction,
        duration: Double,
        connections: Int,
        onProgress: @Sendable (Double, Double) async -> Void
    ) async throws -> Double {
        let counter = TransferCounter()
        let session = Self.makeSession(delegate: counter, connections: connections)
        let uploadPayload = Data(count: 8_000_000)
        let downloadURL = Self.base.appending(path: "__down")
            .appending(queryItems: [URLQueryItem(name: "bytes", value: "50000000")])
        let uploadURL = Self.base.appending(path: "__up")

        let workers = Task.detached {
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<max(1, connections) {
                    group.addTask {
                        while !Task.isCancelled && !counter.isStopped {
                            let task: URLSessionTask
                            switch direction {
                            case .download:
                                task = session.dataTask(with: Self.request(downloadURL))
                            case .upload:
                                var r = Self.request(uploadURL, method: "POST")
                                r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                                task = session.uploadTask(with: r, from: uploadPayload)
                            }
                            let ok = await counter.run(task)
                            if !ok && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(250)) }
                        }
                    }
                }
            }
        }
        defer {
            workers.cancel()
            counter.stop()
            session.invalidateAndCancel()
        }

        let clock = ContinuousClock()
        let start = clock.now
        var samples: [(t: Double, bytes: Int64)] = [(0, 0)]
        let warmup = min(2.0, duration * 0.25)

        while true {
            try await Task.sleep(for: .milliseconds(100))
            let t = (clock.now - start).seconds
            let bytes = counter.bytes
            samples.append((t, bytes))

            // Live value: throughput over the trailing ~1 second.
            let windowStart = samples.last(where: { $0.t <= t - 1.0 }) ?? samples[0]
            let dt = t - windowStart.t
            let live = dt > 0 ? Double(bytes - windowStart.bytes) * 8 / dt / 1_000_000 : 0
            await onProgress(max(0, live), min(1, t / duration))

            if t >= duration { break }
            if t > 5, bytes == 0 { throw SpeedTestError.noConnection }
        }

        guard let last = samples.last, last.bytes > 0 else { throw SpeedTestError.noConnection }
        let from = samples.first(where: { $0.t >= warmup }) ?? samples[0]
        let span = last.t - from.t
        guard span > 0 else { return 0 }
        return Double(last.bytes - from.bytes) * 8 / span / 1_000_000
    }
}

private extension Duration {
    var seconds: Double {
        let c = components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }
}

// MARK: - URLSession delegates

/// Collects time-to-first-byte for a single request.
private final class MetricsCollector: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _ttfb: Double?
    var ttfb: Double? { lock.withLock { _ttfb } }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let m = metrics.transactionMetrics.last,
              let req = m.requestStartDate ?? m.fetchStartDate,
              let res = m.responseStartDate else { return }
        lock.withLock { _ttfb = res.timeIntervalSince(req) }
    }
}

/// Counts bytes moved across all tasks of a session and bridges task completion to async.
private final class TransferCounter: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _bytes: Int64 = 0
    private var waiters: [Int: CheckedContinuation<Bool, Never>] = [:]
    private var stopped = false

    var bytes: Int64 { lock.withLock { _bytes } }
    var isStopped: Bool { lock.withLock { stopped } }

    func run(_ task: URLSessionTask) async -> Bool {
        await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                let accepted = lock.withLock {
                    if stopped { return false }
                    waiters[task.taskIdentifier] = c
                    return true
                }
                if accepted { task.resume() } else { c.resume(returning: false) }
            }
        } onCancel: {
            task.cancel()
        }
    }

    /// Stops accepting new work and releases everything still waiting.
    func stop() {
        let pending = lock.withLock {
            stopped = true
            let w = waiters
            waiters = [:]
            return w
        }
        pending.values.forEach { $0.resume(returning: false) }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard dataTask.originalRequest?.httpMethod != "POST" else { return }
        lock.withLock { _bytes += Int64(data.count) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        lock.withLock { _bytes += bytesSent }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let c = lock.withLock { waiters.removeValue(forKey: task.taskIdentifier) }
        c?.resume(returning: error == nil)
    }
}
