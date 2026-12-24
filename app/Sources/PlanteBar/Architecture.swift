import Foundation

/// Contenu de `plante-bar/architecture.json` : des zones, qui contiennent des blocs reliés entre eux.
/// Les champs `modules`, `services`, `ports`, `routes` et `sauvegardes` du fichier ne servent qu'au script `verifie-architecture`.
struct Architecture: Decodable {
    let misAJour: String
    let zones: [Zone]
    /// Absent des schémas antérieurs à l'onglet « Connexions » : plante peut encore avoir une telle version.
    let connexions: [Connexion]?

    struct Zone: Decodable, Identifiable {
        let id: String
        let titre: String
        let explication: String
        /// Place dans l'onglet « Connexions », de gauche à droite. Sans valeur : tout à droite.
        let colonne: Int?
        let blocs: [Bloc]
    }

    struct Bloc: Decodable, Identifiable {
        let id: String
        let nom: String
        let symbole: String
        let resume: String
        let explication: String
        let acces: Acces?
        let adresse: String?
        let details: [Detail]
        let liens: [String]
    }

    struct Detail: Decodable {
        let titre: String
        let valeur: String
    }

    /// Un lien orienté : `de` agit sur `vers` (transmet, range, sauvegarde ou fournit le code).
    struct Connexion: Decodable {
        let de: String
        let vers: String
        let type: TypeConnexion
        let texte: String
    }

    enum TypeConnexion: String, Decodable, CaseIterable {
        case acces, donnees, sauvegarde, code
    }

    enum Acces: String, Decodable {
        case `public`, prive
    }

    enum Erreur: LocalizedError {
        case identifiantEnDouble(String)
        case lienInconnu(bloc: String, lien: String)

        var errorDescription: String? {
            switch self {
            case .identifiantEnDouble(let id): return "identifiant en double : \(id)"
            case .lienInconnu(let bloc, let lien): return "« \(bloc) » pointe vers un bloc inconnu : \(lien)"
            }
        }
    }

    /// Décode puis contrôle les liens : une faute de frappe doit se voir, pas donner un schéma incomplet.
    static func lire(_ donnees: Data) throws -> Architecture {
        let architecture = try JSONDecoder().decode(Architecture.self, from: donnees)
        var connus = Set<String>()
        for id in architecture.zones.map(\.id) + architecture.blocs.map(\.id) {
            guard connus.insert(id).inserted else { throw Erreur.identifiantEnDouble(id) }
        }
        let idsBlocs = Set(architecture.blocs.map(\.id))
        for bloc in architecture.blocs {
            if let lien = bloc.liens.first(where: { !idsBlocs.contains($0) }) {
                throw Erreur.lienInconnu(bloc: bloc.id, lien: lien)
            }
        }
        for connexion in architecture.connexions ?? [] {
            if let inconnu = [connexion.de, connexion.vers].first(where: { !idsBlocs.contains($0) }) {
                throw Erreur.lienInconnu(bloc: "\(connexion.de) → \(connexion.vers)", lien: inconnu)
            }
        }
        return architecture
    }

    var blocs: [Bloc] { zones.flatMap(\.blocs) }

    var zonesEnColonnes: [Zone] {
        zones.enumerated()
            .sorted { ($0.element.colonne ?? .max, $0.offset) < ($1.element.colonne ?? .max, $1.offset) }
            .map(\.element)
    }

    /// Blocs reliés à `id`, dans les deux sens : un lien écrit d'un seul côté suffit.
    func voisins(de id: String) -> [Bloc] {
        let sortants = Set(blocs.first { $0.id == id }?.liens ?? [])
        return blocs.filter { $0.id != id && (sortants.contains($0.id) || $0.liens.contains(id)) }
    }
}

/// Charge le schéma : la copie de l'app tout de suite, puis la version déployée sur plante si elle répond.
@MainActor
final class ChargeurArchitecture: ObservableObject {
    @Published private(set) var architecture: Architecture?
    @Published private(set) var origine = ""
    private var copieLocale: Architecture?
    @Published private(set) var enChargement = false

    /// Schéma pour l'onglet « Connexions » : la copie de l'app si la version de plante n'en contient pas encore.
    var avecConnexions: Architecture? {
        [architecture, copieLocale].compactMap { $0 }.first { !($0.connexions ?? []).isEmpty }
    }

    var connexionsPasDeployees: Bool { (architecture?.connexions ?? []).isEmpty && avecConnexions != nil }

    private static let commande = "cat ~/serveur/plante-bar/architecture.json"

    func charger() async {
        guard !enChargement else { return }
        enChargement = true
        defer { enChargement = false }

        if architecture == nil { chargerCopieLocale() }
        let r = await SSH.lancer(Self.commande)
        guard r.code == 0 else {
            signalerCopie(r.code == 255 ? "plante injoignable" : "schéma absent de plante")
            return
        }
        do {
            // SSH mélange les avertissements à la sortie : le JSON commence à la première accolade.
            architecture = try Architecture.lire(Data(r.sortie.drop { $0 != "{" }.utf8))
            origine = "Version déployée sur plante"
        } catch {
            Journal.ecrire("architecture illisible sur plante — \(error)")
            signalerCopie("schéma illisible sur plante")
        }
    }

    private func chargerCopieLocale() {
        guard let url = Bundle.main.url(forResource: "architecture", withExtension: "json") else {
            origine = "Copie du schéma absente de l'app"
            return
        }
        do {
            copieLocale = try Architecture.lire(Data(contentsOf: url))
            architecture = copieLocale
        } catch {
            Journal.ecrire("architecture illisible dans l'app — \(error)")
            origine = "Schéma illisible : \(error.localizedDescription)"
        }
    }

    /// Si rien n'est affiché, on garde le message d'erreur de la copie locale, plus utile.
    private func signalerCopie(_ raison: String) {
        if architecture != nil { origine = "Dernière copie connue (\(raison))" }
    }
}
