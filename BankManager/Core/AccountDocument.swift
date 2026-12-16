import Foundation
import Combine

/// An open RealBank account. Like RealBank, every change is written to the file at once.
final class AccountDocument: ObservableObject, Identifiable {
    let file: RBKFile
    let readOnly: Bool
    var id: URL { file.url }
    var url: URL { file.url }
    var name: String { url.deletingPathExtension().lastPathComponent }

    @Published private(set) var operations: [Operation] = []
    @Published private(set) var subOperations: [SubOperation] = []
    @Published private(set) var posts: [Post] = []
    @Published private(set) var groups: [PostGroup] = []
    @Published private(set) var modes: [PaymentMode] = []
    @Published private(set) var checkbooks: [Checkbook] = []
    @Published private(set) var cards: [Card] = []
    @Published private(set) var predefined: [PredefinedOperation] = []
    @Published private(set) var scheduled: [ScheduledOperation] = []
    @Published private(set) var owner = Owner()
    @Published private(set) var bank = BankInfo()
    @Published private(set) var initialBalances = Balances()
    @Published private(set) var lastError: String?
    /// Non-blocking problem with the other account of an internal transfer.
    @Published var transferWarning: String?

    /// Recomputed from the operations; also written to TableBalance row 2 for RealBank.
    var balances: Balances { RBKLogic.balances(initial: initialBalances, operations: operations) }
    var runningBalances: [Int64: Double] { RBKLogic.runningBalances(initial: initialBalances, operations: operations) }

    init(url: URL, readOnly: Bool = false) throws {
        file = try RBKFile(url: url, readOnly: readOnly)
        self.readOnly = readOnly
        try reload()
    }

    static func create(at url: URL, owner: Owner, bank: BankInfo, initialBalance: Double) throws -> AccountDocument {
        _ = try RBKFile.create(at: url, owner: owner, bank: bank, initialBalance: initialBalance)
        return try AccountDocument(url: url)
    }

    func reload() throws {
        operations = try file.loadOperations()
        subOperations = try file.loadSubOperations()
        posts = try file.loadPosts()
        groups = try file.loadGroups()
        modes = try file.loadModes()
        checkbooks = try file.loadCheckbooks()
        cards = try file.loadCards()
        predefined = try file.loadPredefined()
        scheduled = try file.loadScheduled()
        owner = try file.loadOwner()
        bank = try file.loadBank()
        initialBalances = try file.loadBalances().initial
    }

    // MARK: - Writing helpers

    /// Runs a write in a transaction, refreshes the cached balances, then reloads.
    @discardableResult
    private func write<T>(_ body: () throws -> T) -> T? {
        guard !readOnly else {
            lastError = String(localized: "Ce compte est ouvert en lecture seule.")
            return nil
        }
        do {
            let result = try file.db.transaction { () -> T in
                let r = try body()
                let ops = try file.loadOperations()
                let initial = try file.loadBalances().initial
                try file.saveBalances(current: RBKLogic.balances(initial: initial, operations: ops))
                return r
            }
            try reload()
            lastError = nil
            return result
        } catch {
            lastError = "\(error)"
            return nil
        }
    }

    // MARK: - Lookups

    func operation(_ id: Int64) -> Operation? { operations.first { $0.id == id } }
    func subs(of id: Int64) -> [SubOperation] { subOperations.filter { $0.parentID == id } }
    func post(named name: String) -> Post? { posts.first { $0.name == name } }
    func mode(named name: String) -> PaymentMode? { modes.first { $0.name == name } }

    /// Distinct labels, most recent first (label history / autocompletion).
    var labelHistory: [String] {
        var seen = Set<String>()
        return RBKLogic.chronological(operations).reversed().compactMap { op in
            seen.insert(op.label).inserted ? op.label : nil
        }
    }

    /// Next cheque number for a payment mode linked to a checkbook, if any.
    func nextChequeNumber(forMode name: String) -> Int? {
        guard let m = mode(named: name), m.type == .checkbook,
              checkbooks.indices.contains(m.toolIndex) else { return nil }
        let book = checkbooks[m.toolIndex]
        return book.nextSerial > 0 ? book.nextSerial : nil
    }

    // MARK: - Operations

