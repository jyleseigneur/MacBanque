import SwiftUI

/// "Nouvelle opération" / "Modifier…" form, modelled on RealBank's entry panel.
struct OperationEditor: View {
    @ObservedObject var controller: AccountController
    let original: Operation?
    @Environment(\.dismiss) private var dismiss

    @State private var op = Operation()
    @State private var amountText = ""
    @State private var splitEnabled = false
    @State private var splits: [SubOperation] = []
    @State private var selectedSplit: SubOperation.ID?
    @State private var showNote = false
    @State private var showCalendar = false
    @State private var createdInSession: [Int64] = []
    @State private var pendingAnswer: PredefinedOperation?
    @State private var answer = ""
    @State private var newPostName = ""
    @State private var askNewPost = false
    @State private var warning: String?
    @State private var transferTarget: URL?
    @State private var confirmLinked = false
    @FocusState private var labelFocused: Bool

    private var doc: AccountDocument { controller.doc }
    private var isNew: Bool { original == nil }
    private var amount: Double { Fmt.parseAmount(amountText) ?? 0 }
    private var canValidate: Bool { !op.label.trimmingCharacters(in: .whitespaces).isEmpty && amount != 0 }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 12) {
                Image(systemName: "eurosign.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.blue.gradient)
                    .padding(.top, 20)
                Spacer()
                if isNew {
                    Button("Valider et continuer") { validate(andContinue: true) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canValidate)
                    Button("Valider et arrêter") { validate(andContinue: false) }
                        .disabled(!canValidate)
                    Button("Sortir de la saisie") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Tout annuler") { cancelAll() }
                        .help("Annule toutes les opérations saisies depuis l'ouverture du formulaire")
                } else {
                    Button("Valider") {
                        if original?.isTransfer == true { confirmLinked = true } else { validate(andContinue: false) }
                    }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canValidate)
                    Button("Annuler") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                Spacer().frame(height: 10)
            }
            .buttonStyle(EditorButtonStyle())
            .frame(width: 170)

            VStack(alignment: .leading, spacing: 12) {
                operationBox
                subOperationsBox
                GroupBox("Soldes") {
                    HStack {
                        mini("Banque", doc.balances.bank, Palette.bank)
                        mini("Engagé", doc.balances.engaged, Palette.engaged)
                        mini("Prévu", doc.balances.planned, Palette.planned)
                    }
                    .padding(4)
                }
            }
            .frame(width: 560)

            VStack(alignment: .leading, spacing: 4) {
                Text("Opérations prédéfinies :").font(.callout)
                List(doc.predefined) { p in
                    Text(p.name)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { applyPredefined(p) }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
            }
            .frame(width: 180)
        }
        .padding()
        .frame(height: 560)
        .onAppear(perform: load)
        .alert("Complément d'information", isPresented: Binding(get: { pendingAnswer != nil }, set: { if !$0 { pendingAnswer = nil } })) {
            TextField("Complément", text: $answer)
            Button("OK") {
                if let p = pendingAnswer { fill(from: p, answer: answer) }
                pendingAnswer = nil
            }
            Button("Annuler", role: .cancel) { pendingAnswer = nil }
        } message: {
            Text(pendingAnswer?.label ?? "")
        }
        .alert("Cette opération est liée à un autre compte. Voulez-vous également modifier l'opération externe ?", isPresented: $confirmLinked) {
            Button("Modifier") { validate(andContinue: false) }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le compte « \(original?.transferAccountName ?? "") » sera modifié même s'il n'est pas ouvert.")
        }
        .alert("Nouveau poste", isPresented: $askNewPost) {
            TextField("Nom du poste", text: $newPostName)
            Button("Créer") { createPost() }
            Button("Annuler", role: .cancel) {}
        }
        .alert("MacBanque", isPresented: Binding(get: { warning != nil }, set: { if !$0 { warning = nil } })) {
            Button("OK") { warning = nil }
        } message: { Text(warning ?? "") }
    }

    // MARK: Sections

    private var operationBox: some View {
        GroupBox {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    labeled("Date :") {
                        HStack(spacing: 4) {
                            Button { showCalendar.toggle() } label: { Image(systemName: "calendar") }
                                .buttonStyle(.borderless)
                                .popover(isPresented: $showCalendar) {
                                    DatePicker("", selection: $op.date, displayedComponents: .date)
                                        .datePickerStyle(.graphical)
                                        .labelsHidden()
                                        .padding()
                                }
                            DatePicker("", selection: $op.date, displayedComponents: .date)
                                .datePickerStyle(.stepperField)
                                .labelsHidden()
                        }
                    }
                    labeled("Libellé :") {
                        HStack(spacing: 2) {
                            TextField("", text: $op.label)
                                .focused($labelFocused)
                            if AppSettings.shared.labelHistory {
                                Menu {
                                    ForEach(doc.labelHistory.sorted().prefix(200), id: \.self) { l in
                                        Button(l) { op.label = l }
                                    }
                                } label: { Image(systemName: "clock.arrow.circlepath") }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .help("Libellés récents")
                                .fixedSize()
                            }
                        }
                    }
                    .gridCellColumns(2)
                }
                GridRow {
                    labeled("Poste :") {
                        Picker("", selection: $op.post) {
                            Text("").tag("")
                            ForEach(doc.posts) { Text($0.name).tag($0.name) }
                            if !op.post.isEmpty && doc.post(named: op.post) == nil { Text(op.post).tag(op.post) }
                            Divider()
                            Text("Nouveau poste…").tag("\u{1}new")
                        }
                        .labelsHidden()
                        .onChange(of: op.post) { _, v in
                            if v == "\u{1}new" { op.post = ""; askNewPost = true }
                        }
                    }
                    labeled("Mode de paiement :") {
                        Picker("", selection: $op.mode) {
                            Text("").tag("")
                            ForEach(doc.modes) { Text($0.name).tag($0.name) }
                            if !op.mode.isEmpty && doc.mode(named: op.mode) == nil { Text(op.mode).tag(op.mode) }
                        }
                        .labelsHidden()
                        .disabled(!isNew && op.isTransfer)
                        .onChange(of: op.mode) { _, m in
                            if m != "Virement" { transferTarget = nil }
                            if isNew, let n = doc.nextChequeNumber(forMode: m) { op.reference = String(n) }
                        }
                    }
                    labeled("Référence :") { TextField("", text: $op.reference) }
                }
                if op.mode == "Virement" || op.isTransfer {
                    GridRow {
                        Color.clear.frame(height: 1)
                        HStack {
                            Toggle("Interne", isOn: Binding(get: { transferTarget != nil || op.isTransfer }, set: { on in
                                if on { chooseTransferTarget() } else { transferTarget = nil }
                            }))
                            .disabled(!isNew)
                            .help("Virement vers un autre compte RealBank : l'opération inverse y est inscrite automatiquement")
                            Text(transferTarget?.lastPathComponent ?? (op.isTransfer ? op.transferAccountName : ""))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .gridCellColumns(2)
                    }
                }
                GridRow {
                    labeled("Opération :") {
                        Picker("", selection: $op.kind) {
                            ForEach(OperationKind.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                    }
                    labeled("Montant :") {
                        TextField("", text: $amountText)
                            .multilineTextAlignment(.trailing)
                            .onChange(of: amountText) { _, _ in if splitEnabled { rebalance() } }
                    }
                    labeled("Statut :") {
                        Picker("", selection: $op.status) {
                            ForEach(OperationStatus.allCases.reversed()) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                    }
                }
            }
            .padding(6)
        } label: { Text("Opération").font(.callout.italic()) }
    }

    private var subOperationsBox: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Toggle("Ventilation", isOn: $splitEnabled)
                        .onChange(of: splitEnabled) { _, on in
                            if on { rebalance() } else { splits = [] }
                        }
                    Table($splits, selection: $selectedSplit) {
                        TableColumn("Libellé") { $s in
                            TextField("", text: $s.label).disabled(s.label == SubOperation.defaultLabel)
                        }
                        TableColumn("Poste") { $s in
                            Picker("", selection: $s.post) {
                                Text("").tag("")
                                ForEach(doc.posts) { Text($0.name).tag($0.name) }
                            }
                            .labelsHidden()
                        }
                        TableColumn("Montant") { $s in
                            TextField("", value: Binding(get: { abs(s.amount) }, set: { s.amount = op.kind.signed($0); rebalance() }),
                                      format: .number.precision(.fractionLength(2)))
                                .multilineTextAlignment(.trailing)
                                .disabled(s.label == SubOperation.defaultLabel)
                        }
                        .width(90)
                    }
                    .frame(height: 110)
                    .disabled(!splitEnabled)
                    VStack {
                        Button("Ajouter") {
                            splits.append(SubOperation(id: -Int64(splits.count + 1) - 1000, label: "Sans titre", post: op.post, amount: 0))
                        }
                        Button("Effacer") {
                            splits.removeAll { $0.id == selectedSplit && $0.label != SubOperation.defaultLabel }
                            rebalance()
                        }
                        .disabled(selectedSplit == nil)
                    }
                    .disabled(!splitEnabled)
                    .controlSize(.small)
                }
                HStack {
                    Menu("Pièce jointe") {
                        Button("Choisir un fichier…") { chooseAttachment() }
                        Button("Supprimer la pièce jointe") { op.linkFile = "" }
                            .disabled(!op.hasAttachment)
                        Button("Ouvrir") { if let u = op.attachmentURL { NSWorkspace.shared.open(u) } }
                            .disabled(!op.hasAttachment)
                    }
                    .fixedSize()
                    TextField("", text: .constant(op.attachmentURL?.path ?? ""))
                        .disabled(true)
                    Button { showNote.toggle() } label: {
                        Image(systemName: op.hasNote ? "note.text" : "note")
                            .font(.title2)
                            .foregroundStyle(.yellow)
                    }
                    .buttonStyle(.borderless)
                    .help("Note personnelle")
                    .popover(isPresented: $showNote) {
                        TextEditor(text: $op.note)
                            .frame(width: 260, height: 160)
                            .scrollContentBackground(.hidden)
                            .background(Color.yellow.opacity(0.3))
                            .padding(8)
                    }
                }
            }
            .padding(6)
        } label: { Text("Sous-opérations").font(.callout.italic()) }
    }

    private func labeled<C: View>(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption)
            content()
        }
    }

    private func mini(_ title: LocalizedStringKey, _ value: Double, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption)
            Text(Fmt.money(value)).foregroundStyle(color.opacity(0.8)).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Logic

    private func load() {
        if let original {
            op = original
            amountText = String(format: "%.2f", abs(original.amount)).replacingOccurrences(of: ".", with: ",")
            splits = doc.subs(of: original.id)
            splitEnabled = !splits.isEmpty
        } else {
            reset()
        }
    }

    private func reset() {
        let keepDate = op.date
        op = Operation()
        op.date = createdInSession.isEmpty ? Calendar.current.startOfDay(for: Date()) : keepDate
        amountText = ""
        splits = []
        splitEnabled = false
        labelFocused = true
    }

    private func rebalance() {
        splits = RBKLogic.rebalanceSplits(splits, total: op.kind.signed(amount), defaultPost: op.post)
    }

    private func applyPredefined(_ p: PredefinedOperation) {
        if RBKLogic.needsAnswer(p.label) {
            answer = ""
            pendingAnswer = p
        } else {
            fill(from: p, answer: "")
        }
    }

    private func fill(from p: PredefinedOperation, answer: String) {
        op.label = RBKLogic.expand(p.label, date: op.date, answer: answer)
        if !p.post.isEmpty { op.post = p.post }
        if !p.mode.isEmpty { op.mode = p.mode }
        op.kind = p.kind
        op.status = p.status
        if p.amount != 0 {
            amountText = String(format: "%.2f", abs(p.amount)).replacingOccurrences(of: ".", with: ",")
        }
    }

    private func createPost() {
        let name = newPostName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if doc.post(named: name) == nil {
            doc.savePosts(doc.posts + [Post(name: name)])
        }
        op.post = name
        newPostName = ""
    }

    private func chooseTransferTarget() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choisir un fichier compte…")
        panel.message = String(localized: "Choisissez le compte destinataire du virement…")
        panel.allowedContentTypes = [.realBankAccount]
        panel.directoryURL = doc.url.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if url.standardizedFileURL == doc.url.standardizedFileURL {
            warning = String(localized: "Le compte destinataire doit être différent du compte courant.")
            return
        }
        transferTarget = url
        if op.post.isEmpty, doc.post(named: "Epargne") != nil { op.post = "Epargne" }
    }

    private func chooseAttachment() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Pièce jointe")
        if panel.runModal() == .OK, let url = panel.url {
            op.linkFile = RBKPath.hfs(from: url)
        }
    }

    private func validate(andContinue: Bool) {
        var final = op
        final.label = final.label.trimmingCharacters(in: .whitespaces)
        final.amount = final.kind.signed(amount)
        let finalSplits = splitEnabled
            ? RBKLogic.rebalanceSplits(splits, total: final.amount, defaultPost: final.post).filter { $0.amount != 0 || $0.label != SubOperation.defaultLabel }
            : []
        if isNew {
            let result = doc.add(final, splits: finalSplits, transferTo: final.mode == "Virement" ? transferTarget : nil)
            if let id = result.id {
                createdInSession.append(id)
                controller.selection = [id]
            }
            if let w = result.warning { warning = w }
        } else {
            doc.update(final, splits: splitEnabled ? finalSplits : (original?.hasSplits == true ? [] : nil))
        }
        controller.report()
        if andContinue && doc.lastError == nil {
            reset()
        } else if doc.lastError == nil && warning == nil {
            dismiss()
        }
    }

    /// "Tout annuler": removes every operation entered since the form opened.
    private func cancelAll() {
        if !createdInSession.isEmpty { doc.delete(Set(createdInSession)) }
        controller.selection = []
        controller.report()
        dismiss()
    }
}

/// Equal-width buttons stacked on the left of the form, like RealBank.
struct EditorButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            configuration.label.frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}
