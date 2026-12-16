import SwiftUI

/// Account configuration ("Configurer"): posts, groups, payment modes, checkbooks, cards,
/// predefined and scheduled operations. Changes are written when the dialog is validated.
struct ConfigureView: View {
    @ObservedObject var controller: AccountController
    @State var tab: AccountController.ConfigureTab
    @Environment(\.dismiss) private var dismiss

    @State private var posts: [Post] = []
    @State private var groups: [PostGroup] = []
    @State private var modes: [PaymentMode] = []
    @State private var checkbooks: [Checkbook] = []
    @State private var cards: [Card] = []
    @State private var predefined: [PredefinedOperation] = []
    @State private var scheduled: [ScheduledOperation] = []
    @State private var problem: String?

    private var doc: AccountDocument { controller.doc }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $tab) {
                PostsTab(posts: $posts).tabItem { Text("Postes") }.tag(AccountController.ConfigureTab.posts)
                GroupsTab(groups: $groups, posts: posts).tabItem { Text("Groupes") }.tag(AccountController.ConfigureTab.groups)
                ModesTab(modes: $modes, checkbooks: checkbooks, cards: cards).tabItem { Text("Modes") }.tag(AccountController.ConfigureTab.modes)
                CheckbooksTab(items: $checkbooks).tabItem { Text("Chéquiers") }.tag(AccountController.ConfigureTab.checkbooks)
                CardsTab(items: $cards).tabItem { Text("Cartes") }.tag(AccountController.ConfigureTab.cards)
                PredefinedTab(items: $predefined, posts: posts, modes: modes).tabItem { Text("Prédéfinies") }.tag(AccountController.ConfigureTab.predefined)
                ScheduledTab(items: $scheduled, posts: posts, modes: modes).tabItem { Text("Programmées") }.tag(AccountController.ConfigureTab.scheduled)
            }
            .padding()
            HStack {
                if let problem { Text(problem).foregroundStyle(.red).font(.callout) }
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Valider") { save() }.keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom])
        }
        .frame(width: 820, height: 560)
        .onAppear {
            posts = doc.posts
            groups = doc.groups
            modes = doc.modes
            checkbooks = doc.checkbooks
            cards = doc.cards
            predefined = doc.predefined
            scheduled = doc.scheduled
        }
    }

    private func save() {
        // Consistency checks from the manual: a group can't share a post's name, a post belongs to one group.
        let postNames = Set(posts.map(\.name))
        if let clash = groups.first(where: { postNames.contains($0.name) }) {
            problem = String(localized: "Le groupe « \(clash.name) » porte le même nom qu'un poste.")
            return
        }
        var owner: [String: String] = [:]
        for g in groups {
            for p in g.posts {
                if let other = owner[p], other != g.name {
                    problem = String(localized: "Le poste « \(p) » est affecté aux groupes « \(other) » et « \(g.name) ».")
                    return
                }
                owner[p] = g.name
            }
        }
        var fixedGroups = groups
        for i in fixedGroups.indices {
            fixedGroups[i].posts = fixedGroups[i].posts.filter(postNames.contains)
            fixedGroups[i].budget = posts.filter { fixedGroups[i].posts.contains($0.name) }.reduce(0) { $0 + $1.budget }
        }
        if posts != doc.posts { doc.savePosts(posts) }
        if fixedGroups != doc.groups { doc.saveGroups(fixedGroups) }
        if modes != doc.modes { doc.saveModes(modes) }
        if checkbooks != doc.checkbooks { doc.saveCheckbooks(checkbooks) }
        if cards != doc.cards { doc.saveCards(cards) }
        if predefined != doc.predefined { doc.savePredefined(predefined) }
        if scheduled != doc.scheduled {
            doc.saveScheduled(scheduled)
            controller.checkScheduled()
        }
        controller.report()
        dismiss()
    }
}

// MARK: - Shared list editor (Ajouter / Effacer / Trier, like every RealBank configuration dialog)