    /// Adds an operation (and its split lines). Returns a warning when the checkbook runs out.
    @discardableResult
    func add(_ op: Operation, splits: [SubOperation] = [], transferTo target: URL? = nil) -> (id: Int64?, warning: String?) {
        var warning: String?
        let id: Int64? = write {
            var op = op
            op.amount = op.kind.signed(op.amount)
            op.hasSplits = !splits.isEmpty
            if let target {
                op.linkID = 1
                op.linkPath = RBKPath.hfs(from: target)
                try insertMirror(of: op, in: target)
            }
            let id = try file.insert(op)
            if !splits.isEmpty { try file.replaceSubOperations(parentID: id, with: splits) }
            warning = try consumeCheque(mode: op.mode, reference: op.reference)
            return id
        }
        return (id, warning)
    }

    func update(_ op: Operation, splits: [SubOperation]? = nil) {
        let original = operation(op.id)
        write {
            var op = op
            op.amount = op.kind.signed(op.amount)
            if let splits {
                op.hasSplits = !splits.isEmpty
                try file.replaceSubOperations(parentID: op.id, with: splits)
            }
            try file.update(op)
            if let original, original.isTransfer, Self.mirrorNeedsUpdate(original, op) {
                do { try updateMirror(of: original, to: op) } catch { transferWarning = String(localized: "Le compte lié n'a pas été modifié : \(String(describing: error))") }
            }
        }
    }

    private static func mirrorNeedsUpdate(_ a: Operation, _ b: Operation) -> Bool {
        a.date != b.date || a.label != b.label || a.post != b.post || a.reference != b.reference
            || abs(a.amount - b.amount) > 0.001 || (mirrorPointing && a.status != b.status)
    }

    func delete(_ ids: Set<Int64>) {
        let doomed = operations.filter { ids.contains($0.id) }
        write {
            for op in doomed {
                try file.deleteOperation(id: op.id)
                if op.isTransfer {
                    do { try deleteMirror(of: op) } catch { transferWarning = String(localized: "L'opération liée n'a pas été effacée : \(String(describing: error))") }
                }
            }
        }
    }

    /// Ticking the "Pt" box: pointed ⇄ engaged.
    func togglePointed(_ id: Int64) {
        guard var op = operation(id) else { return }
        op.status = op.status == .pointed ? .engaged : .pointed
        update(op)
    }

    func setStatus(_ status: OperationStatus, for ids: Set<Int64>) {
        write {
            for id in ids {
                guard var op = operations.first(where: { $0.id == id }) else { continue }
                op.status = status
                try file.update(op)
            }
        }
    }

    /// "Dupliquer": same operation dated today, label suffixed with "Copie".
    @discardableResult
    func duplicate(_ id: Int64) -> Int64? {
        guard var op = operation(id) else { return nil }
        let splits = subs(of: id)
        op.id = 0
        op.date = Calendar.current.startOfDay(for: Date())
        op.label += " " + String(localized: "Copie")
        op.linkID = 0
        op.linkPath = ""
        return add(op, splits: splits).id
    }

    struct GroupChange {
        var label: String?
        var replaceIn: String?           // replace this substring by `label` instead of the whole label
        var date: Date?
        var post: String?
        var mode: String?
        var status: OperationStatus?
        var reference: String?
        var note: String?
    }

    /// "Changement groupé…". Operations linked to another account are left untouched.
    func groupChange(_ ids: Set<Int64>, _ change: GroupChange) {
        write {
            for id in ids {
                guard var op = operations.first(where: { $0.id == id }), op.linkID == 0 else { continue }
                if let l = change.label {
                    if let r = change.replaceIn { op.label = op.label.replacingOccurrences(of: r, with: l) } else { op.label = l }
                }
                if let d = change.date { op.date = d }
                if let p = change.post { op.post = p }
                if let m = change.mode { op.mode = m }
                if let s = change.status { op.status = s }
                if let r = change.reference { op.reference = r }
                if let n = change.note { op.note = n }
                try file.update(op)
            }
        }
    }

