import Foundation
import SwiftUI
import BarHubCore

@MainActor
final class HubViewModel: ObservableObject {
    @Published var widgets: [WidgetPayload] = []
    @Published var query: String = ""
    @Published var filter: HubStatusFilter = .all
    @Published var collapsedIDs: Set<String> = []
    @Published var runningActionID: String?
    @Published var toast: (text: String, isError: Bool)?
    @Published var serverPort: Int?
    @Published var now: Date = Date()
    @Published var zoom: Double

    let store: FileWidgetStore
    private let prefsStore: PreferencesStore
    private let onRefreshPlugins: () -> Void
    private let onSummaryChange: (AggregateSummary) -> Void
    private let onZoomChange: (Double) -> Void

    init(
        store: FileWidgetStore,
        prefsStore: PreferencesStore = PreferencesStore(),
        onRefreshPlugins: @escaping () -> Void,
        onSummaryChange: @escaping (AggregateSummary) -> Void,
        onZoomChange: @escaping (Double) -> Void
    ) {
        self.store = store
        self.prefsStore = prefsStore
        self.zoom = prefsStore.load().zoom
        self.onRefreshPlugins = onRefreshPlugins
        self.onSummaryChange = onSummaryChange
        self.onZoomChange = onZoomChange
    }

    var aggregate: AggregateSummary {
        WidgetAggregator.summarize(widgets, now: now)
    }

    var visibleWidgets: [WidgetPayload] {
        WidgetAggregator.filterAndSort(widgets, query: query, filter: filter, now: now)
    }

    func reload() {
        now = Date()
        widgets = store.loadAll()
        onSummaryChange(aggregate)
    }

    func refreshAll() {
        onRefreshPlugins()
        reload()
        showToast("Refreshed", isError: false)
    }

    func toggleCollapse(_ id: String) {
        if collapsedIDs.contains(id) {
            collapsedIDs.remove(id)
        } else {
            collapsedIDs.insert(id)
        }
    }

    func removeWidget(_ id: String) {
        _ = try? store.delete(id: id)
        reload()
        showToast("Removed \(id)", isError: false)
    }

    func applyZoom(_ command: ZoomCommand) {
        let next: Double
        switch command {
        case .zoomIn: next = ZoomLevel.zoomIn(zoom)
        case .zoomOut: next = ZoomLevel.zoomOut(zoom)
        case .reset: next = ZoomLevel.defaultZoom
        }
        guard next != zoom else { return }
        zoom = next
        try? prefsStore.save(HubPreferences(zoom: next))
        onZoomChange(next)
        showToast("Zoom \(ZoomLevel.percentLabel(next))", isError: false)
    }

    func execute(_ action: WidgetAction) {
        runningActionID = action.id
        Task {
            let result = await ActionExecutor.run(action)
            self.runningActionID = nil
            switch result {
            case .success(let msg):
                self.showToast(msg, isError: false)
                self.reload()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    self?.reload()
                }
            case .failure(let err):
                self.showToast(err.localizedDescription, isError: true)
            }
        }
    }

    func openItem(_ item: WidgetItem) {
        if let action = item.action {
            execute(action)
        } else if let url = item.url {
            execute(WidgetAction(label: item.title, kind: .openURL, url: url))
        }
    }

    private func showToast(_ text: String, isError: Bool) {
        toast = (text, isError)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            if self?.toast?.text == text {
                self?.toast = nil
            }
        }
    }
}
