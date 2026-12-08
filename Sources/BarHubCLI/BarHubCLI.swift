import Foundation
import BarHubCore

@main
struct BarHubCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let cmd = args.first else {
            printUsage()
            exit(0)
        }
        switch cmd {
        case "push":
            cmdPush(Array(args.dropFirst()))
        case "remove", "rm":
            cmdRemove(Array(args.dropFirst()))
        case "list", "ls":
            cmdList()
        case "status":
            cmdStatus()
        case "help", "-h", "--help":
            printUsage()
        default:
            fputs("Unknown command: \(cmd)\n", stderr)
            printUsage()
            exit(2)
        }
    }

    private static func printUsage() {
        print("""
        barhub — Open API CLI for BarHub macOS menu bar hub

        Usage:
          barhub push <id> [file.json]   Validate and push a widget payload (or read JSON from stdin)
          barhub remove <id>             Remove a widget
          barhub list                    List all active widgets
          barhub status                  Show BarHub daemon, HTTP endpoint, and widget count
        """)
    }

    private static func cmdPush(_ args: [String]) {
        guard let id = args.first, WidgetPayload.isValidID(id) else {
            fputs("Usage: barhub push <valid-id> [file.json]\n", stderr)
            exit(2)
        }
        let data: Data
        if args.count >= 2 {
            do {
                data = try Data(contentsOf: URL(fileURLWithPath: args[1]))
            } catch {
                fputs("Failed to read \(args[1]): \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        } else {
            data = FileHandle.standardInput.readDataToEndOfFile()
        }
        do {
            var payload = try BarHubJSON.makeDecoder().decode(WidgetPayload.self, from: data)
            if payload.id != id {
                fputs("Payload id '\(payload.id)' does not match '\(id)'\n", stderr)
                exit(1)
            }
            if payload.updatedAt == nil { payload.updatedAt = Date() }
            try FileWidgetStore().save(payload)
            print("pushed \(id) (\(payload.status.rawValue))")
        } catch {
            fputs("Invalid widget JSON: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    private static func cmdRemove(_ args: [String]) {
        guard let id = args.first, WidgetPayload.isValidID(id) else {
            fputs("Usage: barhub remove <valid-id>\n", stderr)
            exit(2)
        }
        do {
            let deleted = try FileWidgetStore().delete(id: id)
            print(deleted ? "removed \(id)" : "not found: \(id)")
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    private static func cmdList() {
        let now = Date()
        let widgets = WidgetAggregator.filterAndSort(FileWidgetStore().loadAll(), now: now)
        if widgets.isEmpty {
            print("(no widgets)")
            return
        }
        for w in widgets {
            let eff = w.effectiveStatus(now: now).rawValue
            let badge = w.badge.map { " [\($0)]" } ?? ""
            let summary = w.summary.map { " — \($0)" } ?? ""
            print("\(w.id)\t\(eff)\(badge)\t\(w.title)\(summary)")
        }
    }

    private static func cmdStatus() {
        let store = FileWidgetStore()
        let widgets = store.loadAll()
        let summary = WidgetAggregator.summarize(widgets)
        let running = isDaemonLoaded()
        print("daemon: \(running ? "on" : "off")")
        if let data = try? Data(contentsOf: BarHubPaths.serverInfoFile),
           let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let port = info["port"] as? Int {
            print("http: http://127.0.0.1:\(port)/v1/widgets")
        } else {
            print("http: not running")
        }
        print("widgetsDir: \(store.directory.path)")
        print("widgets: \(summary.totalCount) (status: \(summary.status.rawValue), attention: \(summary.attentionCount))")
    }

    private static func isDaemonLoaded() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = ["print", "gui/\(getuid())/com.tinwritescode.barhub"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
