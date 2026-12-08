import Foundation

public enum ZoomLevel {
    public static let minZoom: Double = 0.7
    public static let maxZoom: Double = 1.6
    public static let step: Double = 0.1
    public static let defaultZoom: Double = 1.0
    public static let baseWidth: Double = 420
    public static let baseHeight: Double = 560

    public static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return defaultZoom }
        let bounded = min(max(value, minZoom), maxZoom)
        return (bounded * 100).rounded() / 100
    }

    public static func zoomIn(_ current: Double) -> Double {
        clamped(current + step)
    }

    public static func zoomOut(_ current: Double) -> Double {
        clamped(current - step)
    }

    public static func percentLabel(_ value: Double) -> String {
        "\(Int((clamped(value) * 100).rounded()))%"
    }

    public static func dimensions(for zoom: Double) -> (width: Double, height: Double) {
        let z = clamped(zoom)
        return ((baseWidth * z).rounded(), (baseHeight * z).rounded())
    }
}

public enum ZoomCommand: Equatable, Sendable {
    case zoomIn
    case zoomOut
    case reset

    /// Match Ctrl/Cmd with +, =, -, or 0 (including keypad equivalents).
    /// Pass `charactersIgnoringModifiers` so Ctrl+- isn't turned into a control character.
    public static func match(
        characters: String,
        keyCode: UInt16,
        control: Bool,
        command: Bool,
        option: Bool
    ) -> ZoomCommand? {
        guard (control != command), !option else { return nil }
        if keyCode == 69 || characters == "=" || characters == "+" {
            return .zoomIn
        }
        if keyCode == 78 || characters == "-" || characters == "_" {
            return .zoomOut
        }
        if keyCode == 82 || characters == "0" {
            return .reset
        }
        return nil
    }
}

public struct HubPreferences: Codable, Equatable, Sendable {
    public var zoom: Double

    public init(zoom: Double = ZoomLevel.defaultZoom) {
        self.zoom = ZoomLevel.clamped(zoom)
    }
}

public final class PreferencesStore: @unchecked Sendable {
    public let fileURL: URL
    private let fm = FileManager.default
    private let lock = NSLock()

    public init(fileURL: URL = BarHubPaths.prefsFile) {
        self.fileURL = fileURL
    }

    public func load() -> HubPreferences {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? BarHubJSON.makeDecoder().decode(HubPreferences.self, from: data) else {
            return HubPreferences()
        }
        return HubPreferences(zoom: decoded.zoom)
    }

    public func save(_ prefs: HubPreferences) throws {
        let normalized = HubPreferences(zoom: prefs.zoom)
        let data = try BarHubJSON.makeEncoder().encode(normalized)
        lock.lock()
        defer { lock.unlock() }
        let dir = fileURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(".prefs.\(UUID().uuidString).tmp")
        try data.write(to: tmp, options: .atomic)
        if fm.fileExists(atPath: fileURL.path) {
            _ = try fm.replaceItemAt(fileURL, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: fileURL)
        }
    }
}
