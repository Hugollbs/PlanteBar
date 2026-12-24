import AppKit
import XCTest
@testable import PlanteBar

final class ArchitectureTests: XCTestCase {
    private func json(liensDeA: String = "", idB: String = "b") -> Data {
        Data("""
        {"misAJour": "2026-12-24", "zones": [{"id": "z", "titre": "Z", "explication": "", "blocs": [
          {"id": "a", "nom": "A", "symbole": "leaf", "resume": "", "explication": "", "details": [], "liens": [\(liensDeA)]},
          {"id": "\(idB)", "nom": "B", "symbole": "leaf", "resume": "", "explication": "", "details": [], "liens": []}
        ]}]}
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

    /// Un nom de symbole faux s'afficherait comme un vide, sans erreur.
    func testVraiSchemaLisibleEtSymbolesExistants() throws {
        for bloc in try vraiSchema().blocs {
            XCTAssertNotNil(NSImage(systemSymbolName: bloc.symbole, accessibilityDescription: nil), bloc.symbole)
        }
    }
}
