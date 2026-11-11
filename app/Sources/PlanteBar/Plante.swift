import AppKit
import Foundation
import ServiceManagement

struct Sante {
    var charge = 0.0
    var uptime = 0
    var disqueUtilise = 0.0   // en Ko
    var disqueTotal = 0.0
    var memTotale = 0.0
    var memDispo = 0.0
    var temperature: Double?
    var servicesEnEchec = 0

    var partDisque: Double { disqueTotal > 0 ? disqueUtilise / disqueTotal : 0 }
    var partMemoire: Double { memTotale > 0 ? 1 - memDispo / memTotale : 0 }
}

@MainActor
final class Plante: ObservableObject {
    static let services = ["ecran", "cage-tty1", "planning", "nginx", "syncthing", "tailscaled"]
    static let seuilDisque = 0.9
    static let seuilTemperature = 80.0

    // Un script envoyé à `bash -s` : une seule connexion SSH pour tout lire.
    private static let scriptSante = """
    echo "load=$(cut -d' ' -f1 /proc/loadavg)"
    echo "uptime=$(cut -d. -f1 /proc/uptime)"
    echo "disque=$(df -P / | awk 'NR==2{print $3, $2}')"
    echo "memoire=$(awk '/MemTotal/{t=$2}/MemAvailable/{a=$2}END{print t, a}' /proc/meminfo)"
    for z in /sys/class/thermal/thermal_zone*; do
      [ "$(cat $z/type 2>/dev/null)" = x86_pkg_temp ] && echo "temp=$(cat $z/temp)"
    done
    echo "echecs=$(systemctl --failed --no-legend | wc -l)"
    for s in \(services.joined(separator: " ")); do echo "svc.$s=$(systemctl is-active $s)"; done
    """

    @Published var joignable: Bool?
    @Published var etat: [String: String] = [:]
    @Published var sante: Sante?
    @Published var enSauvegarde = false
    @Published var serviceEnCours: String?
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

    /// Vrai si un service est tombé, si le disque se remplit ou si le processeur chauffe.
    var alerte: Bool {
        guard joignable == true else { return false }
        if etat.values.contains(where: { $0 != "active" }) { return true }
        guard let s = sante else { return false }
        return s.partDisque > Self.seuilDisque
            || (s.temperature ?? 0) > Self.seuilTemperature
            || s.servicesEnEchec > 0
    }

    var icone: String {
        if joignable == false { return "exclamationmark.triangle" }
        return alerte ? "exclamationmark.circle" : "leaf"
    }

    func actualiser() {
        derniereSauvegarde = lireDerniereSauvegarde()
        Task {
            let r = await SSH.lancer("bash -s", entree: Self.scriptSante)
            if r.code == 255 {
                joignable = false
                etat = [:]
                sante = nil
                return
            }
            lire(r.sortie)
            joignable = true
        }
    }

    private func lire(_ sortie: String) {
        var s = Sante()
        var services: [String: String] = [:]
        for ligne in sortie.split(separator: "\n") {
            let morceaux = ligne.split(separator: "=", maxSplits: 1).map(String.init)
            guard morceaux.count == 2 else { continue }
            let (cle, valeur) = (morceaux[0], morceaux[1])
            let nombres = valeur.split(separator: " ").compactMap { Double($0) }
            switch cle {
            case "load": s.charge = nombres.first ?? 0
            case "uptime": s.uptime = Int(nombres.first ?? 0)
            case "disque" where nombres.count == 2: (s.disqueUtilise, s.disqueTotal) = (nombres[0], nombres[1])
            case "memoire" where nombres.count == 2: (s.memTotale, s.memDispo) = (nombres[0], nombres[1])
            case "temp": s.temperature = (nombres.first ?? 0) / 1000
            case "echecs": s.servicesEnEchec = Int(nombres.first ?? 0)
            default:
                if cle.hasPrefix("svc.") { services[String(cle.dropFirst(4))] = valeur }
            }
        }
        sante = s
        etat = services
    }

    // MARK: - Actions

    /// Redémarre un service après confirmation. Seuls les services connus sont acceptés.
    func redemarrer(_ service: String) {
        guard Self.services.contains(service), serviceEnCours == nil else { return }
        let alerte = NSAlert()
        alerte.messageText = "Redémarrer « \(service) » ?"
        alerte.informativeText = "Le service sera relancé sur plante (sudo systemctl restart)."
        alerte.addButton(withTitle: "Redémarrer")
        alerte.addButton(withTitle: "Annuler")
        guard alerte.runModal() == .alertFirstButtonReturn else { return }

        serviceEnCours = service
        message = "Redémarrage de \(service)…"
        Task {
            let r = await SSH.lancer("sudo -n systemctl restart \(service)")
            serviceEnCours = nil
            message = r.code == 0 ? "\(service) redémarré" : "Échec du redémarrage de \(service)"
            actualiser()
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

    func ouvrir(_ adresse: String) {
        guard let url = URL(string: adresse) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Démarrage automatique

    var demarrageAuto: Bool { SMAppService.mainApp.status == .enabled }

    func changerDemarrageAuto(_ actif: Bool) {
        do {
            if actif { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "Démarrage auto impossible : \(error.localizedDescription)"
        }
        objectWillChange.send()
    }

    private func lireDerniereSauvegarde() -> Date? {
        let fichiers = (try? FileManager.default.contentsOfDirectory(
            at: dossierSauvegardes, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return fichiers.compactMap {
            try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }.max()
    }
}
