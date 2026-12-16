import SwiftUI

/// One line of the account table: an operation, or one of its sub-operations (ventilation).
struct OperationRow: Identifiable, Hashable {
    let id: Int64                      // operation rowid, or -rowid for a sub-operation
    let operation: Operation           // the operation, or the parent of the sub-operation
    let sub: SubOperation?
    let running: Double?
    var children: [OperationRow]?

    var isSub: Bool { sub != nil }
    var date: Date { operation.date }
    var label: String { sub?.label ?? operation.label }
    var post: String { sub?.post ?? operation.post }
    var amount: Double { sub?.amount ?? operation.amount }
}

struct OperationTable: View {
    @ObservedObject var controller: AccountController
    @ObservedObject private var settings = AppSettings.shared

    private var rows: [OperationRow] {
        let doc = controller.doc
        let running = doc.runningBalances
        let subsByParent = Dictionary(grouping: doc.subOperations, by: \.parentID)
        var ops = RBKLogic.chronological(controller.visibleOperations)
        if !settings.newestAtBottom { ops.reverse() }
        return ops.map { op in
            var row = OperationRow(id: op.id, operation: op, sub: nil, running: running[op.id])
            if op.hasSplits, let subs = subsByParent[op.id], !subs.isEmpty {
                row.children = subs.map { OperationRow(id: -$0.id, operation: op, sub: $0, running: nil) }
            }
            return row
        }
    }

    var body: some View {
        let today = Calendar.current.startOfDay(for: Date())
        Table(of: OperationRow.self, selection: $controller.selection) {
            TableColumn("Date") { row in
                styled(row, Text(row.isSub ? "" : Fmt.day(row.date)).monospacedDigit(), today: today)
            }
            .width(min: 78, ideal: 84, max: 96)
            TableColumn("Libellé") { row in
                HStack(spacing: 4) {
                    if row.operation.hasNote && !row.isSub {
                        Image(systemName: "note.text").foregroundStyle(.yellow).help(row.operation.note)
                    }
                    if row.operation.isTransfer && !row.isSub {
                        Image(systemName: "arrow.left.arrow.right").foregroundStyle(.secondary)
                            .help("Virement interne avec « \(row.operation.transferAccountName) »")
                    }
                    if row.operation.hasAttachment && !row.isSub {
                        Image(systemName: "paperclip").foregroundStyle(.secondary)
                    }
                    styled(row, Text(row.label).italic(row.isSub), today: today)
                }
            }
            .width(min: 120, ideal: 210)
            TableColumn("Poste") { row in styled(row, Text(row.post), today: today) }
                .width(min: 60, ideal: 95, max: 140)
            TableColumn("Mode") { row in styled(row, Text(row.isSub ? "" : row.operation.mode), today: today) }
                .width(min: 55, ideal: 85, max: 120)
            TableColumn("Référence") { row in styled(row, Text(row.isSub ? "" : row.operation.reference).monospacedDigit(), today: today) }
                .width(min: 50, ideal: 70, max: 110)
            TableColumn("Dépense") { row in
                styled(row, Text(row.amount < 0 ? Fmt.column(row.amount) : "").monospacedDigit(), today: today)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 64, ideal: 82, max: 110)
            TableColumn("Recette") { row in
                styled(row, Text(row.amount > 0 ? Fmt.column(row.amount) : "").monospacedDigit(), today: today)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 64, ideal: 82, max: 110)
            TableColumn("Pt") { row in
                if !row.isSub {
                    Toggle("", isOn: Binding(get: { row.operation.isPointed }, set: { _ in controller.togglePointed(row.id) }))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .disabled(controller.doc.readOnly)
                        .help(row.operation.status.label)
                }
            }
            .width(24)
            TableColumn("Solde Prog.") { row in
                if let running = row.running {
                    styled(row, Text(Fmt.money(running, signed: true)).monospacedDigit(), today: today)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .width(min: 86, ideal: 100, max: 130)
        } rows: {
            ForEach(rows) { row in
                if let children = row.children {
                    DisclosureTableRow(row) {
                        ForEach(children) { TableRow($0) }
                    }
                } else {
                    TableRow(row)
                }
            }
        }
        .font(.system(size: settings.fontSize))
        .alternatingRowBackgrounds(settings.alternateRows ? .enabled : .disabled)
        .contextMenu(forSelectionType: Int64.self) { ids in
            contextMenu(ids)
        } primaryAction: { ids in
            controller.edit(ids)
        }
        .onDeleteCommand { controller.requestDelete() }
        .background(TableScroller(toEnd: settings.newestAtBottom, trigger: controller.doc.operations.count))
    }

    private func styled<V: View>(_ row: OperationRow, _ content: V, today: Date) -> some View {
        LineStyle(color: Palette.line(row.operation, mode: settings.colorMode), isSub: row.isSub,
                  future: settings.highlightFuture && row.date > today) { content }
    }

    @ViewBuilder
    private func contextMenu(_ ids: Set<Int64>) -> some View {
        let opIDs = Set(ids.filter { $0 > 0 })
        if !opIDs.isEmpty {
            if opIDs.count == 1 {
                Button("Modifier…") { controller.edit(opIDs) }
                Button("Dupliquer") { controller.selection = opIDs; controller.duplicateSelected() }
            }
            Button("Effacer…") { controller.selection = opIDs; controller.requestDelete() }
            Divider()
            Menu("Statut") {
                ForEach(OperationStatus.allCases) { s in
                    Button(s.label) { controller.setStatus(s, opIDs) }
                }
            }
            Menu("Poste") {
                ForEach(controller.doc.posts) { p in
                    Button(p.name) { controller.changePost(p.name, opIDs) }
                }
            }
            Menu("Mode de paiement") {
                ForEach(controller.doc.modes) { m in
                    Button(m.name) { controller.changeMode(m.name, opIDs) }
                }
            }
            if opIDs.count > 1 {
                Divider()
                Button("Changement groupé…") { controller.selection = opIDs; controller.sheet = .groupChange }
            }
        }
    }
}

/// Scrolls the underlying NSTableView so the most recent operation is visible, as RealBank does at opening
/// (SwiftUI's Table has no scrolling API on macOS 14).
struct TableScroller: NSViewRepresentable {
    let toEnd: Bool
    let trigger: Int

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        guard context.coordinator.lastTrigger != trigger else { return }
        context.coordinator.lastTrigger = trigger
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            guard let root = view.window?.contentView, let table = Self.findTable(in: root) else { return }
            let rows = table.numberOfRows
            guard rows > 0 else { return }
            table.scrollRowToVisible(toEnd ? rows - 1 : 0)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var lastTrigger = -1 }

    private static func findTable(in view: NSView) -> NSTableView? {
        if let t = view as? NSTableView { return t }
        for sub in view.subviews { if let t = findTable(in: sub) { return t } }
        return nil
    }
}

/// Operation colours, except on an emphasized (accent-coloured) selection where the system's
/// contrasting text colour is used, so selected lines stay readable.
struct LineStyle<Content: View>: View {
    let color: Color
    let isSub: Bool
    let future: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let emphasized = prominence == .increased
        content()
            .foregroundStyle(emphasized ? AnyShapeStyle(.primary) : AnyShapeStyle(isSub ? color.opacity(0.75) : color))
            .lineLimit(1)
            .background(future && !emphasized ? Color.orange.opacity(0.12) : Color.clear)
    }
}
