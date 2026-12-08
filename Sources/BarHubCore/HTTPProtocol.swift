import Foundation

public struct HTTPRequest: Equatable, Sendable {
    public var method: String
    public var path: String
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, headers: [String: String] = [:], body: Data = Data()) {
        self.method = method
        self.path = path
        self.headers = headers
        self.body = body
    }
}

public struct HTTPResponse: Equatable, Sendable {
    public var status: Int
    public var reason: String
    public var body: Data

    public init(status: Int, reason: String, body: Data) {
        self.status = status
        self.reason = reason
        self.body = body
    }

    public static func json(_ status: Int, _ reason: String, object: some Encodable) -> HTTPResponse {
        let data = (try? BarHubJSON.makeEncoder().encode(object)) ?? Data("{}".utf8)
        return HTTPResponse(status: status, reason: reason, body: data)
    }

    public static func error(_ status: Int, _ reason: String, message: String) -> HTTPResponse {
        json(status, reason, object: ["error": message])
    }

    public func serialize() -> Data {
        let head = "HTTP/1.1 \(status) \(reason)\r\n"
            + "Content-Type: application/json; charset=utf-8\r\n"
            + "Content-Length: \(body.count)\r\n"
            + "Connection: close\r\n\r\n"
        var out = Data(head.utf8)
        out.append(body)
        return out
    }
}

public enum HTTPParser {
    public static func parse(_ data: Data) -> HTTPRequest? {
        let sep = Data("\r\n\r\n".utf8)
        guard let range = data.range(of: sep) else { return nil }
        guard let headStr = String(data: data[..<range.lowerBound], encoding: .utf8) else { return nil }
        let lines = headStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let rawPath = String(parts[1]).split(separator: "?", maxSplits: 1).first.map(String.init) ?? "/"
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let idx = line.firstIndex(of: ":") else { continue }
            let k = line[..<idx].trimmingCharacters(in: .whitespaces).lowercased()
            let v = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
            headers[k] = v
        }
        let bodyData = Data(data[range.upperBound...])
        if let lenStr = headers["content-length"], let expected = Int(lenStr) {
            guard bodyData.count >= expected else { return nil }
            return HTTPRequest(method: method, path: rawPath, headers: headers, body: bodyData.prefix(expected))
        }
        return HTTPRequest(method: method, path: rawPath, headers: headers, body: bodyData)
    }
}

public final class BarHubRouter: Sendable {
    private let store: FileWidgetStore
    private let onMutate: (@Sendable () -> Void)?

    public init(store: FileWidgetStore, onMutate: (@Sendable () -> Void)? = nil) {
        self.store = store
        self.onMutate = onMutate
    }

    private struct HealthPayload: Encodable {
        let ok: Bool
        let version: String
        let widgets: Int
    }

    public func handle(_ req: HTTPRequest) -> HTTPResponse {
        let path = req.path
        if req.method == "GET" && path == "/v1/health" {
            return .json(200, "OK", object: HealthPayload(ok: true, version: "0.1.0", widgets: store.loadAll().count))
        }
        if req.method == "GET" && path == "/v1/widgets" {
            let widgets = WidgetAggregator.filterAndSort(store.loadAll())
            return .json(200, "OK", object: widgets)
        }
        if path.hasPrefix("/v1/widgets/") {
            let id = String(path.dropFirst("/v1/widgets/".count))
            guard WidgetPayload.isValidID(id) else {
                return .error(400, "Bad Request", message: "Invalid widget id: \(id)")
            }
            switch req.method {
            case "GET":
                do {
                    guard let widget = try store.load(id: id) else {
                        return .error(404, "Not Found", message: "Widget not found: \(id)")
                    }
                    return .json(200, "OK", object: widget)
                } catch {
                    return .error(500, "Internal Server Error", message: error.localizedDescription)
                }
            case "PUT":
                do {
                    var payload = try BarHubJSON.makeDecoder().decode(WidgetPayload.self, from: req.body)
                    if payload.id != id {
                        return .error(400, "Bad Request", message: "Body id '\(payload.id)' must match path id '\(id)'")
                    }
                    if payload.updatedAt == nil { payload.updatedAt = Date() }
                    try store.save(payload)
                    onMutate?()
                    return .json(200, "OK", object: payload)
                } catch {
                    return .error(400, "Bad Request", message: error.localizedDescription)
                }
            case "DELETE":
                do {
                    let removed = try store.delete(id: id)
                    guard removed else {
                        return .error(404, "Not Found", message: "Widget not found: \(id)")
                    }
                    onMutate?()
                    return .json(200, "OK", object: ["deleted": id])
                } catch {
                    return .error(500, "Internal Server Error", message: error.localizedDescription)
                }
            default:
                return .error(405, "Method Not Allowed", message: "Unsupported method \(req.method)")
            }
        }
        return .error(404, "Not Found", message: "Unknown route \(path)")
    }
}
