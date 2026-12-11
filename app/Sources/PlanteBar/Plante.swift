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
    var coeurs = 1.0

    var partDisque: Double { disqueTotal > 0 ? disqueUtilise / disqueTotal : 0 }
    var partMemoire: Double { memTotale > 0 ? 1 - memDispo / memTotale : 0 }
    /// Charge rapportée au nombre de cœurs : 1 = processeur occupé à plein.
    var partCharge: Double { coeurs > 0 ? charge / coeurs : 0 }
}

struct Reseau {
    var interface = ""
    var recus = 0.0         // octets depuis le démarrage de plante
    var envoyes = 0.0
    var debitRecu = 0.0     // octets par seconde, entre deux mesures
    var debitEnvoye = 0.0
}

struct DepotsGit {
    var nombre = 0
    var taille = 0.0        // en Ko
    var dernierDepot = ""
    var derniereEcriture: Date?
}

@MainActor
final class Plante: ObservableObject {
    static let services = ["project", "nginx", "tailscaled"]
    static let seuilDisque = 0.9
    static let seuilTemperature = 80.0

    // Un script envoyé à `bash -s` : une seule connexion SSH pour tout lire.
    private static let scriptSante = """
    echo "load=$(cut -d' ' -f1 /proc/loadavg)"
    echo "coeurs=$(nproc)"
    echo "uptime=$(cut -d. -f1 /proc/uptime)"
    echo "disque=$(df -P / | awk 'NR==2{print $3, $2}')"
    echo "memoire=$(awk '/MemTotal/{t=$2}/MemAvailable/{a=$2}END{print t, a}' /proc/meminfo)"
    for z in /sys/class/thermal/thermal_zone*; do
      [ "$(cat $z/type 2>/dev/null)" = x86_pkg_temp ] && echo "temp=$(cat $z/temp)"
    done
    echo "echecs=$(systemctl --failed --no-legend | wc -l)"
    for s in \(services.joined(separator: " ")); do echo "svc.$s=$(systemctl is-active $s)"; done
    echo "git=$(ls -d $HOME/git/*.git 2>/dev/null | wc -l) $(du -sk $HOME/git | cut -f1)"
    p=$(find $HOME/git -type f -printf '%T@ %h\\n' 2>/dev/null | sort -n | tail -1)
    echo "gitdernier=$(echo "$p" | sed -E 's#^([0-9.]+) .*/git/([^/]+)(/.*)?$#\\1 \\2#')"
    \(scriptReseau)
    """

    // Léger : sert aux mesures rapides quand le panneau est ouvert.
    private static let scriptReseau = """
    iface=$(ip route show default 2>/dev/null | awk '{print $5; exit}')
    if [ -n "$iface" ]; then
      echo "reseau=$iface $(cat /sys/class/net/$iface/statistics/rx_bytes) $(cat /sys/class/net/$iface/statistics/tx_bytes)"
    fi
    echo "horloge=$(cut -d' ' -f1 /proc/uptime)"
    """

    @Published var joignable: Bool?
    @Published var etat: [String: String] = [:]
    @Published var sante: Sante?
    @Published var reseau: Reseau?
    @Published var git: DepotsGit?
    @Published var enSauvegarde = false
    @Published var enDeploiement = false
    @Published var serviceEnCours: String?
    @Published var enRedemarrage = false
    @Published var enActualisation = false
    @Published var detailInjoignable = ""
    @Published var derniereSauvegarde: Date?
    @Published var historiqueRecu: [Double] = []
    @Published var historiqueEnvoye: [Double] = []

    /// Les messages s'effacent seuls, sauf pendant une action longue (sauvegarde, redémarrage).
    @Published var message = "" {
        didSet { programmerEffacement(message) }
    }

    private static let tailleHistorique = 40
    private static let dureeMessage: Duration = .seconds(6)

    var servicesEnPanne: [String] {
        Self.services.filter { etat[$0] != nil && etat[$0] != "active" }
    }

    private func programmerEffacement(_ texte: String) {
        guard !texte.isEmpty else { return }
        Task {
            try? await Task.sleep(for: Self.dureeMessage)
            if message == texte, !enSauvegarde, !enDeploiement, !enRedemarrage, serviceEnCours == nil { message = "" }
        }
    }

    private var minuteur: Timer?
    private var minuteurRapide: Timer?
    private var finMesuresRapides: Date?
    private var mesureEnCours = false
    private var minuteurRedemarrage: Timer?
    private var debutRedemarrage: Date?
    private var aEteInjoignable = false

    private static let delaiAvantRedemarrage = 3          // secondes : laisse SSH se fermer proprement
    private static let intervalleSuiviRedemarrage: TimeInterval = 6
    private static let dureeMaxRedemarrage: TimeInterval = 300
    private var precedent: (recus: Double, envoyes: Double, horloge: Double)?

