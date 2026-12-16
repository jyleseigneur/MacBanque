import SwiftUI

/// "Chercher…" with RealBank's operators and saved searches.
struct SearchView: View {
    @ObservedObject var controller: AccountController
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss

    @State private var matchAll = true
    @State private var useLabel = false
    @State private var label = ""
    @State private var labelMatch = RBKLogic.TextMatch.contains
    @State private var usePost = false
    @State private var post = ""
    @State private var useMode = false
    @State private var mode = ""
    @State private var useReference = false
    @State private var reference = ""
    @State private var referenceMatch = RBKLogic.TextMatch.contains
    @State private var useStatus = false
    @State private var status = OperationStatus.engaged
    @State private var useKind = false
    @State private var kind = OperationKind.debit
    @State private var useAmount = false
    @State private var amount1 = 0.0
    @State private var amount2 = 0.0
    @State private var amountComparison = RBKLogic.Comparison.equals
    @State private var useDate = false
    @State private var date1 = Date()
    @State private var date2 = Date()
    @State private var dateComparison = RBKLogic.Comparison.between
    @State private var includeSplits = false
    @State private var useNote = false
    @State private var note = ""
    @State private var noteMatch = RBKLogic.TextMatch.contains
    @State private var hasAttachment = false
    @State private var saved: [AppSettings.SavedSearch] = []
    @State private var selectedSaved: UUID?
    @State private var newName = ""
    @State private var askName = false

