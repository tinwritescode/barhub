import Cocoa
import SwiftUI
import BarHubCore

extension WidgetStatus {
    var color: Color {
        switch self {
        case .ok: return .green
        case .running: return .blue
        case .warning: return .orange
        case .error: return .red
        case .stale: return .yellow
        case .paused: return .secondary
        }
    }
}

struct HubPopoverView: View {
    @ObservedObject var vm: HubViewModel
    let onQuit: () -> Void

    private var z: CGFloat { CGFloat(vm.zoom) }
    private func s(_ v: CGFloat) -> CGFloat { v * z }

    var body: some View {
        let dims = ZoomLevel.dimensions(for: vm.zoom)
        VStack(spacing: 0) {
            headerBar
            Divider()
            searchBar
            Divider()
            contentArea
            Divider()
            footerBar
        }
        .frame(width: dims.width, height: dims.height)
        .background(.ultraThinMaterial)
    }

    private var headerBar: some View {
        HStack(spacing: s(10)) {
            HStack(spacing: s(6)) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: s(14), weight: .semibold))
                    .foregroundStyle(vm.aggregate.status.color)
                Text("BarHub")
                    .font(.system(size: s(14), weight: .semibold))
            }

            statusSummaryPill

            Spacer()

            Button {
                vm.refreshAll()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: s(12), weight: .medium))
            }
            .buttonStyle(.borderless)
            .help("Refresh all widgets")

            Button {
                NSWorkspace.shared.open(BarHubPaths.widgetsDir)
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: s(12), weight: .medium))
            }
            .buttonStyle(.borderless)
            .help("Open widgets folder")

            Button {
                onQuit()
            } label: {
                Image(systemName: "power")
                    .font(.system(size: s(12), weight: .medium))
            }
            .buttonStyle(.borderless)
            .help("Quit BarHub")
        }
        .padding(.horizontal, s(14))
        .padding(.vertical, s(10))
    }

    private var statusSummaryPill: some View {
        let agg = vm.aggregate
        let text: String = {
            if agg.totalCount == 0 { return "No widgets" }
            if agg.attentionCount > 0 { return "\(agg.attentionCount) attention" }
            if agg.runningCount > 0 { return "\(agg.runningCount) running" }
            return "\(agg.totalCount) active"
        }()
        return HStack(spacing: s(5)) {
            Circle()
                .fill(agg.status.color)
                .frame(width: s(6), height: s(6))
            Text(text)
                .font(.system(size: s(11), weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, s(8))
        .padding(.vertical, s(3))
        .background(agg.status.color.opacity(0.12), in: Capsule())
    }

    private var searchBar: some View {
        HStack(spacing: s(8)) {
            HStack(spacing: s(6)) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: s(11)))
                    .foregroundStyle(.secondary)
                TextField("Filter widgets & items…", text: $vm.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: s(12)))
                if !vm.query.isEmpty {
                    Button {
                        vm.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: s(11)))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, s(8))
            .padding(.vertical, s(5))
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: s(7)))

            HStack(spacing: s(2)) {
                ForEach(HubStatusFilter.allCases, id: \.self) { f in
                    let selected = vm.filter == f
                    Button {
                        vm.filter = f
                    } label: {
                        Text(f.rawValue)
                            .font(.system(size: s(11), weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? .primary : .secondary)
                            .padding(.horizontal, s(8))
                            .padding(.vertical, s(4))
                            .background(
                                selected ? Color.primary.opacity(0.12) : Color.clear,
                                in: RoundedRectangle(cornerRadius: s(5))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(s(2))
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: s(7)))
        }
        .padding(.horizontal, s(12))
        .padding(.vertical, s(8))
    }

    @ViewBuilder
    private var contentArea: some View {
        let list = vm.visibleWidgets
        if vm.widgets.isEmpty {
            emptyState
        } else if list.isEmpty {
            VStack(spacing: s(8)) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: s(26)))
                    .foregroundStyle(.secondary)
                Text("No matching widgets")
                    .font(.system(size: s(13), weight: .medium))
                Text("Try clearing the search or switching filter to All.")
                    .font(.system(size: s(11)))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: s(10)) {
                    ForEach(list) { widget in
                        WidgetCardView(
                            widget: widget,
                            now: vm.now,
                            zoom: z,
                            isCollapsed: vm.collapsedIDs.contains(widget.id),
                            runningActionID: vm.runningActionID,
                            onToggleCollapse: { vm.toggleCollapse(widget.id) },
                            onOpenItem: { vm.openItem($0) },
                            onRunAction: { vm.execute($0) },
                            onRemove: { vm.removeWidget(widget.id) }
                        )
                    }
                }
                .padding(s(12))
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: s(10)) {
            HStack(spacing: s(8)) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: s(22)))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: s(2)) {
                    Text("Ready for your tools")
                        .font(.system(size: s(14), weight: .semibold))
                    Text("Push any JSON widget to appear here — one icon for everything.")
                        .font(.system(size: s(11)))
                        .foregroundStyle(.secondary)
                }
            }

            let port = vm.serverPort ?? BarHubConfig.defaultPort
            Text("""
            curl -X PUT http://127.0.0.1:\(port)/v1/widgets/demo \\
              -H 'Content-Type: application/json' \\
              -d '{"id":"demo","title":"My Tool","status":"ok","summary":"Hello from API"}'
            """)
                .font(.system(size: s(10.5), design: .monospaced))
                .textSelection(.enabled)
                .padding(s(10))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: s(8)))

            Text("Or drop JSON files into ~/.local/state/barhub/widgets/<id>.json")
                .font(.system(size: s(11)))
                .foregroundStyle(.secondary)
        }
        .padding(s(18))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var footerBar: some View {
        HStack(spacing: s(8)) {
            if let toast = vm.toast {
                Image(systemName: toast.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: s(11)))
                    .foregroundStyle(toast.isError ? .red : .green)
                Text(toast.text)
                    .font(.system(size: s(11)))
                    .foregroundStyle(toast.isError ? .red : .primary)
                    .lineLimit(1)
            } else {
                Text("127.0.0.1:\(vm.serverPort ?? BarHubConfig.defaultPort)")
                    .font(.system(size: s(10.5), design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer()

            HStack(spacing: s(3)) {
                Button {
                    vm.applyZoom(.zoomOut)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: s(9.5), weight: .semibold))
                        .frame(width: s(16), height: s(16))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(vm.zoom <= ZoomLevel.minZoom)
                .help("Zoom out (⌃-)")

                Button {
                    vm.applyZoom(.reset)
                } label: {
                    Text(ZoomLevel.percentLabel(vm.zoom))
                        .font(.system(size: s(10), weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: s(34))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Reset zoom (⌃0)")

                Button {
                    vm.applyZoom(.zoomIn)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: s(9.5), weight: .semibold))
                        .frame(width: s(16), height: s(16))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(vm.zoom >= ZoomLevel.maxZoom)
                .help("Zoom in (⌃+)")
            }
            .padding(.horizontal, s(4))
            .padding(.vertical, s(1))
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: s(5)))

            Text("⌘⇧B")
                .font(.system(size: s(10.5), weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, s(5))
                .padding(.vertical, s(2))
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: s(4)))
        }
        .padding(.horizontal, s(12))
        .padding(.vertical, s(7))
    }
}

