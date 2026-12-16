import SwiftUI
import UniformTypeIdentifiers

private func chooseStatement() -> (URL, Data)? {
    let panel = NSOpenPanel()
    panel.title = String(localized: "Relevé bancaire (OFX, QIF, CSV)")
    panel.allowedContentTypes = ["ofx", "qfx", "qif", "csv", "txt", "asc"].compactMap { UTType(filenameExtension: $0) }
    guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return nil }
    return (url, data)
}

/// "Pointage automatique…": reconcile unpointed operations with a downloaded statement.
struct PointingView: View {
    @ObservedObject var controller: AccountController
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [StatementLine] = []
    @State private var fileName = ""
    @State private var toPoint: Set<Int64> = []
    @State private var toImport: Set<UUID> = []
    @State private var matched: Set<UUID> = []

    private var unpointed: [Operation] {
        RBKLogic.chronological(controller.doc.operations.filter { $0.status != .pointed })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pointage automatique").font(.headline)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading) {
                    Text("Opérations non pointées du compte").font(.callout)
                    List(unpointed) { op in
                        Toggle(isOn: Binding(get: { toPoint.contains(op.id) }, set: { on in
                            if on { toPoint.insert(op.id) } else { toPoint.remove(op.id) }
                        })) {
                            HStack { Text(Fmt.day(op.date)); Text(op.label).lineLimit(1); Spacer(); Text(Fmt.money(op.amount)).monospacedDigit() }
                        }
                    }
                    .listStyle(.bordered)
                }
                VStack(alignment: .leading) {
                    (fileName.isEmpty ? Text("Relevé téléchargé") : Text(fileName)).font(.callout)
                    List(lines) { line in
                        Toggle(isOn: Binding(get: { toImport.contains(line.id) }, set: { on in
                            if on { toImport.insert(line.id) } else { toImport.remove(line.id) }
                        })) {
                            HStack {
                                Text(Fmt.day(line.date))
                                Text(line.label).lineLimit(1)
                                Spacer()
                                Text(Fmt.money(line.amount)).monospacedDigit()
                            }
                            .foregroundStyle(matched.contains(line.id) ? Palette.bank : .primary)
                        }
                        .disabled(matched.contains(line.id))
                    }
                    .listStyle(.bordered)
                    Text("Cochez à droite les opérations absentes du compte pour les importer (statut « Pointé »).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Ouvrir un fichier…") { open() }
                Button("Rapprochement auto") { reconcile() }.disabled(lines.isEmpty)
                Button("RAZ") { toPoint = []; matched = []; toImport = [] }
                Spacer()
                Text("\(toPoint.count) à pointer, \(toImport.count) à importer").font(.callout)
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Valider") { validate() }.keyboardShortcut(.defaultAction)
                    .disabled(toPoint.isEmpty && toImport.isEmpty)
            }
        }
        .padding()
        .frame(width: 940, height: 540)
    }

    private func open() {
        guard let (url, data) = chooseStatement() else { return }
        lines = StatementParser.parse(data, fileExtension: url.pathExtension, fieldSeparator: AppSettings.shared.fieldSeparator)
        fileName = url.lastPathComponent
        if lines.isEmpty { controller.message = String(localized: "Aucune opération n'a été reconnue dans « \(url.lastPathComponent) ».") }
        reconcile()
    }

    private func reconcile() {
        let matches = StatementParser.match(lines, operations: controller.doc.operations)
        toPoint = Set(matches.map(\.operation))
        matched = Set(matches.map(\.line))
        toImport = []
    }

    private func validate() {
        controller.doc.setStatus(.pointed, for: toPoint)
        for line in lines where toImport.contains(line.id) {
            var op = Operation()
            op.date = Calendar.current.startOfDay(for: line.date)
            op.label = line.label
            op.reference = line.reference
            op.kind = line.amount < 0 ? .debit : .credit
            op.amount = line.amount
            op.status = .pointed
            controller.doc.add(op)
        }
        controller.report()
        dismiss()
    }
}

/// "Importer…": adds the operations of an OFX / QIF / CSV file, then offers to look for duplicates.
struct ImportView: View {
    @ObservedObject var controller: AccountController
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [StatementLine] = []
    @State private var selected: Set<UUID> = []
    @State private var status = OperationStatus.pointed
    @State private var post = ""
    @State private var fileName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Importer des opérations").font(.headline)
            HStack {
                Button("Choisir un fichier…") { choose() }
                Text(fileName).foregroundStyle(.secondary)
            }
            Table(lines, selection: $selected) {
                TableColumn("Date") { Text(Fmt.day($0.date)) }.width(80)
                TableColumn("Libellé", value: \.label)
                TableColumn("Référence", value: \.reference).width(90)
                TableColumn("Montant") { Text(Fmt.money($0.amount)).monospacedDigit() }.width(100)
            }
            HStack {
                Picker("Statut :", selection: $status) { ForEach(OperationStatus.allCases) { Text($0.label).tag($0) } }
                    .frame(width: 200)
                Picker("Poste :", selection: $post) {
                    Text("Aucun").tag("")
                    ForEach(controller.doc.posts) { Text($0.name).tag($0.name) }
                }
                .frame(width: 240)
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Importer \(selected.count) opération(s)") { importSelected() }
                    .keyboardShortcut(.defaultAction).disabled(selected.isEmpty)
            }
            Text("Formats acceptés : OFX, QIF, et texte délimité (date ; libellé ; montant, ou date ; libellé ; débit ; crédit). Séparateur de champs : « \(AppSettings.shared.fieldSeparator) » (Préférences).")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 760, height: 480)
    }

    private func choose() {
        guard let (url, data) = chooseStatement() else { return }
        lines = StatementParser.parse(data, fileExtension: url.pathExtension, fieldSeparator: AppSettings.shared.fieldSeparator)
        selected = Set(lines.map(\.id))
        fileName = String(localized: "\(url.lastPathComponent) — \(lines.count) opération(s)")
    }

    private func importSelected() {
        for line in lines where selected.contains(line.id) {
            var op = Operation()
            op.date = Calendar.current.startOfDay(for: line.date)
            op.label = line.label
            op.reference = line.reference
            op.post = post
            op.kind = line.amount < 0 ? .debit : .credit
            op.amount = line.amount
            op.status = status
            controller.doc.add(op)
        }
        controller.report()
        dismiss()
        if !RBKLogic.duplicates(controller.doc.operations).isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { controller.sheet = .duplicates }
        }
    }
}

enum ExportService {
    static func exportCSV(_ controller: AccountController) {
        let s = AppSettings.shared
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = controller.doc.name + ".csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = CSVExport.export(controller.visibleOperations, separator: s.fieldSeparator, delimiter: s.textDelimiter)
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { controller.message = "\(error)" }
    }

    static func saveCopy(_ controller: AccountController) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.realBankAccount]
        panel.nameFieldStringValue = controller.doc.backupName
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try controller.doc.saveCopy(to: url) } catch { controller.message = "\(error)" }
    }
}
