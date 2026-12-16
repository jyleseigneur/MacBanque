import SwiftUI

/// Window of one account: loads the file and hosts the account view.
struct AccountWindow: View {
    let url: URL
    @State private var controller: AccountController?
    @State private var error: String?
    @State private var askProtection = false

    var body: some View {
        Group {
            if let controller {
                AccountView(controller: controller)
            } else if let error {
                ContentUnavailableView("Ouverture impossible", systemImage: "exclamationmark.triangle", description: Text(error))
            } else {
                ProgressView()
            }
        }
        .frame(minWidth: 860, minHeight: 480)
        .task(id: url) {
            do {
                let doc = try AccountRegistry.shared.document(for: url)
                let c = AccountController(doc: doc)
                controller = c
                if doc.readOnly && AccountRegistry.shared.isPasswordProtected(url) {
                    askProtection = true
                } else {
                    c.checkScheduled()
                }
                DebugSnapshots.accountAppeared(c)
            } catch {
                self.error = "\(error)"
            }
        }
        .alert("Ce compte est protégé par un mot de passe RealBank", isPresented: $askProtection) {
            Button("Retirer la protection") { removeProtection() }
            Button("Lecture seule", role: .cancel) {}
        } message: {
            Text("MacBanque ne sait pas vérifier les mots de passe de RealBank (ils sont chiffrés avec une clé propre à RealBank). Vos opérations, elles, ne sont pas chiffrées.\n\nRetirer la protection permet de modifier le compte dans MacBanque ; RealBank ne demandera plus de mot de passe pour ce compte. Une copie de sécurité est faite d'abord, dans le dossier « Copies de sécurité » à côté du compte.")
        }
        .onDisappear { AccountRegistry.shared.close(url) }
        .navigationTitle(url.deletingPathExtension().lastPathComponent)
        .navigationSubtitle(controller?.doc.readOnly == true
                            ? String(localized: "\(url.lastPathComponent)  (lecture seule)")
                            : String(localized: "\(url.lastPathComponent)  (lecture et écriture)"))
    }

    private func removeProtection() {
        do {
            let doc = try AccountRegistry.shared.removeProtection(url)
            let c = AccountController(doc: doc)
            controller = c
            c.checkScheduled()
        } catch {
            controller?.message = String(localized: "Impossible de retirer la protection : \(String(describing: error))")
        }
    }
}

