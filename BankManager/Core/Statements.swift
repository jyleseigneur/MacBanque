import Foundation

/// A line of a bank statement (OFX, QIF, CSV) used by import and automatic pointing.
struct StatementLine: Identifiable, Hashable {
    var id = UUID()
    var date: Date
    var amount: Double          // signed
    var label: String
    var reference: String = ""
}

enum StatementParser {
    enum Format { case ofx, qif, csv }

    static func detect(_ text: String, fileExtension: String) -> Format {
        let ext = fileExtension.lowercased()
        if ext == "ofx" || ext == "qfx" || text.contains("<OFX>") || text.contains("<STMTTRN>") { return .ofx }
        if ext == "qif" || text.hasPrefix("!Type") { return .qif }
        return .csv
    }

    static func decodeText(_ data: Data) -> String {
        if let s = String(data: data, encoding: .utf8) { return s }
        if let s = String(data: data, encoding: .isoLatin1) { return s }
        return String(decoding: data, as: UTF8.self)
    }

    static func parse(_ data: Data, fileExtension: String, fieldSeparator: String = ";") -> [StatementLine] {
        let text = decodeText(data)
        switch detect(text, fileExtension: fileExtension) {
        case .ofx: return parseOFX(text)
        case .qif: return parseQIF(text)
        case .csv: return parseCSV(text, separator: fieldSeparator)
        }
    }

    // MARK: OFX (SGML or XML)

