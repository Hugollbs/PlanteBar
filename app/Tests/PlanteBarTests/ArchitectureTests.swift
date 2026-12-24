import AppKit
import XCTest
@testable import PlanteBar

final class ArchitectureTests: XCTestCase {
    private func json(liensDeA: String = "", idB: String = "b", fin: String = "") -> Data {
        Data("""
        {"misAJour": "2026-12-24", "zones": [{"id": "z", "titre": "Z", "explication": "", "blocs": [
          {"id": "a", "nom": "A", "symbole": "leaf", "resume": "", "explication": "", "details": [], "liens": [\(liensDeA)]},
          {"id": "\(idB)", "nom": "B", "symbole": "leaf", "resume": "", "explication": "", "details": [], "liens": []}
        ]}]\(fin)}
        """.utf8)
    }

    private func vraiSchema() throws -> Architecture {
        let fichier = URL(fileURLWithPath: #filePath)   // …/plante-bar/app/Tests/PlanteBarTests/ce fichier
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("architecture.json")
        return try Architecture.lire(Data(contentsOf: fichier))
    }

    func testVoisinsDansLesDeuxSens() throws {
        let a = try Architecture.lire(json(liensDeA: "\"b\""))
        XCTAssertEqual(a.voisins(de: "a").map(\.id), ["b"])
        XCTAssertEqual(a.voisins(de: "b").map(\.id), ["a"])
    }

    func testBlocSansLien() throws {
        XCTAssertTrue(try Architecture.lire(json()).voisins(de: "a").isEmpty)
    }

    func testFichierVideOuInvalide() {
        XCTAssertThrowsError(try Architecture.lire(Data()))
        XCTAssertThrowsError(try Architecture.lire(Data("{\"zones\": 3}".utf8)))
    }

    func testLienInconnuRefuse() {
        XCTAssertThrowsError(try Architecture.lire(json(liensDeA: "\"absent\""))) {
            XCTAssertTrue($0.localizedDescription.contains("absent"))
        }
    }

    func testIdentifiantEnDoubleRefuse() {
        XCTAssertThrowsError(try Architecture.lire(json(idB: "a")))
    }

    // MARK: - Connexions

    private func connexion(vers: String = "b", type: String = "acces") -> String {
        ", \"connexions\": [{\"de\": \"a\", \"vers\": \"\(vers)\", \"type\": \"\(type)\", \"texte\": \"t\"}]"
    }

    /// Le schéma déployé sur plante peut dater d'avant l'onglet « Connexions ».
    func testAncienSchemaSansConnexions() throws {
        XCTAssertNil(try Architecture.lire(json()).connexions)
    }

    func testConnexionLue() throws {
        let c = try XCTUnwrap(try Architecture.lire(json(fin: connexion())).connexions?.first)
        XCTAssertEqual([c.de, c.vers], ["a", "b"])
        XCTAssertEqual(c.type, .acces)
    }

    func testConnexionInvalideRefusee() {
        XCTAssertThrowsError(try Architecture.lire(json(fin: connexion(vers: "absent"))))
        XCTAssertThrowsError(try Architecture.lire(json(fin: connexion(type: "magie"))))
    }

    /// Même à la taille minimale, aucun bloc ne doit en recouvrir un autre ni sortir du cadre.
    func testDispositionDuVraiSchema() throws {
        let a = try vraiSchema()
        let taille = Disposition.tailleMinimale
        let d = Disposition(a, taille: taille)
        XCTAssertEqual(d.cadres.count, a.blocs.count)
        XCTAssertEqual(d.traces.count, a.connexions?.count)
        let cadres = Array(d.cadres.values)
        for (i, cadre) in cadres.enumerated() {
            XCTAssertTrue(CGRect(origin: .zero, size: taille).insetBy(dx: -0.5, dy: -0.5).contains(cadre))
            XCTAssertFalse(cadres[(i + 1)...].contains { $0.intersects(cadre) })
        }
    }

    /// Une flèche cachée derrière un bloc semblerait y mener.
    func testFlechesHorsDesBlocsTraverses() throws {
        let d = Disposition(try vraiSchema(), taille: Disposition.tailleMinimale)
        for passage in d.traces.flatMap(\.passages) {
            let milieu = CGPoint(x: (passage.xEntree + passage.xSortie) / 2, y: passage.y)
            XCTAssertNil(d.cadres.first { $0.value.contains(milieu) }?.key)
        }
    }

    /// Une boucle à droite de la dernière colonne serait coupée par le bord.
    func testBouclesDuCoteLibre() throws {
        let seule = Disposition(try Architecture.lire(json(fin: connexion())), taille: Disposition.tailleMinimale)
        XCTAssertEqual(seule.traces.map(\.sortie), [1])

        let d = Disposition(try vraiSchema(), taille: Disposition.tailleMinimale)
        let derniere = try XCTUnwrap(d.colonnes.last)
        let boucles = d.traces.filter { derniere.contains($0.connexion.de) && derniere.contains($0.connexion.vers) }
        XCTAssertFalse(boucles.isEmpty)
        XCTAssertTrue(boucles.allSatisfy { $0.sortie == -1 && $0.entree == 1 })
    }

    func testFlecheAuDessusDUneZoneVide() throws {
        let bloc = { (id: String) in """
            {"id": "\(id)", "nom": "", "symbole": "leaf", "resume": "", "explication": "", "details": [], "liens": []}
            """ }
        let zones = [("z1", bloc("a")), ("z2", ""), ("z3", bloc("b"))].map {
            "{\"id\": \"\($0.0)\", \"titre\": \"\", \"explication\": \"\", \"blocs\": [\($0.1)]}"
        }
        let texte = "{\"misAJour\": \"\", \"zones\": [\(zones.joined(separator: ","))]\(connexion())}"
        let d = Disposition(try Architecture.lire(Data(texte.utf8)), taille: Disposition.tailleMinimale)
        XCTAssertEqual(d.traces.first?.passages.count, 1)
    }

    func testDispositionSansConnexion() throws {
        XCTAssertTrue(Disposition(try Architecture.lire(json()), taille: Disposition.tailleMinimale).traces.isEmpty)
    }

    /// a → b et c → d se croisent au départ : après rangement, chaque paire est à la même hauteur.
    func testOrdreEviteUnCroisementSimple() {
        let connexions = [("a", "b"), ("c", "d")].map {
            Architecture.Connexion(de: $0.0, vers: $0.1, type: .acces, texte: "")
        }
        let ordre = Disposition.ordonner([["a", "c"], ["d", "b"]], connexions)
        XCTAssertEqual(ordre[0].firstIndex(of: "a"), ordre[1].firstIndex(of: "b"))
        XCTAssertEqual(ordre[0].firstIndex(of: "c"), ordre[1].firstIndex(of: "d"))
    }

    /// Un nom de symbole faux s'afficherait comme un vide, sans erreur.
    func testVraiSchemaLisibleEtSymbolesExistants() throws {
        for bloc in try vraiSchema().blocs {
            XCTAssertNotNil(NSImage(systemSymbolName: bloc.symbole, accessibilityDescription: nil), bloc.symbole)
        }
    }
}
