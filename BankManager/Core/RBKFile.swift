import Foundation

/// Reads and writes the tables of a RealBank account file.
///
/// The schema below is copied verbatim from files written by RealBank 1.8.3 so that
/// files created here open unchanged in RealBank, and vice versa.
final class RBKFile {
    let db: SQLiteDatabase
    var url: URL { db.url }
    /// The holder table's name carries RealBank's version: TableOwner8 in 1.8.3, TableOwner9 in later files.
    let ownerTable: String

    static let schema: [String] = [
        "CREATE TABLE TableOwner8 (title varchar , name varchar , first varchar , address varchar , zipcode varchar , city varchar , perso1 varchar , perso2 varchar)",
        "CREATE TABLE TableBank (name varchar , contact varchar , phone varchar , address1 varchar , address2 varchar , zipcode varchar , city varchar , webaddress varchar , code varchar , teller varchar , account varchar , key varchar , domiciliation varchar , iban1 varchar , iban2 varchar , bic varchar)",
        "CREATE TABLE TableBalance (bank currency , engaged currency , planned currency)",
        "CREATE TABLE TableAccount (creationdate date , label varchar , post varchar , mode varchar , reference varchar , operation integer , amount currency , status integer , checked boolean , flagsub boolean , linkid integer , linkpath varchar , linkfile varchar , note varchar)",
        "CREATE TABLE TableSub (linkid integer , label varchar , post varchar , amount currency)",
        "CREATE TABLE TableMode (name varchar , type integer , idlink integer)",
        "CREATE TABLE TableCheck (name varchar , startserial integer , nb integer , nextserial integer)",
        "CREATE TABLE TableCard (name varchar , serial varchar , limitdate date , day integer , amount currency)",
        "CREATE TABLE TablePost (name varchar , budget currency , red integer , green integer , blue integer , type integer)",
        "CREATE TABLE TableGroup (name varchar , budget currency , red integer , green integer , blue integer , type integer , content varchar)",
        "CREATE TABLE TableInput (name varchar , label varchar , post varchar , mode varchar , operation integer , amount currency , status integer)",
        "CREATE TABLE TableAuto (name varchar , label varchar , post varchar , mode varchar , operation integer , amount currency , status integer , startdate date , enddate date , nbperiod integer , period integer , nextdate date , valid boolean , linkfile varchar , flagunlimit boolean , gap integer)",
        "CREATE TABLE TablePwd (valid boolean , content varchar)",
    ]

    /// Default payment modes of a fresh RealBank account.
    static let defaultModes: [(String, PaymentToolType, Int)] = [
        ("Chèque", .checkbook, 0), ("Carte", .card, 0), ("Prélèvement", .other, -1),
        ("Virement", .other, -1), ("Remise", .other, -1), ("Dépot", .other, -1), ("Fictif", .other, -1),
    ]

    init(url: URL, readOnly: Bool = false) throws {
        db = try SQLiteDatabase(url: url, readOnly: readOnly)
        guard db.tableExists("TableAccount"), db.tableExists("TableBalance") else {
            throw SQLiteDatabase.SQLiteError.open(String(localized: "ce fichier n'est pas un compte RealBank"))
        }
        ownerTable = (try? db.query("SELECT name FROM sqlite_master WHERE type='table' AND name GLOB 'TableOwner[0-9]*' ORDER BY length(name) DESC, name DESC LIMIT 1").first?["name"]?.string) ?? "TableOwner8"
    }

    /// Creates a new, empty account file with RealBank's layout (1 KB pages, legacy journal).
    static func create(at url: URL, owner: Owner, bank: BankInfo, initialBalance: Double) throws -> RBKFile {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        let db = try SQLiteDatabase(url: url, create: true)
        try db.execute("PRAGMA page_size = 1024")
        try db.execute("PRAGMA legacy_file_format = ON")
        try db.transaction {
            for sql in schema { try db.execute(sql) }
            let b = SQLiteDatabase.Value.real(initialBalance)
            try db.execute("INSERT INTO TableBalance (bank, engaged, planned) VALUES (?, ?, ?)", [b, b, b])
            try db.execute("INSERT INTO TableBalance (bank, engaged, planned) VALUES (?, ?, ?)", [b, b, b])
            for (name, type, link) in defaultModes {
                try db.execute("INSERT INTO TableMode (name, type, idlink) VALUES (?, ?, ?)",
                               [.text(name), .integer(Int64(type.rawValue)), .integer(Int64(link))])
            }
            try db.execute("INSERT INTO TableCheck (name, startserial, nb, nextserial) VALUES ('Mon chéquier', 0, 40, 0)")
            try db.execute("INSERT INTO TableCard (name, serial, limitdate, day, amount) VALUES ('Ma carte', '', '', 0, 0)")
            try db.execute("INSERT INTO TablePwd (valid, content) VALUES (0, '')")
        }
        let file = try RBKFile(url: url)
        try file.saveOwner(owner)
        try file.saveBank(bank)
        return file
    }

