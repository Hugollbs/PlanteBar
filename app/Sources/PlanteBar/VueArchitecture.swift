import AppKit
import SwiftUI

/// Fenêtre du schéma. Gérée avec AppKit et non une scène SwiftUI `Window` : une app de barre de menus
/// n'a pas de fenêtre au lancement, et on ne veut l'ouvrir que sur demande.
@MainActor
enum FenetreArchitecture {
    private static let taille = NSSize(width: 1340, height: 700)
    private static let tailleMinimale = NSSize(width: 860, height: 520)
    private static var fenetre: NSWindow?
    private static let chargeur = ChargeurArchitecture()

    static func ouvrir() {
        let f = fenetre ?? creer()
        fenetre = f
        f.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)   // sinon la fenêtre s'ouvre derrière l'app active
        // Ici et non dans un `.task` de la vue, qui ne repart pas quand on rouvre la même fenêtre.
        Task { await chargeur.charger() }
    }

    private static func creer() -> NSWindow {
        let f = NSWindow(contentRect: NSRect(origin: .zero, size: taille),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        f.title = "Architecture de plante"
        f.appearance = NSAppearance(named: .darkAqua)
        f.isReleasedWhenClosed = false   // réutilisée à la prochaine ouverture
        let hote = NSHostingView(rootView: VueArchitecture(chargeur: chargeur))
        hote.sizingOptions = []          // la taille vient de la fenêtre, pas du contenu
        f.contentView = hote
        f.contentMinSize = tailleMinimale
        f.center()
        return f
    }
}

struct VueArchitecture: View {
    @ObservedObject var chargeur: ChargeurArchitecture
    @State var onglet = Onglet.ensemble

    enum Onglet: String, CaseIterable {
        case ensemble = "Vue d'ensemble"
        case connexions = "Connexions"
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Affichage", selection: $onglet) {
                ForEach(Onglet.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) { Theme.filet.frame(height: 1) }

            if onglet == .connexions, let architecture = chargeur.avecConnexions {
                SchemaConnexions(architecture: architecture)
            } else if onglet == .ensemble, let architecture = chargeur.architecture {
                SchemaArchitecture(architecture: architecture)
            } else {
                Text(chargeur.origine.isEmpty ? "Chargement…" : chargeur.origine)
                    .foregroundStyle(Theme.texteDiscret)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            pied
        }
        .background(Theme.fond)
        .foregroundStyle(Theme.texte)
        .environment(\.colorScheme, .dark)
    }

    private var pied: some View {
        HStack(spacing: 12) {
            if onglet == .ensemble {
                LegendeAcces(acces: .public)
                LegendeAcces(acces: .prive)
            } else if chargeur.connexionsPasDeployees {
                Text("Connexions lues dans la copie de l'app : pas encore déployées sur plante")
            }
            Spacer()
            if let date = chargeur.architecture?.misAJour { Text("Schéma du \(date)") }
            Text(chargeur.enChargement ? "Lecture sur plante…" : chargeur.origine)
            Button { Task { await chargeur.charger() } } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.plain)
                .disabled(chargeur.enChargement)
                .help("Relire le schéma sur plante")
                .accessibilityLabel("Relire le schéma")
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.texteDiscret)
        .padding(.horizontal, 20)
        .frame(height: 34)
        .overlay(alignment: .top) { Theme.filet.frame(height: 1) }
    }
}

/// Élément expliqué dans le volet de droite, partagé par les deux onglets.
struct Choix {
    /// Zone ou bloc expliqué. Il reste affiché quand la souris sort, pour pouvoir lire et cliquer.
    var actif: String?
    /// Un clic fige l'explication : le survol des autres blocs ne la change plus.
    private(set) var epingle: String?

    init(actif: String? = nil) { self.actif = actif }

    mutating func survoler(_ id: String, dans architecture: Architecture) {
        // Après une relecture du schéma, le bloc figé peut ne plus exister.
        if !architecture.blocs.contains(where: { $0.id == epingle }) { actif = id }
    }

    mutating func basculerEpingle(_ id: String) {
        epingle = epingle == id ? nil : id
        actif = id
    }
}

struct TexteExplication: View {
    let titre: String
    let corps: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titre).font(.system(size: 17, weight: .bold))
            Text(corps).font(.system(size: 13)).lineSpacing(3)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Le schéma (zones empilées) à gauche, l'explication de l'élément survolé à droite.
struct SchemaArchitecture: View {
    let architecture: Architecture
    @State var choix = Choix()

