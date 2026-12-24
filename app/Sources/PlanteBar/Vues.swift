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
        ("Échecs", "crown", "https://plante.example.ts.net:8443/echecs/"),
    ]

    /// En dessous de ce débit, la courbe n'est pas étirée : le bruit de fond reste plat.
    private static let echelleMinimale = 50.0 * 1024

    var body: some View {
        VStack(spacing: 12) {
            entete
            if plante.enRedemarrage {
                carteAttente
            } else if plante.joignable == false {
                carteInjoignable
            } else {
                if let sante = plante.sante { systeme(sante) }
                reseau
                services
                sites
                deploiement
            }
            if !plante.message.isEmpty { bandeau }
            pied
        }
        .padding(12)
        // Hauteur imposée par le contenu et ancrage en haut : sans ça, la fenêtre garde sa taille
        // précédente quand le contenu rétrécit et le panneau flotte loin sous la barre de menus.
        .frame(width: Self.largeurPanneau, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.fond.ignoresSafeArea())
        .foregroundStyle(Theme.texte)
        .environment(\.colorScheme, .dark)
        .background(GeometryReader { g in AjusteFenetre(taille: g.size) })
        .onAppear {
            plante.actualiser()
            plante.panneauOuvert()
        }
        .onDisappear { plante.panneauFerme() }
    }

    // MARK: - En-tête

    /// Emblème centré, état dessous ; le menu « … » est posé dans le coin pour ne pas décaler l'emblème.
    private var entete: some View {
        VStack(spacing: 7) {
            Image(systemName: "leaf.fill").font(.system(size: 26)).foregroundStyle(.white)
            Pastille(texte: sousTitre, couleur: couleurEtat)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .overlay(alignment: .topTrailing) { menuPlus }
    }

    private var menuPlus: some View {
        Menu {
            Toggle("Lancer à l'ouverture de session", isOn: Binding(
                get: { plante.demarrageAuto },
                set: { plante.changerDemarrageAuto($0) }))
            Divider()
            Button("Redémarrer plante…") { plante.redemarrerServeur() }
                .disabled(plante.joignable != true || plante.enRedemarrage || plante.serviceEnCours != nil)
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
        if plante.enRedemarrage { return Theme.attention }
        switch plante.joignable {
        case .some(true): return plante.alerte ? Theme.attention : Theme.succes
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
            return "En ligne"
        }
    }

    // MARK: - Santé et réseau

    private func systeme(_ s: Sante) -> some View {
        VStack(spacing: 6) {
            TitreSection(titre: "Système") { detail("Allumé depuis \(duree(s.uptime))") }
            Carte {
                VStack(spacing: 4) {
                    Barre(titre: "Processeur", part: (s.temperature ?? 0) / 100,
                          texte: s.temperature.map { "\(Int($0.rounded())) °C" } ?? "–")
                    Barre(titre: "Charge", part: s.partCharge, texte: pourcent(s.partCharge))
                    Barre(titre: "Mémoire", part: s.partMemoire, texte: pourcent(s.partMemoire))
                    Barre(titre: "Disque", part: s.partDisque, texte: pourcent(s.partDisque))
                }
            }
        }
    }

    @ViewBuilder private var reseau: some View {
        if let r = plante.reseau {
            let maxi = max((plante.historiqueRecu + plante.historiqueEnvoye).max() ?? 0, Self.echelleMinimale)
            VStack(spacing: 6) {
                TitreSection(titre: "Réseau") { EmptyView() }
                Carte {
                    VStack(spacing: 8) {
                        HStack {
                            ligneDebit("arrow.down", r.debitRecu, Theme.recu)
                            Spacer()
                            ligneDebit("arrow.up", r.debitEnvoye, Theme.envoye)
                        }
                        ZStack {
                            Courbe(valeurs: plante.historiqueRecu, maximum: maxi, couleur: Theme.recu, remplie: true)
                            Courbe(valeurs: plante.historiqueEnvoye, maximum: maxi, couleur: Theme.envoye)
                        }
                        .frame(height: 28)
                    }
                }
            }
        }
    }

    private func detail(_ texte: String) -> some View {
        Text(texte).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.texteDiscret)
    }

    private func ligneDebit(_ symbole: String, _ valeur: Double, _ couleur: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbole).font(.system(size: 10, weight: .bold)).foregroundStyle(couleur)
            Text(debit(valeur)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
        }
    }

    // MARK: - Services

    /// Repliés, les services tiennent sur le titre (« 3/3 ») ; un service en panne reste toujours visible.
    private var services: some View {
        let enPanne = plante.servicesEnPanne
        let visibles = Plante.services.filter { servicesDeplies || enPanne.contains($0) }
        return VStack(spacing: 6) {
            Button { servicesDeplies.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.texteDiscret)
                        .rotationEffect(.degrees(servicesDeplies ? 90 : 0))
                    TitreSection(titre: "Services") {
                        Text(compteServices)
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(enPanne.isEmpty ? Theme.accent : Theme.danger)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Services, \(compteServices) actifs")
            if !visibles.isEmpty {
                Carte {
                    VStack(spacing: 4) {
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
        }
    }

    private var compteServices: String {
        if plante.etat.isEmpty { return "…" }
        let actifs = Plante.services.filter { plante.etat[$0] == "active" }.count
        return "\(actifs)/\(Plante.services.count)"
    }

    // MARK: - Sites

    private var sites: some View {
        VStack(spacing: 6) {
            TitreSection(titre: "Sites") { EmptyView() }
            HStack(spacing: 6) {
                ForEach(raccourcis, id: \.titre) { r in
                    Tuile(titre: r.titre, symbole: r.symbole) { plante.ouvrir(r.adresse) }
                }
            }
        }
    }

    // MARK: - Mise à jour du serveur

    private var deploiement: some View {
        Carte {
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Mise à jour").font(.system(size: 12, weight: .semibold))
                    Text("Depuis GitHub (main)")
                        .font(.system(size: 10)).foregroundStyle(Theme.texteDiscret).lineLimit(1)
                }
                Spacer()
                if plante.enDeploiement {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Déployer") { plante.deployer() }
                        .buttonStyle(StylePrincipal())
                        .disabled(plante.joignable != true || plante.serviceEnCours != nil)
                }
            }
        }
    }

    // MARK: - États particuliers

    private var carteInjoignable: some View {
        Carte {
            VStack(spacing: 8) {
                Image(systemName: "wifi.exclamationmark").font(.system(size: 22)).foregroundStyle(Theme.danger)
                Text("plante ne répond pas").font(.system(size: 13, weight: .semibold))
                Text("Vérifie que Tailscale est lancé sur ce Mac, ou que plante est allumé.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.texteDiscret)
                    .multilineTextAlignment(.center)
                if !plante.detailInjoignable.isEmpty {
                    Text(plante.detailInjoignable)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.texteDiscret)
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
                Text("plante redémarre…").font(.system(size: 13, weight: .semibold))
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
        .background(Theme.surfaceHaute, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var occupe: Bool {
        plante.enDeploiement || plante.enRedemarrage || plante.serviceEnCours != nil
    }

    private var pied: some View {
        VStack(spacing: 8) {
            BoutonPied(titre: "Architecture", symbole: "square.stack.3d.up") { FenetreArchitecture.ouvrir() }
            HStack(spacing: 8) {
                BoutonPied(titre: plante.enActualisation ? "Lecture…" : "Actualiser", symbole: "arrow.clockwise") {
                    plante.actualiser()
                }
                // Quitter en plein déploiement ou redémarrage ferait perdre le suivi et le résultat.
                BoutonPied(titre: "Quitter", symbole: "power") { NSApplication.shared.terminate(nil) }
                    .disabled(occupe)
                    .opacity(occupe ? 0.4 : 1)
            }
        }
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
