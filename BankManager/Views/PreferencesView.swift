import SwiftUI

/// "Préférences…" (⌘,), with RealBank's tabs.
struct PreferencesView: View {
    @ObservedObject private var s = AppSettings.shared

    var body: some View {
        TabView {
            Form {
                Toggle("Fenêtre globale « Mes comptes » au démarrage", isOn: $s.showGlobalWindow)
                LabeledContent("Ouverture automatique :") {
                    HStack {
                        s.autoOpenPath.isEmpty ? Text("Aucune") : Text(verbatim: URL(fileURLWithPath: s.autoOpenPath).lastPathComponent)
                        Button("Sélecteur…") {
                            let p = NSOpenPanel()
                            p.allowedContentTypes = [.realBankAccount]
                            if p.runModal() == .OK, let u = p.url { s.autoOpenPath = u.path }
                        }
                        if !s.autoOpenPath.isEmpty { Button("Aucune") { s.autoOpenPath = "" } }
                    }
                }
                Toggle("Copie de sécurité automatique à l'ouverture d'un compte", isOn: $s.backupOnOpen)
                Text("Les copies sont rangées dans un dossier « Copies de sécurité » à côté du compte.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .tabItem { Label("Démarrage", systemImage: "power") }

            Form {
                Slider(value: $s.fontSize, in: 10...18, step: 1) { Text("Taille : \(Int(s.fontSize))") }
                Toggle("Lignes bicolores", isOn: $s.alternateRows)
                Toggle("Séparation des dates futures", isOn: $s.highlightFuture)
                Picker("Écriture la plus récente :", selection: $s.newestAtBottom) {
                    Text("En bas").tag(true)
                    Text("En haut").tag(false)
                }
                Picker("Couleurs des écritures :", selection: $s.colorMode) {
                    Text("BEP : Banque - Engagé - Prévu").tag(ColorMode.bep)
                    Text("RD : Recettes - Dépenses").tag(ColorMode.rd)
                }
                TextField("Devise par défaut :", text: $s.currencySymbol)
                Picker("Placée :", selection: $s.symbolAfter) {
                    Text("Après la valeur").tag(true)
                    Text("Avant la valeur").tag(false)
                }
                LabeledContent("Exemple :") { Text(Fmt.money(-1234.5)) }
            }
            .tabItem { Label("Affichage", systemImage: "eye") }

            Form {
                TextField("Séparateur de champs :", text: $s.fieldSeparator)
                TextField("Séparateur de données :", text: $s.textDelimiter)
                Toggle("Historique des libellés (autocomplétion)", isOn: $s.labelHistory)
                Toggle("Répercussion du pointage sur les virements internes", isOn: $s.mirrorPointing)
            }
            .tabItem { Label("Autres", systemImage: "gearshape") }
        }
        .padding()
        .frame(width: 520, height: 320)
    }
}
