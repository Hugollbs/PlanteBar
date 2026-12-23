import AppKit
import SwiftUI

/// Identité visuelle inspirée du panneau de Vorssaint : noir, cartes gris foncé, accent bleu.
/// Toujours sombre, comme son modèle : pas de variante claire. Aucun code n'en est repris (GPL-3.0).
enum Theme {
    static let fond = Color(hex: 0x181818)
    static let surface = Color(hex: 0x282828)
    static let surfaceHaute = Color(hex: 0x333333)   // bloc posé sur une carte, survol
    static let filet = Color.white.opacity(0.11)
    static let piste = Color.white.opacity(0.10)     // fond des barres
    static let texte = Color(hex: 0xECECEC)
    static let texteDiscret = Color(hex: 0xA0A0A0)

    static let accent = Color(hex: 0x0A84FF)
    static let accentBouton = Color(hex: 0x006EDB)   // plus foncé : texte blanc lisible dessus (≥ 4,5:1)
    static let accentFonce = Color(hex: 0x0058B0)
    static let succes = Color(hex: 0x30D158)
    static let attention = Color(hex: 0xFF9F0A)
    static let danger = Color(hex: 0xFF6961)
    static let recu = Color(hex: 0x0A84FF)
    static let envoye = Color(hex: 0x40C8E0)

    static let rayonCarte: CGFloat = 10

    /// Bleu sous 70 %, orange jusqu'à 90 %, rouge au-delà.
    static func niveau(_ part: Double) -> Color {
        part < 0.7 ? accent : (part < 0.9 ? attention : danger)
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Titre de section : petites capitales grises, avec une information facultative à droite.
struct TitreSection<Detail: View>: View {
    let titre: String
    @ViewBuilder var detail: Detail

    var body: some View {
        HStack {
            Text(titre.uppercased(with: Format.locale))
                .font(.system(size: 10.5, weight: .bold))
                .kerning(0.6)
                .foregroundStyle(Theme.texteDiscret)
            Spacer()
            detail
        }
        .frame(height: 16)
    }
}

/// Fond commun des blocs du panneau.
struct Carte<Contenu: View>: View {
    @ViewBuilder var contenu: Contenu

    var body: some View {
        contenu
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.rayonCarte, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.rayonCarte, style: .continuous).stroke(Theme.filet, lineWidth: 1))
    }
}

/// Mesure sur une ligne : nom, barre horizontale, valeur.
struct Barre: View {
    let titre: String
    let part: Double
    let texte: String

    var body: some View {
        HStack(spacing: 10) {
            Text(titre)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.texteDiscret)
                .frame(width: 72, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.piste)
                    Capsule().fill(Theme.niveau(part))
                        .frame(width: g.size.width * min(max(part, 0.02), 1))
                }
            }
            .frame(height: 5)
            Text(texte)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 46, alignment: .trailing)
        }
        .frame(height: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titre)
        .accessibilityValue(texte)
    }
}

/// État en un mot, dans une capsule teintée (« ● En ligne »).
struct Pastille: View {
    let texte: String
    let couleur: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(couleur).frame(width: 6, height: 6)
            Text(texte).font(.system(size: 11, weight: .semibold)).foregroundStyle(couleur)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(couleur.opacity(0.16), in: Capsule())
    }
}

/// Courbe de débit : les valeurs sont ramenées à la hauteur disponible.
struct Courbe: View {
    let valeurs: [Double]
    let maximum: Double
    let couleur: Color
    var remplie = false

    var body: some View {
        GeometryReader { g in
            let points = points(dans: g.size)
            if points.count > 1 {
                if remplie {
                    Path { p in
                        p.move(to: CGPoint(x: points[0].x, y: g.size.height))
                        p.addLines(points)
                        p.addLine(to: CGPoint(x: points[points.count - 1].x, y: g.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [couleur.opacity(0.3), couleur.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                }
                Path { p in p.addLines(points) }
                    .stroke(couleur, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            } else {
                // Pas encore assez de mesures : une ligne de base discrète.
                Path { p in
                    p.move(to: CGPoint(x: 0, y: g.size.height - 1))
                    p.addLine(to: CGPoint(x: g.size.width, y: g.size.height - 1))
                }
                .stroke(Theme.piste, lineWidth: 1)
            }
        }
    }

    private func points(dans taille: CGSize) -> [CGPoint] {
        guard valeurs.count > 1, maximum > 0 else { return [] }
        let pas = taille.width / CGFloat(valeurs.count - 1)
        return valeurs.enumerated().map { i, v in
            CGPoint(x: CGFloat(i) * pas, y: taille.height * (1 - CGFloat(min(v / maximum, 1))))
        }
    }
}

/// Bouton principal : bleu plein.
struct StylePrincipal: ButtonStyle {
    @Environment(\.isEnabled) private var actif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill((configuration.isPressed ? Theme.accentFonce : Theme.accentBouton).opacity(actif ? 1 : 0.35)))
            .contentShape(Rectangle())
    }
}

/// Raccourci vers un site : icône bleue au-dessus du nom.
struct Tuile: View {
    let titre: String
    let symbole: String
    let action: () -> Void
    @State private var survol = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbole)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(height: 18)
                Text(titre).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: Theme.rayonCarte, style: .continuous)
                .fill(survol ? Theme.surfaceHaute : Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.rayonCarte, style: .continuous).stroke(Theme.filet, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { survol = $0 }
        .help("Ouvrir \(titre)")
    }
}

/// Bouton large du bas du panneau (Actualiser, Quitter).
struct BoutonPied: View {
    let titre: String
    let symbole: String
    let action: () -> Void
    @State private var survol = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbole).font(.system(size: 11, weight: .semibold))
                Text(titre).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Theme.texteDiscret)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(survol ? Theme.surfaceHaute : Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.filet, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { survol = $0 }
    }
}

