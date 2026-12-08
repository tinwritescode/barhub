import Foundation

public enum BarHubPaths {
    public static var home: URL { URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true) }
    public static var configDir: URL { home.appendingPathComponent(".config/barhub", isDirectory: true) }
    public static var configFile: URL { configDir.appendingPathComponent("config.json") }
    public static var stateDir: URL { home.appendingPathComponent(".local/state/barhub", isDirectory: true) }
    public static var widgetsDir: URL { stateDir.appendingPathComponent("widgets", isDirectory: true) }
    public static var serverInfoFile: URL { stateDir.appendingPathComponent("server.json") }
    public static var prefsFile: URL { stateDir.appendingPathComponent("prefs.json") }
    public static var logFile: URL { stateDir.appendingPathComponent("barhub.log") }
}

public struct PullPluginConfig: Codable, Equatable, Sendable {
    public var id: String
    public var command: [String]
    public var intervalSeconds: Double
    public var timeoutSeconds: Double?

    public init(id: String, command: [String], intervalSeconds: Double = 30, timeoutSeconds: Double? = 10) {
        self.id = id
        self.command = command
        self.intervalSeconds = intervalSeconds
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct BarHubConfig: Codable, Equatable, Sendable {
    public var port: Int
    public var plugins: [PullPluginConfig]

    public static let defaultPort = 47821

    public init(port: Int = defaultPort, plugins: [PullPluginConfig] = []) {
        self.port = port
        self.plugins = plugins
    }

    public static func load(from url: URL = BarHubPaths.configFile) -> BarHubConfig {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? BarHubJSON.makeDecoder().decode(BarHubConfig.self, from: data) else {
            return BarHubConfig()
        }
        let safePort = (1024...65535).contains(decoded.port) ? decoded.port : defaultPort
        let validPlugins = decoded.plugins.filter { WidgetPayload.isValidID($0.id) && !$0.command.isEmpty && $0.intervalSeconds >= 5 }
        return BarHubConfig(port: safePort, plugins: validPlugins)
    }
}

public enum WidgetStoreError: Error, LocalizedError, Equatable {
    case invalidID(String)
    case mismatchedID(expected: String, actual: String)
    case invalidPayload(String)
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case .invalidID(let id): return "Invalid widget id: \(id)"
        case .mismatchedID(let expected, let actual): return "Widget id '\(actual)' does not match route id '\(expected)'"
        case .invalidPayload(let msg): return "Invalid widget payload: \(msg)"
        case .notFound(let id): return "Widget not found: \(id)"
        }
    }
}

public final class FileWidgetStore: @unchecked Sendable {
    public let directory: URL
    private let fm = FileManager.default
    private let lock = NSLock()

    public init(directory: URL = BarHubPaths.widgetsDir) {
        self.directory = directory
    }

    public func ensureDirectory() throws {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public func fileURL(for id: String) throws -> URL {
        guard WidgetPayload.isValidID(id) else {
            throw WidgetStoreError.invalidID(id)
        }
        return directory.appendingPathComponent("\(id).json")
    }

    public func save(_ payload: WidgetPayload) throws {
        var normalized = payload
        if normalized.updatedAt == nil {
            normalized.updatedAt = Date()
        }
        let target = try fileURL(for: normalized.id)
        let data = try BarHubJSON.makeEncoder().encode(normalized)
        lock.lock()
        defer { lock.unlock() }
        try ensureDirectory()
        let tmp = directory.appendingPathComponent(".\(normalized.id).\(UUID().uuidString).tmp")
        try data.write(to: tmp, options: .atomic)
        if fm.fileExists(atPath: target.path) {
            _ = try fm.replaceItemAt(target, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: target)
        }
    }

    public func load(id: String) throws -> WidgetPayload? {
        let url = try fileURL(for: id)
        lock.lock()
        defer { lock.unlock() }
        guard fm.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try BarHubJSON.makeDecoder().decode(WidgetPayload.self, from: data)
    }

    public func delete(id: String) throws -> Bool {
        let url = try fileURL(for: id)
        lock.lock()
        defer { lock.unlock() }
        guard fm.fileExists(atPath: url.path) else { return false }
        try fm.removeItem(at: url)
        return true
    }

    public func loadAll() -> [WidgetPayload] {
        lock.lock()
        defer { lock.unlock() }
        guard let files = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let decoder = BarHubJSON.makeDecoder()
        var result: [WidgetPayload] = []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  var payload = try? decoder.decode(WidgetPayload.self, from: data),
                  WidgetPayload.isValidID(payload.id) else {
                continue
            }
            if payload.updatedAt == nil {
                payload.updatedAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            }
            result.append(payload)
        }
        return result
    }
}
