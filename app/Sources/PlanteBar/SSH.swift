import Foundation

struct Resultat {
    let code: Int32
    let sortie: String
}

enum SSH {
    static let hote = "nixos"
    static let adresseTailscale = "100.64.0.1"
    private static let base = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=4"]

    /// Essaie l'alias SSH (maison), puis l'adresse Tailscale. 255 = connexion impossible.
    /// `entree` est envoyé sur l'entrée standard (pour `bash -s`).
    static func lancer(_ commande: String, entree: String? = nil) async -> Resultat {
        let variantes: [(nom: String, options: [String])] = [("réseau local", []),
                                                             ("Tailscale", ["-o", "HostName=\(adresseTailscale)"])]
        var erreurs: [String] = []
        for variante in variantes {
            let r = await executer("/usr/bin/ssh", base + variante.options + [hote, commande], entree: entree)
            if r.code != 255 { return r }
            let ligne = r.sortie.split(separator: "\n").last.map(String.init) ?? "pas de réponse"
            erreurs.append("\(variante.nom) : \(ligne)")
        }
        // On garde la raison de chaque échec : c'est elle qui permet de comprendre un « injoignable ».
        return Resultat(code: 255, sortie: erreurs.joined(separator: "\n"))
    }

    static func executer(_ chemin: String, _ arguments: [String], entree: String? = nil) async -> Resultat {
        await Task.detached {
            let processus = Process()
            processus.executableURL = URL(fileURLWithPath: chemin)
            processus.arguments = arguments
            let tuyau = Pipe()
            processus.standardOutput = tuyau
            processus.standardError = tuyau
            let entreeTuyau = Pipe()
            processus.standardInput = entree == nil ? FileHandle.nullDevice : entreeTuyau
            do { try processus.run() } catch {
                return Resultat(code: -1, sortie: "\(error)")
            }
            if let entree {
                entreeTuyau.fileHandleForWriting.write(Data(entree.utf8))
                try? entreeTuyau.fileHandleForWriting.close()
            }
            let donnees = tuyau.fileHandleForReading.readDataToEndOfFile()
            processus.waitUntilExit()
            return Resultat(code: processus.terminationStatus,
                            sortie: String(decoding: donnees, as: UTF8.self))
        }.value
    }
}
