import Foundation

// Data model mirroring the tables of a RealBank 1.8 account file (.rbk).
// Every struct keeps the SQLite rowid so updates can target the exact record RealBank wrote.

enum OperationStatus: Int, CaseIterable, Identifiable, Codable {
    case pointed = 0   // "Pointé" — shown in the bank statement
    case engaged = 1   // "Engagé" — done but not yet on the statement
    case planned = 2   // "Prévu" — forecast

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .pointed: return String(localized: "Pointé")
        case .engaged: return String(localized: "Engagé")
        case .planned: return String(localized: "Prévu")
        }
    }
}

enum OperationKind: Int, CaseIterable, Identifiable, Codable {
    case debit = 0
    case credit = 1

    var id: Int { rawValue }
    var label: String { self == .debit ? String(localized: "Débit") : String(localized: "Crédit") }

    /// Forces the sign RealBank expects: debits negative, credits positive.
    func signed(_ amount: Double) -> Double {
        self == .debit ? -abs(amount) : abs(amount)
    }
}

struct Operation: Identifiable, Hashable {
    var id: Int64 = 0                 // rowid, 0 until inserted
    var date: Date = Calendar.current.startOfDay(for: Date())
    var label: String = ""
    var post: String = ""
    var mode: String = ""
    var reference: String = ""
    var kind: OperationKind = .debit
    var amount: Double = 0            // signed, as stored by RealBank
    var status: OperationStatus = .engaged
    var hasSplits: Bool = false       // "flagsub": a folder of sub-operations
    var linkID: Int64 = 0             // 1 = internal transfer, mirrored in the account `linkPath`
    var linkPath: String = ""         // HFS path of the other account of an internal transfer
    var linkFile: String = ""         // HFS path of the attached file
    var note: String = ""

    var isPointed: Bool { status == .pointed }
    var expense: Double { amount < 0 ? -amount : 0 }
    var income: Double { amount > 0 ? amount : 0 }
    var hasAttachment: Bool { !linkFile.isEmpty }
    var hasNote: Bool { !note.isEmpty }
    var attachmentURL: URL? { RBKPath.url(fromHFS: linkFile) }
    var isTransfer: Bool { linkID != 0 && !linkPath.isEmpty }
    var transferAccountName: String { RBKPath.fileName(linkPath) }
}

struct SubOperation: Identifiable, Hashable {
    var id: Int64 = 0
    var parentID: Int64 = 0
    var label: String = ""
    var post: String = ""
    var amount: Double = 0

    static let defaultLabel = "Par défaut"
}

struct RGB: Hashable, Codable {
    var red: Int
    var green: Int
    var blue: Int

    static let gray = RGB(red: 153, green: 153, blue: 153)
}

struct Post: Identifiable, Hashable {
    var id: Int64 = 0
    var name: String = "Sans titre"
    var budget: Double = 0            // monthly budget, signed (expenses negative)
    var color: RGB = .gray
    var type: Int = 0                 // 0 = dépenses, 1 = recettes

    var isIncome: Bool { type == 1 || budget > 0 }
}

struct PostGroup: Identifiable, Hashable {
    var id: Int64 = 0
    var name: String = "Sans titre"
    var budget: Double = 0
    var color: RGB = .gray
    var type: Int = 0
    var posts: [String] = []          // stored as "a;b;c"
}

enum PaymentToolType: Int, CaseIterable, Identifiable {
    case other = 0
    case checkbook = 1
    case card = 2

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .other: return String(localized: "Autre")
        case .checkbook: return String(localized: "Chèque")
        case .card: return String(localized: "Carte")
        }
    }
}

struct PaymentMode: Identifiable, Hashable {
    var id: Int64 = 0
    var name: String = "Sans titre"
    var type: PaymentToolType = .other
    var toolIndex: Int = -1           // 0-based index into checkbooks or cards, -1 = none

    /// Modes RealBank uses internally; they can be neither deleted nor renamed.
    static let reservedNames: Set<String> = ["Virement", "Remise", "Fictif"]
    var isReserved: Bool { Self.reservedNames.contains(name) }
}

struct Checkbook: Identifiable, Hashable {
    var id: Int64 = 0
    var name: String = "Sans titre"
    var startSerial: Int = 0
    var count: Int = 40
    var nextSerial: Int = 0

    var lastSerial: Int { startSerial + count - 1 }
}

struct Card: Identifiable, Hashable {
    var id: Int64 = 0
    var name: String = "Sans titre"
    var serial: String = ""
    var expiry: Date?
    var dueDay: Int = 0               // day of the month the card is debited (≤ 28)
    var monthlyLimit: Double = 0
}

struct PredefinedOperation: Identifiable, Hashable {
    var id: Int64 = 0
    var name: String = "Sans titre"
    var label: String = ""
    var post: String = ""
    var mode: String = ""
    var kind: OperationKind = .debit
    var amount: Double = 0
    var status: OperationStatus = .engaged
}

/// Units of RealBank's "Puis, se répète tous les" menu, stored in TableAuto.period (order of the menu,
/// confirmed in RealBank 1.8.3: 2 = Mois, 3 = Trimestres).
enum PeriodUnit: Int, CaseIterable, Identifiable {
    case day = 0
    case week = 1
    case month = 2
    case quarter = 3
    case year = 4

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .day: return String(localized: "Jours")
        case .week: return String(localized: "Semaines")
        case .month: return String(localized: "Mois")
        case .quarter: return String(localized: "Trimestres")
        case .year: return String(localized: "Année")
        }
    }

    /// Calendar step for one unit.
    var step: (component: Calendar.Component, value: Int) {
        switch self {
        case .day: return (.day, 1)
        case .week: return (.weekOfYear, 1)
        case .month: return (.month, 1)
        case .quarter: return (.month, 3)
        case .year: return (.year, 1)
        }
    }
}

struct ScheduledOperation: Identifiable, Hashable {
    var id: Int64 = 0
    var name: String = "Sans titre"
    var label: String = ""
    var post: String = ""
    var mode: String = ""
    var kind: OperationKind = .debit
    var amount: Double = 0
    var status: OperationStatus = .engaged
    var startDate: Date = Calendar.current.startOfDay(for: Date())
    var endDate: Date = Calendar.current.startOfDay(for: Date())
    var every: Int = 1                // "nbperiod"
    var unit: PeriodUnit = .month     // "period"
    var nextDate: Date?               // nil = suspended
    var isActive: Bool = false        // "valid"
    var targetAccount: String = ""    // "linkfile": internal transfer destination
    var unlimited: Bool = false       // "flagunlimit"
    var daysBefore: Int = 0           // "gap": created this many days before the due date
}

struct Owner: Hashable {
    var title = ""
    var name = ""
    var firstName = ""
    var address = ""
    var zipCode = ""
    var city = ""
    var personal1 = ""
    var personal2 = ""
}

struct BankInfo: Hashable {
    var name = ""
    var contact = ""
    var phone = ""
    var address1 = ""
    var address2 = ""
    var zipCode = ""
    var city = ""
    var webAddress = ""
    var bankCode = ""       // code banque
    var tellerCode = ""     // code guichet
    var accountNumber = ""
    var ribKey = ""
    var domiciliation = ""
    var iban1 = ""          // country + check digits, e.g. "FR76"
    var iban2 = ""          // rest of the IBAN
    var bic = ""

    var iban: String { iban1 + iban2 }
}

struct Balances: Hashable {
    var bank: Double = 0
    var engaged: Double = 0
    var planned: Double = 0
}
