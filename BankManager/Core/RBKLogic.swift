import Foundation

/// Pure computations reproducing RealBank's behaviour. No UI, no I/O: easy to test.
enum RBKLogic {

    static func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    // MARK: - Balances

    /// Banque = pointed operations; Engagé = pointed + engaged; Prévu = everything.
    /// Like RealBank, all three start from the initial *bank* balance: the initial
    /// Engagé and Prévu values stored in the file have no effect.
    static func balances(initial: Balances, operations: [Operation]) -> Balances {
        var b = Balances(bank: initial.bank, engaged: initial.bank, planned: initial.bank)
        for op in operations {
            switch op.status {
            case .pointed:
                b.bank += op.amount
                b.engaged += op.amount
                b.planned += op.amount
            case .engaged:
                b.engaged += op.amount
                b.planned += op.amount
            case .planned:
                b.planned += op.amount
            }
        }
        return Balances(bank: round2(b.bank), engaged: round2(b.engaged), planned: round2(b.planned))
    }

    /// Chronological order used by RealBank: date, then insertion order.
    static func chronological(_ ops: [Operation]) -> [Operation] {
        ops.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    /// "Solde Prog.": balance right after each operation, all statuses included.
    /// Like RealBank, it starts from the initial *bank* balance ("Banque" in
    /// "Correction des soldes initiaux"), not from the initial planned one.
    static func runningBalances(initial: Balances, operations: [Operation]) -> [Int64: Double] {
        var total = initial.bank
        var result: [Int64: Double] = [:]
        for op in chronological(operations) {
            total += op.amount
            result[op.id] = round2(total)
        }
        return result
    }

    /// "Cumuls de la sélection": sums of the selected operations split like the balances.
    static func selectionTotals(_ ops: [Operation]) -> Balances {
        balances(initial: Balances(), operations: ops)
    }

    // MARK: - Label mini-language (<M>, <m>, <A>, <a>, <T>, <t>, <s>, <j>, <?>)

    static var monthNames: [String] {
        [String(localized: "Janvier"), String(localized: "Février"), String(localized: "Mars"),
         String(localized: "Avril"), String(localized: "Mai"), String(localized: "Juin"),
         String(localized: "Juillet"), String(localized: "Août"), String(localized: "Septembre"),
         String(localized: "Octobre"), String(localized: "Novembre"), String(localized: "Décembre")]
    }

    /// True when the label asks the user for extra text (`<?>`).
    static func needsAnswer(_ label: String) -> Bool { label.contains("<?>") }

    /// Expands the tags between "<" and ">" for the given date.
    /// Supports offsets such as `<M-1>`, `<m+1>`, `<A-1>`, `<a+1>`.
    static func expand(_ label: String, date: Date, answer: String = "") -> String {
        var result = ""
        var rest = Substring(label)
        let cal = Calendar(identifier: .gregorian)
        while let open = rest.firstIndex(of: "<") {
            result += rest[..<open]
            guard let close = rest[open...].firstIndex(of: ">") else {
                result += rest[open...]
                return result
            }
            let tag = String(rest[rest.index(after: open)..<close])
            result += render(tag: tag, date: date, answer: answer, calendar: cal) ?? "<\(tag)>"
            rest = rest[rest.index(after: close)...]
        }
        return result + rest
    }

    private static func render(tag: String, date: Date, answer: String, calendar cal: Calendar) -> String? {
        if tag == "?" { return answer }
        guard let code = tag.first else { return nil }
        var offset = 0
        let tail = tag.dropFirst()
        if !tail.isEmpty {
            guard let n = Int(tail.replacingOccurrences(of: "+", with: "")) else { return nil }
            offset = n
        }
        switch code {
        case "M", "m":
            let d = cal.date(byAdding: .month, value: offset, to: date) ?? date
            let month = cal.component(.month, from: d)
            return code == "M" ? monthNames[month - 1] : String(format: "%02d", month)
        case "A", "a", "À":
            let d = cal.date(byAdding: .year, value: offset, to: date) ?? date
            let year = cal.component(.year, from: d)
            return code == "a" ? String(format: "%02d", year % 100) : String(year)
        case "T":
            let q = (cal.component(.month, from: date) - 1) / 3 + 1
            return q == 1 ? String(localized: "1er trimestre") : String(localized: "\(q)e trimestre")
        case "t":
            return "T\((cal.component(.month, from: date) - 1) / 3 + 1)"
        case "s":
            var iso = Calendar(identifier: .iso8601)
            iso.timeZone = cal.timeZone
            return String(format: "%02d", iso.component(.weekOfYear, from: date))
        case "j":
            return String(format: "%02d", cal.component(.day, from: date))
        default:
            return nil
        }
    }

    // MARK: - Scheduled operations

    static func advance(_ date: Date, every: Int, unit: PeriodUnit) -> Date {
        Calendar(identifier: .gregorian).date(byAdding: unit.step.component, value: max(1, every) * unit.step.value, to: date) ?? date
    }

    /// Operations due at `today` (catching up missed occurrences), and the schedules updated past them.
    static func dueOperations(_ schedules: [ScheduledOperation], today: Date = Date())
        -> (operations: [(schedule: Int64, operation: Operation)], updated: [ScheduledOperation]) {
        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: today)
        var created: [(Int64, Operation)] = []
        var updated: [ScheduledOperation] = []
        for var s in schedules {
            defer { updated.append(s) }
            guard s.isActive, var next = s.nextDate else { continue }
            var guardCount = 0
            while guardCount < 1000 {
                guardCount += 1
                if !s.unlimited && next > s.endDate { s.isActive = false; s.nextDate = nil; break }
                let visibleFrom = cal.date(byAdding: .day, value: -s.daysBefore, to: next) ?? next
                guard visibleFrom <= today else { s.nextDate = next; break }
                var op = Operation()
                op.date = next
                op.label = expand(s.label, date: next)
                op.post = s.post
                op.mode = s.mode
                op.kind = s.kind
                op.amount = s.kind.signed(s.amount)
                op.status = s.status
                created.append((s.id, op))
                next = advance(next, every: s.every, unit: s.unit)
                s.nextDate = next
            }
        }
        return (created, updated)
    }

