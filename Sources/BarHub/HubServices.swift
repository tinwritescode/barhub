import Carbon
import Cocoa
import Foundation
import Network
import BarHubCore

final class DirectoryWatcher {
    private let directory: URL
    private let onChange: () -> Void
    private var fd: CInt = -1
    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?

    init(directory: URL, onChange: @escaping () -> Void) {
        self.directory = directory
        self.onChange = onChange
    }

    func start() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fd = open(directory.path, O_EVTONLY)
        if fd >= 0 {
            let src = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .delete, .rename, .extend],
                queue: .main
            )
            src.setEventHandler { [weak self] in self?.onChange() }
            src.setCancelHandler { [fd] in close(fd) }
            src.resume()
            source = src
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.onChange()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        source?.cancel()
        source = nil
    }
}

final class LocalHTTPServer {
    private let router: BarHubRouter
    private let requestedPort: Int
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "barhub.http", qos: .userInitiated)
    private(set) var activePort: Int?

    init(router: BarHubRouter, port: Int) {
        self.router = router
        self.requestedPort = port
    }

    func start(onReady: @escaping (Int) -> Void) {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: .ipv4(.loopback),
            port: NWEndpoint.Port(rawValue: UInt16(requestedPort)) ?? .any
        )
        guard let listener = try? NWListener(using: params) else { return }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self] state in
            if case .ready = state, let port = listener.port?.rawValue {
                let p = Int(port)
                self?.activePort = p
                self?.writeServerInfo(port: p)
                DispatchQueue.main.async { onReady(p) }
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        listener.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        listener = nil
        try? FileManager.default.removeItem(at: BarHubPaths.serverInfoFile)
    }

    private func writeServerInfo(port: Int) {
        struct ServerInfo: Encodable {
            let host: String
            let port: Int
            let pid: Int32
        }
        try? FileManager.default.createDirectory(at: BarHubPaths.stateDir, withIntermediateDirectories: true)
        if let data = try? BarHubJSON.makeEncoder().encode(ServerInfo(host: "127.0.0.1", port: port, pid: getpid())) {
            try? data.write(to: BarHubPaths.serverInfoFile, options: .atomic)
        }
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        receiveLoop(conn: conn, buffer: Data())
    }

    private func receiveLoop(conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] chunk, _, isComplete, error in
            guard let self else {
                conn.cancel()
                return
            }
            var next = buffer
            if let chunk { next.append(chunk) }
            if next.count > 1_048_576 {
                let resp = HTTPResponse.error(413, "Payload Too Large", message: "Request body exceeds 1 MiB")
                conn.send(content: resp.serialize(), completion: .contentProcessed { _ in conn.cancel() })
                return
            }
            if let req = HTTPParser.parse(next) {
                let resp = self.router.handle(req)
                conn.send(content: resp.serialize(), completion: .contentProcessed { _ in conn.cancel() })
                return
            }
            if isComplete || error != nil {
                if !next.isEmpty {
                    let resp = HTTPResponse.error(400, "Bad Request", message: "Malformed HTTP request")
                    conn.send(content: resp.serialize(), completion: .contentProcessed { _ in conn.cancel() })
                } else {
                    conn.cancel()
                }
                return
            }
            self.receiveLoop(conn: conn, buffer: next)
        }
    }
}

final class PluginRunner {
    private let store: FileWidgetStore
    private let plugins: [PullPluginConfig]
    private var timers: [Timer] = []
    private let queue = DispatchQueue(label: "barhub.plugins", qos: .utility, attributes: .concurrent)

    init(store: FileWidgetStore, plugins: [PullPluginConfig]) {
        self.store = store
        self.plugins = plugins
    }

    func start() {
        stop()
        for plugin in plugins {
            runPlugin(plugin)
            let t = Timer.scheduledTimer(withTimeInterval: plugin.intervalSeconds, repeats: true) { [weak self] _ in
                self?.runPlugin(plugin)
            }
            timers.append(t)
        }
    }

    func runAllNow() {
        for plugin in plugins {
            runPlugin(plugin)
        }
    }

    func stop() {
        timers.forEach { $0.invalidate() }
        timers.removeAll()
    }

