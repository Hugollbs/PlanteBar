import SwiftUI

struct PanneauView: View {
    @ObservedObject var plante: Plante
    @State private var servicesDeplies = false

    private static let adresseCV = URL(string: "https://plante.example.ts.net:8443/cv-modulaire/")!
    private static let largeurPanneau: CGFloat = 300

    private let raccourcis: [(titre: String, symbole: String, adresse: String)] = [
        ("Project", "checklist", "https://plante.example.ts.net"),
        ("Portfolio", "person.crop.square", "https://plante.example.ts.net:8443"),
        ("CV", "doc.text", adresseCV.absoluteString),
    ]

    /// En dessous de ce débit, la courbe n'est pas étirée : le bruit de fond reste plat.
    private static let echelleMinimale = 50.0 * 1024

    var body: some View {
        VStack(spacing: 10) {
            entete
            if plante.enRedemarrage {
                carteAttente
            } else if plante.joignable == false {
                carteInjoignable
            } else {
                if let sante = plante.sante { jauges(sante) }
                reseau
                services
                HStack(spacing: 8) {
                    ForEach(raccourcis, id: \.titre) { r in
                        Tuile(titre: r.titre, symbole: r.symbole) { plante.ouvrir(r.adresse) }
                    }
                }
                sauvegarde
                deploiement
            }
            if !plante.message.isEmpty { bandeau }
        }
        .padding(12)
        // Hauteur imposée par le contenu et ancrage en haut : sans ça, la fenêtre garde sa taille
        // précédente quand le contenu rétrécit et le panneau flotte loin sous la barre de menus.
        .frame(width: Self.largeurPanneau, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.fond.ignoresSafeArea())
        .foregroundStyle(Theme.texte)
        .background(GeometryReader { g in AjusteFenetre(taille: g.size) })
        .onAppear {
            plante.actualiser()
            plante.panneauOuvert()
        }
        .onDisappear { plante.panneauFerme() }
    }

    // MARK: - En-tête