    // MARK: - Search ("Chercher…")

    enum TextMatch: String, CaseIterable, Identifiable {
        case equals = "="
        case notEquals = "≠"
        case startsWith = "[…"
        case endsWith = "…]"
        case contains = "[…]"
        case notContains = "[x]"
        var id: String { rawValue }

        func matches(_ value: String, _ pattern: String) -> Bool {
            let v = value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            let p = pattern.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            switch self {
            case .equals: return v == p
            case .notEquals: return v != p
            case .startsWith: return v.hasPrefix(p)
            case .endsWith: return v.hasSuffix(p)
            case .contains: return v.contains(p)
            case .notContains: return !v.contains(p)
            }
        }
    }

    enum Comparison: String, CaseIterable, Identifiable {
        case equals = "="
        case notEquals = "≠"
        case less = "<"
        case greater = ">"
        case between = "<->"
        var id: String { rawValue }

        func matches<T: Comparable>(_ value: T, _ a: T, _ b: T) -> Bool {
            switch self {
            case .equals: return value == a
            case .notEquals: return value != a
            case .less: return value < a
            case .greater: return value > a
            case .between: return value >= min(a, b) && value <= max(a, b)
            }
        }
    }

    struct SearchCriteria: Equatable {
        var matchAll = true
        var label: String? = nil
        var labelMatch: TextMatch = .contains
        var post: String? = nil
        var mode: String? = nil
        var reference: String? = nil
        var referenceMatch: TextMatch = .contains
        var status: OperationStatus? = nil
        var kind: OperationKind? = nil
        var amount: (Double, Double)? = nil
        var amountComparison: Comparison = .equals
        var date: (Date, Date)? = nil
        var dateComparison: Comparison = .between
        var includeSplits = false
        var note: String? = nil
        var noteMatch: TextMatch = .contains
        var hasAttachment = false

        static func == (l: SearchCriteria, r: SearchCriteria) -> Bool {
            l.matchAll == r.matchAll && l.label == r.label && l.labelMatch == r.labelMatch && l.post == r.post
                && l.mode == r.mode && l.reference == r.reference && l.status == r.status && l.kind == r.kind
                && l.amount?.0 == r.amount?.0 && l.amount?.1 == r.amount?.1 && l.amountComparison == r.amountComparison
                && l.date?.0 == r.date?.0 && l.date?.1 == r.date?.1 && l.includeSplits == r.includeSplits
                && l.note == r.note && l.noteMatch == r.noteMatch && l.hasAttachment == r.hasAttachment
        }

        var isEmpty: Bool {
            label == nil && post == nil && mode == nil && reference == nil && status == nil && kind == nil
                && amount == nil && date == nil && note == nil && !hasAttachment
        }
    }

