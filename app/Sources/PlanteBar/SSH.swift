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
    static func lancer(_ commande: String) async -> Resultat {
        let variantes: [[String]] = [[], ["-o", "HostName=\(adresseTailscale)"]]
        for extra in variantes {
            let r = await executer("/usr/bin/ssh", base + extra + [hote, commande])
            if r.code != 255 { return r }
        }
        return Resultat(code: 255, sortie: "")
    }

    static func executer(_ chemin: String, _ arguments: [String]) async -> Resultat {
        await Task.detached {
            let processus = Process()
            processus.executableURL = URL(fileURLWithPath: chemin)
            processus.arguments = arguments
            let tuyau = Pipe()
            processus.standardOutput = tuyau
            processus.standardError = tuyau
            do { try processus.run() } catch {
                return Resultat(code: -1, sortie: "\(error)")
            }
            let donnees = tuyau.fileHandleForReading.readDataToEndOfFile()
            processus.waitUntilExit()
            return Resultat(code: processus.terminationStatus,
                            sortie: String(decoding: donnees, as: UTF8.self))
        }.value
    }
}