    private func consumeCheque(mode name: String, reference: String) throws -> String? {
        guard let m = modes.first(where: { $0.name == name }), m.type == .checkbook,
              checkbooks.indices.contains(m.toolIndex), let used = Int(reference) else { return nil }
        var books = checkbooks
        var book = books[m.toolIndex]
        guard used == book.nextSerial else { return nil }
        if used >= book.lastSerial {
            book.startSerial = 0
            book.count = 0
            book.nextSerial = 0
            books[m.toolIndex] = book
            try file.saveCheckbooks(books)
            return String(localized: "Vous venez d'utiliser le dernier chèque du chéquier « \(book.name) ». Pensez à configurer votre nouveau chéquier.")
        }
        book.nextSerial = used + 1
        books[m.toolIndex] = book
        try file.saveCheckbooks(books)
        return nil
    }


    // MARK: - Internal transfers ("Virement interne")
    //
    // Observed in RealBank 1.8.3: both operations get linkid = 1 and linkpath = HFS path of the other
    // account; the mirror has the opposite kind and amount. RealBank finds the mirror again by the
    // back-link, the label and the (opposite) amount — rowids differ between the two files.

    /// Called after another account file was changed, so an open window can reload it.
    static var linkedFileDidChange: ((URL) -> Void)?

    /// "Répercussion du pointage" preference: pointing a transfer also points its mirror.
    static var mirrorPointing = false

    private func otherFile(_ op: Operation) throws -> RBKFile {
        guard let url = RBKPath.resolve(op.linkPath, near: self.url) else {
            throw SQLiteDatabase.SQLiteError.open(String(localized: "le compte lié « \(op.transferAccountName) » est introuvable"))
        }
        return try RBKFile(url: url)
    }

    private func insertMirror(of op: Operation, in target: URL) throws {
        let other = try RBKFile(url: target)
        var mirror = op
        mirror.kind = op.kind == .debit ? .credit : .debit
        mirror.amount = -op.amount
        mirror.linkID = 1
        mirror.linkPath = RBKPath.hfs(from: url)
        mirror.hasSplits = false
        mirror.linkFile = ""
        try other.db.transaction {
            try other.insert(mirror)
            try other.refreshCachedBalances()
        }
        Self.linkedFileDidChange?(target)
    }

    private func findMirror(of op: Operation, in other: RBKFile) throws -> Operation? {
        let back = RBKPath.hfs(from: url)
        let candidates = try other.loadOperations().filter {
            $0.linkID != 0 && $0.label == op.label && abs($0.amount + op.amount) < 0.005
        }
        // Prefer an exact back-link; accept a same-named account moved elsewhere.
        return candidates.first { $0.linkPath == back }
            ?? candidates.first { RBKPath.fileName($0.linkPath) == url.lastPathComponent }
    }

    private func updateMirror(of original: Operation, to op: Operation) throws {
        let other = try otherFile(original)
        guard var mirror = try findMirror(of: original, in: other) else {
            throw SQLiteDatabase.SQLiteError.open(String(localized: "l'opération liée est introuvable dans « \(original.transferAccountName) »"))
        }
        mirror.date = op.date
        mirror.label = op.label
        mirror.post = op.post
        mirror.reference = op.reference
        mirror.kind = op.kind == .debit ? .credit : .debit
        mirror.amount = -op.amount
        if Self.mirrorPointing { mirror.status = op.status }
        try other.db.transaction {
            try other.update(mirror)
            try other.refreshCachedBalances()
        }
        Self.linkedFileDidChange?(other.url)
    }

    private func deleteMirror(of op: Operation) throws {
        let other = try otherFile(op)
        guard let mirror = try findMirror(of: op, in: other) else { return }
        try other.db.transaction {
            try other.deleteOperation(id: mirror.id)
            try other.refreshCachedBalances()
        }
        Self.linkedFileDidChange?(other.url)
    }

    // MARK: - Configuration

    func savePosts(_ items: [Post]) { write { try file.savePosts(items) } }
    func saveGroups(_ items: [PostGroup]) { write { try file.saveGroups(items) } }
    func saveModes(_ items: [PaymentMode]) { write { try file.saveModes(items) } }
    func saveCheckbooks(_ items: [Checkbook]) { write { try file.saveCheckbooks(items) } }
    func saveCards(_ items: [Card]) { write { try file.saveCards(items) } }
    func savePredefined(_ items: [PredefinedOperation]) { write { try file.savePredefined(items) } }
    func saveScheduled(_ items: [ScheduledOperation]) { write { try file.saveScheduled(items) } }
    func saveOwner(_ o: Owner) { write { try file.saveOwner(o) } }
    func saveBank(_ b: BankInfo) { write { try file.saveBank(b) } }

