import Foundation

public enum WidgetStatus: String, Codable, CaseIterable, Sendable {
    case error
    case warning
    case running
    case stale
    case ok
    case paused

    /// Higher number means higher urgency on the menu bar and in default sorting.
    public var severity: Int {
        switch self {
        case .error: return 5
        case .warning: return 4
        case .running: return 3
        case .stale: return 2
        case .ok: return 1
        case .paused: return 0
        }
    }

    public var needsAttention: Bool {
        self == .error || self == .warning || self == .stale
    }

    public var displayLabel: String {
        switch self {
        case .error: return "Error"
        case .warning: return "Warning"
        case .running: return "Running"
        case .stale: return "Stale"
        case .ok: return "OK"
        case .paused: return "Paused"
        }
    }
}

public enum ActionKind: String, Codable, Sendable {
    case openURL = "open_url"
    case openPath = "open_path"
    case command = "command"
    case httpPost = "http_post"
}

public enum ActionStyle: String, Codable, Sendable {
    case `default`
    case primary
    case danger
}

public struct WidgetAction: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(label)::\(kind.rawValue)::\(url ?? path ?? (command?.joined(separator: " ") ?? ""))" }
    public var label: String
    public var icon: String?
    public var style: ActionStyle?
    public var kind: ActionKind
    public var url: String?
    public var path: String?
    public var command: [String]?
    public var cwd: String?
    public var body: String?

    public init(
        label: String,
        icon: String? = nil,
        style: ActionStyle? = nil,
        kind: ActionKind,
        url: String? = nil,
        path: String? = nil,
        command: [String]? = nil,
        cwd: String? = nil,
        body: String? = nil
    ) {
        self.label = label
        self.icon = icon
        self.style = style
        self.kind = kind
        self.url = url
        self.path = path
        self.command = command
        self.cwd = cwd
        self.body = body
    }
}

public struct WidgetItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String?
    public var badge: String?
    public var status: WidgetStatus?
    public var url: String?
    public var action: WidgetAction?

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, badge, status, url, action
    }

    public init(
        id: String? = nil,
        title: String,
        subtitle: String? = nil,
        badge: String? = nil,
        status: WidgetStatus? = nil,
        url: String? = nil,
        action: WidgetAction? = nil
    ) {
        self.id = id ?? "\(title)::\(url ?? subtitle ?? "")"
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.status = status
        self.url = url
        self.action = action
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let title = try c.decode(String.self, forKey: .title)
        let subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle)
        let url = try c.decodeIfPresent(String.self, forKey: .url)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? "\(title)::\(url ?? subtitle ?? "")"
        self.title = title
        self.subtitle = subtitle
        self.badge = try c.decodeIfPresent(String.self, forKey: .badge)
        self.status = try c.decodeIfPresent(WidgetStatus.self, forKey: .status)
        self.url = url
        self.action = try c.decodeIfPresent(WidgetAction.self, forKey: .action)
    }
}

public struct WidgetPayload: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String?
    public var icon: String?
    public var status: WidgetStatus
    public var badge: String?
    public var priority: Int?
    public var summary: String?
    public var updatedAt: Date?
    public var ttlSeconds: Double?
    public var items: [WidgetItem]?
    public var actions: [WidgetAction]?

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        icon: String? = nil,
        status: WidgetStatus = .ok,
        badge: String? = nil,
        priority: Int? = nil,
        summary: String? = nil,
        updatedAt: Date? = nil,
        ttlSeconds: Double? = nil,
        items: [WidgetItem]? = nil,
        actions: [WidgetAction]? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.status = status
        self.badge = badge
        self.priority = priority
        self.summary = summary
        self.updatedAt = updatedAt
        self.ttlSeconds = ttlSeconds
        self.items = items
        self.actions = actions
    }

    public static func isValidID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 64 else { return false }
        if id == "." || id == ".." { return false }
        return id.unicodeScalars.allSatisfy { scalar in
            (scalar >= "a" && scalar <= "z")
                || (scalar >= "A" && scalar <= "Z")
                || (scalar >= "0" && scalar <= "9")
                || scalar == "-" || scalar == "_" || scalar == "."
        }
    }

    public func effectiveStatus(now: Date = Date()) -> WidgetStatus {
        guard status != .paused,
              let ttl = ttlSeconds, ttl > 0,
              let updated = updatedAt else {
            return status
        }
        return now.timeIntervalSince(updated) > ttl ? .stale : status
    }
}

public enum HubStatusFilter: String, CaseIterable, Sendable {
    case all = "All"
    case attention = "Attention"
    case active = "Active"
}

public struct AggregateSummary: Equatable, Sendable {
    public let status: WidgetStatus
    public let attentionCount: Int
    public let runningCount: Int
    public let totalCount: Int
}

public enum WidgetAggregator {
    public static func summarize(_ widgets: [WidgetPayload], now: Date = Date()) -> AggregateSummary {
        guard !widgets.isEmpty else {
            return AggregateSummary(status: .ok, attentionCount: 0, runningCount: 0, totalCount: 0)
        }
        var worst: WidgetStatus = .paused
        var attention = 0
        var running = 0
        for w in widgets {
            let eff = w.effectiveStatus(now: now)
            if eff.severity > worst.severity { worst = eff }
            if eff.needsAttention { attention += 1 }
            if eff == .running { running += 1 }
        }
        return AggregateSummary(
            status: worst,
            attentionCount: attention,
            runningCount: running,
            totalCount: widgets.count
        )
    }

    public static func filterAndSort(
        _ widgets: [WidgetPayload],
        query: String = "",
        filter: HubStatusFilter = .all,
        now: Date = Date()
    ) -> [WidgetPayload] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = widgets.filter { w in
            let eff = w.effectiveStatus(now: now)
            switch filter {
            case .all: break
            case .attention:
                if !eff.needsAttention { return false }
            case .active:
                if eff == .paused { return false }
            }
            if q.isEmpty { return true }
            if w.id.lowercased().contains(q)
                || w.title.lowercased().contains(q)
                || (w.subtitle?.lowercased().contains(q) ?? false)
                || (w.summary?.lowercased().contains(q) ?? false) {
                return true
            }
            return (w.items ?? []).contains {
                $0.title.lowercased().contains(q) || ($0.subtitle?.lowercased().contains(q) ?? false)
            }
        }
        return filtered.sorted { a, b in
            let pa = a.priority ?? 0
            let pb = b.priority ?? 0
            if pa != pb { return pa > pb }
            let sa = a.effectiveStatus(now: now).severity
            let sb = b.effectiveStatus(now: now).severity
            if sa != sb { return sa > sb }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }
}

public enum BarHubJSON {
    public static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let str = try container.decode(String.self)
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = isoFrac.date(from: str) { return date }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            if let date = iso.date(from: str) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(str)")
        }
        return d
    }

    public static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }
}