    private var entete: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(couleurEtat.opacity(0.16))
                Image(systemName: "leaf.fill").font(.system(size: 15)).foregroundStyle(couleurEtat)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("plante").font(Theme.titre(17))
                Text(sousTitre).font(.system(size: 11)).foregroundStyle(Theme.texteDiscret).lineLimit(1)
            }
            Spacer()
            BoutonIcone(symbole: "arrow.clockwise", aide: "Actualiser", tourne: plante.enActualisation) {
                plante.actualiser()
            }
            menuPlus
        }
    }

    private var menuPlus: some View {
        Menu {
            Toggle("Lancer à l'ouverture de session", isOn: Binding(
                get: { plante.demarrageAuto },
                set: { plante.changerDemarrageAuto($0) }))
            Button("Ouvrir le dossier des sauvegardes") {
                NSWorkspace.shared.open(plante.dossierSauvegardes)
            }
            Divider()
            Button("Redémarrer plante…") { plante.redemarrerServeur() }
                .disabled(plante.joignable != true || plante.enRedemarrage
                          || plante.enSauvegarde || plante.serviceEnCours != nil)
            Divider()
            Button("Quitter PlanteBar") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 26)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Plus d'options")
    }

    private var couleurEtat: Color {
        if plante.enRedemarrage { return Theme.accent }
        switch plante.joignable {
        case .some(true): return plante.alerte ? Theme.accent : Theme.succes
        case .some(false): return Theme.danger
        case .none: return .gray
        }
    }

    private var sousTitre: String {
        if plante.enRedemarrage { return "Redémarrage en cours…" }
        switch plante.joignable {
        case .none: return "Connexion…"
        case .some(false): return "Injoignable"
        case .some(true):
            let enPanne = plante.servicesEnPanne.count
            if enPanne > 0 { return enPanne == 1 ? "1 service arrêté" : "\(enPanne) services arrêtés" }
            if plante.alerte { return "À surveiller" }
            if let s = plante.sante { return "En ligne · depuis \(duree(s.uptime))" }
            return "En ligne"
        }
    }

    // MARK: - Santé et réseau

    private func jauges(_ s: Sante) -> some View {
        Carte {
            HStack(spacing: 0) {
                Jauge(titre: "Processeur", part: (s.temperature ?? 0) / 100,
                      texte: s.temperature.map { "\(Int($0.rounded()))°" } ?? "–")
                Jauge(titre: "Charge", part: s.partCharge, texte: pourcent(s.partCharge))
                Jauge(titre: "Mémoire", part: s.partMemoire, texte: pourcent(s.partMemoire))
                Jauge(titre: "Disque", part: s.partDisque, texte: pourcent(s.partDisque))
            }
        }
    }

    @ViewBuilder private var reseau: some View {
        if let r = plante.reseau {
            let maxi = max((plante.historiqueRecu + plante.historiqueEnvoye).max() ?? 0, Self.echelleMinimale)
            Carte {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            ligneDebit("arrow.down", r.debitRecu, Theme.recu)
                            ligneDebit("arrow.up", r.debitEnvoye, Theme.envoye)
                        }
                        Spacer(minLength: 12)
                        ZStack {
                            Courbe(valeurs: plante.historiqueRecu, maximum: maxi, couleur: Theme.recu, remplie: true)
                            Courbe(valeurs: plante.historiqueEnvoye, maximum: maxi, couleur: Theme.envoye)
                        }
                        .frame(width: 130, height: 34)
                    }
                    if let g = plante.git, let date = g.derniereEcriture {
                        Text("Dernier échange git : \(g.dernierDepot), \(Format.relatif(date))")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.texteDiscret)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private func ligneDebit(_ symbole: String, _ valeur: Double, _ couleur: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbole).font(.system(size: 10, weight: .bold)).foregroundStyle(couleur)
            Text(debit(valeur)).font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit()
        }
    }

    // MARK: - Services

    private var services: some View {
        let enPanne = plante.servicesEnPanne
        let visibles = Plante.services.filter { servicesDeplies || enPanne.contains($0) }
        return Carte {
            VStack(alignment: .leading, spacing: 6) {
                Button { servicesDeplies.toggle() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: enPanne.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(enPanne.isEmpty ? Theme.succes : Theme.danger)
                        Text(resumeServices(enPanne)).font(.system(size: 12, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.texteDiscret.opacity(0.7))
                            .rotationEffect(.degrees(servicesDeplies ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                ForEach(visibles, id: \.self) { nom in
                    LigneService(nom: nom,
                                 etat: plante.etat[nom],
                                 enCours: plante.serviceEnCours == nom,
                                 actif: plante.joignable == true && plante.serviceEnCours == nil) {
                        plante.redemarrer(nom)
                    }
                }
            }
        }
    }

    private func resumeServices(_ enPanne: [String]) -> String {
        if plante.etat.isEmpty { return "Services…" }
        if enPanne.isEmpty { return "\(plante.etat.values.filter { $0 == "active" }.count) services actifs" }
        return enPanne.count == 1 ? "1 service arrêté" : "\(enPanne.count) services arrêtés"
    }

    // MARK: - Sauvegarde

    private var sauvegarde: some View {
        Carte {
            HStack(spacing: 10) {
                Image(systemName: "externaldrive.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Sauvegarde").font(.system(size: 12, weight: .medium))
                    Text(texteSauvegarde).font(.system(size: 10)).foregroundStyle(Theme.texteDiscret).lineLimit(1)
                }
                Spacer()
                if plante.enSauvegarde {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Sauvegarder") { plante.sauvegarder() }
                        .buttonStyle(StylePrincipal())
                        .disabled(plante.joignable != true)
                }
            }
        }
    }

    // MARK: - Mise à jour du serveur

    private var deploiement: some View {
        Carte {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Mise à jour").font(.system(size: 12, weight: .medium))
                    Text("Plante tire main (GitHub) et l'applique")
                        .font(.system(size: 10)).foregroundStyle(Theme.texteDiscret).lineLimit(1)
                }
                Spacer()
                if plante.enDeploiement {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Déployer") { plante.deployer() }
                        .buttonStyle(StylePrincipal())
                        .disabled(plante.joignable != true || plante.enSauvegarde || plante.serviceEnCours != nil)
                }
            }
        }
    }

    private var texteSauvegarde: String {
        var morceaux: [String] = []
        if let date = plante.derniereSauvegarde {
            morceaux.append(Format.relatif(date))
        } else {
            morceaux.append("Jamais sauvegardé")
        }
        return morceaux.joined(separator: " · ")
    }

    // MARK: - États particuliers

    private var carteInjoignable: some View {
        Carte {
            VStack(spacing: 8) {
                Image(systemName: "wifi.exclamationmark").font(.system(size: 22)).foregroundStyle(Theme.accent)
                Text("plante ne répond pas").font(Theme.titre(14))
                Text("Vérifie que Tailscale est lancé sur ce Mac, ou que plante est allumé.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.texteDiscret)
                    .multilineTextAlignment(.center)
                if !plante.detailInjoignable.isEmpty {
                    Text(plante.detailInjoignable)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.texteDiscret.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                }
                Button("Réessayer") { plante.actualiser() }.buttonStyle(StylePrincipal())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }

    private var carteAttente: some View {
        Carte {
            VStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("plante redémarre…").font(Theme.titre(14))
                Text("Il revient en général en 1 à 2 minutes.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.texteDiscret)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }

    private var bandeau: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle.fill").foregroundStyle(Theme.texteDiscret)
            Text(plante.message).font(.system(size: 11)).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Theme.surfaceSurvol, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Mise en forme

    private func pourcent(_ part: Double) -> String { "\(Int((part * 100).rounded()))%" }

    private func debit(_ octetsParSeconde: Double) -> String { Format.taille(octetsParSeconde) + "/s" }

    private func duree(_ secondes: Int) -> String {
        let jours = secondes / 86_400
        let heures = (secondes % 86_400) / 3_600
        return jours > 0 ? "\(jours) j \(heures) h" : "\(heures) h \((secondes % 3_600) / 60) min"
    }
}
