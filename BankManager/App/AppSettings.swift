import SwiftUI

/// Application preferences (RealBank's "Préférences" dialog), stored in UserDefaults.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard

    @Published var colorMode: ColorMode { didSet { defaults.set(colorMode.rawValue, forKey: "colorMode") } }
    @Published var newestAtBottom: Bool { didSet { defaults.set(newestAtBottom, forKey: "newestAtBottom") } }
    @Published var alternateRows: Bool { didSet { defaults.set(alternateRows, forKey: "alternateRows") } }
    @Published var highlightFuture: Bool { didSet { defaults.set(highlightFuture, forKey: "highlightFuture") } }
    @Published var currencySymbol: String { didSet { defaults.set(currencySymbol, forKey: "currencySymbol") } }
    @Published var symbolAfter: Bool { didSet { defaults.set(symbolAfter, forKey: "symbolAfter") } }
    @Published var showGlobalWindow: Bool { didSet { defaults.set(showGlobalWindow, forKey: "showGlobalWindow") } }
    @Published var autoOpenPath: String { didSet { defaults.set(autoOpenPath, forKey: "autoOpenPath") } }
    @Published var backupOnOpen: Bool { didSet { defaults.set(backupOnOpen, forKey: "backupOnOpen") } }
    @Published var labelHistory: Bool { didSet { defaults.set(labelHistory, forKey: "labelHistory") } }
    @Published var fieldSeparator: String { didSet { defaults.set(fieldSeparator, forKey: "fieldSeparator") } }
    @Published var textDelimiter: String { didSet { defaults.set(textDelimiter, forKey: "textDelimiter") } }
    @Published var fontSize: Double { didSet { defaults.set(fontSize, forKey: "fontSize") } }
    @Published var mirrorPointing: Bool {
        didSet {
            defaults.set(mirrorPointing, forKey: "mirrorPointing")
            AccountDocument.mirrorPointing = mirrorPointing
        }
    }

    private init() {
        defaults.register(defaults: [
            "colorMode": ColorMode.bep.rawValue, "newestAtBottom": true, "alternateRows": false,
            "highlightFuture": true, "currencySymbol": "€", "symbolAfter": true, "showGlobalWindow": true,
            "autoOpenPath": "", "backupOnOpen": false, "labelHistory": true, "fieldSeparator": ";",
            "textDelimiter": "\"", "fontSize": 13.0, "mirrorPointing": false,
        ])
        colorMode = ColorMode(rawValue: defaults.string(forKey: "colorMode") ?? "") ?? .bep
        newestAtBottom = defaults.bool(forKey: "newestAtBottom")
        alternateRows = defaults.bool(forKey: "alternateRows")
        highlightFuture = defaults.bool(forKey: "highlightFuture")
        currencySymbol = defaults.string(forKey: "currencySymbol") ?? "€"
        symbolAfter = defaults.bool(forKey: "symbolAfter")
        showGlobalWindow = defaults.bool(forKey: "showGlobalWindow")
        autoOpenPath = defaults.string(forKey: "autoOpenPath") ?? ""
        backupOnOpen = defaults.bool(forKey: "backupOnOpen")
        labelHistory = defaults.bool(forKey: "labelHistory")
        fieldSeparator = defaults.string(forKey: "fieldSeparator") ?? ";"
        textDelimiter = defaults.string(forKey: "textDelimiter") ?? "\""
        fontSize = defaults.double(forKey: "fontSize")
        mirrorPointing = defaults.bool(forKey: "mirrorPointing")
    }

    // MARK: Saved searches ("Recherches"), per account file name

    struct SavedSearch: Codable, Identifiable, Hashable {
        var id = UUID()
        var name: String
        var matchAll: Bool
        var label: String?
        var labelMatch: String
        var post: String?
        var mode: String?
        var reference: String?
        var status: Int?
        var kind: Int?
        var amountMin: Double?
        var amountMax: Double?
        var amountComparison: String
        var dateFrom: Date?
        var dateTo: Date?
        var dateComparison: String
        var includeSplits: Bool
        var note: String?
        var noteMatch: String?
        var hasAttachment: Bool?

        init(name: String, criteria c: RBKLogic.SearchCriteria) {
            self.name = name
            matchAll = c.matchAll
            label = c.label
            labelMatch = c.labelMatch.rawValue
            post = c.post
            mode = c.mode
            reference = c.reference
            status = c.status?.rawValue
            kind = c.kind?.rawValue
            amountMin = c.amount?.0
            amountMax = c.amount?.1
            amountComparison = c.amountComparison.rawValue
            dateFrom = c.date?.0
            dateTo = c.date?.1
            dateComparison = c.dateComparison.rawValue
            includeSplits = c.includeSplits
            note = c.note
            noteMatch = c.noteMatch.rawValue
            hasAttachment = c.hasAttachment
        }

        var criteria: RBKLogic.SearchCriteria {
            var c = RBKLogic.SearchCriteria()
            c.matchAll = matchAll
            c.label = label
            c.labelMatch = RBKLogic.TextMatch(rawValue: labelMatch) ?? .contains
            c.post = post
            c.mode = mode
            c.reference = reference
            c.status = status.flatMap(OperationStatus.init(rawValue:))
            c.kind = kind.flatMap(OperationKind.init(rawValue:))
            if let a = amountMin { c.amount = (a, amountMax ?? a) }
            c.amountComparison = RBKLogic.Comparison(rawValue: amountComparison) ?? .equals
            if let d = dateFrom { c.date = (d, dateTo ?? d) }
            c.dateComparison = RBKLogic.Comparison(rawValue: dateComparison) ?? .between
            c.includeSplits = includeSplits
            c.note = note
            c.noteMatch = noteMatch.flatMap(RBKLogic.TextMatch.init(rawValue:)) ?? .contains
            c.hasAttachment = hasAttachment ?? false
            return c
        }
    }

    func savedSearches(for account: String) -> [SavedSearch] {
        guard let data = defaults.data(forKey: "searches.\(account)") else { return [] }
        return (try? JSONDecoder().decode([SavedSearch].self, from: data)) ?? []
    }

    func setSavedSearches(_ items: [SavedSearch], for account: String) {
        defaults.set(try? JSONEncoder().encode(items), forKey: "searches.\(account)")
        objectWillChange.send()
    }
}
