import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let realBankAccount = UTType(importedAs: "com.realworks.realbank.account", conformingTo: .database)
}

/// Keeps track of open accounts, recent files and the accounts listed in the "Mes comptes" window.
final class AccountRegistry: ObservableObject {
    static let shared = AccountRegistry()

    @Published private(set) var documents: [URL: AccountDocument] = [:]
    @Published private(set) var globalAccounts: [URL] = []
    @Published var alert: String?

    /// Set by the first scene that appears; lets non-view code open windows.
    var openWindow: OpenWindowAction? {
        didSet { flushPending() }
    }
    private var pending: [URL] = []

    private init() {
        AccountDocument.linkedFileDidChange = { [weak self] url in
            DispatchQueue.main.async {
                try? self?.documents[url.standardizedFileURL]?.reload()
                self?.refresh()
            }
        }
        AccountDocument.mirrorPointing = AppSettings.shared.mirrorPointing
        let paths = UserDefaults.standard.stringArray(forKey: "globalAccounts") ?? []
        globalAccounts = paths.map { URL(fileURLWithPath: $0) }
    }

    // MARK: Opening and closing

    /// Opens the account in its own window (or brings it to front if already open).
    func open(_ url: URL) {
        let url = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            alert = String(localized: "Le compte « \(url.lastPathComponent) » est introuvable. Il a peut-être été déplacé, renommé ou effacé.")
            return
        }
        guard let openWindow else {
            pending.append(url)
            return
        }
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        openWindow(value: url)
    }

    /// Creates a fresh demonstration account (with its savings account) in a temporary folder and opens it.
    /// The user's own accounts and settings are not touched.
    func openDemo() {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacBanque-Demo-\(UUID().uuidString.prefix(8))")
        do {
            let files = try DemoAccount.create(in: folder)
            open(files.checking)
        } catch {
            alert = String(localized: "Impossible de créer le compte de démonstration : \(String(describing: error))")
        }
    }

    private func flushPending() {
        let urls = pending
        pending = []
        urls.forEach(open)
    }

    /// The document shown by a window; loaded on first use.
    func document(for url: URL) throws -> AccountDocument {
        let url = url.standardizedFileURL
        if let doc = documents[url] { return doc }
        if AppSettings.shared.backupOnOpen { backup(url) }
        // RealBank's password protection (TablePwd) uses an encryption BankManager can't verify yet:
        // rather than bypassing it, such accounts open read-only.
        let isProtected = (try? RBKFile(url: url, readOnly: true).loadPassword().enabled) ?? false
        let doc = try AccountDocument(url: url, readOnly: isProtected)
        documents[url] = doc
        return doc
    }

    func isPasswordProtected(_ url: URL) -> Bool {
        (try? RBKFile(url: url, readOnly: true).loadPassword().enabled) ?? false
    }

    /// Removes the RealBank password, after a safety copy next to the account, and reopens it read-write.
    func removeProtection(_ url: URL) throws -> AccountDocument {
        let url = url.standardizedFileURL
        backup(url)
        documents[url] = nil
        try RBKFile(url: url).removePassword()
        return try document(for: url)
    }

    func close(_ url: URL) {
        documents[url.standardizedFileURL] = nil
    }

    func isOpen(_ url: URL) -> Bool { documents[url.standardizedFileURL] != nil }

    private func backup(_ url: URL) {
        let folder = url.deletingLastPathComponent().appendingPathComponent("Copies de sécurité", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let dest = folder.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)_bkp_\(f.string(from: Date())).rbk")
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.copyItem(at: url, to: dest)
    }

    // MARK: Panels

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Ouvrir un compte")
        panel.allowedContentTypes = [.realBankAccount]
        panel.allowsMultipleSelection = true
        panel.directoryURL = Self.accountsFolder
        if panel.runModal() == .OK { panel.urls.forEach(open) }
    }

    /// "Comptes RealBank" in Documents, like RealBank's default folder.
    static var accountsFolder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("Comptes RealBank", isDirectory: true)
        return FileManager.default.fileExists(atPath: folder.path) ? folder : docs
    }

    var recentURLs: [URL] { NSDocumentController.shared.recentDocumentURLs }

    func clearRecents() {
        NSDocumentController.shared.clearRecentDocuments(nil)
        objectWillChange.send()
    }

    // MARK: "Mes comptes" (fenêtre globale)

    func addToGlobal(_ url: URL) {
        let url = url.standardizedFileURL
        guard !globalAccounts.contains(url) else { return }
        globalAccounts.append(url)
        persistGlobal()
    }

    func removeFromGlobal(_ url: URL) {
        globalAccounts.removeAll { $0 == url }
        persistGlobal()
    }

    private func persistGlobal() {
        UserDefaults.standard.set(globalAccounts.map(\.path), forKey: "globalAccounts")
    }

    /// Live balances when the account is open, otherwise the values cached in the file (like RealBank).
    func balances(of url: URL) -> Balances? {
        if let doc = documents[url.standardizedFileURL] { return doc.balances }
        guard let file = try? RBKFile(url: url, readOnly: true) else { return nil }
        return try? file.loadBalances().cached
    }

    func refresh() { objectWillChange.send() }
}

/// Receives files opened from the Finder (double click on a .rbk).
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        DebugSnapshots.startIfRequested()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach(AccountRegistry.shared.open)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { true }
}
