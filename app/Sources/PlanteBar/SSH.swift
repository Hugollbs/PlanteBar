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
        let variantes: [[String]] = [[], ["-o", "HostName=\(adresseTailscale)"]]
        for extra in variantes {
            let r = await executer("/usr/bin/ssh", base + extra + [hote, commande], entree: entree)
            if r.code != 255 { return r }
        }
        return Resultat(code: 255, sortie: "")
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
