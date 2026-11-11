import Foundation

@MainActor
final class Plante: ObservableObject {
    static let services = ["ecran", "cage-tty1", "planning", "nginx", "syncthing", "tailscaled"]
    private static let etatsConnus: Set<String> =
        ["active", "inactive", "failed", "activating", "deactivating", "unknown"]

    @Published var joignable: Bool?
    @Published var etat: [String: Bool] = [:]
    @Published var enSauvegarde = false
    @Published var message = ""
    @Published var derniereSauvegarde: Date?

    private var minuteur: Timer?

    init() {
        actualiser()
        minuteur = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.actualiser() }
        }
    }

    var dossierSauvegardes: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Backups/git")
    }

    func actualiser() {
        derniereSauvegarde = lireDerniereSauvegarde()
        Task {
            let r = await SSH.lancer("systemctl is-active " + Self.services.joined(separator: " "))
            if r.code == 255 {
                joignable = false
                etat = [:]
                return
            }
            // On ignore tout ce qui n'est pas un état systemd (avertissements SSH éventuels).
            let lignes = r.sortie.split(separator: "\n").map(String.init)
                .filter { Self.etatsConnus.contains($0) }
            var nouveau: [String: Bool] = [:]
            for (nom, ligne) in zip(Self.services, lignes) { nouveau[nom] = (ligne == "active") }
            etat = nouveau
            joignable = true
        }
    }

    func sauvegarder() {
        guard !enSauvegarde else { return }
        guard let script = Bundle.main.path(forResource: "sauvegarde-plante", ofType: nil) else {
            message = "Script de sauvegarde introuvable"
            return
        }
        enSauvegarde = true
        message = "Sauvegarde en cours…"
        Task {
            let r = await SSH.executer("/bin/bash", [script])
            enSauvegarde = false
            if r.code == 0, let chemin = r.sortie.split(separator: "\n").last {
                message = "Sauvegarde OK : " + URL(fileURLWithPath: String(chemin)).lastPathComponent
            } else {
                let detail = r.sortie.split(separator: "\n").last.map(String.init) ?? "erreur inconnue"
                message = "Échec : " + detail
            }
            derniereSauvegarde = lireDerniereSauvegarde()
        }
    }

    private func lireDerniereSauvegarde() -> Date? {
        let fichiers = (try? FileManager.default.contentsOfDirectory(
            at: dossierSauvegardes, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return fichiers.compactMap {
            try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }.max()
    }
}
