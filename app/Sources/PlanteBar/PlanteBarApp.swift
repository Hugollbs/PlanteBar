import SwiftUI

@main
struct PlanteBarApp: App {
    @StateObject private var plante = Plante()

    var body: some Scene {
        MenuBarExtra {
            MenuView(plante: plante)
        } label: {
            Image(systemName: plante.joignable == false ? "exclamationmark.triangle" : "leaf")
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuView: View {
    @ObservedObject var plante: Plante

    var body: some View {
        Text(statut)
        Divider()
        ForEach(Plante.services, id: \.self) { nom in
            Text("\(symbole(plante.etat[nom])) \(nom)")
        }
        Divider()
        Button("Sauvegarder maintenant") { plante.sauvegarder() }
            .disabled(plante.enSauvegarde || plante.joignable == false)
        if let date = plante.derniereSauvegarde {
            Text("Dernière sauvegarde : \(date.formatted(date: .abbreviated, time: .shortened))")
        }
        if !plante.message.isEmpty { Text(plante.message) }
        Button("Ouvrir le dossier des sauvegardes") {
            NSWorkspace.shared.open(plante.dossierSauvegardes)
        }
        Divider()
        Button("Actualiser") { plante.actualiser() }
        Button("Quitter") { NSApplication.shared.terminate(nil) }
    }

    private var statut: String {
        switch plante.joignable {
        case .some(true): return "plante : en ligne"
        case .some(false): return "plante : injoignable (Tailscale lancé ?)"
        case .none: return "plante : vérification…"
        }
    }

    private func symbole(_ actif: Bool?) -> String {
        switch actif {
        case .some(true): return "✅"
        case .some(false): return "❌"
        case .none: return "▫️"
        }
    }
}
