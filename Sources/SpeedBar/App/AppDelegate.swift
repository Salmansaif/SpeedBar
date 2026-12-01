import AppKit
import Observation
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var scheduler: Timer?

    private let model = SpeedTestModel.shared
    private let prefs = Preferences.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        if DebugTools.handleLaunchArguments() {
            if !ProcessInfo.processInfo.arguments.contains("--cli-test") { exit(0) }
            return
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            button.toolTip = "SpeedBar"
        }

        let host = NSHostingController(rootView: PopoverView(
            openSettings: { [weak self] in self?.showSettings() },
            quit: { NSApp.terminate(nil) }
        ))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.contentSize = host.view.fittingSize
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        model.onDisplayChange = { [weak self] in self?.updateStatusItem() }
        observePreferences()
        updateStatusItem()

        // Debug helpers: `open SpeedBar.app --args --open-popover` / `--open-settings`
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--open-popover") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.togglePopover() }
        }
        if args.contains("--open-settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.showSettings() }
        }

        scheduler = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.runScheduledTestIfDue() }
        }
    }

    // MARK: Status item

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = statusItem.button else { return }
        if prefs.autoStartOnOpen {
            if !model.isRunning { model.start() }
        } else {
            model.prepareForOpen()
        }
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        button.highlight(true)
    }

    func popoverDidClose(_ notification: Notification) {
        statusItem.button?.highlight(false)
        updateStatusItem()
    }

    private func showContextMenu() {
        let menu = NSMenu()
        let run = NSMenuItem(title: model.isRunning ? "Stop Test" : "Start Test",
                             action: #selector(menuToggleTest), keyEquivalent: "")
        run.target = self
        menu.addItem(run)
        if let last = model.lastResult {
            let info = NSMenuItem(title: "Last: ↓ \(prefs.unit.format(last.download)) \(prefs.unit.label)"
                + (last.upload.map { "  ↑ \(prefs.unit.format($0))" } ?? "")
                + String(format: "  · %.0f ms", last.ping), action: nil, keyEquivalent: "")
            info.isEnabled = false
            menu.addItem(info)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(menuSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit SpeedBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuToggleTest() { model.toggle() }
    @objc private func menuSettings() { showSettings() }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let symbol = model.isRunning ? "gauge.with.dots.needle.67percent" : "gauge.with.dots.needle.33percent"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "SpeedBar")
        image?.isTemplate = true

        // Never show live test values, and never resize the item while the popover is
        // anchored to it — a width change makes the popover slide sideways.
        if popover.isShown {
            button.image = button.image == nil ? nil : image
            return
        }

        var title = ""
        if prefs.menuBarDisplay != .icon, let last = model.lastResult {
            title = "\(prefs.unit.format(last.download)) \(prefs.unit.label)"
        }

        let showImage = prefs.menuBarDisplay != .speedOnly || title.isEmpty
        button.image = showImage ? image : nil
        button.attributedTitle = NSAttributedString(
            string: title.isEmpty ? "" : (showImage ? " " : "") + title,
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)]
        )
    }

    private func observePreferences() {
        withObservationTracking {
            _ = prefs.menuBarDisplay
            _ = prefs.unit
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateStatusItem()
                self?.observePreferences()
            }
        }
    }

    // MARK: Scheduled tests

    private func runScheduledTestIfDue() {
        let minutes = prefs.autoTestInterval.rawValue
        guard minutes > 0, !model.isRunning else { return }
        let last = model.lastResult?.date ?? .distantPast
        if Date().timeIntervalSince(last) >= Double(minutes) * 60 {
            model.start()
        }
    }

    // MARK: Settings window

    func showSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            tabs.canPropagateSelectedChildViewControllerTitle = true
            tabs.addTabViewItem(Self.tab("General", "gearshape", GeneralSettingsView()))
            tabs.addTabViewItem(Self.tab("Test", "speedometer", TestSettingsView()))
            tabs.addTabViewItem(Self.tab("History", "clock.arrow.circlepath", HistorySettingsView()))
            tabs.addTabViewItem(Self.tab("About", "info.circle", AboutSettingsView()))

            let window = NSWindow(contentViewController: tabs)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.toolbarStyle = .preference
            window.title = "General"
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private static func tab<V: View>(_ label: String, _ symbol: String, _ view: V) -> NSTabViewItem {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize]
        host.title = label  // propagated to the window title by the tab controller
        let item = NSTabViewItem(viewController: host)
        item.label = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        return item
    }
}
