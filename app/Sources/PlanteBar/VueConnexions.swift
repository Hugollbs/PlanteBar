import SwiftUI

/// Place les blocs en colonnes (une par zone) et calcule les extrémités des flèches.
/// Sans SwiftUI dans les calculs, pour pouvoir les tester.
struct Disposition {
    struct Trace {
        let connexion: Architecture.Connexion
        let depart: CGPoint
        let arrivee: CGPoint
        /// Hauteur de passage dans chaque colonne traversée, entre deux blocs, dans l'ordre du trajet.
        let passages: [Passage]
        /// Sens horizontal de la flèche à chaque bout : +1 vers la droite, -1 vers la gauche.
        let sortie: CGFloat
        let entree: CGFloat
    }

    struct Passage {
        let xEntree: CGFloat
        let xSortie: CGFloat
        let y: CGFloat
    }

    static let tailleBloc = CGSize(width: 156, height: 38)
    static let hauteurTitre: CGFloat = 30
    /// En dessous, les flèches ne se distinguent plus : la vue défile au lieu de rétrécir.
    static let tailleMinimale = CGSize(width: 940, height: 480)
    private static let ecartFleches: CGFloat = 6
    private static let ecartPassages: CGFloat = 5
    private static let passes = 8

    let colonnes: [[String]]
    private let largeur: CGFloat
    private(set) var cadres: [String: CGRect] = [:]
    private(set) var traces: [Trace] = []

    init(_ architecture: Architecture, taille: CGSize) {
        let connexions = architecture.connexions ?? []
        largeur = taille.width
        colonnes = Self.ordonner(architecture.zonesEnColonnes.map { $0.blocs.map(\.id) }, connexions)
        placerBlocs(dans: taille)
        tracer(connexions)
    }

    func centre(colonne: Int) -> CGFloat {
        let pas = (largeur - Self.tailleBloc.width) / CGFloat(max(colonnes.count - 1, 1))
        return Self.tailleBloc.width / 2 + CGFloat(colonne) * pas
    }

    /// Méthode du barycentre : chaque bloc se rapproche de la hauteur moyenne de ses voisins, plusieurs
    /// fois de suite. C'est une heuristique : elle réduit les croisements sans garantir le minimum.
    static func ordonner(_ depart: [[String]], _ connexions: [Architecture.Connexion]) -> [[String]] {
        var voisins: [String: [String]] = [:]
        for c in connexions {
            voisins[c.de, default: []].append(c.vers)
            voisins[c.vers, default: []].append(c.de)
        }
        var colonnes = depart
        for _ in 0..<passes {
            for i in colonnes.indices {
                var hauteur: [String: Double] = [:]
                for colonne in colonnes {
                    for (rang, id) in colonne.enumerated() {
                        hauteur[id] = (Double(rang) + 0.5) / Double(colonne.count)
                    }
                }
                let cible = colonnes[i].enumerated().map { rang, id in
                    let autres = (voisins[id] ?? []).compactMap { hauteur[$0] }
                    let moyenne = autres.isEmpty ? hauteur[id]! : autres.reduce(0, +) / Double(autres.count)
                    return (id: id, moyenne: moyenne, rang: rang)
                }
                // À égalité, on garde l'ordre précédent : le schéma ne change pas d'une ouverture à l'autre.
                colonnes[i] = cible.sorted { ($0.moyenne, $0.rang) < ($1.moyenne, $1.rang) }.map(\.id)
            }
        }
        return colonnes
    }

    private mutating func placerBlocs(dans taille: CGSize) {
        let hauteurUtile = taille.height - Self.hauteurTitre
        for (i, colonne) in colonnes.enumerated() {
            let pas = hauteurUtile / CGFloat(max(colonne.count, 1))
            for (rang, id) in colonne.enumerated() {
                let y = Self.hauteurTitre + (CGFloat(rang) + 0.5) * pas
                cadres[id] = CGRect(x: centre(colonne: i) - Self.tailleBloc.width / 2,
                                    y: y - Self.tailleBloc.height / 2,
                                    width: Self.tailleBloc.width, height: Self.tailleBloc.height)
            }
        }
    }