    static func parseOFX(_ text: String) -> [StatementLine] {
        var lines: [StatementLine] = []
        let blocks = text.components(separatedBy: "<STMTTRN>").dropFirst()
        for block in blocks {
            let body = block.components(separatedBy: "</STMTTRN>").first ?? block
            func tag(_ name: String) -> String? {
                guard let r = body.range(of: "<\(name)>") else { return nil }
                let rest = body[r.upperBound...]
                let end = rest.firstIndex(where: { $0 == "<" || $0 == "\n" || $0 == "\r" }) ?? rest.endIndex
                let value = rest[..<end].trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : value
            }
            guard let rawDate = tag("DTPOSTED"), let date = parseCompactDate(rawDate),
                  let amountText = tag("TRNAMT"), let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) else { continue }
            let name = tag("NAME") ?? ""
            let memo = tag("MEMO") ?? ""
            let label = [name, memo].filter { !$0.isEmpty }.joined(separator: " ")
            lines.append(StatementLine(date: date, amount: amount, label: decodeEntities(label),
                                       reference: tag("CHECKNUM") ?? tag("FITID") ?? ""))
        }
        return lines
    }

    private static func parseCompactDate(_ s: String) -> Date? {
        let digits = String(s.prefix(8))
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return f.date(from: digits)
    }

    private static func decodeEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
    }

    // MARK: QIF

    static func parseQIF(_ text: String) -> [StatementLine] {
        var lines: [StatementLine] = []
        var date: Date?, amount: Double?, payee = "", memo = "", number = ""
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let code = line.first else { continue }
            let value = String(line.dropFirst())
            switch code {
            case "D": date = parseLooseDate(value)
            case "T", "U": amount = parseAmount(value)
            case "P": payee = value
            case "M": memo = value
            case "N": number = value
            case "^":
                if let d = date, let a = amount {
                    lines.append(StatementLine(date: d, amount: a, label: payee.isEmpty ? memo : payee, reference: number))
                }
                date = nil; amount = nil; payee = ""; memo = ""; number = ""
            default: break
            }
        }
        return lines
    }

    // MARK: CSV (date ; libellé ; montant) or (date ; libellé ; débit ; crédit)

    static func parseCSV(_ text: String, separator: String) -> [StatementLine] {
        var lines: [StatementLine] = []
        for raw in text.components(separatedBy: .newlines) where !raw.trimmingCharacters(in: .whitespaces).isEmpty {
            let fields = splitCSV(raw, separator: separator)
            guard fields.count >= 3, let date = parseLooseDate(fields[0]) else { continue }
            var amount: Double?
            if fields.count >= 4, fields[2].isEmpty || fields[3].isEmpty {
                // separate "débit" and "crédit" columns, one of them empty
                amount = (parseAmount(fields[3]) ?? 0) - abs(parseAmount(fields[2]) ?? 0)
            } else {
                amount = fields.dropFirst(2).compactMap(parseAmount).first
            }
            guard let a = amount else { continue }
            lines.append(StatementLine(date: date, amount: a, label: fields[1]))
        }
        return lines
    }

    static func splitCSV(_ line: String, separator: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var quoted = false
        for ch in line {
            if ch == "\"" { quoted.toggle(); continue }
            if !quoted && String(ch) == separator {
                fields.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        fields.append(current.trimmingCharacters(in: .whitespaces))
        return fields
    }

    static func parseAmount(_ s: String) -> Double? {
        var t = s.replacingOccurrences(of: "€", with: "").replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "").trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        if t.contains(",") && t.contains(".") {
            // "1.234,56" (French) or "1,234.56" (English)
            if t.lastIndex(of: ",")! > t.lastIndex(of: ".")! {
                t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                t = t.replacingOccurrences(of: ",", with: "")
            }
        } else {
            t = t.replacingOccurrences(of: ",", with: ".")
        }
        return Double(t)
    }

    /// dd/MM/yyyy, dd/MM/yy, yyyy-MM-dd, dd-MM-yyyy, dd.MM.yyyy, yyyyMMdd (and QIF's dd/MM'yy).
    static func parseLooseDate(_ s: String) -> Date? {
        let v = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "'", with: "/").replacingOccurrences(of: " ", with: "")
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.isLenient = false
        let parts = v.split(whereSeparator: { "/-.".contains($0) })
        if parts.count == 3, parts[0].count <= 2, parts[2].count == 2 {
            // Two-digit year: must be tried before "yyyy", which would read "08" as year 8.
            f.dateFormat = "dd/MM/yy"
            f.twoDigitStartDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 1950, month: 1, day: 1))
            return f.date(from: parts.joined(separator: "/"))
        }
        for format in ["dd/MM/yyyy", "yyyy-MM-dd", "dd-MM-yyyy", "dd.MM.yyyy", "yyyyMMdd", "yyyy/MM/dd"] {
            f.dateFormat = format
            if let d = f.date(from: v) { return d }
        }
        return nil
    }

    // MARK: Automatic pointing

    struct Match: Hashable {
        let line: StatementLine.ID
        let operation: Int64
    }

    /// Pairs statement lines with unpointed operations: same amount, date within `tolerance` days, closest first.
    static func match(_ lines: [StatementLine], operations: [Operation], toleranceDays: Int = 10) -> [Match] {
        var available = operations.filter { $0.status != .pointed }
        var result: [Match] = []
        for line in lines.sorted(by: { $0.date < $1.date }) {
            let candidates = available.enumerated().filter { _, op in
                abs(op.amount - line.amount) < 0.005
                    && abs(op.date.timeIntervalSince(line.date)) <= Double(toleranceDays) * 86_400
            }
            guard let best = candidates.min(by: {
                abs($0.element.date.timeIntervalSince(line.date)) < abs($1.element.date.timeIntervalSince(line.date))
            }) else { continue }
            result.append(Match(line: line.id, operation: best.element.id))
            available.remove(at: best.offset)
        }
        return result
    }
}

enum CSVExport {
    /// Exports the operations like RealBank: Date;Libellé;Poste;Mode;Référence;Montant;Statut.
    static func export(_ ops: [Operation], separator: String, delimiter: String) -> String {
        let q = delimiter
        let f = DateFormatter()
        f.dateFormat = "dd/MM/yyyy"
        let header = [String(localized: "Date"), String(localized: "Libellé"), String(localized: "Poste"), String(localized: "Mode"),
                      String(localized: "Référence"), String(localized: "Montant"), String(localized: "Statut")].map { q + $0 + q }.joined(separator: separator)
        let rows = RBKLogic.chronological(ops).map { op in
            [f.string(from: op.date), op.label, op.post, op.mode, op.reference].map { q + $0.replacingOccurrences(of: q, with: "") + q }
                + [String(format: "%.2f", op.amount).replacingOccurrences(of: ".", with: ","), q + op.status.label + q]
        }
        return ([header] + rows.map { $0.joined(separator: separator) }).joined(separator: "\n") + "\n"
    }
}
