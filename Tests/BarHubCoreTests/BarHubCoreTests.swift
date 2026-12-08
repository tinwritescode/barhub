import Foundation
import XCTest
@testable import BarHubCore

final class BarHubCoreTests: XCTestCase {
    private var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("barhub-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    func testValidWidgetIDRejectsPathTraversalAndBlanks() {
        XCTAssertTrue(WidgetPayload.isValidID("pr-review-bot"))
        XCTAssertTrue(WidgetPayload.isValidID("local_ports.v1"))
        XCTAssertFalse(WidgetPayload.isValidID(""))
        XCTAssertFalse(WidgetPayload.isValidID(".."))
        XCTAssertFalse(WidgetPayload.isValidID("../evil"))
        XCTAssertFalse(WidgetPayload.isValidID("a/b"))
        XCTAssertFalse(WidgetPayload.isValidID("has space"))
        XCTAssertFalse(WidgetPayload.isValidID(String(repeating: "a", count: 65)))
    }

    func testEffectiveStatusBecomesStaleAfterTTLUnlessPaused() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let fresh = WidgetPayload(id: "a", title: "A", status: .ok, updatedAt: base, ttlSeconds: 60)
        XCTAssertEqual(fresh.effectiveStatus(now: base.addingTimeInterval(30)), .ok)
        XCTAssertEqual(fresh.effectiveStatus(now: base.addingTimeInterval(61)), .stale)

