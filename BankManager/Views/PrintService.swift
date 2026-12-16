import SwiftUI

/// Printing through the macOS print system (PDF, printer, preview).
enum PrintService {
    static func run<V: View>(_ view: V, title: String) {
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false
        info.topMargin = 36
        info.bottomMargin = 36
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let hosting = NSHostingView(rootView: view.frame(width: width).background(Color.white).environment(\.colorScheme, .light))
        hosting.frame = NSRect(origin: .zero, size: CGSize(width: width, height: hosting.fittingSize.height))
        let op = NSPrintOperation(view: hosting, printInfo: info)
        op.jobTitle = title
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.run()
    }

    /// Prints the operations currently displayed (whole account, or the result of a search).
    static func printAccount(_ controller: AccountController) {
        run(AccountPrintout(doc: controller.doc, operations: controller.visibleOperations, filterName: controller.filterName),
            title: controller.doc.name)
    }

    static func printRIB(owner: Owner, bank: BankInfo) {
        run(RIBPrintout(owner: owner, bank: bank), title: String(localized: "RIB"))
    }
}

struct AccountPrintout: View {
    let doc: AccountDocument
    let operations: [Operation]
    let filterName: String?

    var body: some View {
        let running = doc.runningBalances
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(doc.name).font(.title2.bold())
                Spacer()
                Text("Imprimé le \(Fmt.day(Date()))").font(.caption)
            }
            if let filterName { Text("Sélection : \(filterName)").font(.caption) }
            else {
                HStack(spacing: 20) {
                    Text("Banque : \(Fmt.money(doc.balances.bank))").foregroundStyle(Palette.bank)
                    Text("Engagé : \(Fmt.money(doc.balances.engaged))").foregroundStyle(Palette.engaged)
                    Text("Prévu : \(Fmt.money(doc.balances.planned))").foregroundStyle(Palette.planned)
                }
                .font(.callout.bold())
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 3) {
                GridRow {
                    ForEach([String(localized: "Date"), String(localized: "Libellé"), String(localized: "Poste"), String(localized: "Mode"),
                             String(localized: "Réf."), String(localized: "Dépense"), String(localized: "Recette"),
                             String(localized: "Pt"), String(localized: "Solde")], id: \.self) {
                        Text($0).bold()
                    }
                }
                Divider().gridCellColumns(9)
                ForEach(RBKLogic.chronological(operations)) { op in
                    GridRow {
                        Text(Fmt.day(op.date))
                        Text(op.label).lineLimit(1)
                        Text(op.post).lineLimit(1)
                        Text(op.mode).lineLimit(1)
                        Text(op.reference)
                        Text(op.amount < 0 ? Fmt.column(op.amount) : "").gridColumnAlignment(.trailing)
                        Text(op.amount > 0 ? Fmt.column(op.amount) : "").gridColumnAlignment(.trailing)
                        Text(op.isPointed ? "✓" : "")
                        Text(filterName == nil ? Fmt.money(running[op.id] ?? 0, signed: true) : "").gridColumnAlignment(.trailing)
                    }
                    .foregroundStyle(Palette.line(op, mode: AppSettings.shared.colorMode))
                }
            }
            .font(.system(size: 9).monospacedDigit())
            if filterName != nil {
                let t = operations.reduce(0) { $0 + $1.amount }
                Text("Total de la sélection : \(Fmt.money(t))").font(.callout.bold()).padding(.top, 6)
            }
        }
        .padding(4)
        .foregroundStyle(.black)
    }
}

struct RIBPrintout: View {
    let owner: Owner
    let bank: BankInfo

    var body: some View {
        VStack(spacing: 18) {
            ForEach(0..<4) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    Text("RELEVÉ D'IDENTITÉ BANCAIRE").font(.headline)
                    Text("Titulaire : \(owner.title) \(owner.firstName) \(owner.name)")
                    Text(verbatim: "\(owner.address) \(owner.zipCode) \(owner.city)")
                    Grid(alignment: .leading, horizontalSpacing: 14) {
                        GridRow { Text("Banque").bold(); Text("Guichet").bold(); Text("N° de compte").bold(); Text("Clé").bold() }
                        GridRow { Text(bank.bankCode); Text(bank.tellerCode); Text(bank.accountNumber); Text(bank.ribKey) }
                    }
                    .font(.system(.body, design: .monospaced))
                    Text("Domiciliation : \(bank.domiciliation)")
                    Text("IBAN : \(grouped(bank.iban))").font(.system(.body, design: .monospaced))
                    Text("BIC : \(bank.bic)").font(.system(.body, design: .monospaced))
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(Rectangle().stroke(Color.black.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
        }
        .foregroundStyle(.black)
    }

    private func grouped(_ s: String) -> String {
        stride(from: 0, to: s.count, by: 4).map { i in
            let start = s.index(s.startIndex, offsetBy: i)
            return String(s[start..<(s.index(start, offsetBy: 4, limitedBy: s.endIndex) ?? s.endIndex)])
        }.joined(separator: " ")
    }
}
