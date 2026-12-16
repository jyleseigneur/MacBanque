import SwiftUI

@main
struct BankManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var registry = AccountRegistry.shared

    var body: some Scene {
        Window("Mes comptes", id: "global") {
            GlobalWindow()
                .task { openAtLaunch() }
                .alert("MacBanque", isPresented: Binding(get: { registry.alert != nil }, set: { if !$0 { registry.alert = nil } })) {
                    Button("OK") { registry.alert = nil }
                } message: { Text(registry.alert ?? "") }
        }
        .defaultSize(width: 520, height: 240)
        .defaultPosition(.topTrailing)

        WindowGroup("Compte", for: URL.self) { $url in
            if let url {
                AccountWindow(url: url)
            }
        }
        .defaultSize(width: 1040, height: 700)
        .commands { MainCommands() }

        Window("Créer un compte", id: "create") {
            CreateAccountView()
        }
        .windowResizability(.contentSize)

        Settings { PreferencesView() }
    }

    private func openAtLaunch() {
        let path = AppSettings.shared.autoOpenPath
        if !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: path) {
                registry.open(url)
            } else {
                registry.alert = String(localized: "Le compte programmé à l'ouverture (« \(url.lastPathComponent) ») a été effacé ou déplacé.")
            }
        }
    }
}

/// RealBank's menus: Fichier, Compte, Utilitaires and Fenêtre items, acting on the front account.
struct MainCommands: Commands {
    @FocusedValue(\.account) private var account
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var registry = AccountRegistry.shared

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Créer un compte…") { openWindow(id: "create") }
            Button("Ouvrir un compte…") { registry.presentOpenPanel() }
                .keyboardShortcut("o")
            Menu("Ouvrir un compte récent") {
                ForEach(registry.recentURLs, id: \.self) { url in
                    Button(url.lastPathComponent) { registry.open(url) }
                }
                Divider()
                Button("Effacer le menu") { registry.clearRecents() }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
            }
        }
        CommandGroup(replacing: .saveItem) {
            Button("Importer…") { account?.sheet = .importFile }
                .keyboardShortcut("i")
                .disabled(account == nil)
            Button("Exporter…") { if let a = account { ExportService.exportCSV(a) } }
                .keyboardShortcut("e")
                .disabled(account == nil)
            Button("Enregistrer une copie…") { if let a = account { ExportService.saveCopy(a) } }
                .disabled(account == nil)
        }
        CommandGroup(replacing: .printItem) {
            Button("Imprimer…") { if let a = account { PrintService.printAccount(a) } }
                .keyboardShortcut("p")
                .disabled(account == nil)
        }
        CommandGroup(after: .pasteboard) {
            Button("Tout sélectionner les opérations") { account?.selectAll() }
                .keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(account == nil)
        }

        CommandMenu("Compte") {
            Button("Nouvelle opération…") { account?.newOperation() }
                .keyboardShortcut("n")
                .disabled(account == nil)
            Button("Dupliquer") { account?.duplicateSelected() }
                .keyboardShortcut("d")
                .disabled(account?.singleSelection == nil)
            Button("Modifier…") { account?.editSelected() }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(account?.singleSelection == nil)
            Button("Effacer…") { account?.requestDelete() }
                .keyboardShortcut(.delete, modifiers: [.command, .shift])
                .disabled(account?.selectedOperationIDs.isEmpty != false)
            Divider()
            Button("Remise de chèques…") { account?.sheet = .chequeDeposit }
                .keyboardShortcut("r")
                .disabled(account == nil)
            Divider()
            Button("Joindre un fichier…") { account?.attachFile() }
                .keyboardShortcut("j")
                .disabled(account?.singleSelection == nil)
            Button("Lire le fichier joint") { account?.openAttachment() }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(account?.singleSelection?.hasAttachment != true)
            Button("Lire une note jointe") { account?.showNote() }
                .keyboardShortcut("l")
                .disabled(account?.singleSelection?.hasNote != true)
            Divider()
            Button("Postes…") { account?.sheet = .configure(.posts) }.disabled(account == nil)
            Button("Groupes de postes…") { account?.sheet = .configure(.groups) }.disabled(account == nil)
            Menu("Modes de paiement") {
                Button("Chéquiers…") { account?.sheet = .configure(.checkbooks) }
                Button("Cartes…") { account?.sheet = .configure(.cards) }
                Button("Modes de paiement…") { account?.sheet = .configure(.modes) }
            }
            .disabled(account == nil)
            Button("Opérations prédéfinies…") { account?.sheet = .configure(.predefined) }.disabled(account == nil)
            Button("Opérations programmées…") { account?.sheet = .configure(.scheduled) }.disabled(account == nil)
            Divider()
            Button("Chercher…") { account?.sheet = .search }
                .keyboardShortcut("f")
                .disabled(account == nil)
            Button("Tout afficher") { account?.showAll() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(account?.filter == nil)
            Divider()
            Button("Paramètres du compte…") { account?.sheet = .accountSettings }
                .keyboardShortcut("k")
                .disabled(account == nil)
            Button("Éditer un RIB…") { if let a = account { PrintService.printRIB(owner: a.doc.owner, bank: a.doc.bank) } }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(account == nil)
            Button("Balance des postes…") { account?.sheet = .balance }.disabled(account == nil)
            Divider()
            Button("Pointage automatique…") { account?.sheet = .pointing }
                .keyboardShortcut("*")
                .disabled(account == nil)
        }

        CommandMenu("Utilitaires") {
            Button("Changement groupé…") { account?.sheet = .groupChange }
                .keyboardShortcut("g")
                .disabled((account?.selectedOperationIDs.count ?? 0) < 2)
            Menu("Renommer dynamiquement") {
                Button("Un poste…") { account?.sheet = .renamePost }
                Button("Un mode de paiement…") { account?.sheet = .renameMode }
            }
            .disabled(account == nil)
            Button("Supprimer les doublons…") { account?.sheet = .duplicates }.disabled(account == nil)
            Divider()
            Button("Correction du solde pointé en cours…") { account?.sheet = .bankCorrection }.disabled(account == nil)
            Button("Correction des soldes initiaux…") { account?.sheet = .initialBalances }.disabled(account == nil)
            Divider()
            Button("Prévisions…") { account?.sheet = .forecast }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(account == nil)
            Button("Vérification des cartes…") { account?.sheet = .cardCheck }.disabled(account == nil)
            Divider()
            Button("Ajouter dans la fenêtre globale") { if let a = account { registry.addToGlobal(a.doc.url) } }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(account == nil)
            Divider()
            Button("Purge des écritures…") { account?.sheet = .purge }.disabled(account == nil)
        }

        CommandGroup(before: .windowList) {
            Button("Ouvrir / Fermer la fenêtre globale") { openWindow(id: "global") }
                .keyboardShortcut("w", modifiers: [.command, .shift])
            Divider()
        }

        CommandGroup(replacing: .help) {
            Link("Aide de MacBanque", destination: ProjectLinks.repository)
            Button("Ouvrir le compte de démonstration") { AccountRegistry.shared.openDemo() }
            Divider()
            Link("Soutenir sur GitHub Sponsors…", destination: ProjectLinks.githubSponsors)
            Link("Offrir un café (Buy Me a Coffee)…", destination: ProjectLinks.buyMeACoffee)
            Divider()
            Link("Contact technique : \(ProjectLinks.contactEmail)", destination: ProjectLinks.contact)
        }
    }
}