    /// Si le panneau ne signale pas sa fermeture, les mesures rapides s'arrêtent seules.
    private static let dureeMaxMesuresRapides: TimeInterval = 300
    private static let intervalleMesuresRapides: TimeInterval = 3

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
        if !servicesEnPanne.isEmpty { return true }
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
        enActualisation = true
        Task {
            let r = await SSH.lancer("bash -s", entree: Self.scriptSante)
            enActualisation = false
            if r.code == 255 {
                joignable = false
                etat = [:]
                sante = nil
                detailInjoignable = r.sortie
                Journal.ecrire("injoignable — \(r.sortie.replacingOccurrences(of: "\n", with: " | "))")
                suivreRedemarrage()
                return
            }
            detailInjoignable = ""
            lire(r.sortie)
            joignable = true
            suivreRedemarrage()
        }
    }

    private func lire(_ sortie: String) {
        var s = Sante()
        var services: [String: String] = [:]
        var interface: String?
        var octets: (recus: Double, envoyes: Double)?
        var horloge: Double?
        for ligne in sortie.split(separator: "\n") {
            let morceaux = ligne.split(separator: "=", maxSplits: 1).map(String.init)
            guard morceaux.count == 2 else { continue }
            let (cle, valeur) = (morceaux[0], morceaux[1])
            let nombres = valeur.split(separator: " ").compactMap { Double($0) }
            switch cle {
            case "reseau":
                let mots = valeur.split(separator: " ").map(String.init)
                if mots.count == 3, let rx = Double(mots[1]), let tx = Double(mots[2]) {
                    interface = mots[0]
                    octets = (rx, tx)
                }
            case "horloge": horloge = nombres.first
            case "git" where nombres.count == 2:
                var depots = git ?? DepotsGit()
                (depots.nombre, depots.taille) = (Int(nombres[0]), nombres[1])
                git = depots
            case "gitdernier":
                let mots = valeur.split(separator: " ").map(String.init)
                if mots.count == 2, let horodatage = Double(mots[0]) {
                    var depots = git ?? DepotsGit()
                    depots.dernierDepot = mots[1].replacingOccurrences(of: ".git", with: "")
                    depots.derniereEcriture = Date(timeIntervalSince1970: horodatage)
                    git = depots
                }
            case "load": s.charge = nombres.first ?? 0
            case "coeurs": s.coeurs = max(nombres.first ?? 1, 1)
            case "uptime": s.uptime = Int(nombres.first ?? 0)
            case "disque" where nombres.count == 2: (s.disqueUtilise, s.disqueTotal) = (nombres[0], nombres[1])
            case "memoire" where nombres.count == 2: (s.memTotale, s.memDispo) = (nombres[0], nombres[1])
            case "temp": s.temperature = (nombres.first ?? 0) / 1000
            case "echecs": s.servicesEnEchec = Int(nombres.first ?? 0)
            default:
                if cle.hasPrefix("svc.") { services[String(cle.dropFirst(4))] = valeur }
            }
        }
        // Une lecture rapide (réseau seul) ne contient pas les services : on garde l'état précédent.
        if !services.isEmpty {
            sante = s
            etat = services
        }
        if let interface, let octets, let horloge { appliquerReseau(interface, octets, horloge) }
    }

    private func appliquerReseau(_ interface: String, _ octets: (recus: Double, envoyes: Double), _ horloge: Double) {
        var mesure = Reseau(interface: interface, recus: octets.recus, envoyes: octets.envoyes)
        // Le débit vient de l'horloge de plante, pas de la nôtre : la latence SSH ne fausse pas le calcul.
        if let p = precedent, horloge > p.horloge, octets.recus >= p.recus, octets.envoyes >= p.envoyes {
            let duree = horloge - p.horloge
            mesure.debitRecu = (octets.recus - p.recus) / duree
            mesure.debitEnvoye = (octets.envoyes - p.envoyes) / duree
            historiqueRecu = Array((historiqueRecu + [mesure.debitRecu]).suffix(Self.tailleHistorique))
            historiqueEnvoye = Array((historiqueEnvoye + [mesure.debitEnvoye]).suffix(Self.tailleHistorique))
        }
        precedent = (octets.recus, octets.envoyes, horloge)
        reseau = mesure
    }

    // MARK: - Mesures rapides (panneau ouvert)

    func panneauOuvert() {
        finMesuresRapides = Date().addingTimeInterval(Self.dureeMaxMesuresRapides)
        guard minuteurRapide == nil else { return }
        minuteurRapide = Timer.scheduledTimer(withTimeInterval: Self.intervalleMesuresRapides, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.mesurerReseau() }
        }
        mesurerReseau()
    }

    func panneauFerme() {
        minuteurRapide?.invalidate()
        minuteurRapide = nil
    }

    private func mesurerReseau() {
        if let fin = finMesuresRapides, Date() > fin { panneauFerme(); return }
        guard !mesureEnCours else { return }
        mesureEnCours = true
        Task {
            let r = await SSH.lancer("bash -s", entree: Self.scriptReseau)
            mesureEnCours = false
            if r.code != 255 { lire(r.sortie) }
        }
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

    /// Redémarre tout le serveur, après une confirmation explicite (le bouton « Annuler » est le choix par défaut).
    func redemarrerServeur() {
        guard joignable == true, !enRedemarrage, !enSauvegarde, !enDeploiement, serviceEnCours == nil else { return }
        let alerte = NSAlert()
        alerte.alertStyle = .warning
        alerte.messageText = "Redémarrer plante ?"
        alerte.informativeText = "Le serveur sera indisponible 1 à 2 minutes : Project et le "
            + "Portfolio seront coupés. S'il ne revient pas, il faudra le vérifier sur place."
        alerte.addButton(withTitle: "Annuler")
        alerte.addButton(withTitle: "Redémarrer")
        guard alerte.runModal() == .alertSecondButtonReturn else { return }

        message = "Envoi de l'ordre de redémarrage…"
        Task { [self] in
            // Programmé dans quelques secondes : SSH répond avant l'arrêt, sans fausse erreur de connexion.
            let r = await SSH.lancer("sudo -n systemd-run --on-active=\(Self.delaiAvantRedemarrage)s systemctl reboot")
            guard r.code == 0 else {
                message = "Échec : le redémarrage n'a pas été lancé"
                return
            }
            enRedemarrage = true
            aEteInjoignable = false
            debutRedemarrage = Date()
            message = "Redémarrage en cours…"
            minuteurRedemarrage?.invalidate()
            minuteurRedemarrage = Timer.scheduledTimer(withTimeInterval: Self.intervalleSuiviRedemarrage, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.actualiser() }
            }
        }
    }

    /// Appelé après chaque mesure : détecte la coupure, puis le retour de plante.
    private func suivreRedemarrage() {
        guard enRedemarrage, let debut = debutRedemarrage else { return }
        let ecoule = Int(Date().timeIntervalSince(debut))
        if joignable == false { aEteInjoignable = true }
        if joignable == true && aEteInjoignable {
            terminerSuiviRedemarrage("plante a redémarré en \(ecoule) s")
        } else if Date().timeIntervalSince(debut) > Self.dureeMaxRedemarrage {
            terminerSuiviRedemarrage("plante n'est pas revenu après 5 min : à vérifier sur place")
        }
    }

    private func terminerSuiviRedemarrage(_ texte: String) {
        enRedemarrage = false
        minuteurRedemarrage?.invalidate()
        minuteurRedemarrage = nil
        message = texte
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

    /// Plante tire `main` depuis GitHub (en SSH) puis applique la config (script `deploie-plante`).
    /// Le Mac ne pousse rien : le `git push` se fait avant, à la main.
    /// Confirmation obligatoire : `switch` est définitif et peut interrompre des services quelques secondes.
    func deployer() {
        guard joignable == true, !enDeploiement, !enSauvegarde, !enRedemarrage, serviceEnCours == nil else { return }
        guard let script = Bundle.main.path(forResource: "deploie-plante", ofType: nil) else {
            message = "Script de déploiement introuvable"
            return
        }
        let alerte = NSAlert()
        alerte.alertStyle = .warning
        alerte.messageText = "Mettre à jour plante ?"
        alerte.informativeText = "Plante va tirer la branche main depuis GitHub puis appliquer la "
            + "configuration (dry-build puis switch). As-tu bien poussé (git push) ? Sinon l'ancien "
            + "commit sera redéployé. Des services peuvent redémarrer quelques secondes."
        alerte.addButton(withTitle: "Annuler")
        alerte.addButton(withTitle: "Déployer")
        guard alerte.runModal() == .alertSecondButtonReturn else { return }

        enDeploiement = true
        message = "Déploiement en cours…"
        Task {
            let r = await SSH.executer("/bin/bash", [script])
            enDeploiement = false
            if r.code == 0 {
                let commit = r.sortie.split(separator: "\n")
                    .first { $0.hasPrefix("Commit déployé : ") }
                    .map { String($0.dropFirst("Commit déployé : ".count)) } ?? "OK"
                message = "Déployé : " + commit
            } else {
                let detail = r.sortie.split(separator: "\n").last.map(String.init) ?? "erreur inconnue"
                message = "Échec du déploiement : " + detail
            }
            actualiser()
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