        let paused = WidgetPayload(id: "b", title: "B", status: .paused, updatedAt: base, ttlSeconds: 60)
        XCTAssertEqual(paused.effectiveStatus(now: base.addingTimeInterval(600)), .paused)
    }

    func testAggregatorPicksWorstStatusAndCountsAttention() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let widgets = [
            WidgetPayload(id: "ok", title: "OK", status: .ok, updatedAt: now),
            WidgetPayload(id: "run", title: "Run", status: .running, updatedAt: now),
            WidgetPayload(id: "warn", title: "Warn", status: .warning, updatedAt: now),
            WidgetPayload(id: "stale", title: "Stale", status: .ok, updatedAt: now.addingTimeInterval(-120), ttlSeconds: 60),
        ]
        let summary = WidgetAggregator.summarize(widgets, now: now)
        XCTAssertEqual(summary.status, .warning)
        XCTAssertEqual(summary.attentionCount, 2)
        XCTAssertEqual(summary.runningCount, 1)
        XCTAssertEqual(summary.totalCount, 4)
    }

    func testFilterAndSortMatchesItemsAndOrdersByPriorityThenSeverity() {
        let now = Date()
        let w1 = WidgetPayload(id: "a", title: "Alpha", status: .ok, priority: 1, items: [WidgetItem(title: "PR #162")])
        let w2 = WidgetPayload(id: "b", title: "Beta", status: .error, priority: 1)
        let w3 = WidgetPayload(id: "c", title: "Gamma", status: .paused, priority: 10)
        let sorted = WidgetAggregator.filterAndSort([w1, w2, w3], now: now)
        XCTAssertEqual(sorted.map(\.id), ["c", "b", "a"])

        let searched = WidgetAggregator.filterAndSort([w1, w2, w3], query: "162", now: now)
        XCTAssertEqual(searched.map(\.id), ["a"])

        let attention = WidgetAggregator.filterAndSort([w1, w2, w3], filter: .attention, now: now)
        XCTAssertEqual(attention.map(\.id), ["b"])
    }

    func testFileWidgetStoreAtomicCRUDAndIgnoresCorruptFiles() throws {
        let store = FileWidgetStore(directory: tmpDir)
        let widget = WidgetPayload(id: "pr-review-bot", title: "PR Review Bot", status: .ok, summary: "All clear")
        try store.save(widget)
        try Data("not-json".utf8).write(to: tmpDir.appendingPathComponent("broken.json"))

        let loaded = try store.load(id: "pr-review-bot")
        XCTAssertEqual(loaded?.title, "PR Review Bot")
        XCTAssertEqual(store.loadAll().map(\.id), ["pr-review-bot"])

        XCTAssertTrue(try store.delete(id: "pr-review-bot"))
        XCTAssertFalse(try store.delete(id: "pr-review-bot"))
    }

    func testHTTPRouterPutGetDeleteAndValidation() throws {
        let store = FileWidgetStore(directory: tmpDir)
        let router = BarHubRouter(store: store)
        let payload = WidgetPayload(id: "demo", title: "Demo", status: .running, badge: "2")
        let body = try BarHubJSON.makeEncoder().encode(payload)

        let putRaw = Data("PUT /v1/widgets/demo HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: \(body.count)\r\n\r\n".utf8) + body
        let putReq = try XCTUnwrap(HTTPParser.parse(putRaw))
        XCTAssertEqual(router.handle(putReq).status, 200)

        let badIDReq = HTTPRequest(method: "PUT", path: "/v1/widgets/other", body: body)
        XCTAssertEqual(router.handle(badIDReq).status, 400)

        let getResp = router.handle(HTTPRequest(method: "GET", path: "/v1/widgets/demo"))
        XCTAssertEqual(getResp.status, 200)

        let healthResp = router.handle(HTTPRequest(method: "GET", path: "/v1/health"))
        XCTAssertEqual(healthResp.status, 200)

        let delResp = router.handle(HTTPRequest(method: "DELETE", path: "/v1/widgets/demo"))
        XCTAssertEqual(delResp.status, 200)
        XCTAssertEqual(router.handle(HTTPRequest(method: "GET", path: "/v1/widgets/demo")).status, 404)
    }

    func testZoomLevelStepsClampAndFormatCleanly() {
        XCTAssertEqual(ZoomLevel.defaultZoom, 1.0)
        XCTAssertEqual(ZoomLevel.zoomIn(1.0), 1.1)
        XCTAssertEqual(ZoomLevel.zoomIn(1.1), 1.2)
        XCTAssertEqual(ZoomLevel.zoomOut(1.0), 0.9)
        XCTAssertEqual(ZoomLevel.zoomIn(ZoomLevel.maxZoom), ZoomLevel.maxZoom)
        XCTAssertEqual(ZoomLevel.zoomOut(ZoomLevel.minZoom), ZoomLevel.minZoom)
        XCTAssertEqual(ZoomLevel.clamped(9.9), ZoomLevel.maxZoom)
        XCTAssertEqual(ZoomLevel.clamped(0.1), ZoomLevel.minZoom)
        XCTAssertEqual(ZoomLevel.percentLabel(1.2), "120%")

        // Stepping down to minZoom and back up lands cleanly on 1.0 (100%).
        var z = ZoomLevel.defaultZoom
        for _ in 0..<5 { z = ZoomLevel.zoomOut(z) }
        XCTAssertEqual(z, ZoomLevel.minZoom)
        for _ in 0..<3 { z = ZoomLevel.zoomIn(z) }
        XCTAssertEqual(z, ZoomLevel.defaultZoom)
    }

    func testZoomCommandMatchesCtrlAndCmdWithoutHijackingPlainTyping() {
        XCTAssertEqual(ZoomCommand.match(characters: "=", keyCode: 24, control: true, command: false, option: false), .zoomIn)
        XCTAssertEqual(ZoomCommand.match(characters: "+", keyCode: 24, control: true, command: false, option: false), .zoomIn)
        XCTAssertEqual(ZoomCommand.match(characters: "+", keyCode: 69, control: true, command: false, option: false), .zoomIn)
        XCTAssertEqual(ZoomCommand.match(characters: "-", keyCode: 27, control: true, command: false, option: false), .zoomOut)
        XCTAssertEqual(ZoomCommand.match(characters: "-", keyCode: 78, control: true, command: false, option: false), .zoomOut)
        XCTAssertEqual(ZoomCommand.match(characters: "0", keyCode: 29, control: true, command: false, option: false), .reset)
        XCTAssertEqual(ZoomCommand.match(characters: "=", keyCode: 24, control: false, command: true, option: false), .zoomIn)
        XCTAssertEqual(ZoomCommand.match(characters: "-", keyCode: 27, control: false, command: true, option: false), .zoomOut)
        XCTAssertEqual(ZoomCommand.match(characters: "0", keyCode: 29, control: false, command: true, option: false), .reset)

        // Plain typing in search box or Option-modified keys must never trigger zoom.
        XCTAssertNil(ZoomCommand.match(characters: "-", keyCode: 27, control: false, command: false, option: false))
        XCTAssertNil(ZoomCommand.match(characters: "=", keyCode: 24, control: false, command: false, option: false))
        XCTAssertNil(ZoomCommand.match(characters: "0", keyCode: 29, control: false, command: false, option: false))
        XCTAssertNil(ZoomCommand.match(characters: "-", keyCode: 27, control: true, command: false, option: true))
        XCTAssertNil(ZoomCommand.match(characters: "a", keyCode: 0, control: true, command: false, option: false))
    }

    func testPreferencesStorePersistsAndClampsZoom() throws {
        let prefsFile = tmpDir.appendingPathComponent("prefs.json")
        let store = PreferencesStore(fileURL: prefsFile)
        XCTAssertEqual(store.load().zoom, ZoomLevel.defaultZoom)

        try store.save(HubPreferences(zoom: 1.3))
        XCTAssertEqual(store.load().zoom, 1.3)

        // Corrupt or out-of-bounds files recover safely.
        try Data("{\"zoom\": 42.0}".utf8).write(to: prefsFile)
        XCTAssertEqual(store.load().zoom, ZoomLevel.maxZoom)

        try Data("not-json".utf8).write(to: prefsFile)
        XCTAssertEqual(store.load().zoom, ZoomLevel.defaultZoom)
    }
}