    // MARK: - Date encoding ("2008-03-10 00:00:00")

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func encode(_ date: Date?) -> SQLiteDatabase.Value {
        guard let date else { return .text("") }
        return .text(dateFormatter.string(from: Calendar.current.startOfDay(for: date)))
    }

    static func decode(_ value: SQLiteDatabase.Value?) -> Date? {
        guard let s = value?.string.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if let d = dateFormatter.date(from: s) { return d }
        let short = DateFormatter()
        short.locale = Locale(identifier: "en_US_POSIX")
        short.dateFormat = "yyyy-MM-dd"
        return short.date(from: String(s.prefix(10)))
    }

    private static func t(_ s: String) -> SQLiteDatabase.Value { .text(s) }
    private static func i(_ n: Int) -> SQLiteDatabase.Value { .integer(Int64(n)) }
    private static func r(_ d: Double) -> SQLiteDatabase.Value { .real((d * 100).rounded() / 100) }
    private static func b(_ v: Bool) -> SQLiteDatabase.Value { .integer(v ? 1 : 0) }

    // MARK: - Balances

    /// Row 1 holds the initial balances, row 2 the balances RealBank last computed.
    func loadBalances() throws -> (initial: Balances, cached: Balances) {
        let rows = try db.query("SELECT rowid, bank, engaged, planned FROM TableBalance ORDER BY rowid")
        func balances(_ row: SQLiteDatabase.Row?) -> Balances {
            Balances(bank: row?["bank"]?.double ?? 0, engaged: row?["engaged"]?.double ?? 0, planned: row?["planned"]?.double ?? 0)
        }
        let initial = balances(rows.first)
        return (initial, rows.count > 1 ? balances(rows[1]) : initial)
    }

    func saveBalances(initial: Balances? = nil, current: Balances) throws {
        let rows = try db.query("SELECT rowid FROM TableBalance ORDER BY rowid")
        let values: (Balances) -> [SQLiteDatabase.Value] = { [Self.r($0.bank), Self.r($0.engaged), Self.r($0.planned)] }
        if let initial {
            if let first = rows.first?["rowid"] {
                try db.execute("UPDATE TableBalance SET bank=?, engaged=?, planned=? WHERE rowid=?", values(initial) + [first])
            } else {
                try db.execute("INSERT INTO TableBalance (bank, engaged, planned) VALUES (?, ?, ?)", values(initial))
            }
        }
        let refreshed = try db.query("SELECT rowid FROM TableBalance ORDER BY rowid")
        if refreshed.count > 1, let second = refreshed[1]["rowid"] {
            try db.execute("UPDATE TableBalance SET bank=?, engaged=?, planned=? WHERE rowid=?", values(current) + [second])
        } else {
            try db.execute("INSERT INTO TableBalance (bank, engaged, planned) VALUES (?, ?, ?)", values(current))
        }
    }

    /// Recomputes TableBalance row 2 from the operations (what RealBank shows when it opens the file).
    func refreshCachedBalances() throws {
        try saveBalances(current: RBKLogic.balances(initial: try loadBalances().initial, operations: try loadOperations()))
    }

    // MARK: - Operations

    func loadOperations() throws -> [Operation] {
        try db.query("SELECT rowid, * FROM TableAccount ORDER BY creationdate, rowid").map { row in
            var op = Operation()
            op.id = Int64(row["rowid"]?.int ?? 0)
            op.date = Self.decode(row["creationdate"]) ?? Date.distantPast
            op.label = row["label"]?.string ?? ""
            op.post = row["post"]?.string ?? ""
            op.mode = row["mode"]?.string ?? ""
            op.reference = row["reference"]?.string ?? ""
            op.kind = OperationKind(rawValue: row["operation"]?.int ?? 0) ?? .debit
            op.amount = row["amount"]?.double ?? 0
            op.status = OperationStatus(rawValue: row["status"]?.int ?? 1) ?? .engaged
            op.hasSplits = row["flagsub"]?.bool ?? false
            op.linkID = Int64(row["linkid"]?.int ?? 0)
            op.linkPath = row["linkpath"]?.string ?? ""
            op.linkFile = row["linkfile"]?.string ?? ""
            op.note = row["note"]?.string ?? ""
            return op
        }
    }