    static func search(_ ops: [Operation], subs: [SubOperation], _ c: SearchCriteria) -> Set<Int64> {
        guard !c.isEmpty else { return Set(ops.map(\.id)) }
        let subsByParent = Dictionary(grouping: subs, by: \.parentID)
        var result = Set<Int64>()
        for op in ops {
            var tests: [Bool] = []
            let splitPosts = c.includeSplits ? (subsByParent[op.id] ?? []).map(\.post) : []
            let splitLabels = c.includeSplits ? (subsByParent[op.id] ?? []).map(\.label) : []
            if let l = c.label { tests.append(([op.label] + splitLabels).contains { c.labelMatch.matches($0, l) }) }
            if let p = c.post { tests.append(([op.post] + splitPosts).contains(p)) }
            if let m = c.mode { tests.append(op.mode == m) }
            if let r = c.reference { tests.append(c.referenceMatch.matches(op.reference, r)) }
            if let s = c.status { tests.append(op.status == s) }
            if let k = c.kind { tests.append(op.kind == k) }
            if let (a, b) = c.amount { tests.append(c.amountComparison.matches(abs(op.amount), abs(a), abs(b))) }
            if let (a, b) = c.date {
                let cal = Calendar.current
                tests.append(c.dateComparison.matches(cal.startOfDay(for: op.date), cal.startOfDay(for: a), cal.startOfDay(for: b)))
            }
            if let n = c.note { tests.append(c.noteMatch.matches(op.note, n)) }
            if c.hasAttachment { tests.append(op.hasAttachment) }
            if c.matchAll ? tests.allSatisfy({ $0 }) : tests.contains(true) { result.insert(op.id) }
        }
        return result
    }

    // MARK: - Balance des postes
    //
    // Reproduces RealBank 1.8.3's table (checked against its screen on the sample account):
    // selected posts that belong to a group are summed on the group's line (expandable),
    // rows are sorted by name, empty cells stay blank, "Moyenne" = total / number of months and
    // "Résultat" = moyenne / monthly budget.

    struct BalanceLine: Identifiable {
        var id: String { (isGroup ? "g:" : "p:") + name }
        let name: String
        let isGroup: Bool
        var members: [BalanceLine] = []           // selected posts of a group
        let values: [Double?]                     // per month, nil = no operation
        let budget: Double                        // monthly budget (0 = none)
        let color: RGB

        var total: Double { round2(values.reduce(0) { $0 + ($1 ?? 0) }) }
        func average(months: Int) -> Double { months == 0 ? 0 : round2(total / Double(months)) }

        /// Moyenne / budget, as a fraction (0.2735 = 27,35 %). 0 when there is no budget.
        func result(months: Int) -> Double { budget == 0 ? 0 : average(months: months) / budget }

        /// nil when no budget or empty cell; true when the month stays within the budget.
        func withinBudget(month i: Int) -> Bool? {
            guard budget != 0, let v = values[i] else { return nil }
            return budget < 0 ? v >= budget : v >= budget
        }
    }

    struct PostBalance {
        var months: [Date]                        // first day of each month
        var lines: [BalanceLine]                  // top level: posts and groups, sorted by name

        /// Every selected post, including the members of groups.
        var postLines: [BalanceLine] { lines.flatMap { $0.isGroup ? $0.members : [$0] } }
        func line(_ name: String) -> BalanceLine? { postLines.first { $0.name == name } ?? lines.first { $0.name == name } }
        func monthTotal(_ i: Int) -> Double { round2(lines.reduce(0) { $0 + ($1.values[i] ?? 0) }) }
        var grandTotal: Double { round2(lines.reduce(0) { $0 + $1.total }) }
        var grandAverage: Double { months.isEmpty ? 0 : round2(grandTotal / Double(months.count)) }
    }

