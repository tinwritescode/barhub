import Cocoa
import SwiftUI
import BarHubCore

@MainActor
final class BarHubAppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var vm: HubViewModel!
    private var watcher: DirectoryWatcher!
    private var httpServer: LocalHTTPServer!
    private var pluginRunner: PluginRunner!
    private let hotKey = GlobalHotKey()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let config = BarHubConfig.load()
        let store = FileWidgetStore()
        try? store.ensureDirectory()

        pluginRunner = PluginRunner(store: store, plugins: config.plugins)
        vm = HubViewModel(
            store: store,
            onRefreshPlugins: { [weak self] in self?.pluginRunner.runAllNow() },
            onSummaryChange: { [weak self] summary in self?.updateStatusItem(summary) }
        )

        let router = BarHubRouter(store: store) { [weak self] in
            DispatchQueue.main.async { self?.vm.reload() }
        }
        let portEnv = ProcessInfo.processInfo.environment["BARHUB_PORT"].flatMap(Int.init)
        httpServer = LocalHTTPServer(router: router, port: portEnv ?? config.port)
        httpServer.start { [weak self] port in
            self?.vm.serverPort = port
        }

        popover = NSPopover()
        popover.contentSize = NSSize(width: 420, height: 560)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: HubPopoverView(vm: vm, onQuit: { [weak self] in self?.quitApp() })
        )

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.action = #selector(handleStatusClick(_:))
            btn.target = self
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        watcher = DirectoryWatcher(directory: store.directory) { [weak self] in
            self?.vm.reload()
        }
        watcher.start()
        pluginRunner.start()
        vm.reload()

        hotKey.registerCmdShiftB { [weak self] in
            self?.togglePopover()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKey.unregister()
        watcher?.stop()
        pluginRunner?.stop()
        httpServer?.stop()
    }

    private func updateStatusItem(_ summary: AggregateSummary) {
        guard let btn = statusItem?.button else { return }
        let symbol: String
        switch summary.status {
        case .error: symbol = "exclamationmark.triangle.fill"
        case .warning, .stale: symbol = "square.grid.2x2.fill"
        case .running: symbol = "square.grid.2x2.fill"
        case .ok, .paused: symbol = "square.grid.2x2"
        }
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "BarHub") {
            img.isTemplate = true
            btn.image = img
        }
        btn.title = summary.attentionCount > 0 ? " \(summary.attentionCount)" : ""
        btn.toolTip = "BarHub · \(summary.totalCount) widget(s) · \(summary.status.displayLabel)"
    }

    @objc private func handleStatusClick(_ sender: AnyObject?) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showContextMenu()
            return
        }
        togglePopover()
    }

    private func togglePopover() {
        guard let btn = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            vm.reload()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
        }
    }

    private func showContextMenu() {
        let m = NSMenu()
        m.addItem(withTitle: "Open BarHub (⌘⇧B)", action: #selector(menuOpen), keyEquivalent: "")
        m.addItem(withTitle: "Refresh All", action: #selector(menuRefresh), keyEquivalent: "")
        m.addItem(withTitle: "Open Widgets Folder", action: #selector(menuOpenFolder), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: "Quit BarHub", action: #selector(menuQuit), keyEquivalent: "")
        m.items.forEach { $0.target = self }
        statusItem.menu = m
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpen() { togglePopover() }
    @objc private func menuRefresh() { vm.refreshAll() }
    @objc private func menuOpenFolder() { NSWorkspace.shared.open(BarHubPaths.widgetsDir) }
    @objc private func menuQuit() { quitApp() }

    private func quitApp() {
        let plist = "\(NSHomeDirectory())/Library/LaunchAgents/com.tinwritescode.barhub.plist"
        if FileManager.default.fileExists(atPath: plist) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            p.arguments = ["bootout", "gui/\(getuid())", plist]
            try? p.run()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            NSApp.terminate(nil)
        }
    }
}

@main
struct BarHubMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = BarHubAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