    /// Une flèche qui saute des colonnes passe dans l'intervalle entre deux blocs le plus proche de sa ligne
    /// droite : cachée derrière un bloc, elle semblerait y mener.
    private func passages(_ connexions: [Architecture.Connexion]) -> [[Passage]] {
        struct Intervalle: Hashable { let colonne: Int; let rang: Int }
        var rangColonne: [String: Int] = [:]
        for (i, colonne) in colonnes.enumerated() { for id in colonne { rangColonne[id] = i } }

        var resultat = [[Passage]](repeating: [], count: connexions.count)
        var occupants: [Intervalle: [(index: Int, position: Int, ideal: CGFloat)]] = [:]
        for (index, c) in connexions.enumerated() {
            guard let i = rangColonne[c.de], let j = rangColonne[c.vers], abs(j - i) > 1,
                  let a = cadres[c.de], let b = cadres[c.vers] else { continue }
            let sens = j > i ? 1 : -1
            for (position, colonne) in stride(from: i + sens, to: j, by: sens).enumerated() {
                let ideal = a.midY + (b.midY - a.midY) * CGFloat(abs(colonne - i)) / CGFloat(abs(j - i))
                let hauteurs = hauteursLibres(colonne)
                let rang = hauteurs.indices.min { abs(hauteurs[$0] - ideal) < abs(hauteurs[$1] - ideal) } ?? 0
                occupants[Intervalle(colonne: colonne, rang: rang), default: []].append((index, position, ideal))
                let gauche = centre(colonne: colonne) - Self.tailleBloc.width / 2
                let droite = gauche + Self.tailleBloc.width
                resultat[index].append(Passage(xEntree: sens > 0 ? gauche : droite,
                                               xSortie: sens > 0 ? droite : gauche, y: hauteurs[rang]))
            }
        }
        // Plusieurs flèches dans le même intervalle : on les écarte, sans changer leur ordre vertical.
        for groupe in occupants.values {
            for (rang, o) in groupe.sorted(by: { ($0.ideal, $0.index) < ($1.ideal, $1.index) }).enumerated() {
                let p = resultat[o.index][o.position]
                let decalage = (CGFloat(rang) - CGFloat(groupe.count - 1) / 2) * Self.ecartPassages
                resultat[o.index][o.position] = Passage(xEntree: p.xEntree, xSortie: p.xSortie, y: p.y + decalage)
            }
        }
        return resultat
    }

    /// Milieu de chaque intervalle entre deux blocs voisins d'une colonne, plus un au-dessus et un en dessous.
    private func hauteursLibres(_ colonne: Int) -> [CGFloat] {
        let blocs = colonnes[colonne].compactMap { cadres[$0] }
        guard let premier = blocs.first, let dernier = blocs.last else {
            return [Self.hauteurTitre + Self.tailleBloc.height]   // zone vide : la voie est libre
        }
        let marge: CGFloat = 12
        return [premier.minY - marge] + zip(blocs, blocs.dropFirst()).map { ($0.maxY + $1.minY) / 2 }
            + [dernier.maxY + marge]
    }

    /// Une flèche part du côté du bloc qui regarde l'autre bout. Sur un même côté, les flèches sont
    /// espacées et triées selon la hauteur où elles vont, pour ne pas se superposer.
    private mutating func tracer(_ connexions: [Architecture.Connexion]) {
        struct Cote: Hashable { let bloc: String; let sens: CGFloat }
        let trajets = passages(connexions)
        var parCote: [Cote: [(index: Int, depart: Bool, versY: CGFloat)]] = [:]
        var sens: [Int: (sortie: CGFloat, entree: CGFloat)] = [:]
        for (index, c) in connexions.enumerated() {
            guard let a = cadres[c.de], let b = cadres[c.vers] else { continue }
            // Même colonne : la flèche boucle d'un seul côté, à gauche pour la dernière (à droite, elle
            // sortirait du cadre).
            let memeColonne = a.midX == b.midX
            let boucle: CGFloat = colonnes.count > 1 && colonnes.last?.contains(c.de) == true ? -1 : 1
            let sortie: CGFloat = memeColonne ? boucle : (b.midX > a.midX ? 1 : -1)
            let coteArrivee: CGFloat = memeColonne ? boucle : -sortie
            sens[index] = (sortie, -coteArrivee)
            parCote[Cote(bloc: c.de, sens: sortie), default: []]
                .append((index, true, trajets[index].first?.y ?? b.midY))
            parCote[Cote(bloc: c.vers, sens: coteArrivee), default: []]
                .append((index, false, trajets[index].last?.y ?? a.midY))
        }
        var departs: [Int: CGPoint] = [:]
        var arrivees: [Int: CGPoint] = [:]
        for (cote, fleches) in parCote {
            guard let cadre = cadres[cote.bloc] else { continue }
            let ecart = min(Self.ecartFleches, (cadre.height - 8) / CGFloat(fleches.count))
            for (rang, f) in fleches.sorted(by: { ($0.versY, $0.index) < ($1.versY, $1.index) }).enumerated() {
                let point = CGPoint(x: cote.sens > 0 ? cadre.maxX : cadre.minX,
                                    y: cadre.midY + (CGFloat(rang) - CGFloat(fleches.count - 1) / 2) * ecart)
                if f.depart { departs[f.index] = point } else { arrivees[f.index] = point }
            }
        }
        traces = connexions.indices.compactMap { i in
            guard let depart = departs[i], let arrivee = arrivees[i], let s = sens[i] else { return nil }
            return Trace(connexion: connexions[i], depart: depart, arrivee: arrivee, passages: trajets[i],
                         sortie: s.sortie, entree: s.entree)
        }
    }
}