    static func postBalance(_ ops: [Operation], subs: [SubOperation], posts: [Post], groups: [PostGroup] = [],
                            selected: [String], from: Date, to: Date, pointedOnly: Bool = false) -> PostBalance {
        let cal = Calendar(identifier: .gregorian)
        var months: [Date] = []
        var cursor = cal.date(from: cal.dateComponents([.year, .month], from: from)) ?? from
        let end = cal.date(from: cal.dateComponents([.year, .month], from: to)) ?? to
        while cursor <= end && months.count < 240 {
            months.append(cursor)
            cursor = cal.date(byAdding: .month, value: 1, to: cursor) ?? end.addingTimeInterval(1)
        }
        let wanted = Set(selected)
        var cells: [String: [Double?]] = Dictionary(uniqueKeysWithValues: selected.map { ($0, Array(repeating: nil, count: months.count)) })
        let subsByParent = Dictionary(grouping: subs, by: \.parentID)
        let lower = cal.startOfDay(for: from), upper = cal.startOfDay(for: to)
        for op in ops where op.date >= lower && op.date <= upper && (!pointedOnly || op.status == .pointed) {
            guard let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: op.date)),
                  let index = months.firstIndex(of: monthStart) else { continue }
            let parts: [(String, Double)] = op.hasSplits
                ? (subsByParent[op.id] ?? []).map { ($0.post, $0.amount) }
                : [(op.post, op.amount)]
            for (post, amount) in parts where wanted.contains(post) {
                cells[post]![index] = round2((cells[post]![index] ?? 0) + amount)
            }
        }
        let postByName = Dictionary(posts.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        func postLine(_ name: String) -> BalanceLine {
            BalanceLine(name: name, isGroup: false, values: cells[name] ?? [], budget: postByName[name]?.budget ?? 0,
                        color: postByName[name]?.color ?? .gray)
        }
        var lines: [BalanceLine] = []
        var grouped = Set<String>()
        for g in groups {
            let members = g.posts.filter(wanted.contains)
            guard !members.isEmpty else { continue }
            grouped.formUnion(members)
            let memberLines = members.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map(postLine)
            let values: [Double?] = months.indices.map { i in
                let vs = memberLines.compactMap { $0.values[i] }
                return vs.isEmpty ? nil : round2(vs.reduce(0, +))
            }
            let budget = round2(memberLines.reduce(0) { $0 + $1.budget })
            lines.append(BalanceLine(name: g.name, isGroup: true, members: memberLines, values: values, budget: budget, color: g.color))
        }
        lines += selected.filter { !grouped.contains($0) }.map(postLine)
        lines.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return PostBalance(months: months, lines: lines)
    }

    /// "Janvier 08", RealBank's column title.
    static func monthTitle(_ date: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        return "\(monthNames[cal.component(.month, from: date) - 1]) \(String(format: "%02d", cal.component(.year, from: date) % 100))"
    }

    // MARK: - Duplicates

    /// Groups of operations sharing date, label and amount; the first of each group is kept.
    static func duplicates(_ ops: [Operation]) -> [Int64] {
        var seen = Set<String>()
        var dupes: [Int64] = []
        for op in chronological(ops) {
            let key = "\(Calendar.current.startOfDay(for: op.date).timeIntervalSince1970)|\(op.label)|\(round2(op.amount))"
            if seen.contains(key) { dupes.append(op.id) } else { seen.insert(key) }
        }
        return dupes
    }

    // MARK: - Ventilation

    /// Recomputes the "Par défaut" line so sub-operations always add up to the parent amount.
    static func rebalanceSplits(_ subs: [SubOperation], total: Double, defaultPost: String) -> [SubOperation] {
        var others = subs.filter { $0.label != SubOperation.defaultLabel }
        let rest = round2(total - others.reduce(0) { $0 + $1.amount })
        let existing = subs.first { $0.label == SubOperation.defaultLabel }
        if rest != 0 || existing != nil {
            var line = existing ?? SubOperation(label: SubOperation.defaultLabel, post: defaultPost)
            line.amount = rest
            if line.post.isEmpty { line.post = defaultPost }
            others.insert(line, at: 0)
        }
        return others
    }

    // MARK: - Card periods ("Vérification des cartes")

    /// Current card period: from the day after the due day of the previous month to the due day.
    static func cardPeriod(dueDay: Int, today: Date = Date()) -> (start: Date, end: Date) {
        let cal = Calendar(identifier: .gregorian)
        let day = min(max(dueDay, 1), 28)
        var comps = cal.dateComponents([.year, .month], from: today)
        comps.day = day
        var end = cal.date(from: comps) ?? today
        if cal.startOfDay(for: today) > end { end = cal.date(byAdding: .month, value: 1, to: end) ?? end }
        let prevEnd = cal.date(byAdding: .month, value: -1, to: end) ?? end
        let start = cal.date(byAdding: .day, value: 1, to: prevEnd) ?? prevEnd
        return (start, end)
    }
}
