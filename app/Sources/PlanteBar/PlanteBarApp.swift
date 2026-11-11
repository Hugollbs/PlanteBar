import SwiftUI

@main
struct PlanteBarApp: App {
    @StateObject private var plante = Plante()

    var body: some Scene {
        MenuBarExtra {
            PanneauView(plante: plante)
        } label: {
            Image(systemName: plante.icone)
        }
        .menuBarExtraStyle(.window)
    }
}

struct PanneauView: View {
    @ObservedObject var plante: Plante

    private let raccourcis: [(titre: String, icone: String, adresse: String)] = [
        ("Plan de travail", "calendar", "https://plante.example.ts.net"),
        ("Portfolio", "person.crop.rectangle", "https://plante.example.ts.net:8443"),
        ("Écran (réseau local)", "display", "http://192.168.1.10:8090"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            entete
            Divider()
            if let sante = plante.sante { santeView(sante) }
            if plante.reseau != nil || plante.git != nil { transfertsView }
            servicesView
            Divider()
            raccourcisView
            Divider()
            sauvegardeView
            Divider()
            pied
        }
        .padding(14)
        .frame(width: 330)
        .onAppear {
            plante.actualiser()
            plante.panneauOuvert()
        }
        .onDisappear { plante.panneauFerme() }
    }

    // MARK: - Sections

    private var entete: some View {
        HStack {
            Image(systemName: plante.icone)
            Text("plante").font(.headline)
            Spacer()
            Circle().fill(couleurStatut).frame(width: 9, height: 9)
            Text(texteStatut).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func santeView(_ s: Sante) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            barre("Disque", valeur: s.partDisque,
                  detail: "\(octets(s.disqueUtilise)) / \(octets(s.disqueTotal))",
                  alerte: s.partDisque > Plante.seuilDisque)
            barre("Mémoire", valeur: s.partMemoire,
                  detail: "\(octets(s.memTotale - s.memDispo)) / \(octets(s.memTotale))",
                  alerte: false)
            HStack {
                if let t = s.temperature {
                    Label(String(format: "%.0f °C", t), systemImage: "thermometer.medium")
                        .foregroundStyle(t > Plante.seuilTemperature ? .red : .primary)
                }
                Label(String(format: "%.2f", s.charge), systemImage: "gauge.medium")
                Label(duree(s.uptime), systemImage: "clock")
            }
            .font(.caption)
        }
    }

    private var transfertsView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Transferts").font(.subheadline).foregroundStyle(.secondary)
            if let r = plante.reseau {
                HStack {
                    Label(debit(r.debitRecu), systemImage: "arrow.down")
                    Label(debit(r.debitEnvoye), systemImage: "arrow.up")
                    Spacer()
                    Text(r.interface).font(.caption).foregroundStyle(.secondary)
                }
                Text("Depuis le démarrage : ↓ \(taille(r.recus)) · ↑ \(taille(r.envoyes))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let g = plante.git {
                Label("\(g.nombre) dépôts git · \(taille(g.taille * 1024))", systemImage: "externaldrive")
                    .font(.caption)
                if let date = g.derniereEcriture {
                    Text("Dernier échange : \(g.dernierDepot), \(date.formatted(.relative(presentation: .named)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var servicesView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Services").font(.subheadline).foregroundStyle(.secondary)
            ForEach(Plante.services, id: \.self) { nom in
                let etat = plante.etat[nom]
                HStack {
                    Circle().fill(etat == "active" ? .green : (etat == nil ? .gray : .red))
                        .frame(width: 8, height: 8)
                    Text(nom)
                    if let etat, etat != "active" { Text(etat).font(.caption).foregroundStyle(.red) }
                    Spacer()
                    if plante.serviceEnCours == nom {
                        ProgressView().controlSize(.small)
                    } else {
                        Button { plante.redemarrer(nom) } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.borderless)
                            .help("Redémarrer \(nom)")
                            .disabled(plante.joignable != true || plante.serviceEnCours != nil)
                    }
                }
            }
        }
    }

    private var raccourcisView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Raccourcis").font(.subheadline).foregroundStyle(.secondary)
            ForEach(raccourcis, id: \.titre) { r in
                Button { plante.ouvrir(r.adresse) } label: { Label(r.titre, systemImage: r.icone) }
                    .buttonStyle(.borderless)
            }
        }
    }

    private var sauvegardeView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button("Sauvegarder maintenant") { plante.sauvegarder() }
                    .disabled(plante.enSauvegarde || plante.joignable != true)
                if plante.enSauvegarde { ProgressView().controlSize(.small) }
                Spacer()
                Button { NSWorkspace.shared.open(plante.dossierSauvegardes) } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("Ouvrir le dossier des sauvegardes")
            }
            if let date = plante.derniereSauvegarde {
                Text("Dernière sauvegarde : \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !plante.message.isEmpty {
                Text(plante.message).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var pied: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(role: .destructive) { plante.redemarrerServeur() } label: {
                    Label("Redémarrer plante…", systemImage: "power")
                }
                .disabled(plante.joignable != true || plante.enRedemarrage
                          || plante.enSauvegarde || plante.serviceEnCours != nil)
                .help("Redémarre tout le serveur, après confirmation")
                if plante.enRedemarrage { ProgressView().controlSize(.small) }
            }
            Toggle("Lancer à l'ouverture de session", isOn: Binding(
                get: { plante.demarrageAuto },
                set: { plante.changerDemarrageAuto($0) }))
            HStack {
                Button("Actualiser") { plante.actualiser() }
                Spacer()
                Button("Quitter") { NSApplication.shared.terminate(nil) }
            }
        }
    }

    // MARK: - Aides d'affichage

    private var couleurStatut: Color {
        switch plante.joignable {
        case .some(true): return plante.alerte ? .orange : .green
        case .some(false): return .red
        case .none: return .gray
        }
    }

    private var texteStatut: String {
        switch plante.joignable {
        case .some(true): return plante.alerte ? "attention" : "en ligne"
        case .some(false): return "injoignable (Tailscale lancé ?)"
        case .none: return "vérification…"
        }
    }

    private func barre(_ titre: String, valeur: Double, detail: String, alerte: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(titre).font(.caption)
                Spacer()
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            ProgressView(value: min(max(valeur, 0), 1)).tint(alerte ? .red : .accentColor)
        }
    }

    private func octets(_ ko: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(ko * 1024), countStyle: .binary)
    }

    private func taille(_ octets: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(octets), countStyle: .binary)
    }

    private func debit(_ octetsParSeconde: Double) -> String {
        taille(octetsParSeconde) + "/s"
    }

    private func duree(_ secondes: Int) -> String {
        let jours = secondes / 86_400
        let heures = (secondes % 86_400) / 3_600
        return jours > 0 ? "\(jours) j \(heures) h" : "\(heures) h \((secondes % 3_600) / 60) min"
    }
}