struct ListEditor<Item: Identifiable & Hashable & IDAssignable, Detail: View>: View where Item.ID == Int64 {
    @Binding var items: [Item]
    let title: (Item) -> String
    let make: () -> Item
    var canDelete: (Item) -> Bool = { _ in true }
    var sort: (([Item]) -> [Item])? = nil
    @ViewBuilder let detail: (Binding<Item>) -> Detail
    @State private var selected: Int64?
    @State private var nextID: Int64 = -1

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 6) {
                List(selection: $selected) {
                    ForEach(items) { item in
                        Text(title(item)).tag(item.id)
                    }
                    .onMove { items.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                HStack {
                    Button("Ajouter") {
                        var item = make()
                        setID(&item)
                        items.append(item)
                        selected = item.id
                    }
                    Button("Effacer") {
                        items.removeAll { $0.id == selected && canDelete($0) }
                        selected = nil
                    }
                    .disabled(selectedItem.map(canDelete) != true)
                    if let sort {
                        Button("Trier") { items = sort(items) }
                    }
                }
                .controlSize(.small)
            }
            .frame(width: 230)
            if let index = items.firstIndex(where: { $0.id == selected }) {
                detail($items[index])
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            } else {
                Text("Sélectionnez un élément de la liste.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var selectedItem: Item? { items.first { $0.id == selected } }

    /// New items get unique negative ids until they are written (then SQLite assigns rowids).
    private func setID(_ item: inout Item) {
        let used = Set(items.map(\.id))
        while used.contains(nextID) { nextID -= 1 }
        item.assignID(nextID)
        nextID -= 1
    }
}

protocol IDAssignable {
    mutating func assignID(_ id: Int64)
}

extension Post: IDAssignable { mutating func assignID(_ id: Int64) { self.id = id } }
extension PostGroup: IDAssignable { mutating func assignID(_ id: Int64) { self.id = id } }
extension PaymentMode: IDAssignable { mutating func assignID(_ id: Int64) { self.id = id } }
extension Checkbook: IDAssignable { mutating func assignID(_ id: Int64) { self.id = id } }
extension Card: IDAssignable { mutating func assignID(_ id: Int64) { self.id = id } }
extension PredefinedOperation: IDAssignable { mutating func assignID(_ id: Int64) { self.id = id } }
extension ScheduledOperation: IDAssignable { mutating func assignID(_ id: Int64) { self.id = id } }

// MARK: - Tabs

struct PostsTab: View {
    @Binding var posts: [Post]

    var body: some View {
        VStack(alignment: .leading) {
            ListEditor(items: $posts, title: \.name, make: { Post() },
                       sort: { $0.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }) { $post in
                Form {
                    TextField("Nom :", text: $post.name)
                    Picker("Type :", selection: $post.type) {
                        Text("Dépenses").tag(0)
                        Text("Recettes").tag(1)
                    }
                    TextField("Budget mensuel :", value: Binding(get: { abs(post.budget) }, set: {
                        post.budget = post.type == 1 ? abs($0) : -abs($0)
                    }), format: .number.precision(.fractionLength(2)))
                    ColorPicker("Couleur :", selection: Binding(get: { post.color.color }, set: { post.color = RGB($0) }), supportsOpacity: false)
                }
            }
            Menu("Couleurs automatiques") {
                Button("Dégradé") { gradient() }
                Button("Aléatoires") { randomColors() }
            }
            .fixedSize()
        }
    }

    private func gradient() {
        for i in posts.indices {
            let hue = Double(i) / Double(max(posts.count, 1))
            posts[i].color = RGB(Color(hue: hue, saturation: 0.65, brightness: 0.9))
        }
    }

    private func randomColors() {
        for i in posts.indices {
            posts[i].color = RGB(red: .random(in: 30...240), green: .random(in: 30...240), blue: .random(in: 30...240))
        }
    }
}

struct GroupsTab: View {
    @Binding var groups: [PostGroup]
    let posts: [Post]

    var body: some View {
        ListEditor(items: $groups, title: \.name, make: { PostGroup() },
                   sort: { $0.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }) { $group in
            VStack(alignment: .leading) {
                Form {
                    TextField("Nom :", text: $group.name)
                    Picker("Type :", selection: $group.type) {
                        Text("Dépenses").tag(0)
                        Text("Recettes").tag(1)
                    }
                    LabeledContent("Budget mensuel :") {
                        Text(Fmt.money(posts.filter { group.posts.contains($0.name) }.reduce(0) { $0 + $1.budget }))
                    }
                    ColorPicker("Couleur :", selection: Binding(get: { group.color.color }, set: { group.color = RGB($0) }), supportsOpacity: false)
                }
                Text("Postes du groupe :").font(.callout)
                List(posts) { p in
                    Toggle(p.name, isOn: Binding(get: { group.posts.contains(p.name) }, set: { on in
                        if on { group.posts.append(p.name) } else { group.posts.removeAll { $0 == p.name } }
                    }))
                }
                .listStyle(.bordered)
            }
        }
    }
}

struct ModesTab: View {
    @Binding var modes: [PaymentMode]
    let checkbooks: [Checkbook]
    let cards: [Card]

    var body: some View {
        ListEditor(items: $modes, title: \.name, make: { PaymentMode() }, canDelete: { !$0.isReserved }) { $mode in
            Form {
                TextField("Nom :", text: $mode.name)
                    .disabled(mode.isReserved)
                Picker("Type de paiement :", selection: $mode.type) {
                    ForEach(PaymentToolType.allCases) { Text($0.label).tag($0) }
                }
                .onChange(of: mode.type) { _, t in mode.toolIndex = t == .other ? -1 : max(mode.toolIndex, 0) }
                if mode.type == .checkbook {
                    Picker("Chéquier :", selection: $mode.toolIndex) {
                        ForEach(Array(checkbooks.enumerated()), id: \.offset) { i, c in Text(c.name).tag(i) }
                    }
                } else if mode.type == .card {
                    Picker("Carte :", selection: $mode.toolIndex) {
                        ForEach(Array(cards.enumerated()), id: \.offset) { i, c in Text(c.name).tag(i) }
                    }
                }
                if mode.isReserved {
                    Text("Ce mode est utilisé par MacBanque et RealBank : il ne peut être ni supprimé ni renommé.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct CheckbooksTab: View {
    @Binding var items: [Checkbook]

    var body: some View {
        ListEditor(items: $items, title: \.name, make: { Checkbook() }) { $c in
            Form {
                TextField("Nom :", text: $c.name)
                TextField("N° du premier chèque :", value: $c.startSerial, format: .number.grouping(.never))
                TextField("Nombre de chèques :", value: $c.count, format: .number)
                TextField("N° du prochain chèque :", value: $c.nextSerial, format: .number.grouping(.never))
                Text("Pour un nouveau chéquier, inscrivez à nouveau le numéro du premier chèque comme prochain chèque.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct CardsTab: View {
    @Binding var items: [Card]

    var body: some View {
        ListEditor(items: $items, title: \.name, make: { Card() }) { $c in
            Form {
                TextField("Nom :", text: $c.name)
                TextField("Numéro :", text: $c.serial)
                DatePicker("Date d'expiration :", selection: Binding(get: { c.expiry ?? Date() }, set: { c.expiry = $0 }), displayedComponents: .date)
                Stepper("Jour d'échéance : \(c.dueDay)", value: $c.dueDay, in: 0...28)
                TextField("Plafond mensuel :", value: $c.monthlyLimit, format: .number.precision(.fractionLength(2)))
            }
        }
    }
}

/// Tags reminder shared by predefined and scheduled operations.
private let tagsHelp = String(localized: "Balises : <M> mois, <m> n° du mois, <A> année, <a> année sur 2 chiffres, <T>/<t> trimestre, <s> semaine, <j> jour, <?> complément saisi (prédéfinies uniquement). Décalages possibles : <M-1>, <a+1>…")

struct PredefinedTab: View {
    @Binding var items: [PredefinedOperation]
    let posts: [Post]
    let modes: [PaymentMode]

    var body: some View {
        ListEditor(items: $items, title: \.name, make: { PredefinedOperation() },
                   sort: { $0.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }) { $p in
            Form {
                TextField("Nom :", text: $p.name)
                TextField("Libellé :", text: $p.label)
                Text(tagsHelp).font(.caption).foregroundStyle(.secondary)
                Picker("Poste :", selection: $p.post) {
                    Text("Indéterminé").tag("")
                    ForEach(posts) { Text($0.name).tag($0.name) }
                }
                Picker("Mode :", selection: $p.mode) {
                    Text("Indéterminé").tag("")
                    ForEach(modes) { Text($0.name).tag($0.name) }
                }
                Picker("Opération :", selection: $p.kind) {
                    ForEach(OperationKind.allCases) { Text($0.label).tag($0) }
                }
                TextField("Montant :", value: Binding(get: { abs(p.amount) }, set: { p.amount = p.kind.signed($0) }),
                          format: .number.precision(.fractionLength(2)))
                Picker("Statut :", selection: $p.status) {
                    ForEach(OperationStatus.allCases) { Text($0.label).tag($0) }
                }
            }
        }
    }
}

struct ScheduledTab: View {
    @Binding var items: [ScheduledOperation]
    let posts: [Post]
    let modes: [PaymentMode]

    var body: some View {
        ListEditor(items: $items, title: \.name, make: { ScheduledOperation() }) { $s in
            ScrollView {
                Form {
                    TextField("Nom :", text: $s.name)
                    TextField("Libellé :", text: $s.label)
                    Text(tagsHelp).font(.caption).foregroundStyle(.secondary)
                    Picker("Poste :", selection: $s.post) {
                        Text("").tag("")
                        ForEach(posts) { Text($0.name).tag($0.name) }
                    }
                    Picker("Mode :", selection: $s.mode) {
                        Text("").tag("")
                        ForEach(modes) { Text($0.name).tag($0.name) }
                    }
                    Picker("Opération :", selection: $s.kind) {
                        ForEach(OperationKind.allCases) { Text($0.label).tag($0) }
                    }
                    TextField("Montant :", value: Binding(get: { abs(s.amount) }, set: { s.amount = s.kind.signed($0) }),
                              format: .number.precision(.fractionLength(2)))
                    Picker("Statut :", selection: $s.status) {
                        ForEach(OperationStatus.allCases) { Text($0.label).tag($0) }
                    }
                    Section("Programmation") {
                        DatePicker("Début :", selection: $s.startDate, displayedComponents: .date)
                        Toggle("Fin indéterminée", isOn: $s.unlimited)
                        if !s.unlimited {
                            DatePicker("Fin :", selection: $s.endDate, displayedComponents: .date)
                        }
                        HStack {
                            Stepper("Tous les \(s.every)", value: $s.every, in: 1...365)
                            Picker("", selection: $s.unit) {
                                ForEach(PeriodUnit.allCases) { Text($0.label).tag($0) }
                            }
                            .labelsHidden()
                            .frame(width: 130)
                        }
                        Toggle("Prochaine opération active", isOn: Binding(get: { s.isActive && s.nextDate != nil }, set: { on in
                            s.isActive = on
                            if on && s.nextDate == nil { s.nextDate = s.startDate }
                        }))
                        if s.isActive {
                            DatePicker("Prochaine opération :", selection: Binding(get: { s.nextDate ?? s.startDate }, set: { s.nextDate = $0 }), displayedComponents: .date)
                        }
                        Stepper("Afficher \(s.daysBefore) jour(s) avant l'échéance", value: $s.daysBefore, in: 0...60)
                        Button("Opération unique") {
                            s.endDate = s.nextDate ?? s.startDate
                            s.startDate = s.endDate
                            s.unlimited = false
                        }
                        Button("Aujourd'hui") {
                            s.startDate = Calendar.current.startOfDay(for: Date())
                            s.nextDate = s.startDate
                        }
                    }
                }
            }
        }
    }
}