    /// "Correction des soldes initiaux…".
    func setInitialBalances(_ b: Balances) {
        write { try file.saveBalances(initial: b, current: RBKLogic.balances(initial: b, operations: operations)) }
    }

    /// "Correction du solde pointé en cours…": adds a pointed "Fictif" operation for the difference.
    @discardableResult
    func correctBankBalance(to target: Double) -> Int64? {
        let diff = RBKLogic.round2(target - balances.bank)
        guard diff != 0 else { return nil }
        if mode(named: "Fictif") == nil {
            var m = modes
            m.append(PaymentMode(name: "Fictif", type: .other, toolIndex: -1))
            saveModes(m)
        }
        var op = Operation()
        op.label = String(localized: "Correction du solde pointé")
        op.mode = "Fictif"
        op.kind = diff < 0 ? .debit : .credit
        op.amount = abs(diff)
        op.status = .pointed
        return add(op).id
    }

    /// "Renommer dynamiquement un poste…": in the post list, the groups and every operation.
    func renamePost(_ old: String, to new: String) {
        write {
            try file.db.execute("UPDATE TablePost SET name=? WHERE name=?", [.text(new), .text(old)])
            try file.db.execute("UPDATE TableAccount SET post=? WHERE post=? AND linkid=0", [.text(new), .text(old)])
            try file.db.execute("UPDATE TableSub SET post=? WHERE post=?", [.text(new), .text(old)])
            try file.db.execute("UPDATE TableInput SET post=? WHERE post=?", [.text(new), .text(old)])
            try file.db.execute("UPDATE TableAuto SET post=? WHERE post=?", [.text(new), .text(old)])
            var gs = try file.loadGroups()
            for i in gs.indices { gs[i].posts = gs[i].posts.map { $0 == old ? new : $0 } }
            try file.saveGroups(gs)
        }
    }

    /// "Renommer dynamiquement un mode de paiement…".
    func renameMode(_ old: String, to new: String) {
        guard !PaymentMode.reservedNames.contains(old) else { return }
        write {
            try file.db.execute("UPDATE TableMode SET name=? WHERE name=?", [.text(new), .text(old)])
            try file.db.execute("UPDATE TableAccount SET mode=? WHERE mode=? AND linkid=0", [.text(new), .text(old)])
            try file.db.execute("UPDATE TableInput SET mode=? WHERE mode=?", [.text(new), .text(old)])
            try file.db.execute("UPDATE TableAuto SET mode=? WHERE mode=?", [.text(new), .text(old)])
        }
    }

    // MARK: - Scheduled operations

    /// Occurrences due now, to be confirmed by the user before `applyScheduled`.
    func pendingScheduled(today: Date = Date()) -> [(schedule: Int64, operation: Operation)] {
        RBKLogic.dueOperations(scheduled, today: today).operations
    }

    /// Creates the accepted occurrences and moves every schedule past today.
    func applyScheduled(accepting accepted: (Int, Operation) -> Bool = { _, _ in true }, today: Date = Date()) {
        let due = RBKLogic.dueOperations(scheduled, today: today)
        guard !due.operations.isEmpty || due.updated != scheduled else { return }
        write {
            for (index, item) in due.operations.enumerated() where accepted(index, item.operation) {
                try file.insert(item.operation)
            }
            try file.saveScheduled(due.updated)
        }
    }

    // MARK: - Maintenance

    /// "Purge des écritures…": removes pointed operations up to `date`, folding them into the initial balances.
    func purge(upTo date: Date) -> Int {
        let victims = operations.filter { $0.status == .pointed && $0.date <= date }
        guard !victims.isEmpty else { return 0 }
        let total = victims.reduce(0) { $0 + $1.amount }
        var initial = initialBalances
        initial.bank += total
        initial.engaged += total
        initial.planned += total
        write {
            for op in victims { try file.deleteOperation(id: op.id) }
            let remaining = try file.loadOperations()
            try file.saveBalances(initial: initial, current: RBKLogic.balances(initial: initial, operations: remaining))
        }
        return victims.count
    }

    /// "Enregistrer une copie…": proposes "<name>_bkp_AAAA-MM-JJ".
    var backupName: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return "\(name)_bkp_\(f.string(from: Date())).rbk"
    }

    func saveCopy(to destination: URL) throws {
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: url, to: destination)
    }
}