/// Onglet « Connexions » : tous les blocs, reliés par des flèches colorées selon leur rôle.
struct SchemaConnexions: View {
    let architecture: Architecture
    @State var choix = Choix()
    @State private var masques: Set<Architecture.TypeConnexion> = []

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                filtres
                GeometryReader { g in
                    let taille = CGSize(width: max(g.size.width - 40, Disposition.tailleMinimale.width),
                                        height: max(g.size.height - 20, Disposition.tailleMinimale.height))
                    ScrollView([.horizontal, .vertical]) {
                        graphe(Disposition(architecture, taille: taille), taille)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 20)
                    }
                }
            }
            Theme.filet.frame(width: 1)
            ScrollView { explication.padding(20) }
                .frame(width: SchemaArchitecture.largeurExplication)
        }
    }

    // MARK: - Filtres

    private var filtres: some View {
        HStack(spacing: 8) {
            ForEach(Architecture.TypeConnexion.allCases, id: \.self) { type in
                let visible = !masques.contains(type)
                Button {
                    if visible { masques.insert(type) } else { masques.remove(type) }
                } label: {
                    HStack(spacing: 6) {
                        TraitLegende(type: type)
                        Text(type.nom).font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.filet, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(visible ? 1 : 0.4)
                .help(visible ? "Masquer : \(type.nom)" : "Afficher : \(type.nom)")
                .accessibilityValue(visible ? "affiché" : "masqué")
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Graphe

    private func graphe(_ disposition: Disposition, _ taille: CGSize) -> some View {
        let traces = disposition.traces.filter { !masques.contains($0.connexion.type) }
        return ZStack(alignment: .topLeading) {
            Canvas { contexte, _ in
                // Les flèches allumées en dernier, pour passer au-dessus des autres.
                for trace in traces where !estAllumee(trace.connexion) { dessiner(trace, contexte, opacite: 0.07) }
                for trace in traces where estAllumee(trace.connexion) {
                    dessiner(trace, contexte, opacite: blocActif == nil ? 0.6 : 1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { choix = Choix() }   // un clic dans le vide rallume tout
            .accessibilityHidden(true)   // les mêmes liens sont écrits dans le volet de droite
            ForEach(Array(architecture.zonesEnColonnes.enumerated()), id: \.element.id) { i, zone in
                Text(zone.titre)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.texteDiscret)
                    .position(x: disposition.centre(colonne: i), y: 10)
            }
            ForEach(architecture.blocs) { bloc in
                if let cadre = disposition.cadres[bloc.id] {
                    NoeudBloc(bloc: bloc,
                              choisi: choix.actif == bloc.id,
                              attenue: estAttenue(bloc.id),
                              epingle: choix.epingle == bloc.id) { choix.basculerEpingle(bloc.id) }
                        .frame(width: cadre.width, height: cadre.height)
                        .onHover { if $0 { choix.survoler(bloc.id, dans: architecture) } }
                        .position(x: cadre.midX, y: cadre.midY)
                }
            }
        }
        .frame(width: taille.width, height: taille.height)
    }

    private func dessiner(_ trace: Disposition.Trace, _ contexte: GraphicsContext, opacite: Double) {
        let pointe: CGFloat = 6
        let fin = CGPoint(x: trace.arrivee.x - trace.entree * pointe, y: trace.arrivee.y)
        var ligne = Path()
        ligne.move(to: trace.depart)
        for passage in trace.passages {
            courber(&ligne, vers: CGPoint(x: passage.xEntree, y: passage.y), trace.sortie, trace.sortie)
            ligne.addLine(to: CGPoint(x: passage.xSortie, y: passage.y))
        }
        courber(&ligne, vers: fin, trace.sortie, trace.entree)
        var triangle = Path()
        triangle.move(to: trace.arrivee)
        triangle.addLine(to: CGPoint(x: fin.x, y: fin.y - 3.5))
        triangle.addLine(to: CGPoint(x: fin.x, y: fin.y + 3.5))
        triangle.closeSubpath()
        let couleur = trace.connexion.type.couleur.opacity(opacite)
        contexte.stroke(ligne, with: .color(couleur), style: trace.connexion.type.trait)
        contexte.fill(triangle, with: .color(couleur))
    }

    /// Courbe en S : elle part et arrive à l'horizontale, dans les sens donnés (+1 droite, -1 gauche).
    private func courber(_ ligne: inout Path, vers fin: CGPoint, _ sortie: CGFloat, _ entree: CGFloat) {
        let debut = ligne.currentPoint ?? fin
        // Boucle dans une même colonne : plus elle est longue, plus elle s'écarte, pour ne pas se superposer.
        let courbure = sortie == entree ? max(24, abs(fin.x - debut.x) * 0.5)
                                        : min(20 + abs(fin.y - debut.y) * 0.1, 50)
        ligne.addCurve(to: fin,
                       control1: CGPoint(x: debut.x + sortie * courbure, y: debut.y),
                       control2: CGPoint(x: fin.x - entree * courbure, y: fin.y))
    }

    // MARK: - Sélection

    private var blocActif: Architecture.Bloc? { architecture.blocs.first { $0.id == choix.actif } }

    /// Connexions visibles du bloc choisi.
    private var connexionsActives: [Architecture.Connexion] {
        (architecture.connexions ?? []).filter {
            !masques.contains($0.type) && ($0.de == choix.actif || $0.vers == choix.actif)
        }
    }

    private func estAllumee(_ c: Architecture.Connexion) -> Bool {
        blocActif == nil || c.de == choix.actif || c.vers == choix.actif
    }

    private func estAttenue(_ id: String) -> Bool {
        guard blocActif != nil, id != choix.actif else { return false }
        return !connexionsActives.contains { $0.de == id || $0.vers == id }
    }

    // MARK: - Explication

    @ViewBuilder private var explication: some View {
        if let bloc = blocActif {
            VStack(alignment: .leading, spacing: 20) {
                TexteExplication(titre: bloc.nom, corps: bloc.explication)
                liste("Reçoit de", connexionsActives.filter { $0.vers == bloc.id }) { $0.de }
                liste("Agit sur", connexionsActives.filter { $0.de == bloc.id }) { $0.vers }
            }
        } else {
            TexteExplication(titre: "Connexions",
                             corps: "Chaque flèche va de celui qui agit vers celui qui reçoit. Survole un bloc "
                                + "pour n'allumer que ses connexions, clique pour figer, clique dans le "
                                + "vide pour tout rallumer. Les boutons du haut masquent un type de lien.")
        }
    }

    @ViewBuilder private func liste(_ titre: String, _ connexions: [Architecture.Connexion],
                                    autre: @escaping (Architecture.Connexion) -> String) -> some View {
        if !connexions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(titre).font(.system(size: 11)).foregroundStyle(Theme.texteDiscret)
                ForEach(Array(connexions.enumerated()), id: \.offset) { _, c in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            TraitLegende(type: c.type)
                            Text(nom(autre(c))).font(.system(size: 12.5, weight: .semibold))
                        }
                        Text(c.texte).font(.system(size: 12)).foregroundStyle(Theme.texteDiscret)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func nom(_ id: String) -> String { architecture.blocs.first { $0.id == id }?.nom ?? id }
}

/// Bloc compact : l'icône et le nom seulement, le reste est dans le volet de droite.
private struct NoeudBloc: View {
    let bloc: Architecture.Bloc
    let choisi: Bool
    let attenue: Bool
    let epingle: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: epingle ? "pin.fill" : bloc.symbole)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 18)
                Text(bloc.nom).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(maxHeight: .infinity)
            .opacity(attenue ? 0.3 : 1)
            // Fond opaque même atténué : les flèches passent derrière, pas à travers le texte.
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(attenue ? Theme.surface : Theme.surfaceHaute))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(choisi ? Theme.accent : Theme.filet, lineWidth: choisi ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(bloc.nom)
        .accessibilityHint(bloc.explication)
    }
}

private struct TraitLegende: View {
    let type: Architecture.TypeConnexion

    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: 4))
            p.addLine(to: CGPoint(x: 18, y: 4))
        }
        .stroke(type.couleur, style: type.trait)
        .frame(width: 18, height: 8)
    }
}

private extension Architecture.TypeConnexion {
    var nom: String {
        switch self {
        case .acces: return "Accès"
        case .donnees: return "Données"
        case .sauvegarde: return "Sauvegarde"
        case .code: return "Code et config"
        }
    }

    var couleur: Color {
        switch self {
        case .acces: return Theme.accent
        case .donnees: return Theme.succes
        case .sauvegarde: return Theme.attention
        case .code: return Color(hex: 0xBF8AFF)
        }
    }

    /// Le motif double la couleur, pour rester lisible sans bien distinguer les teintes.
    var trait: StrokeStyle {
        switch self {
        case .acces: return StrokeStyle(lineWidth: 1.6)
        case .donnees: return StrokeStyle(lineWidth: 1.6, dash: [7, 3])
        case .sauvegarde: return StrokeStyle(lineWidth: 2.4)
        case .code: return StrokeStyle(lineWidth: 1.6, dash: [2, 3])
        }
    }
}
