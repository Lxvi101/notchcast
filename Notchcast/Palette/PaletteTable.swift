import AppKit
import SwiftUI

/// A palette list on `NSTableView`: AppKit recycles rows, so a keystroke or an arrow only
/// re-renders the rows on screen that changed, never the whole result set.
struct PaletteTable<Item: Equatable>: NSViewRepresentable {
    let items: [Item]
    let id: (Item) -> String
    /// Rows sharing a key share one measured height; a key must change when the height can.
    let sizing: (Item) -> String
    let selectedID: String?
    /// Changes only when the list should scroll, so mouse selection never yanks it.
    let scroll: ScrollIntent
    /// The first row is selected: rest at the origin so its section header shows too.
    let atOrigin: Bool
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    let core: AppCore
    let row: (Item, _ selected: Bool) -> AnyView

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let table = PaletteTableView()
        let column = NSTableColumn(identifier: PaletteTableID.column)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.intercellSpacing = .zero
        table.gridStyleMask = []
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.allowsEmptySelection = true
        table.focusRingType = .none
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.usesAutomaticRowHeights = false
        table.dataSource = context.coordinator
        table.delegate = context.coordinator

        let scrollView = PaletteTableScrollView()
        scrollView.documentView = table
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.verticalScrollElasticity = .allowed
        context.coordinator.table = table
        table.onWidthChange = { [weak coordinator = context.coordinator] in coordinator?.remeasure() }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.core = core
        coordinator.row = row
        coordinator.sizing = sizing
        scrollView.contentInsets = NSEdgeInsets(top: topInset, left: 0, bottom: bottomInset, right: 0)
        coordinator.apply(
            items: items, ids: items.map(id), selectedID: selectedID, scroll: scroll, atOrigin: atOrigin)
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {

        weak var table: NSTableView?
        var core: AppCore?
        var row: (Item, Bool) -> AnyView = { _, _ in AnyView(EmptyView()) }
        var sizing: (Item) -> String = { _ in "" }
        private var items: [Item] = []
        private var ids: [String] = []
        private var selectedID: String?
        private var scrollNonce: UUID?
        private var pendingScroll: ScrollIntent.Kind?
        private var heights: [String: CGFloat] = [:]
        private var measuredWidth: CGFloat = 0
        private lazy var sizer = NSHostingController(rootView: AnyView(EmptyView()))

        func apply(
            items newItems: [Item], ids newIDs: [String], selectedID newSelection: String?,
            scroll: ScrollIntent, atOrigin: Bool
        ) {
            guard let table else { return }
            let oldSelection = selectedID
            selectedID = newSelection
            if newIDs != ids {
                items = newItems
                ids = newIDs
                table.reloadData()
            } else {
                var changed = IndexSet()
                var resized = IndexSet()
                for index in newItems.indices where newItems[index] != items[index] {
                    changed.insert(index)
                    if sizing(newItems[index]) != sizing(items[index]) { resized.insert(index) }
                }
                items = newItems
                if oldSelection != newSelection {
                    for id in [oldSelection, newSelection] {
                        if let id, let index = ids.firstIndex(of: id) { changed.insert(index) }
                    }
                }
                if !resized.isEmpty { table.noteHeightOfRows(withIndexesChanged: resized) }
                // Straight into the visible cells: a reload also rebuilds the key-view loop.
                for index in changed {
                    let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false)
                    (cell as? PaletteTableCell)?.show(row(items[index], ids[index] == newSelection))
                }
            }
            if scroll.nonce != scrollNonce {
                scrollNonce = scroll.nonce
                pendingScroll = scroll.kind
            }
            guard let kind = pendingScroll else { return }
            if kind == .top || atOrigin {
                pendingScroll = nil
                scrollToOrigin(table)
                return
            }
            guard let selected = newSelection.flatMap(ids.firstIndex(of:)) else { return }
            pendingScroll = nil
            switch kind {
            case .follow: table.scrollRowToVisible(selected)
            case .center: center(selected, in: table)
            case .top: break
            }
        }