    private func operationValues(_ op: Operation) -> [SQLiteDatabase.Value] {
        [Self.encode(op.date), Self.t(op.label), Self.t(op.post), Self.t(op.mode), Self.t(op.reference),
         Self.i(op.kind.rawValue), Self.r(op.kind.signed(op.amount)), Self.i(op.status.rawValue),
         Self.b(op.status == .pointed), Self.b(op.hasSplits), .integer(op.linkID),
         Self.t(op.linkPath), Self.t(op.linkFile), Self.t(op.note)]
    }

    @discardableResult
    func insert(_ op: Operation) throws -> Int64 {
        try db.execute("""
            INSERT INTO TableAccount (creationdate, label, post, mode, reference, operation, amount, status, checked, flagsub, linkid, linkpath, linkfile, note)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, operationValues(op))
        return db.lastInsertRowID
    }

    func update(_ op: Operation) throws {
        try db.execute("""
            UPDATE TableAccount SET creationdate=?, label=?, post=?, mode=?, reference=?, operation=?, amount=?, status=?, checked=?, flagsub=?, linkid=?, linkpath=?, linkfile=?, note=?
            WHERE rowid=?
            """, operationValues(op) + [.integer(op.id)])
    }

    func deleteOperation(id: Int64) throws {
        try db.execute("DELETE FROM TableSub WHERE linkid=?", [.integer(id)])
        try db.execute("DELETE FROM TableAccount WHERE rowid=?", [.integer(id)])
    }

    // MARK: - Sub-operations (ventilation)

    func loadSubOperations() throws -> [SubOperation] {
        try db.query("SELECT rowid, * FROM TableSub ORDER BY linkid, rowid").map { row in
            SubOperation(id: Int64(row["rowid"]?.int ?? 0), parentID: Int64(row["linkid"]?.int ?? 0),
                         label: row["label"]?.string ?? "", post: row["post"]?.string ?? "",
                         amount: row["amount"]?.double ?? 0)
        }
    }

    func replaceSubOperations(parentID: Int64, with subs: [SubOperation]) throws {
        try db.execute("DELETE FROM TableSub WHERE linkid=?", [.integer(parentID)])
        for sub in subs {
            try db.execute("INSERT INTO TableSub (linkid, label, post, amount) VALUES (?, ?, ?, ?)",
                           [.integer(parentID), Self.t(sub.label), Self.t(sub.post), Self.r(sub.amount)])
        }
    }

    // MARK: - Configuration tables

    func loadPosts() throws -> [Post] {
        try db.query("SELECT rowid, * FROM TablePost ORDER BY rowid").map { row in
            Post(id: Int64(row["rowid"]?.int ?? 0), name: row["name"]?.string ?? "",
                 budget: row["budget"]?.double ?? 0,
                 color: RGB(red: row["red"]?.int ?? 153, green: row["green"]?.int ?? 153, blue: row["blue"]?.int ?? 153),
                 type: row["type"]?.int ?? 0)
        }
    }

    func savePosts(_ posts: [Post]) throws {
        try db.execute("DELETE FROM TablePost")
        for p in posts {
            try db.execute("INSERT INTO TablePost (name, budget, red, green, blue, type) VALUES (?, ?, ?, ?, ?, ?)",
                           [Self.t(p.name), Self.r(p.budget), Self.i(p.color.red), Self.i(p.color.green), Self.i(p.color.blue), Self.i(p.type)])
        }
    }

    func loadGroups() throws -> [PostGroup] {
        try db.query("SELECT rowid, * FROM TableGroup ORDER BY rowid").map { row in
            PostGroup(id: Int64(row["rowid"]?.int ?? 0), name: row["name"]?.string ?? "",
                      budget: row["budget"]?.double ?? 0,
                      color: RGB(red: row["red"]?.int ?? 153, green: row["green"]?.int ?? 153, blue: row["blue"]?.int ?? 153),
                      type: row["type"]?.int ?? 0,
                      posts: (row["content"]?.string ?? "").split(separator: ";").map(String.init))
        }
    }

    func saveGroups(_ groups: [PostGroup]) throws {
        try db.execute("DELETE FROM TableGroup")
        for g in groups {
            try db.execute("INSERT INTO TableGroup (name, budget, red, green, blue, type, content) VALUES (?, ?, ?, ?, ?, ?, ?)",
                           [Self.t(g.name), Self.r(g.budget), Self.i(g.color.red), Self.i(g.color.green), Self.i(g.color.blue),
                            Self.i(g.type), Self.t(g.posts.joined(separator: ";"))])
        }
    }

    func loadModes() throws -> [PaymentMode] {
        try db.query("SELECT rowid, * FROM TableMode ORDER BY rowid").map { row in
            PaymentMode(id: Int64(row["rowid"]?.int ?? 0), name: row["name"]?.string ?? "",
                        type: PaymentToolType(rawValue: row["type"]?.int ?? 0) ?? .other,
                        toolIndex: row["idlink"]?.int ?? -1)
        }
    }

    func saveModes(_ modes: [PaymentMode]) throws {
        try db.execute("DELETE FROM TableMode")
        for m in modes {
            try db.execute("INSERT INTO TableMode (name, type, idlink) VALUES (?, ?, ?)",
                           [Self.t(m.name), Self.i(m.type.rawValue), Self.i(m.toolIndex)])
        }
    }

    func loadCheckbooks() throws -> [Checkbook] {
        try db.query("SELECT rowid, * FROM TableCheck ORDER BY rowid").map { row in
            Checkbook(id: Int64(row["rowid"]?.int ?? 0), name: row["name"]?.string ?? "",
                      startSerial: row["startserial"]?.int ?? 0, count: row["nb"]?.int ?? 0,
                      nextSerial: row["nextserial"]?.int ?? 0)
        }
    }

    func saveCheckbooks(_ books: [Checkbook]) throws {
        try db.execute("DELETE FROM TableCheck")
        for c in books {
            try db.execute("INSERT INTO TableCheck (name, startserial, nb, nextserial) VALUES (?, ?, ?, ?)",
                           [Self.t(c.name), Self.i(c.startSerial), Self.i(c.count), Self.i(c.nextSerial)])
        }
    }

    func loadCards() throws -> [Card] {
        try db.query("SELECT rowid, * FROM TableCard ORDER BY rowid").map { row in
            Card(id: Int64(row["rowid"]?.int ?? 0), name: row["name"]?.string ?? "",
                 serial: row["serial"]?.string ?? "", expiry: Self.decode(row["limitdate"]),
                 dueDay: row["day"]?.int ?? 0, monthlyLimit: row["amount"]?.double ?? 0)
        }
    }

    func saveCards(_ cards: [Card]) throws {
        try db.execute("DELETE FROM TableCard")
        for c in cards {
            try db.execute("INSERT INTO TableCard (name, serial, limitdate, day, amount) VALUES (?, ?, ?, ?, ?)",
                           [Self.t(c.name), Self.t(c.serial), Self.encode(c.expiry), Self.i(c.dueDay), Self.r(c.monthlyLimit)])
        }
    }

    func loadPredefined() throws -> [PredefinedOperation] {
        try db.query("SELECT rowid, * FROM TableInput ORDER BY rowid").map { row in
            PredefinedOperation(id: Int64(row["rowid"]?.int ?? 0), name: row["name"]?.string ?? "",
                                label: row["label"]?.string ?? "", post: row["post"]?.string ?? "",
                                mode: row["mode"]?.string ?? "",
                                kind: OperationKind(rawValue: row["operation"]?.int ?? 0) ?? .debit,
                                amount: row["amount"]?.double ?? 0,
                                status: OperationStatus(rawValue: row["status"]?.int ?? 1) ?? .engaged)
        }
    }

    func savePredefined(_ items: [PredefinedOperation]) throws {
        try db.execute("DELETE FROM TableInput")
        for p in items {
            try db.execute("INSERT INTO TableInput (name, label, post, mode, operation, amount, status) VALUES (?, ?, ?, ?, ?, ?, ?)",
                           [Self.t(p.name), Self.t(p.label), Self.t(p.post), Self.t(p.mode), Self.i(p.kind.rawValue),
                            Self.r(p.kind.signed(p.amount)), Self.i(p.status.rawValue)])
        }
    }

    func loadScheduled() throws -> [ScheduledOperation] {
        try db.query("SELECT rowid, * FROM TableAuto ORDER BY rowid").map { row in
            let start = Self.decode(row["startdate"]) ?? Calendar.current.startOfDay(for: Date())
            return ScheduledOperation(
                id: Int64(row["rowid"]?.int ?? 0), name: row["name"]?.string ?? "",
                label: row["label"]?.string ?? "", post: row["post"]?.string ?? "",
                mode: row["mode"]?.string ?? "",
                kind: OperationKind(rawValue: row["operation"]?.int ?? 0) ?? .debit,
                amount: row["amount"]?.double ?? 0,
                status: OperationStatus(rawValue: row["status"]?.int ?? 1) ?? .engaged,
                startDate: start, endDate: Self.decode(row["enddate"]) ?? start,
                every: max(1, row["nbperiod"]?.int ?? 1),
                unit: PeriodUnit(rawValue: row["period"]?.int ?? 2) ?? .month,
                nextDate: Self.decode(row["nextdate"]), isActive: row["valid"]?.bool ?? false,
                targetAccount: row["linkfile"]?.string ?? "", unlimited: row["flagunlimit"]?.bool ?? false,
                daysBefore: row["gap"]?.int ?? 0)
        }
    }

    func saveScheduled(_ items: [ScheduledOperation]) throws {
        try db.execute("DELETE FROM TableAuto")
        for s in items {
            try db.execute("""
                INSERT INTO TableAuto (name, label, post, mode, operation, amount, status, startdate, enddate, nbperiod, period, nextdate, valid, linkfile, flagunlimit, gap)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, [Self.t(s.name), Self.t(s.label), Self.t(s.post), Self.t(s.mode), Self.i(s.kind.rawValue),
                      Self.r(s.kind.signed(s.amount)), Self.i(s.status.rawValue), Self.encode(s.startDate),
                      Self.encode(s.endDate), Self.i(s.every), Self.i(s.unit.rawValue),
                      Self.encode(s.isActive ? s.nextDate : nil), Self.b(s.isActive && s.nextDate != nil),
                      Self.t(s.targetAccount), Self.b(s.unlimited), Self.i(s.daysBefore)])
        }
    }

    func loadOwner() throws -> Owner {
        guard db.tableExists(ownerTable), let row = try db.query("SELECT * FROM \(ownerTable) LIMIT 1").first else { return Owner() }
        return Owner(title: row["title"]?.string ?? "", name: row["name"]?.string ?? "",
                     firstName: row["first"]?.string ?? "", address: row["address"]?.string ?? "",
                     zipCode: row["zipcode"]?.string ?? "", city: row["city"]?.string ?? "",
                     personal1: row["perso1"]?.string ?? "", personal2: row["perso2"]?.string ?? "")
    }

    func saveOwner(_ o: Owner) throws {
        if !db.tableExists(ownerTable) { try db.execute(Self.schema[0]) }
        try db.execute("DELETE FROM \(ownerTable)")
        try db.execute("INSERT INTO \(ownerTable) (title, name, first, address, zipcode, city, perso1, perso2) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                       [o.title, o.name, o.firstName, o.address, o.zipCode, o.city, o.personal1, o.personal2].map(Self.t))
    }

    func loadBank() throws -> BankInfo {
        guard let row = try db.query("SELECT * FROM TableBank LIMIT 1").first else { return BankInfo() }
        return BankInfo(name: row["name"]?.string ?? "", contact: row["contact"]?.string ?? "",
                        phone: row["phone"]?.string ?? "", address1: row["address1"]?.string ?? "",
                        address2: row["address2"]?.string ?? "", zipCode: row["zipcode"]?.string ?? "",
                        city: row["city"]?.string ?? "", webAddress: row["webaddress"]?.string ?? "",
                        bankCode: row["code"]?.string ?? "", tellerCode: row["teller"]?.string ?? "",
                        accountNumber: row["account"]?.string ?? "", ribKey: row["key"]?.string ?? "",
                        domiciliation: row["domiciliation"]?.string ?? "", iban1: row["iban1"]?.string ?? "",
                        iban2: row["iban2"]?.string ?? "", bic: row["bic"]?.string ?? "")
    }

    func saveBank(_ b: BankInfo) throws {
        try db.execute("DELETE FROM TableBank")
        try db.execute("""
            INSERT INTO TableBank (name, contact, phone, address1, address2, zipcode, city, webaddress, code, teller, account, key, domiciliation, iban1, iban2, bic)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, [b.name, b.contact, b.phone, b.address1, b.address2, b.zipCode, b.city, b.webAddress, b.bankCode,
                  b.tellerCode, b.accountNumber, b.ribKey, b.domiciliation, b.iban1, b.iban2, b.bic].map(Self.t))
    }

    /// Removes RealBank's password protection (TablePwd back to "no password", as RealBank writes it).
    /// The account data itself was never encrypted: the password only guarded RealBank's opening.
    func removePassword() throws {
        try db.transaction {
            try db.execute("DELETE FROM TablePwd")
            try db.execute("INSERT INTO TablePwd (valid, content) VALUES (0, '')")
        }
    }

    /// Whether a password protects the account (RealBank's TablePwd).
    func loadPassword() throws -> (enabled: Bool, content: String) {
        guard let row = try db.query("SELECT * FROM TablePwd LIMIT 1").first else { return (false, "") }
        return (row["valid"]?.bool ?? false, row["content"]?.string ?? "")
    }
}