    static let largeurExplication: CGFloat = 300

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(architecture.zones) { zone in ligne(zone) }
                }
                .padding(20)
            }
            Theme.filet.frame(width: 1)
            ScrollView { explication.padding(20) }
                .frame(width: Self.largeurExplication)
        }
    }

    // MARK: - Schéma

    private func ligne(_ zone: Architecture.Zone) -> some View {
        Carte {
            HStack(alignment: .top, spacing: 12) {
                Text(zone.titre)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(choix.actif == zone.id ? Theme.texte : Theme.texteDiscret)
                    .padding(.top, 8)
                    .frame(width: 84, alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .contentShape(Rectangle())
                    // Seule la colonne du titre explique la zone : si toute la carte réagissait, son survol
                    // et celui d'un bloc arriveraient ensemble, dans un ordre non garanti.
                    .onHover { if $0 { choix.survoler(zone.id, dans: architecture) } }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 172), spacing: 8)], spacing: 8) {
                    ForEach(zone.blocs) { bloc in
                        TuileBloc(bloc: bloc,
                                  choisi: choix.actif == bloc.id,
                                  attenue: estAttenue(bloc.id),
                                  epingle: choix.epingle == bloc.id) { choix.basculerEpingle(bloc.id) }
                            .onHover { if $0 { choix.survoler(bloc.id, dans: architecture) } }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)   // le titre prend la hauteur de la grille, pas plus
        }
    }

    /// Seuls le bloc choisi et ses voisins restent allumés ; une zone choisie n'éteint rien.
    private func estAttenue(_ id: String) -> Bool {
        guard let bloc = blocActif else { return false }
        return id != bloc.id && !architecture.voisins(de: bloc.id).contains { $0.id == id }
    }

    private var blocActif: Architecture.Bloc? { architecture.blocs.first { $0.id == choix.actif } }

    // MARK: - Explication

    @ViewBuilder private var explication: some View {
        if let bloc = blocActif {
            explicationBloc(bloc)
        } else if let zone = architecture.zones.first(where: { $0.id == choix.actif }) {
            TexteExplication(titre: zone.titre, corps: zone.explication)
        } else {
            TexteExplication(titre: "Architecture de plante",
                  corps: "Survole le nom d'une zone ou un bloc pour savoir à quoi il sert. Les blocs qui lui sont "
                    + "liés restent allumés. Clique sur un bloc pour figer son explication.")
        }
    }

    private func explicationBloc(_ bloc: Architecture.Bloc) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            TexteExplication(titre: bloc.nom, corps: bloc.explication)
            if let acces = bloc.acces { LegendeAcces(acces: acces).font(.system(size: 12)) }
            ForEach(bloc.details, id: \.titre) { detail in
                VStack(alignment: .leading, spacing: 2) {
                    Text(detail.titre).font(.system(size: 11)).foregroundStyle(Theme.texteDiscret)
                    Text(detail.valeur).font(.system(size: 12.5)).textSelection(.enabled)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            let voisins = architecture.voisins(de: bloc.id)
            if !voisins.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lié à").font(.system(size: 11)).foregroundStyle(Theme.texteDiscret)
                    Text(voisins.map(\.nom).joined(separator: ", ")).font(.system(size: 12.5))
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if let adresse = bloc.adresse, let url = URL(string: adresse) {
                Button("Ouvrir") { NSWorkspace.shared.open(url) }
                    .buttonStyle(StylePrincipal())
                    .help(adresse)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TuileBloc: View {
    let bloc: Architecture.Bloc
    let choisi: Bool
    let attenue: Bool
    let epingle: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: bloc.symbole)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(bloc.nom).font(.system(size: 12, weight: .semibold))
                    Text(bloc.resume).font(.system(size: 10.5)).foregroundStyle(Theme.texteDiscret)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if epingle {
                    Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Theme.texteDiscret)
                } else if let acces = bloc.acces {
                    Image(systemName: acces.symbole).font(.system(size: 9)).foregroundStyle(acces.couleur)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surfaceHaute))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(choisi ? Theme.accent : Theme.filet, lineWidth: choisi ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(attenue ? 0.3 : 1)
        .animation(.easeOut(duration: 0.12), value: attenue)
        .accessibilityLabel("\(bloc.nom), \(bloc.resume)")
        .accessibilityHint(bloc.explication)
    }
}

private struct LegendeAcces: View {
    let acces: Architecture.Acces

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: acces.symbole).foregroundStyle(acces.couleur)
            Text(acces.nom)
        }
    }
}

private extension Architecture.Acces {
    var nom: String { self == .public ? "Public" : "Privé" }
    var symbole: String { self == .public ? "globe" : "lock.fill" }
    var couleur: Color { self == .public ? Theme.attention : Theme.succes }
}
