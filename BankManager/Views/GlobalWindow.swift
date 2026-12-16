import SwiftUI
import UniformTypeIdentifiers

/// "Mes comptes RealBank": the global window summing several accounts.
struct GlobalWindow: View {
    @ObservedObject private var registry = AccountRegistry.shared
    @Environment(\.openWindow) private var openWindow
    @State private var selection: URL?

    struct Line: Identifiable {
        var id: URL { url }
        let url: URL
        let balances: Balances?
        let isOpen: Bool
    }

    private var lines: [Line] {
        registry.globalAccounts.map { Line(url: $0, balances: registry.balances(of: $0), isOpen: registry.isOpen($0)) }
    }

    var body: some View {
        let lines = self.lines
        VStack(spacing: 0) {
            Table(lines, selection: $selection) {
                TableColumn("Nom") { l in
                    Text(l.url.deletingPathExtension().lastPathComponent)
                        .fontWeight(l.isOpen ? .bold : .regular)
                        .foregroundStyle(l.balances == nil ? .secondary : .primary)
                        .help(l.url.path)
                }
                TableColumn("Banque") { l in amount(l.balances?.bank, Palette.bank) }.width(95)
                TableColumn("Engagé") { l in amount(l.balances?.engaged, Palette.engaged) }.width(95)
                TableColumn("Prévu") { l in amount(l.balances?.planned, Palette.planned) }.width(95)
            }
            .contextMenu(forSelectionType: URL.self) { urls in
                Button("Ouvrir") { urls.forEach(registry.open) }
                Button("Retirer de la fenêtre") { urls.forEach(registry.removeFromGlobal) }
            } primaryAction: { urls in
                urls.forEach(registry.open)
            }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                for p in providers {
                    _ = p.loadObject(ofClass: URL.self) { url, _ in
                        if let url, url.pathExtension.lowercased() == "rbk" {
                            DispatchQueue.main.async { registry.addToGlobal(url) }
                        }
                    }
                }
                return true
            }
            HStack {
                Text("Totaux :").bold()
                Spacer()
                amount(lines.compactMap(\.balances).reduce(0) { $0 + $1.bank }, Palette.bank).frame(width: 95)
                amount(lines.compactMap(\.balances).reduce(0) { $0 + $1.engaged }, Palette.engaged).frame(width: 95)
                amount(lines.compactMap(\.balances).reduce(0) { $0 + $1.planned }, Palette.planned).frame(width: 95)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.secondary.opacity(0.08))
            HStack {
                Button { addAccounts() } label: { Image(systemName: "plus") }
                    .help("Ajouter un compte dans la fenêtre globale")
                Button { if let s = selection { registry.removeFromGlobal(s) } } label: { Image(systemName: "minus") }
                    .disabled(selection == nil)
                    .help("Retirer le compte de la fenêtre (le fichier n'est pas effacé)")
                Spacer()
                Menu {
                    Link("GitHub Sponsors", destination: ProjectLinks.githubSponsors)
                    Link("Buy Me a Coffee", destination: ProjectLinks.buyMeACoffee)
                } label: {
                    Label { Text("Soutenir") } icon: { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                        .labelStyle(.titleAndIcon)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Soutenir le développement : GitHub Sponsors ou Buy Me a Coffee (ouvre le navigateur)")
                Text(AppSettings.shared.currencySymbol)
                    .padding(.horizontal, 8)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.secondary.opacity(0.5)))
            }
            .padding(8)
            .controlSize(.small)
        }
        .frame(minWidth: 460, minHeight: 200)
        .onAppear { registry.openWindow = openWindow }
    }

    private func amount(_ value: Double?, _ color: Color) -> some View {
        Text(value.map { Fmt.money($0) } ?? "—")
            .monospacedDigit()
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func addAccounts() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.realBankAccount]
        panel.allowsMultipleSelection = true
        panel.directoryURL = AccountRegistry.accountsFolder
        if panel.runModal() == .OK { panel.urls.forEach(registry.addToGlobal) }
    }
}

/// "Créer un compte…": holder, bank, RIB/IBAN, then the file location.
struct CreateAccountView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = String(localized: "Nouveau compte")
    @State private var balance = 0.0
    @State private var owner = Owner()
    @State private var bank = BankInfo()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Créer un compte").font(.headline)
            TabView {
                Form {
                    TextField("Nom du compte :", text: $name)
                    TextField("Solde en banque :", value: $balance, format: .number.precision(.fractionLength(2)))
                    Text("Dernier solde de votre relevé, sans tenir compte des opérations engagées depuis.")
                        .font(.caption).foregroundStyle(.secondary)
                    Section("Titulaire du compte") {
                        TextField("Civilité :", text: $owner.title)
                        TextField("Nom :", text: $owner.name)
                        TextField("Prénom :", text: $owner.firstName)
                        TextField("Adresse :", text: $owner.address)
                        TextField("Code postal :", text: $owner.zipCode)
                        TextField("Ville :", text: $owner.city)
                    }
                    Section("Banque") {
                        TextField("Nom :", text: $bank.name)
                        TextField("Téléphone :", text: $bank.phone)
                        TextField("Adresse Web :", text: $bank.webAddress)
                    }
                }
                .tabItem { Text("Coordonnées") }
                Form {
                    TextField("Code banque :", text: $bank.bankCode)
                    TextField("Code guichet :", text: $bank.tellerCode)
                    TextField("N° de compte :", text: $bank.accountNumber)
                    TextField("Clé RIB :", text: $bank.ribKey)
                    TextField("Domiciliation :", text: $bank.domiciliation)
                    TextField("IBAN (pays + clé) :", text: $bank.iban1)
                    TextField("IBAN (suite) :", text: $bank.iban2)
                    TextField("BIC :", text: $bank.bic)
                }
                .tabItem { Text("RIB / IBAN") }
            }
            .frame(height: 380)
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Créer…") { create() }.keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding()
        .frame(width: 520)
    }

    private func create() {
        let panel = NSSavePanel()
        panel.title = String(localized: "Créer un compte")
        panel.allowedContentTypes = [.realBankAccount]
        panel.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-") + ".rbk"
        panel.directoryURL = AccountRegistry.accountsFolder
        guard panel.runModal() == .OK, let url = panel.url else {
            AccountRegistry.shared.alert = String(localized: "La création du compte est annulée. Le contenu de votre disque est inchangé.")
            return
        }
        var o = owner
        o.name = o.name.uppercased()
        var b = bank
        b.name = b.name.uppercased()
        do {
            _ = try RBKFile.create(at: url, owner: o, bank: b, initialBalance: balance)
            dismiss()
            AccountRegistry.shared.addToGlobal(url)
            AccountRegistry.shared.open(url)
        } catch {
            AccountRegistry.shared.alert = String(localized: "Création impossible : \(String(describing: error))")
        }
    }
}