/// Une ligne de service : le bouton de redémarrage n'apparaît qu'au survol (ou si le service est tombé).
struct LigneService: View {
    let nom: String
    let etat: String?
    let enCours: Bool
    let actif: Bool
    let redemarrer: () -> Void
    @State private var survol = false

    private var enPanne: Bool { etat != nil && etat != "active" }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(etat == "active" ? Theme.succes : (etat == nil ? .gray : Theme.danger))
                .frame(width: 6, height: 6)
            Text(nom).font(.system(size: 12, weight: .medium))
            if enPanne, let etat { Text(etat).font(.system(size: 10)).foregroundStyle(Theme.danger) }
            Spacer()
            if enCours {
                ProgressView().controlSize(.mini)
            } else if survol || enPanne {
                Button(action: redemarrer) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.texteDiscret)
                .disabled(!actif)
                .help("Redémarrer \(nom)")
            }
        }
        .frame(height: 20)
        .contentShape(Rectangle())
        .onHover { survol = $0 }
    }
}

/// Formats en français, quelle que soit la langue que macOS attribue à l'app.
enum Format {
    static let locale = Locale(identifier: "fr_FR")
    private static let unites = ["o", "Ko", "Mo", "Go", "To"]

    static func taille(_ octets: Double) -> String {
        var valeur = max(octets, 0)
        var rang = 0
        while valeur >= 1024 && rang < unites.count - 1 {
            valeur /= 1024
            rang += 1
        }
        let decimales = (rang == 0 || valeur >= 10) ? 0 : 1
        return valeur.formatted(.number.precision(.fractionLength(decimales)).locale(locale)) + " " + unites[rang]
    }

    static func relatif(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated).locale(locale))
    }
}

/// Journal minimal dans ~/Library/Logs/PlanteBar.log, pour comprendre un échec après coup.
enum Journal {
    static let fichier = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/PlanteBar.log")

    static func ecrire(_ texte: String) {
        let ligne = "\(Date().formatted(.iso8601)) \(texte)\n"
        guard let donnees = ligne.data(using: .utf8) else { return }
        if let poignee = try? FileHandle(forWritingTo: fichier) {
            defer { try? poignee.close() }
            _ = try? poignee.seekToEnd()
            try? poignee.write(contentsOf: donnees)
        } else {
            try? donnees.write(to: fichier)
        }
    }
}

/// Cale la fenêtre du panneau sur la taille réelle du contenu, bord supérieur fixe.
/// macOS garde sinon l'ancienne taille quand le contenu rétrécit : le fond translucide de la fenêtre
/// déborde alors autour du panneau (et il flotte sous la barre de menus).
struct AjusteFenetre: NSViewRepresentable {
    let taille: CGSize

    func makeNSView(context: Context) -> VueAjustement { VueAjustement() }

    func updateNSView(_ vue: VueAjustement, context: Context) { vue.taille = taille }
}

final class VueAjustement: NSView {
    var taille: CGSize = .zero {
        didSet { if taille != oldValue { ajuster() } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        ajuster()
    }

    private func ajuster() {
        // Reporté d'un tour de boucle : la fenêtre est en cours de mise en page quand SwiftUI nous appelle.
        DispatchQueue.main.async { [weak self] in
            guard let self, let fenetre = self.window, self.taille.height > 0, self.taille.width > 0 else { return }
            let cadre = fenetre.frame
            let contenu = fenetre.contentRect(forFrameRect: cadre)
            guard abs(contenu.height - self.taille.height) > 0.5 || abs(contenu.width - self.taille.width) > 0.5 else { return }
            Journal.ecrire("fenêtre : contenu \(Int(contenu.width))x\(Int(contenu.height)) pt -> \(Int(self.taille.width))x\(Int(self.taille.height)) pt, haut à \(Int(cadre.maxY))")
            let cible = fenetre.frameRect(forContentRect: NSRect(origin: .zero, size: self.taille))
            // Centré sur l'ancienne position : le panneau reste sous l'icône quand sa largeur change.
            fenetre.setFrame(NSRect(x: cadre.midX - cible.width / 2, y: cadre.maxY - cible.height,
                                    width: cible.width, height: cible.height), display: true)
        }
    }
}