private struct WidgetCardView: View {
    let widget: WidgetPayload
    let now: Date
    let zoom: CGFloat
    let isCollapsed: Bool
    let runningActionID: String?
    let onToggleCollapse: () -> Void
    let onOpenItem: (WidgetItem) -> Void
    let onRunAction: (WidgetAction) -> Void
    let onRemove: () -> Void

    @State private var hoveredItemID: String?

    private func s(_ v: CGFloat) -> CGFloat { v * zoom }

    var body: some View {
        let eff = widget.effectiveStatus(now: now)
        VStack(alignment: .leading, spacing: s(8)) {
            // Card header
            HStack(spacing: s(8)) {
                Button(action: onToggleCollapse) {
                    HStack(spacing: s(8)) {
                        Image(systemName: widget.icon ?? "cube.box")
                            .font(.system(size: s(15), weight: .medium))
                            .foregroundStyle(eff.color)
                            .frame(width: s(22), height: s(22))
                            .background(eff.color.opacity(0.14), in: RoundedRectangle(cornerRadius: s(6)))

                        VStack(alignment: .leading, spacing: s(1)) {
                            HStack(spacing: s(6)) {
                                Text(widget.title)
                                    .font(.system(size: s(13), weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if let badge = widget.badge, !badge.isEmpty {
                                    Text(badge)
                                        .font(.system(size: s(10), weight: .semibold))
                                        .foregroundStyle(eff.color)
                                        .padding(.horizontal, s(5))
                                        .padding(.vertical, s(1))
                                        .background(eff.color.opacity(0.14), in: Capsule())
                                }
                            }
                            if let subtitle = widget.subtitle, !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(.system(size: s(11)))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: s(6)) {
                    if let updated = widget.updatedAt {
                        Text(relativeAge(from: updated, to: now))
                            .font(.system(size: s(10)))
                            .foregroundStyle(.tertiary)
                    }
                    Text(eff.displayLabel)
                        .font(.system(size: s(10), weight: .medium))
                        .foregroundStyle(eff.color)
                        .padding(.horizontal, s(6))
                        .padding(.vertical, s(2))
                        .background(eff.color.opacity(0.12), in: Capsule())

                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: s(10), weight: .semibold))
                        .foregroundStyle(.secondary)
                        .onTapGesture(perform: onToggleCollapse)
                }
            }

            if !isCollapsed {
                if let summary = widget.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: s(11.5)))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let items = widget.items, !items.isEmpty {
                    VStack(spacing: s(3)) {
                        ForEach(items) { item in
                            let clickable = item.url != nil || item.action != nil
                            Button {
                                if clickable { onOpenItem(item) }
                            } label: {
                                HStack(spacing: s(7)) {
                                    Circle()
                                        .fill((item.status ?? eff).color)
                                        .frame(width: s(6), height: s(6))
                                    VStack(alignment: .leading, spacing: s(1)) {
                                        Text(item.title)
                                            .font(.system(size: s(11.5), weight: .medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if let sub = item.subtitle, !sub.isEmpty {
                                            Text(sub)
                                                .font(.system(size: s(10.5)))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if let badge = item.badge, !badge.isEmpty {
                                        Text(badge)
                                            .font(.system(size: s(10), weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, s(5))
                                            .padding(.vertical, s(1))
                                            .background(Color.primary.opacity(0.06), in: Capsule())
                                    }
                                    if clickable {
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: s(9.5), weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.horizontal, s(7))
                                .padding(.vertical, s(5))
                                .background(
                                    hoveredItemID == item.id && clickable
                                        ? Color.primary.opacity(0.07)
                                        : Color.primary.opacity(0.025),
                                    in: RoundedRectangle(cornerRadius: s(6))
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { inside in hoveredItemID = inside ? item.id : nil }
                        }
                    }
                }

                if let actions = widget.actions, !actions.isEmpty {
                    HStack(spacing: s(6)) {
                        ForEach(actions) { action in
                            actionButton(action)
                        }
                        Spacer()
                    }
                    .padding(.top, s(2))
                }
            }
        }
        .padding(s(11))
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: s(11)))
        .overlay(
            RoundedRectangle(cornerRadius: s(11))
                .strokeBorder(
                    eff.needsAttention ? eff.color.opacity(0.35) : Color.primary.opacity(0.08),
                    lineWidth: 1
                )
        )
        .contextMenu {
            Button("Remove widget", role: .destructive, action: onRemove)
        }
    }

    private func actionButton(_ action: WidgetAction) -> some View {
        let isRunning = runningActionID == action.id
        let style = action.style ?? .default
        let fg: Color = style == .danger ? .red : (style == .primary ? .white : .primary)
        let bg: Color = style == .danger
            ? Color.red.opacity(0.14)
            : (style == .primary ? Color.accentColor : Color.primary.opacity(0.08))

        return Button {
            onRunAction(action)
        } label: {
            HStack(spacing: s(4)) {
                if isRunning {
                    ProgressView()
                        .controlSize(.mini)
                } else if let icon = action.icon {
                    Image(systemName: icon)
                        .font(.system(size: s(10.5), weight: .medium))
                }
                Text(action.label)
                    .font(.system(size: s(11), weight: .medium))
            }
            .foregroundStyle(fg)
            .padding(.horizontal, s(8))
            .padding(.vertical, s(4))
            .background(bg, in: RoundedRectangle(cornerRadius: s(6)))
        }
        .buttonStyle(.plain)
        .disabled(isRunning)
    }

    private func relativeAge(from date: Date, to now: Date) -> String {
        let sec = max(0, Int(now.timeIntervalSince(date)))
        if sec < 60 { return "now" }
        if sec < 3600 { return "\(sec / 60)m" }
        if sec < 86400 { return "\(sec / 3600)h" }
        return "\(sec / 86400)d"
    }
}