struct AccountView: View {
    @ObservedObject var controller: AccountController
    @ObservedObject private var settings = AppSettings.shared
    private var doc: AccountDocument { controller.doc }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                BalanceBox(title: "Soldes", balances: doc.balances)
                BalanceBox(title: "Cumuls de la sélection…", balances: selectionTotals, empty: controller.selectedOperationIDs.isEmpty)
            }
            .padding(.horizontal)
            OperationTable(controller: controller)
            bottomBar
                .padding(.horizontal)
                .padding(.bottom, 8)
        }
        .padding(.top, 10)
        .toolbar { toolbar }
        .focusedSceneValue(\.account, controller)
        .sheet(item: $controller.sheet) { sheet in sheetView(sheet) }
        .confirmationDialog(deletePrompt, isPresented: $controller.confirmDelete) {
            Button("Effacer", role: .destructive) { controller.deleteSelected() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Cette opération est irréversible.")
        }
        .alert("MacBanque", isPresented: Binding(get: { controller.message != nil }, set: { if !$0 { controller.message = nil } })) {
            Button("OK") { controller.message = nil }
        } message: {
            Text(controller.message ?? "")
        }
        .sheet(item: $controller.noteToShow) { op in NoteReader(operation: op) }
        .sheet(isPresented: Binding(get: { !controller.pendingScheduled.isEmpty }, set: { if !$0 { controller.pendingScheduled = [] } })) {
            ScheduledConfirmation(controller: controller)
        }
    }

    private var deletePrompt: String {
        let n = controller.selectedOperationIDs.count
        return n == 1 ? String(localized: "Effacer l'opération sélectionnée ?") : String(localized: "Effacer les \(n) opérations sélectionnées ?")
    }

    private var selectionTotals: Balances {
        RBKLogic.selectionTotals(controller.selectedOperations)
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack {
            Button { controller.openAttachment() } label: { Label("Ouvrir", systemImage: "paperclip") }
                .disabled(controller.singleSelection?.hasAttachment != true)
                .help("Lire le fichier joint")
            Button { controller.showNote() } label: { Label("Ouvrir", systemImage: "note.text") }
                .disabled(controller.singleSelection?.hasNote != true)
                .help("Lire la note jointe")
            SearchesMenu(controller: controller)
            if let name = controller.filterName {
                Text("\(name) : \(controller.visibleOperations.count) opération(s)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("", selection: $settings.colorMode) {
                ForEach(ColorMode.allCases) { Text(verbatim: $0.rawValue).tag($0) }
            }
            .pickerStyle(.radioGroup)
            .horizontalRadioGroupLayout()
            .labelsHidden()
            .help("Couleurs des écritures : Banque-Engagé-Prévu ou Recettes-Dépenses")
        }
        .controlSize(.small)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { controller.newOperation() } label: { ToolbarLabel(title: "Ajouter", icon: "square.and.pencil") }
                .disabled(doc.readOnly)
                .help("Nouvelle opération (⌘N)")
            Button { controller.editSelected() } label: { ToolbarLabel(title: "Modifier", icon: "pencil") }
                .disabled(controller.singleSelection == nil || doc.readOnly)
                .help("Modifier l'opération sélectionnée (⇧⌘M)")
            Button { controller.requestDelete() } label: { ToolbarLabel(title: "Effacer", icon: "eraser") }
                .disabled(controller.selectedOperationIDs.isEmpty || doc.readOnly)
                .help("Effacer les opérations sélectionnées")
            Button { controller.attachFile() } label: { ToolbarLabel(title: "Joindre", icon: "paperclip") }
                .disabled(controller.singleSelection == nil || doc.readOnly)
                .help("Joindre un fichier à l'opération (⌘J)")
            Button { controller.sheet = .configure(.posts) } label: { ToolbarLabel(title: "Configurer", icon: "wrench.and.screwdriver") }
                .disabled(doc.readOnly)
                .help("Postes, modes de paiement, opérations prédéfinies et programmées")
            Button { controller.sheet = .search } label: { ToolbarLabel(title: "Chercher", icon: "magnifyingglass") }
                .help("Chercher des opérations (⌘F)")
            Button { PrintService.printAccount(controller) } label: { ToolbarLabel(title: "Imprimer", icon: "printer") }
                .help("Imprimer le compte (⌘P)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { controller.sheet = .pointing } label: { ToolbarLabel(title: "Pointage auto", icon: "checklist") }
                .disabled(doc.readOnly)
                .help("Pointage automatique avec un relevé OFX ou QIF")
            Button { controller.sheet = .balance } label: { ToolbarLabel(title: "Balance", icon: "chart.bar.xaxis") }
                .help("Balance des postes")
            Button { controller.sheet = .accountSettings } label: { ToolbarLabel(title: "Banque", icon: "building.columns") }
                .help("Paramètres du compte et RIB (⌘K)")
        }
    }

    // MARK: Sheets

    @ViewBuilder
    private func sheetView(_ sheet: AccountController.Sheet) -> some View {
        switch sheet {
        case .editor(let op): OperationEditor(controller: controller, original: op)
        case .configure(let tab): ConfigureView(controller: controller, tab: tab)
        case .search: SearchView(controller: controller)
        case .balance: PostBalanceView(controller: controller)
        case .groupChange: GroupChangeView(controller: controller)
        case .duplicates: DuplicatesView(controller: controller)
        case .initialBalances: InitialBalancesView(controller: controller)
        case .bankCorrection: BankCorrectionView(controller: controller)
        case .forecast: ForecastView(controller: controller)
        case .cardCheck: CardCheckView(controller: controller)
        case .purge: PurgeView(controller: controller)
        case .renamePost: RenameView(controller: controller, kind: .post)
        case .renameMode: RenameView(controller: controller, kind: .mode)
        case .accountSettings: AccountSettingsView(controller: controller)
        case .pointing: PointingView(controller: controller)
        case .importFile: ImportView(controller: controller)
        case .chequeDeposit: ChequeDepositView(controller: controller)
        }
    }
}