    private var doc: AccountDocument { controller.doc }
    private var accountKey: String { doc.url.lastPathComponent }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("", selection: $matchAll) {
                    Text("Si toutes les conditions sont remplies…").tag(true)
                    Text("Si l'une des conditions est remplie…").tag(false)
                }
                .labelsHidden()
                .frame(width: 320)

                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        Toggle("Libellé", isOn: $useLabel)
                        textOperator($labelMatch)
                        TextField("", text: $label).disabled(!useLabel)
                    }
                    GridRow {
                        Toggle("Poste", isOn: $usePost)
                        Text(verbatim: "=")
                        Picker("", selection: $post) { ForEach(doc.posts) { Text($0.name).tag($0.name) } }
                            .labelsHidden().disabled(!usePost)
                    }
                    GridRow {
                        Toggle("Mode", isOn: $useMode)
                        Text(verbatim: "=")
                        Picker("", selection: $mode) { ForEach(doc.modes) { Text($0.name).tag($0.name) } }
                            .labelsHidden().disabled(!useMode)
                    }
                    GridRow {
                        Toggle("Référence", isOn: $useReference)
                        textOperator($referenceMatch)
                        TextField("", text: $reference).disabled(!useReference)
                    }
                    GridRow {
                        Toggle("Statut", isOn: $useStatus)
                        Text(verbatim: "=")
                        Picker("", selection: $status) { ForEach(OperationStatus.allCases) { Text($0.label).tag($0) } }
                            .labelsHidden().disabled(!useStatus)
                    }
                    GridRow {
                        Toggle("Opération", isOn: $useKind)
                        Text(verbatim: "=")
                        Picker("", selection: $kind) { ForEach(OperationKind.allCases) { Text($0.label).tag($0) } }
                            .labelsHidden().disabled(!useKind)
                    }
                    GridRow {
                        Toggle("Montant", isOn: $useAmount)
                        comparison($amountComparison)
                        HStack {
                            TextField("", value: $amount1, format: .number.precision(.fractionLength(2)))
                            if amountComparison == .between {
                                Text("et")
                                TextField("", value: $amount2, format: .number.precision(.fractionLength(2)))
                            }
                        }
                        .disabled(!useAmount)
                    }
                    GridRow {
                        Toggle("Date", isOn: $useDate)
                        comparison($dateComparison)
                        HStack {
                            DatePicker("", selection: $date1, displayedComponents: .date).labelsHidden()
                            if dateComparison == .between {
                                Text("et")
                                DatePicker("", selection: $date2, displayedComponents: .date).labelsHidden()
                            }
                        }
                        .disabled(!useDate)
                    }
                }
                HStack {
                    Toggle("Note", isOn: $useNote)
                    textOperator($noteMatch)
                    TextField("", text: $note).disabled(!useNote)
                }
                Toggle("Possède une pièce jointe", isOn: $hasAttachment)
                Toggle("Chercher dans les opérations ventilées", isOn: $includeSplits)
                Spacer()
                HStack {
                    Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Chercher") {
                        controller.applySearch(criteria, name: saved.first { $0.id == selectedSaved }?.name)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .frame(width: 520)

            VStack(alignment: .leading) {
                Text("Recherches sauvegardées").font(.callout)
                List(selection: $selectedSaved) {
                    ForEach(saved) { Text($0.name).tag($0.id) }
                }
                .listStyle(.bordered)
                .onChange(of: selectedSaved) { _, id in
                    if let s = saved.first(where: { $0.id == id }) { load(s.criteria) }
                }
                HStack {
                    Button("Ajouter") { newName = ""; askName = true }
                    Button("Supprimer") {
                        saved.removeAll { $0.id == selectedSaved }
                        settings.setSavedSearches(saved, for: accountKey)
                    }
                    .disabled(selectedSaved == nil)
                    Button("Mettre à jour") {
                        if let i = saved.firstIndex(where: { $0.id == selectedSaved }) {
                            let id = saved[i].id
                            saved[i] = AppSettings.SavedSearch(name: saved[i].name, criteria: criteria)
                            saved[i].id = id
                            settings.setSavedSearches(saved, for: accountKey)
                        }
                    }
                    .disabled(selectedSaved == nil)
                }
                .controlSize(.small)
            }
            .frame(width: 220)
        }
        .padding()
        .frame(height: 440)
        .onAppear {
            saved = settings.savedSearches(for: accountKey)
            post = doc.posts.first?.name ?? ""
            mode = doc.modes.first?.name ?? ""
        }
        .alert("Nom de la recherche", isPresented: $askName) {
            TextField("Nom", text: $newName)
            Button("Ajouter") {
                guard !newName.isEmpty else { return }
                let s = AppSettings.SavedSearch(name: newName, criteria: criteria)
                saved.append(s)
                settings.setSavedSearches(saved, for: accountKey)
                selectedSaved = s.id
            }
            Button("Annuler", role: .cancel) {}
        }
    }

    private func textOperator(_ binding: Binding<RBKLogic.TextMatch>) -> some View {
        Picker("", selection: binding) {
            ForEach(RBKLogic.TextMatch.allCases) { Text($0.rawValue).tag($0) }
        }
        .labelsHidden()
        .frame(width: 70)
        .help("= égal, ≠ différent, [… débute par, …] finit par, […] contient, [x] ne contient pas")
    }

    private func comparison(_ binding: Binding<RBKLogic.Comparison>) -> some View {
        Picker("", selection: binding) {
            ForEach(RBKLogic.Comparison.allCases) { Text($0.rawValue).tag($0) }
        }
        .labelsHidden()
        .frame(width: 70)
        .help("= égal, ≠ différent, < inférieur, > supérieur, <-> compris entre")
    }

    private var criteria: RBKLogic.SearchCriteria {
        var c = RBKLogic.SearchCriteria()
        c.matchAll = matchAll
        if useLabel { c.label = label; c.labelMatch = labelMatch }
        if usePost { c.post = post }
        if useMode { c.mode = mode }
        if useReference { c.reference = reference; c.referenceMatch = referenceMatch }
        if useStatus { c.status = status }
        if useKind { c.kind = kind }
        if useAmount { c.amount = (amount1, amountComparison == .between ? amount2 : amount1); c.amountComparison = amountComparison }
        if useDate { c.date = (date1, dateComparison == .between ? date2 : date1); c.dateComparison = dateComparison }
        c.includeSplits = includeSplits
        if useNote { c.note = note; c.noteMatch = noteMatch }
        c.hasAttachment = hasAttachment
        return c
    }

    private func load(_ c: RBKLogic.SearchCriteria) {
        matchAll = c.matchAll
        useLabel = c.label != nil; label = c.label ?? ""; labelMatch = c.labelMatch
        usePost = c.post != nil; post = c.post ?? post
        useMode = c.mode != nil; mode = c.mode ?? mode
        useReference = c.reference != nil; reference = c.reference ?? ""; referenceMatch = c.referenceMatch
        useStatus = c.status != nil; status = c.status ?? .engaged
        useKind = c.kind != nil; kind = c.kind ?? .debit
        useAmount = c.amount != nil; amount1 = c.amount?.0 ?? 0; amount2 = c.amount?.1 ?? 0; amountComparison = c.amountComparison
        useDate = c.date != nil; date1 = c.date?.0 ?? Date(); date2 = c.date?.1 ?? Date(); dateComparison = c.dateComparison
        includeSplits = c.includeSplits
        useNote = c.note != nil; note = c.note ?? ""; noteMatch = c.noteMatch
        hasAttachment = c.hasAttachment
    }
}