        /// Heights are measured at the table's width, which macOS 15 settles only after the first ask.
        func remeasure() {
            guard let table, table.bounds.width != measuredWidth, !items.isEmpty else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<items.count))
            }
        }

        private func scrollToOrigin(_ table: NSTableView) {
            guard let scrollView = table.enclosingScrollView else { return }
            let origin = NSPoint(x: 0, y: -scrollView.contentInsets.top)
            scrollView.contentView.scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        private func center(_ index: Int, in table: NSTableView) {
            guard let scrollView = table.enclosingScrollView else { return }
            let rect = table.rect(ofRow: index)
            let visible = scrollView.contentView.bounds.height
            let maxY = max(table.bounds.height - visible + scrollView.contentInsets.bottom, 0)
            let y = min(max(rect.midY - visible / 2, -scrollView.contentInsets.top), maxY)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        // MARK: Data source and delegate

        func numberOfRows(in tableView: NSTableView) -> Int { items.count }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

        func tableView(_ tableView: NSTableView, heightOfRow index: Int) -> CGFloat {
            let width = tableView.bounds.width
            guard width >= PaletteTableID.minimumMeasuringWidth else { return 1 }
            if width != measuredWidth {
                measuredWidth = width
                heights.removeAll()
            }
            let item = items[index]
            let key = sizing(item)
            if let height = heights[key] { return height }
            sizer.rootView = hosted(item, selected: false)
            let fitted = sizer.sizeThatFits(in: CGSize(width: max(width, 1), height: 10_000))
            let height = max(ceil(fitted.height), 1)
            heights[key] = height
            return height
        }

        func tableView(
            _ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int
        ) -> NSView? {
            let cell =
                tableView.makeView(withIdentifier: PaletteTableID.cell, owner: nil) as? PaletteTableCell
                ?? PaletteTableCell(identifier: PaletteTableID.cell, core: core)
            let item = items[index]
            cell.show(row(item, ids[index] == selectedID))
            return cell
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            PaletteTableRowView()
        }

        private func hosted(_ item: Item, selected: Bool) -> AnyView {
            guard let core else { return row(item, selected) }
            return AnyView(row(item, selected).paletteEnvironment(core))
        }
    }
}

private enum PaletteTableID {
    static let column = NSUserInterfaceItemIdentifier("palette-row")
    static let cell = NSUserInterfaceItemIdentifier("palette-cell")
    /// Narrower is a table not laid out yet; a row measured there wraps to many lines.
    static let minimumMeasuringWidth: CGFloat = 100
}

/// Keeps first responder in the search field: the list is driven by the palette's selection.
private final class PaletteTableView: NSTableView {
    var onWidthChange: (() -> Void)?

    override var acceptsFirstResponder: Bool { false }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize.width != frame.width
        super.setFrameSize(newSize)
        if changed { onWidthChange?() }
    }

    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        responder !== self
    }
}

private final class PaletteTableScrollView: NSScrollView {
    override var acceptsFirstResponder: Bool { false }
}

/// No AppKit selection or separators: the hosted row draws its own state.
private final class PaletteTableRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {}
    override func drawSeparator(in dirtyRect: NSRect) {}
    override func drawBackground(in dirtyRect: NSRect) {}
    override var isEmphasized: Bool {
        get { false }
        set {}
    }
}

private final class PaletteTableCell: NSTableCellView {
    /// The root stays put and only this changes, so a reuse never re-diffs the environment chain.
    private let content = PaletteTableContent()
    private let host: NSHostingView<AnyView>

    init(identifier: NSUserInterfaceItemIdentifier, core: AppCore?) {
        let root = PaletteTableCellRoot(content: content)
        host = NSHostingView(rootView: core.map { AnyView(root.paletteEnvironment($0)) } ?? AnyView(root))
        super.init(frame: .zero)
        self.identifier = identifier
        host.translatesAutoresizingMaskIntoConstraints = false
        if #available(macOS 13.3, *) { host.sizingOptions = [] }
        host.safeAreaRegions = []
        addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.topAnchor.constraint(equalTo: topAnchor),
            host.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ view: AnyView) {
        content.view = view
    }
}

@MainActor
@Observable
private final class PaletteTableContent {
    var view = AnyView(EmptyView())
}

private struct PaletteTableCellRoot: View {
    let content: PaletteTableContent

    var body: some View { content.view }
}