    private func runPlugin(_ plugin: PullPluginConfig) {
        queue.async { [store] in
            guard let exe = plugin.command.first else { return }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: exe)
            proc.arguments = Array(plugin.command.dropFirst())
            let stdout = Pipe()
            let stderr = Pipe()
            proc.standardOutput = stdout
            proc.standardError = stderr
            do {
                try proc.run()
            } catch {
                try? store.save(WidgetPayload(
                    id: plugin.id,
                    title: plugin.id,
                    icon: "exclamationmark.triangle",
                    status: .error,
                    summary: "Failed to run plugin: \(error.localizedDescription)",
                    updatedAt: Date()
                ))
                return
            }
            let timeout = plugin.timeoutSeconds ?? 10
            let deadline = Date().addingTimeInterval(timeout)
            while proc.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if proc.isRunning {
                proc.terminate()
                try? store.save(WidgetPayload(
                    id: plugin.id,
                    title: plugin.id,
                    icon: "clock.badge.exclamationmark",
                    status: .warning,
                    summary: "Plugin timed out after \(Int(timeout))s",
                    updatedAt: Date()
                ))
                return
            }
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            if proc.terminationStatus == 0,
               var payload = try? BarHubJSON.makeDecoder().decode(WidgetPayload.self, from: data) {
                payload.id = plugin.id
                if payload.updatedAt == nil { payload.updatedAt = Date() }
                try? store.save(payload)
            } else {
                let errText = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit \(proc.terminationStatus)"
                try? store.save(WidgetPayload(
                    id: plugin.id,
                    title: plugin.id,
                    icon: "exclamationmark.triangle",
                    status: .error,
                    summary: String(errText.prefix(120)),
                    updatedAt: Date()
                ))
            }
        }
    }
}

enum ActionExecutor {
    static func run(_ action: WidgetAction) async -> Result<String, Error> {
        switch action.kind {
        case .openURL:
            guard let raw = action.url,
                  let url = URL(string: raw),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                return .failure(NSError(domain: "BarHub", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid HTTP/HTTPS URL"]))
            }
            await MainActor.run { _ = NSWorkspace.shared.open(url) }
            return .success("Opened link")

        case .openPath:
            guard let raw = action.path, !raw.isEmpty else {
                return .failure(NSError(domain: "BarHub", code: 2, userInfo: [NSLocalizedDescriptionKey: "Missing file path"]))
            }
            let expanded = (raw as NSString).expandingTildeInPath
            await MainActor.run { _ = NSWorkspace.shared.open(URL(fileURLWithPath: expanded)) }
            return .success("Opened path")

        case .command:
            guard let argv = action.command, let exe = argv.first else {
                return .failure(NSError(domain: "BarHub", code: 3, userInfo: [NSLocalizedDescriptionKey: "Missing command"]))
            }
            return await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: exe)
                    proc.arguments = Array(argv.dropFirst())
                    if let cwd = action.cwd {
                        proc.currentDirectoryURL = URL(fileURLWithPath: (cwd as NSString).expandingTildeInPath)
                    }
                    let errPipe = Pipe()
                    proc.standardOutput = FileHandle.nullDevice
                    proc.standardError = errPipe
                    do {
                        try proc.run()
                        proc.waitUntilExit()
                        if proc.terminationStatus == 0 {
                            cont.resume(returning: .success("\(action.label) done"))
                        } else {
                            let errStr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit \(proc.terminationStatus)"
                            cont.resume(returning: .failure(NSError(domain: "BarHub", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: errStr.isEmpty ? "exit \(proc.terminationStatus)" : errStr])))
                        }
                    } catch {
                        cont.resume(returning: .failure(error))
                    }
                }
            }

        case .httpPost:
            guard let raw = action.url,
                  let url = URL(string: raw),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                return .failure(NSError(domain: "BarHub", code: 4, userInfo: [NSLocalizedDescriptionKey: "Invalid webhook URL"]))
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            if let body = action.body {
                req.httpBody = Data(body.utf8)
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            do {
                let (_, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    return .failure(NSError(domain: "BarHub", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]))
                }
                return .success("\(action.label) sent")
            } catch {
                return .failure(error)
            }
        }
    }
}

/// Global Cmd+Shift+B hotkey using Carbon (works without macOS Accessibility permission).
final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var callback: (() -> Void)?

    func registerCmdShiftB(onTrigger: @escaping () -> Void) {
        callback = onTrigger
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let obj = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { obj.callback?() }
                return noErr
            },
            1,
            &eventType,
            userData,
            &handlerRef
        )
        let hotKeyID = EventHotKeyID(signature: OSType(0x42485542), id: 1) // "BHUB"
        RegisterEventHotKey(
            UInt32(kVK_ANSI_B),
            UInt32(cmdKey | shiftKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    func unregister() {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        if let h = handlerRef { RemoveEventHandler(h) }
        hotKeyRef = nil
        handlerRef = nil
    }
}
