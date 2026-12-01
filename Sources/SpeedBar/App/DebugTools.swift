import AppKit
import SwiftUI

/// Developer helpers, triggered by launch arguments:
///   --cli-test            run one test, print results, exit
///   --snapshot <dir>      render the popover in several states to PNGs, exit
@MainActor
enum DebugTools {
    static func handleLaunchArguments() -> Bool {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--cli-test") {
            runCLITest()
            return true
        }
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            snapshot(to: URL(fileURLWithPath: args[i + 1]))
            return true
        }
        return false
    }

    private static func runCLITest() {
        let model = SpeedTestModel.shared
        var lastPhase = model.phase
        model.onDisplayChange = {
            if model.phase != lastPhase {
                lastPhase = model.phase
                print("phase:", model.phase.title, "ping:", model.ping ?? -1)
            }
            if model.phase == .finished || { if case .failed = model.phase { return true }; return false }() {
                print(String(format: "RESULT down=%.2f up=%.2f ping=%.1f jitter=%.2f",
                             model.download ?? -1, model.upload ?? -1, model.ping ?? -1, model.jitter ?? -1))
                print("server:", model.server.map { "\($0.serverLabel) / \($0.isp)" } ?? "nil", "state:", model.phase)
                exit(0)
            }
        }
        model.start()
    }

    private static func snapshot(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = SpeedTestModel.shared
        let server = ServerInfo(isp: "Ziggo B.V.", ip: "203.0.113.7", clientCity: "Utrecht",
                                serverCity: "Amsterdam", serverCode: "AMS", country: "NL", httpProtocol: "HTTP/2")
        let states: [(String, () -> Void)] = [
            ("idle", { model.debugApply(phase: .idle, gauge: 0, down: nil, up: nil, ping: nil, jitter: nil, server: server, dl: [], ul: []) }),
            ("download", { model.debugApply(phase: .download, gauge: 412.7, down: 412.7, up: nil, ping: 13, jitter: 3.3, server: server,
                                            dl: demoCurve(60, peak: 420), ul: []) }),
            ("upload", { model.debugApply(phase: .upload, gauge: 61.9, down: 438.2, up: 61.9, ping: 13, jitter: 3.3, server: server,
                                          dl: demoCurve(100, peak: 440), ul: demoCurve(45, peak: 64)) }),
            ("finished", { model.debugApply(phase: .finished, gauge: 438.2, down: 438.2, up: 63.4, ping: 13, jitter: 3.3, server: server,
                                            dl: demoCurve(100, peak: 440), ul: demoCurve(100, peak: 64)) }),
        ]
        for appearance in [NSAppearance.Name.darkAqua, .aqua] {
            for (name, apply) in states {
                apply()
                let view = PopoverView(openSettings: {}, quit: {})
                    .background(appearance == .darkAqua ? Color(white: 0.12) : Color(white: 0.96))
                let png = render(view, size: nil, appearance: appearance)
                try? png?.write(to: dir.appendingPathComponent("popover-\(name)-\(appearance == .darkAqua ? "dark" : "light").png"))
            }
        }
        let settings: [(String, AnyView, CGSize)] = [
            ("general", AnyView(GeneralSettingsView()), CGSize(width: 520, height: 440)),
            ("test", AnyView(TestSettingsView()), CGSize(width: 520, height: 440)),
            ("about", AnyView(AboutSettingsView()), CGSize(width: 520, height: 340)),
        ]
        for (name, view, size) in settings {
            let png = render(view.background(Color(nsColor: .windowBackgroundColor)), size: size, appearance: .darkAqua)
            try? png?.write(to: dir.appendingPathComponent("settings-\(name).png"))
        }
        print("Snapshots written to \(dir.path)")
    }

    private static func demoCurve(_ n: Int, peak: Double) -> [Double] {
        (0..<n).map { i in
            let t = Double(i) / 12
            return peak * (1 - exp(-t)) * (0.94 + 0.06 * sin(Double(i) * 0.7))
        }
    }

    private static func render<V: View>(_ view: V, size: CGSize?, appearance: NSAppearance.Name) -> Data? {
        let host = NSHostingView(rootView: view.frame(width: size?.width, height: size?.height))
        host.frame = NSRect(origin: .zero, size: size ?? host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}

extension SpeedTestModel {
    func debugApply(phase: TestPhase, gauge: Double, down: Double?, up: Double?, ping: Double?, jitter: Double?,
                    server: ServerInfo?, dl: [Double], ul: [Double]) {
        debugSet(phase: phase, gauge: gauge, down: down, up: up, ping: ping, jitter: jitter, server: server,
                 dl: dl.enumerated().map { SpeedSample(id: $0.offset, value: $0.element, progress: Double($0.offset + 1) / 100) },
                 ul: ul.enumerated().map { SpeedSample(id: $0.offset, value: $0.element, progress: Double($0.offset + 1) / 100) })
    }
}
