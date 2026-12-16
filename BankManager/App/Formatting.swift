import SwiftUI

/// Money and date formatting, following the system's region settings
/// ("5 950,37 €" and 31/12/2026 in France, "5,950.37 €" and 12/31/2026 in the US).
enum Fmt {
    static var locale: Locale { .autoupdatingCurrent }

    private static var number: NumberFormatter {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }

    /// "5 950,37 €" (symbol and placement come from the preferences).
    static func money(_ value: Double, signed: Bool = false, settings: AppSettings = .shared) -> String {
        let v = RBKLogic.round2(value)
        var body = number.string(from: NSNumber(value: abs(v))) ?? "\(abs(v))"
        if v < 0 { body = "-" + body } else if signed && v > 0 { body = "+" + body }
        let symbol = settings.currencySymbol
        guard !symbol.isEmpty else { return body }
        return settings.symbolAfter ? "\(body) \(symbol)" : "\(symbol) \(body)"
    }

    /// Absolute amount for the Dépense / Recette columns; empty when zero.
    static func column(_ value: Double) -> String {
        value == 0 ? "" : money(abs(value))
    }

    /// An amount typed with the region's separators ("1 234,56" in France, "1,234.56" in the US);
    /// a decimal point is always accepted too.
    static func parseAmount(_ text: String) -> Double? {
        var t = text.replacingOccurrences(of: AppSettings.shared.currencySymbol, with: "")
            .replacingOccurrences(of: "€", with: "")
            .filter { !$0.isWhitespace }
        if let g = locale.groupingSeparator, !g.isEmpty, g != locale.decimalSeparator,
           !g.allSatisfy(\.isWhitespace) {
            t = t.replacingOccurrences(of: g, with: "")
        }
        if let d = locale.decimalSeparator, d != "." {
            t = t.replacingOccurrences(of: d, with: ".")
        }
        return Double(t)
    }

    /// Day, month and four-digit year in the region's order (31/12/2026, 12/31/2026, 2026-12-31…).
    static var dayFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate("ddMMyyyy")
        return f
    }

    static var monthFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate("MMMyy")
        return f
    }

    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }
    static func month(_ date: Date) -> String { monthFormatter.string(from: date).capitalized }
}

extension RGB {
    var color: Color { Color(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255) }

    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .gray
        self.init(red: Int((ns.redComponent * 255).rounded()), green: Int((ns.greenComponent * 255).rounded()),
                  blue: Int((ns.blueComponent * 255).rounded()))
    }
}

/// Colours of the balances and of the operation lines.
enum Palette {
    static let bank = Color(red: 0.0, green: 0.40, blue: 0.85)      // blue: pointé / Banque
    static let engaged = Color(red: 0.0, green: 0.52, blue: 0.20)   // green: engagé
    static let planned = Color(red: 0.86, green: 0.10, blue: 0.10)  // red: prévu
    static let income = Color(red: 0.0, green: 0.52, blue: 0.20)
    static let expense = Color(red: 0.86, green: 0.10, blue: 0.10)

    static func line(_ op: Operation, mode: ColorMode) -> Color {
        switch mode {
        case .bep:
            switch op.status {
            case .pointed: return bank
            case .engaged: return engaged
            case .planned: return planned
            }
        case .rd:
            return op.amount >= 0 ? income : expense
        }
    }
}

enum ColorMode: String, CaseIterable, Identifiable {
    case bep = "BEP"
    case rd = "RD"
    var id: String { rawValue }
}
