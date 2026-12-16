import SwiftUI
import Combine

/// UI state of one account window: selection, active search, open dialogs.
final class AccountController: ObservableObject {
    let doc: AccountDocument

    enum Sheet: Identifiable {
        case editor(Operation?)            // nil = new operation
        case configure(ConfigureTab)
        case search
        case balance
        case groupChange
        case duplicates
        case initialBalances
        case bankCorrection
        case forecast
        case cardCheck
        case purge
        case renamePost
        case renameMode
        case accountSettings
        case pointing
        case importFile
        case chequeDeposit

        var id: String {
            switch self {
            case .editor(let op): return "editor-\(op?.id ?? 0)"
            case .configure(let tab): return "configure-\(tab.rawValue)"
            default: return String(describing: self)
            }
        }
    }

    enum ConfigureTab: String, CaseIterable, Identifiable {
        case posts = "Postes"
        case groups = "Groupes de postes"
        case modes = "Modes de paiement"
        case checkbooks = "Chéquiers"
        case cards = "Cartes"
        case predefined = "Opérations prédéfinies"
        case scheduled = "Opérations programmées"
        var id: String { rawValue }
    }

    /// Positive ids are operations, negative ids are sub-operation lines (-rowid).
    @Published var selection: Set<Int64> = []
    @Published var filter: Set<Int64>?
    @Published var filterName: String?
    @Published var sheet: Sheet?
    @Published var confirmDelete = false
    @Published var message: String?
    @Published var noteToShow: Operation?
    @Published var pendingScheduled: [(schedule: Int64, operation: Operation)] = []

    private var cancellable: AnyCancellable?

    init(doc: AccountDocument) {
        self.doc = doc
        cancellable = doc.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    // MARK: Selection

    var selectedOperationIDs: Set<Int64> { Set(selection.filter { $0 > 0 }) }
    var selectedOperations: [Operation] { doc.operations.filter { selectedOperationIDs.contains($0.id) } }
    var singleSelection: Operation? { selectedOperations.count == 1 ? selectedOperations.first : nil }
    var visibleOperations: [Operation] {
        guard let filter else { return doc.operations }
        return doc.operations.filter { filter.contains($0.id) }
    }

    // MARK: Actions

    func newOperation() { sheet = .editor(nil) }

    func editSelected() {
        if let op = singleSelection { sheet = .editor(op) }
    }

    func edit(_ ids: Set<Int64>) {
        let opIDs = ids.map { $0 > 0 ? $0 : parentOfSub(-$0) ?? 0 }.filter { $0 != 0 }
        if opIDs.count == 1, let op = doc.operation(opIDs[0]) { sheet = .editor(op) }
    }

    private func parentOfSub(_ subID: Int64) -> Int64? {
        doc.subOperations.first { $0.id == subID }?.parentID
    }

    func requestDelete() {
        if !selectedOperationIDs.isEmpty { confirmDelete = true }
    }

    func deleteSelected() {
        doc.delete(selectedOperationIDs)
        selection = []
        report()
    }

    func duplicateSelected() {
        guard let op = singleSelection, let id = doc.duplicate(op.id) else { return }
        selection = [id]
        report()
    }

    func togglePointed(_ id: Int64) {
        doc.togglePointed(id)
        report()
    }

    func setStatus(_ status: OperationStatus, _ ids: Set<Int64>) {
        doc.setStatus(status, for: Set(ids.filter { $0 > 0 }))
        report()
    }

    func changePost(_ post: String, _ ids: Set<Int64>) {
        doc.groupChange(Set(ids.filter { $0 > 0 }), .init(post: post))
        report()
    }

    func changeMode(_ mode: String, _ ids: Set<Int64>) {
        doc.groupChange(Set(ids.filter { $0 > 0 }), .init(mode: mode))
        report()
    }

    func applySearch(_ criteria: RBKLogic.SearchCriteria, name: String?) {
        let result = RBKLogic.search(doc.operations, subs: doc.subOperations, criteria)
        filter = result
        filterName = name ?? String(localized: "Recherche")
        selection = []
        if result.isEmpty { message = String(localized: "Aucune opération ne correspond à ces critères.") }
    }

    func showAll() {
        filter = nil
        filterName = nil
    }

    func selectAll() { selection = Set(visibleOperations.map(\.id)) }

    func openAttachment() {
        guard let url = singleSelection?.attachmentURL else { return }
        if !NSWorkspace.shared.open(url) { message = String(localized: "Impossible d'ouvrir la pièce jointe « \(url.path) ».") }
    }

    func showNote() {
        if let op = singleSelection, op.hasNote { noteToShow = op }
    }

    /// "Joindre un fichier…" on an existing operation.
    func attachFile() {
        guard var op = singleSelection else { return }
        let panel = NSOpenPanel()
        panel.title = String(localized: "Joindre un fichier")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        op.linkFile = RBKPath.hfs(from: url)
        doc.update(op)
        report()
    }

    /// Checks scheduled operations when the account opens, like RealBank.
    func checkScheduled() {
        pendingScheduled = doc.pendingScheduled()
        if pendingScheduled.isEmpty { doc.applyScheduled() }   // still advance/close finished schedules
    }

    func report() {
        if let error = doc.lastError { message = error }
        else if let warning = doc.transferWarning { message = warning; doc.transferWarning = nil }
        AccountRegistry.shared.refresh()
    }
}

// MARK: - Focused value, so menu commands act on the front account window

struct FocusedAccountKey: FocusedValueKey {
    typealias Value = AccountController
}

extension FocusedValues {
    var account: AccountController? {
        get { self[FocusedAccountKey.self] }
        set { self[FocusedAccountKey.self] = newValue }
    }
}
