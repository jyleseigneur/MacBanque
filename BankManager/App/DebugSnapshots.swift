import SwiftUI

/// Development aid: when BM_SNAPSHOT_DIR is set, the app periodically draws each of its windows
/// into PNG files (no screen-recording permission needed), and BM_OPEN_SHEET opens a dialog of the
/// first account window (editor, configure, search, balance, settings…). Inactive otherwise.
enum DebugSnapshots {
    static let directory: URL? = ProcessInfo.processInfo.environment["BM_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }
    static let sheet = ProcessInfo.processInfo.environment["BM_OPEN_SHEET"]
    private static var timer: Timer?
    private static var sheetOpened = false

    static func startIfRequested() {
        guard let directory, timer == nil else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in capture(into: directory) }
    }

    static func accountAppeared(_ controller: AccountController) {
        guard directory != nil, let sheet, !sheetOpened else { return }
        sheetOpened = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            switch sheet {
            case "editor": controller.sheet = .editor(nil)
            case "edit-split":
                if let op = controller.doc.operations.first(where: \.hasSplits) { controller.sheet = .editor(op) }
            case "configure": controller.sheet = .configure(.posts)
            case "scheduled": controller.sheet = .configure(.scheduled)
            case "search": controller.sheet = .search
            case "balance", "balance-result", "balance-month": controller.sheet = .balance
            case "settings": controller.sheet = .accountSettings
            case "pointing": controller.sheet = .pointing
            case "forecast": controller.sheet = .forecast
            case "select-one":
                controller.selection = Set(controller.doc.operations.filter { $0.label == "Gasoil" }.prefix(2).map(\.id))
            case "select-cards":
                controller.selection = Set(controller.doc.operations.filter { $0.mode == "Carte" && $0.status == .engaged }.map(\.id))
            default: break
            }
        }
    }

    private static func capture(into directory: URL) {
        for (index, window) in NSApp.windows.enumerated() where window.isVisible {
            guard let view = window.contentView?.superview ?? window.contentView else { continue }
            let bounds = view.bounds
            guard bounds.width > 10, let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { continue }
            view.cacheDisplay(in: bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else { continue }
            let name = window.title.isEmpty ? "window-\(index)" : window.title
            let safe = name.replacingOccurrences(of: "/", with: "-")
            try? png.write(to: directory.appendingPathComponent("\(safe).png"))
        }
    }
}
