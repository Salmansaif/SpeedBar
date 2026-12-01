import Foundation
import Observation
import ServiceManagement

enum SpeedUnit: String, CaseIterable, Identifiable {
    case mbps, mbytes, gbps
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mbps: "Mbps"
        case .mbytes: "MB/s"
        case .gbps: "Gbps"
        }
    }
    /// Converts megabits per second into this unit.
    func convert(_ mbps: Double) -> Double {
        switch self {
        case .mbps: mbps
        case .mbytes: mbps / 8
        case .gbps: mbps / 1000
        }
    }
    func format(_ mbps: Double) -> String {
        let v = convert(mbps)
        switch self {
        case .gbps: return String(format: "%.2f", v)
        default:
            if v >= 1000 { return String(format: "%.0f", v) }
            if v >= 100 { return String(format: "%.1f", v) }
            return String(format: "%.2f", v)
        }
    }
}

enum GaugeScale: Int, CaseIterable, Identifiable {
    case s100 = 100, s500 = 500, s1000 = 1000, s2500 = 2500, s10000 = 10000
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .s100: "100 Mbps"
        case .s500: "500 Mbps"
        case .s1000: "1 Gbps"
        case .s2500: "2.5 Gbps"
        case .s10000: "10 Gbps"
        }
    }
    /// Tick marks (in Mbps), spaced evenly around the arc — a log-like scale.
    var marks: [Double] {
        switch self {
        case .s100: [0, 5, 10, 20, 30, 50, 75, 100]
        case .s500: [0, 5, 10, 25, 50, 100, 250, 500]
        case .s1000: [0, 10, 25, 50, 100, 250, 500, 1000]
        case .s2500: [0, 25, 50, 100, 250, 500, 1000, 2500]
        case .s10000: [0, 100, 250, 500, 1000, 2500, 5000, 10000]
        }
    }
}

enum MenuBarDisplay: String, CaseIterable, Identifiable {
    case icon, iconAndSpeed, speedOnly
    var id: String { rawValue }
    var label: String {
        switch self {
        case .icon: "Icon only"
        case .iconAndSpeed: "Icon and last result"
        case .speedOnly: "Last result only"
        }
    }
}

enum AutoTestInterval: Int, CaseIterable, Identifiable {
    case off = 0, m30 = 30, h1 = 60, h3 = 180, h6 = 360, h12 = 720
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .off: "Off"
        case .m30: "Every 30 minutes"
        case .h1: "Every hour"
        case .h3: "Every 3 hours"
        case .h6: "Every 6 hours"
        case .h12: "Every 12 hours"
        }
    }
}

@MainActor
@Observable
final class Preferences {
    static let shared = Preferences()
    private let d = UserDefaults.standard

    var autoStartOnOpen: Bool { didSet { d.set(autoStartOnOpen, forKey: "autoStartOnOpen") } }
    var unit: SpeedUnit { didSet { d.set(unit.rawValue, forKey: "unit") } }
    var gaugeScale: GaugeScale { didSet { d.set(gaugeScale.rawValue, forKey: "gaugeScale") } }
    var testDuration: Double { didSet { d.set(testDuration, forKey: "testDuration") } }
    var connections: Int { didSet { d.set(connections, forKey: "connections") } }
    var latencySamples: Int { didSet { d.set(latencySamples, forKey: "latencySamples") } }
    var includeUpload: Bool { didSet { d.set(includeUpload, forKey: "includeUpload") } }
    var menuBarDisplay: MenuBarDisplay { didSet { d.set(menuBarDisplay.rawValue, forKey: "menuBarDisplay") } }
    var playSound: Bool { didSet { d.set(playSound, forKey: "playSound") } }
    var showIPAddress: Bool { didSet { d.set(showIPAddress, forKey: "showIPAddress") } }
    var keepHistory: Bool { didSet { d.set(keepHistory, forKey: "keepHistory") } }
    var autoTestInterval: AutoTestInterval { didSet { d.set(autoTestInterval.rawValue, forKey: "autoTestInterval") } }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("SpeedBar: launch at login change failed: \(error)")
            }
            launchAtLoginToken &+= 1
        }
    }
    /// Bumped so SwiftUI re-reads `launchAtLogin` after a change.
    private(set) var launchAtLoginToken = 0

    private init() {
        d.register(defaults: [
            "autoStartOnOpen": true,
            "unit": SpeedUnit.mbps.rawValue,
            "gaugeScale": GaugeScale.s1000.rawValue,
            "testDuration": 10.0,
            "connections": 6,
            "latencySamples": 20,
            "includeUpload": true,
            "menuBarDisplay": MenuBarDisplay.icon.rawValue,
            "playSound": true,
            "showIPAddress": false,
            "keepHistory": true,
            "autoTestInterval": 0,
        ])
        autoStartOnOpen = d.bool(forKey: "autoStartOnOpen")
        unit = SpeedUnit(rawValue: d.string(forKey: "unit") ?? "") ?? .mbps
        gaugeScale = GaugeScale(rawValue: d.integer(forKey: "gaugeScale")) ?? .s1000
        testDuration = d.double(forKey: "testDuration")
        connections = d.integer(forKey: "connections")
        latencySamples = d.integer(forKey: "latencySamples")
        includeUpload = d.bool(forKey: "includeUpload")
        menuBarDisplay = MenuBarDisplay(rawValue: d.string(forKey: "menuBarDisplay") ?? "") ?? .icon
        playSound = d.bool(forKey: "playSound")
        showIPAddress = d.bool(forKey: "showIPAddress")
        keepHistory = d.bool(forKey: "keepHistory")
        autoTestInterval = AutoTestInterval(rawValue: d.integer(forKey: "autoTestInterval")) ?? .off
    }

    func resetToDefaults() {
        autoStartOnOpen = true
        unit = .mbps
        gaugeScale = .s1000
        testDuration = 10
        connections = 6
        latencySamples = 20
        includeUpload = true
        menuBarDisplay = .icon
        playSound = true
        showIPAddress = false
        keepHistory = true
        autoTestInterval = .off
    }
}
