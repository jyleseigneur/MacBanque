import SwiftUI

/// Common frame for the small utility dialogs.
struct DialogFrame<Content: View>: View {
    let title: LocalizedStringKey
    var width: CGFloat = 460
    var validate: LocalizedStringKey = "Valider"
    var canValidate = true
    let onValidate: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            content()
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(validate) { onValidate(); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canValidate)
            }
        }
        .padding()
        .frame(width: width)
    }
}

// MARK: - Changement groupé

struct GroupChangeView: View {
    @ObservedObject var controller: AccountController
    @State private var label = ""
    @State private var partial = false
    @State private var replaced = ""
    @State private var changeDate = false
    @State private var date = Date()
    @State private var post = ""
    @State private var mode = ""
    @State private var status: OperationStatus?
    @State private var changeReference = false
    @State private var reference = ""
    @State private var changeNote = false
    @State private var note = ""

    var body: some View {
        DialogFrame(title: "Changement groupé (\(controller.selectedOperationIDs.count) opérations)", width: 520, onValidate: apply) {
            Form {
                TextField("Libellé :", text: $label)
                Toggle("Remplacer seulement :", isOn: $partial).disabled(label.isEmpty)
                if partial { TextField("Chaîne remplacée :", text: $replaced) }
                Toggle("Modifier la date", isOn: $changeDate)
                if changeDate { DatePicker("Date :", selection: $date, displayedComponents: .date) }
                Picker("Poste :", selection: $post) {
                    Text("Inchangé").tag("")
                    ForEach(controller.doc.posts) { Text($0.name).tag($0.name) }
                }
                Picker("Mode :", selection: $mode) {
                    Text("Inchangé").tag("")
                    ForEach(controller.doc.modes) { Text($0.name).tag($0.name) }
                }
                Picker("Statut :", selection: $status) {
                    Text("Inchangé").tag(OperationStatus?.none)
                    ForEach(OperationStatus.allCases) { Text($0.label).tag(OperationStatus?.some($0)) }
                }
                Toggle("Modifier la référence", isOn: $changeReference)
                if changeReference { TextField("Référence :", text: $reference) }
                Toggle("Modifier la note", isOn: $changeNote)
                if changeNote { TextField("Note :", text: $note) }
            }
            Text("Les opérations liées à un autre compte ne sont pas modifiées.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func apply() {
        var c = AccountDocument.GroupChange()
        if !label.isEmpty { c.label = label; c.replaceIn = partial ? replaced : nil }
        if partial && label.isEmpty { c.label = ""; c.replaceIn = replaced }
        if changeDate { c.date = Calendar.current.startOfDay(for: date) }
        if !post.isEmpty { c.post = post }
        if !mode.isEmpty { c.mode = mode }
        c.status = status
        if changeReference { c.reference = reference }
        if changeNote { c.note = note }
        controller.doc.groupChange(controller.selectedOperationIDs, c)
        controller.report()
    }
}

// MARK: - Supprimer les doublons

struct DuplicatesView: View {
    @ObservedObject var controller: AccountController
    @State private var marked: Set<Int64> = []
    private var candidates: [Operation] {
        let ids = Set(RBKLogic.duplicates(controller.doc.operations))
        return controller.doc.operations.filter { ids.contains($0.id) }
    }

    var body: some View {
        DialogFrame(title: "Supprimer les doublons", width: 560, validate: "Effacer", canValidate: !marked.isEmpty, onValidate: {
            controller.doc.delete(marked)
            controller.report()
        }) {
            Text("Sont considérées comme doublons les opérations ayant la même date, le même libellé et le même montant qu'une opération précédente.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            if candidates.isEmpty {
                Text("Aucun doublon trouvé.").foregroundStyle(.secondary)
            } else {
                List(candidates) { op in
                    Toggle(isOn: Binding(get: { marked.contains(op.id) }, set: { on in
                        if on { marked.insert(op.id) } else { marked.remove(op.id) }
                    })) {
                        HStack { Text(Fmt.day(op.date)); Text(op.label); Spacer(); Text(Fmt.money(op.amount)).monospacedDigit() }
                    }
                }
                .frame(height: 220)
                HStack {
                    Button("Tout") { marked = Set(candidates.map(\.id)) }
                    Button("Aucun") { marked = [] }
                }
                .controlSize(.small)
            }
        }
        .onAppear { marked = Set(candidates.map(\.id)) }
    }
}

// MARK: - Corrections

struct InitialBalancesView: View {
    @ObservedObject var controller: AccountController
    @State private var bank = 0.0
    @State private var engaged = 0.0
    @State private var planned = 0.0

    var body: some View {
        DialogFrame(title: "Correction des soldes initiaux", onValidate: {
            controller.doc.setInitialBalances(Balances(bank: bank, engaged: engaged, planned: planned))
            controller.report()
        }) {
            Form {
                TextField("Banque :", value: $bank, format: .number.precision(.fractionLength(2)))
                TextField("Engagé :", value: $engaged, format: .number.precision(.fractionLength(2)))
                TextField("Prévu :", value: $planned, format: .number.precision(.fractionLength(2)))
            }
            Text("Comme dans RealBank, seul le solde Banque est pris en compte : les soldes Banque, Engagé, Prévu et la colonne Solde Prog. en partent.").font(.caption).foregroundStyle(.secondary)
        }
        .onAppear {
            let b = controller.doc.initialBalances
            bank = b.bank
            engaged = b.engaged
            planned = b.planned
        }
    }
}

struct BankCorrectionView: View {
    @ObservedObject var controller: AccountController
    @State private var target = 0.0

    var body: some View {
        DialogFrame(title: "Correction du solde pointé en cours", onValidate: {
            controller.doc.correctBankBalance(to: target)
            controller.report()
        }) {
            LabeledContent("Solde pointé actuel :") { Text(Fmt.money(controller.doc.balances.bank)) }
            TextField("Solde de votre relevé :", value: $target, format: .number.precision(.fractionLength(2)))
            Text("Une opération fictive, pointée, compensera la différence (\(Fmt.money(target - controller.doc.balances.bank))). Vous pourrez l'effacer quand vous aurez retrouvé l'erreur.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { target = controller.doc.balances.bank }
    }
}

// MARK: - Prévisions

struct ForecastView: View {
    @ObservedObject var controller: AccountController
    @State private var includeNextMonth = true
    @Environment(\.dismiss) private var dismiss

    private var upcoming: [(Date, ScheduledOperation)] {
        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: Date())
        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: today))!
        let limit = cal.date(byAdding: .month, value: includeNextMonth ? 2 : 1, to: monthStart)!
        var result: [(Date, ScheduledOperation)] = []
        for s in controller.doc.scheduled where s.isActive {
            var next = s.nextDate
            while let d = next, d < limit {
                if !s.unlimited && d > s.endDate { break }
                if d >= today { result.append((d, s)) }
                next = RBKLogic.advance(d, every: s.every, unit: s.unit)
            }
        }
        return result.sorted { $0.0 < $1.0 }
    }

    var body: some View {
        let items = upcoming
        let total = items.reduce(0) { $0 + $1.1.kind.signed($1.1.amount) }
        VStack(alignment: .leading, spacing: 12) {
            Text("Prévisions").font(.headline)
            Toggle("Inclure le mois suivant", isOn: $includeNextMonth)
            Table(items.map { ForecastItem(date: $0.0, schedule: $0.1) }) {
                TableColumn("Date") { Text(Fmt.day($0.date)) }.width(80)
                TableColumn("Libellé") { Text(RBKLogic.expand($0.schedule.label, date: $0.date)) }
                TableColumn("Montant") { Text(Fmt.money($0.schedule.kind.signed($0.schedule.amount))).monospacedDigit() }.width(100)
            }
            .frame(height: 220)
            LabeledContent("Total :") { Text(Fmt.money(total)).monospacedDigit() }
            LabeledContent("Solde prévu :") {
                Text(Fmt.money(controller.doc.balances.planned + total)).monospacedDigit().foregroundStyle(Palette.planned)
            }
            HStack { Spacer(); Button("Fermer") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding()
        .frame(width: 520)
    }

    struct ForecastItem: Identifiable {
        let id = UUID()
        let date: Date
        let schedule: ScheduledOperation
    }
}

// MARK: - Vérification des cartes

struct CardCheckView: View {
    @ObservedObject var controller: AccountController
    @State private var cardIndex = 0
    @State private var previous = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Vérification des cartes").font(.headline)
            if controller.doc.cards.isEmpty {
                Text("Aucune carte n'est configurée pour ce compte.").foregroundStyle(.secondary)
            } else {
                Picker("Carte :", selection: $cardIndex) {
                    ForEach(Array(controller.doc.cards.enumerated()), id: \.offset) { i, c in Text(c.name).tag(i) }
                }
                Picker("", selection: $previous) {
                    Text("Période en cours").tag(false)
                    Text("Période précédente").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                let card = controller.doc.cards[min(cardIndex, controller.doc.cards.count - 1)]
                let period = self.period(card)
                let modes = Set(controller.doc.modes.filter { $0.type == .card && $0.toolIndex == cardIndex }.map(\.name))
                let ops = controller.doc.operations.filter { modes.contains($0.mode) && $0.date >= period.start && $0.date <= period.end }
                let spent = ops.reduce(0) { $0 + $1.amount }
                Text("Du \(Fmt.day(period.start)) au \(Fmt.day(period.end))").font(.callout)
                Table(ops) {
                    TableColumn("Date") { Text(Fmt.day($0.date)) }.width(80)
                    TableColumn("Libellé", value: \.label)
                    TableColumn("Montant") { Text(Fmt.money($0.amount)).monospacedDigit() }.width(90)
                }
                .frame(height: 180)
                LabeledContent("Dépenses de la période :") { Text(Fmt.money(spent)).monospacedDigit() }
                if card.monthlyLimit > 0 {
                    let rest = card.monthlyLimit + spent
                    LabeledContent("Reste sur le plafond :") {
                        Text(Fmt.money(rest)).monospacedDigit().foregroundStyle(rest < 0 ? Palette.planned : Palette.engaged)
                    }
                }
            }
            HStack { Spacer(); Button("Fermer") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding()
        .frame(width: 520)
    }

    private func period(_ card: Card) -> (start: Date, end: Date) {
        let current = RBKLogic.cardPeriod(dueDay: card.dueDay)
        guard previous else { return current }
        let cal = Calendar(identifier: .gregorian)
        return (cal.date(byAdding: .month, value: -1, to: current.start)!, cal.date(byAdding: .month, value: -1, to: current.end)!)
    }
}

// MARK: - Purge

struct PurgeView: View {
    @ObservedObject var controller: AccountController
    @State private var date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @State private var makeArchive = true

    private var count: Int { controller.doc.operations.filter { $0.status == .pointed && $0.date <= date }.count }

    var body: some View {
        DialogFrame(title: "Purge des écritures", validate: "Purger", canValidate: count > 0, onValidate: purge) {
            DatePicker("Date butoir :", selection: $date, displayedComponents: .date)
            Text("\(count) opération(s) pointée(s) seront supprimées ; leur total est reporté dans les soldes initiaux. Les opérations engagées ou prévues sont conservées.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Toggle("Enregistrer d'abord une copie de sécurité", isOn: $makeArchive)
        }
    }

    private func purge() {
        if makeArchive {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = controller.doc.backupName
            panel.allowedContentTypes = [.realBankAccount]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do { try controller.doc.saveCopy(to: url) } catch { controller.message = "\(error)"; return }
        }
        let n = controller.doc.purge(upTo: date)
        controller.message = String(localized: "\(n) opération(s) purgée(s).")
        controller.report()
    }
}

// MARK: - Renommer dynamiquement

struct RenameView: View {
    enum Kind { case post, mode }
    @ObservedObject var controller: AccountController
    let kind: Kind
    @State private var old = ""
    @State private var new = ""

    private var names: [String] {
        switch kind {
        case .post: return controller.doc.posts.map(\.name)
        case .mode: return controller.doc.modes.filter { !$0.isReserved }.map(\.name)
        }
    }

    var body: some View {
        DialogFrame(title: kind == .post ? LocalizedStringKey("Renommer dynamiquement un poste") : LocalizedStringKey("Renommer dynamiquement un mode de paiement"),
                    canValidate: !old.isEmpty && !new.trimmingCharacters(in: .whitespaces).isEmpty && !names.contains(new),
                    onValidate: {
            let n = new.trimmingCharacters(in: .whitespaces)
            if kind == .post { controller.doc.renamePost(old, to: n) } else { controller.doc.renameMode(old, to: n) }
            controller.report()
        }) {
            HStack {
                Picker("", selection: $old) { ForEach(names, id: \.self) { Text($0).tag($0) } }.labelsHidden()
                Image(systemName: "arrow.right")
                TextField("Nouveau nom", text: $new)
            }
            Text("Le nom est changé dans la liste et dans toutes les écritures du compte. Les opérations liées à un compte externe ne sont pas modifiées.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { old = names.first ?? "" }
    }
}

// MARK: - Paramètres du compte (titulaire, banque, RIB, IBAN)

struct AccountSettingsView: View {
    @ObservedObject var controller: AccountController
    @State private var owner = Owner()
    @State private var bank = BankInfo()

    var body: some View {
        DialogFrame(title: "Paramètres du compte", width: 640, onValidate: {
            controller.doc.saveOwner(uppercased(owner))
            controller.doc.saveBank(uppercased(bank))
            controller.report()
        }) {
            TabView {
                Form {
                    Section("Titulaire du compte") {
                        TextField("Civilité :", text: $owner.title)
                        TextField("Nom :", text: $owner.name)
                        TextField("Prénom :", text: $owner.firstName)
                        TextField("Adresse :", text: $owner.address)
                        TextField("Code postal :", text: $owner.zipCode)
                        TextField("Ville :", text: $owner.city)
                        TextField("Rubrique perso 1 :", text: $owner.personal1)
                        TextField("Rubrique perso 2 :", text: $owner.personal2)
                    }
                }
                .tabItem { Text("Titulaire") }
                Form {
                    Section("Coordonnées de la banque") {
                        TextField("Banque :", text: $bank.name)
                        TextField("Contact :", text: $bank.contact)
                        TextField("Téléphone :", text: $bank.phone)
                        TextField("Adresse :", text: $bank.address1)
                        TextField("Complément :", text: $bank.address2)
                        TextField("Code postal :", text: $bank.zipCode)
                        TextField("Ville :", text: $bank.city)
                        TextField("Adresse Web :", text: $bank.webAddress)
                    }
                }
                .tabItem { Text("Banque") }
                Form {
                    Section("RIB") {
                        TextField("Code banque :", text: $bank.bankCode)
                        TextField("Code guichet :", text: $bank.tellerCode)
                        TextField("N° de compte :", text: $bank.accountNumber)
                        TextField("Clé RIB :", text: $bank.ribKey)
                        TextField("Domiciliation :", text: $bank.domiciliation)
                    }
                    Section("IBAN / BIC") {
                        TextField("IBAN (pays + clé) :", text: $bank.iban1)
                        TextField("IBAN (suite) :", text: $bank.iban2)
                        TextField("BIC :", text: $bank.bic)
                        Button("Compléter l'IBAN d'après le RIB") { fillIBAN() }
                    }
                }
                .tabItem { Text("RIB / IBAN") }
            }
            .frame(height: 360)
            HStack {
                Button("Se connecter à ma banque") {
                    var s = bank.webAddress
                    if !s.isEmpty && !s.contains("://") { s = "https://" + s }
                    if let u = URL(string: s) { NSWorkspace.shared.open(u) }
                }
                .disabled(bank.webAddress.isEmpty)
                Button("Imprimer un RIB") { PrintService.printRIB(owner: owner, bank: bank) }
            }
            .controlSize(.small)
        }
        .onAppear {
            owner = controller.doc.owner
            bank = controller.doc.bank
        }
    }

    /// Bank documents are written in capitals (the manual's convention).
    private func uppercased(_ o: Owner) -> Owner {
        var o = o
        o.name = o.name.uppercased(); o.firstName = o.firstName.uppercased()
        o.address = o.address.uppercased(); o.city = o.city.uppercased()
        return o
    }

    private func uppercased(_ b: BankInfo) -> BankInfo {
        var b = b
        b.name = b.name.uppercased(); b.address1 = b.address1.uppercased(); b.address2 = b.address2.uppercased()
        b.city = b.city.uppercased(); b.domiciliation = b.domiciliation.uppercased()
        b.iban1 = b.iban1.uppercased(); b.iban2 = b.iban2.uppercased(); b.bic = b.bic.uppercased()
        return b
    }

    /// French IBAN from the RIB: FR + check digits + bank + teller + account + key.
    private func fillIBAN() {
        let bban = bank.bankCode + bank.tellerCode + bank.accountNumber + bank.ribKey
        guard bban.count == 23 else { return }
        let digits = (bban + "FR00").uppercased().map { c -> String in
            if let d = c.wholeNumberValue { return String(d) }
            return String(Int(c.asciiValue ?? 65) - 55)
        }.joined()
        var remainder = 0
        for ch in digits { remainder = (remainder * 10 + Int(String(ch))!) % 97 }
        bank.iban1 = String(format: "FR%02d", 98 - remainder)
        bank.iban2 = bban
    }
}

// MARK: - Remise de chèques

struct ChequeDepositView: View {
    @ObservedObject var controller: AccountController
    struct Cheque: Identifiable { var id = UUID(); var drawer = ""; var bank = ""; var post = ""; var amount = 0.0 }
    @State private var reference = ""
    @State private var label = "Remise de chèques"
    @State private var post = ""
    @State private var status = OperationStatus.engaged
    @State private var date = Date()
    @State private var cheques: [Cheque] = [Cheque()]
    @State private var selected: Cheque.ID?

    private var total: Double { cheques.reduce(0) { $0 + $1.amount } }

    var body: some View {
        DialogFrame(title: "Remise de chèques", width: 640, validate: "Créer l'opération", canValidate: total > 0, onValidate: create) {
            Form {
                DatePicker("Date :", selection: $date, displayedComponents: .date)
                TextField("Référence (bordereau) :", text: $reference)
                TextField("Libellé :", text: $label)
                Picker("Poste :", selection: $post) {
                    Text("").tag("")
                    ForEach(controller.doc.posts) { Text($0.name).tag($0.name) }
                }
                Picker("Statut :", selection: $status) { ForEach(OperationStatus.allCases) { Text($0.label).tag($0) } }
            }
            Table($cheques, selection: $selected) {
                TableColumn("Tireur") { $c in TextField("", text: $c.drawer) }
                TableColumn("Banque") { $c in TextField("", text: $c.bank) }
                TableColumn("Poste") { $c in
                    Picker("", selection: $c.post) {
                        Text("Par défaut").tag("")
                        ForEach(controller.doc.posts) { Text($0.name).tag($0.name) }
                    }
                    .labelsHidden()
                }
                TableColumn("Montant") { $c in TextField("", value: $c.amount, format: .number.precision(.fractionLength(2))) }.width(90)
            }
            .frame(height: 180)
            HStack {
                Button("Ajouter") { cheques.append(Cheque()) }
                Button("Supprimer") { cheques.removeAll { $0.id == selected } }.disabled(selected == nil)
                Spacer()
                Text("Total : \(Fmt.money(total))").bold()
            }
            .controlSize(.small)
        }
    }

    private func create() {
        var op = Operation()
        op.date = Calendar.current.startOfDay(for: date)
        op.label = label
        op.post = post
        op.mode = "Remise"
        op.reference = reference
        op.kind = .credit
        op.amount = total
        op.status = status
        if controller.doc.mode(named: "Remise") == nil {
            controller.doc.saveModes(controller.doc.modes + [PaymentMode(name: "Remise", type: .other, toolIndex: -1)])
        }
        let splits = cheques.filter { $0.amount > 0 }.map {
            SubOperation(label: $0.drawer.isEmpty ? "Chèque" : $0.drawer + ($0.bank.isEmpty ? "" : " (\($0.bank))"),
                         post: $0.post.isEmpty ? post : $0.post, amount: $0.amount)
        }
        controller.doc.add(op, splits: splits)
        controller.report()
    }
}