/// Icon above its title, like RealBank's toolbar.
struct ToolbarLabel: View {
    let title: LocalizedStringKey
    let icon: String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 17))
                .frame(height: 20)
            Text(title).font(.system(size: 10))
        }
        .frame(minWidth: 44)
        .opacity(isEnabled ? 1 : 0.4)
    }
}

/// The three coloured amounts: Banque (blue), Engagé (green), Prévu (red).
struct BalanceBox: View {
    let title: LocalizedStringKey
    let balances: Balances
    var empty = false

    var body: some View {
        GroupBox {
            HStack(spacing: 12) {
                field("Banque", balances.bank, Palette.bank)
                field("Engagé", balances.engaged, Palette.engaged)
                field("Prévu", balances.planned, Palette.planned)
            }
            .padding(6)
        } label: {
            Text(title).font(.callout.italic())
        }
    }

    private func field(_ label: LocalizedStringKey, _ value: Double, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Text(label).font(.caption)
            Text(empty ? " " : Fmt.money(value))
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(color)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.secondary.opacity(0.5)))
        }
    }
}

/// "Recherches" pop-up: show all, saved searches, cancel.
struct SearchesMenu: View {
    @ObservedObject var controller: AccountController
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Menu {
            Button("Tout afficher") { controller.showAll() }
            let saved = settings.savedSearches(for: controller.doc.url.lastPathComponent)
            if !saved.isEmpty {
                Divider()
                ForEach(saved) { s in
                    Button(s.name) { controller.applySearch(s.criteria, name: s.name) }
                }
            }
            Divider()
            Button("Nouvelle recherche…") { controller.sheet = .search }
        } label: {
            Label("Recherches", systemImage: "magnifyingglass")
        }
        .menuStyle(.borderedButton)
        .fixedSize()
    }
}

/// Read-only note ("Lire une note jointe"): editing goes through the operation editor, as in RealBank.
struct NoteReader: View {
    let operation: Operation
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(operation.label).font(.headline)
            ScrollView {
                Text(operation.note).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            .padding(10)
            .background(Color.yellow.opacity(0.35))
            HStack { Spacer(); Button("Fermer") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding()
        .frame(width: 360, height: 260)
    }
}

/// Confirms the scheduled operations created when the account opens.
struct ScheduledConfirmation: View {
    @ObservedObject var controller: AccountController
    @State private var accepted: Set<Int> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Opérations programmées").font(.headline)
            Text("Les opérations suivantes arrivent à échéance. Décochez celles qui ne doivent pas être créées (prélèvement suspendu, par exemple).")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            List(Array(controller.pendingScheduled.enumerated()), id: \.offset) { index, item in
                Toggle(isOn: Binding(get: { accepted.contains(index) }, set: { on in
                    if on { accepted.insert(index) } else { accepted.remove(index) }
                })) {
                    HStack {
                        Text(Fmt.day(item.operation.date)).monospacedDigit()
                        Text(item.operation.label)
                        Spacer()
                        Text(Fmt.money(item.operation.amount)).monospacedDigit()
                    }
                }
            }
            .frame(minHeight: 160)
            HStack {
                Button("Plus tard") { dismiss() }
                Spacer()
                Button("Créer les opérations") {
                    controller.doc.applyScheduled(accepting: { index, _ in accepted.contains(index) })
                    controller.pendingScheduled = []
                    controller.report()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 520, height: 380)
        .onAppear { accepted = Set(controller.pendingScheduled.indices) }
    }
}
