import AppKit
import SwiftUI

/// Identité visuelle d'anthropic.com : ivoire et ardoise, accent argile, titres en serif.
enum Theme {
    /// Couleur qui change entre le mode clair et le mode sombre.
    private static func adaptive(clair: UInt32, sombre: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { apparence in
            let estSombre = apparence.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: estSombre ? sombre : clair)
        })
    }

    static let fond = adaptive(clair: 0xFAF9F5, sombre: 0x141413)         // ivory / slate
    static let surface = adaptive(clair: 0xF0EEE6, sombre: 0x1F1E1D)      // ivory-medium
    static let surfaceSurvol = adaptive(clair: 0xE8E6DC, sombre: 0x2A2927) // ivory-dark
    static let filet = adaptive(clair: 0xE8E6DC, sombre: 0x2E2D2A)
    static let texte = adaptive(clair: 0x141413, sombre: 0xFAF9F5)
    static let texteDiscret = adaptive(clair: 0x5E5D59, sombre: 0xB0AEA5)

    static let accent = Color(hex: 0xD97757)       // clay
    static let accentFonce = Color(hex: 0xC6613F)  // clay-interactive
    static let succes = Color(hex: 0x788C5D)       // olive
    static let danger = Color(hex: 0xBF4D43)
    static let recu = Color(hex: 0x6A9BCC)         // sky
    static let envoye = Color(hex: 0xC46686)       // fig

    /// Police des titres : le serif du système, proche de celui d'Anthropic.
    static func titre(_ taille: CGFloat, _ graisse: Font.Weight = .medium) -> Font {
        .system(size: taille, weight: graisse, design: .serif)
    }

    /// Olive sous 70 %, argile jusqu'à 90 %, rouge au-delà.
    static func niveau(_ part: Double) -> Color {
        part < 0.7 ? succes : (part < 0.9 ? accent : danger)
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

/// Fond commun des blocs du panneau.
struct Carte<Contenu: View>: View {
    @ViewBuilder var contenu: Contenu

    var body: some View {
        contenu
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.filet, lineWidth: 1))
    }
}

struct Jauge: View {
    let titre: String
    let part: Double
    let texte: String

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Theme.filet, lineWidth: 4.5)
                Circle()
                    .trim(from: 0, to: min(max(part, 0.02), 1))
                    .stroke(Theme.niveau(part), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(texte)
                    .font(.system(size: 11, weight: .semibold, design: .serif))
                    .monospacedDigit()
            }
            .frame(width: 44, height: 44)
            Text(titre).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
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
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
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

/// Bouton rond discret, qui se révèle au survol.
struct BoutonIcone: View {
    let symbole: String
    let aide: String
    var tourne = false
    let action: () -> Void
    @State private var survol = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbole)
                .font(.system(size: 12, weight: .semibold))
                .rotationEffect(.degrees(tourne ? 360 : 0))
                .animation(tourne ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                           value: tourne)
                .frame(width: 26, height: 26)
                .background(Circle().fill(survol ? Theme.surfaceSurvol : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.texteDiscret)
        .onHover { survol = $0 }
        .help(aide)
    }
}

/// Bouton principal : pastille argile, comme les boutons d'anthropic.com.
struct StylePrincipal: ButtonStyle {
    @Environment(\.isEnabled) private var actif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill((configuration.isPressed ? Theme.accentFonce : Theme.accent).opacity(actif ? 1 : 0.35)))
            .contentShape(Capsule())
    }
}

struct Tuile: View {
    let titre: String
    let symbole: String
    let action: () -> Void
    @State private var survol = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbole).font(.system(size: 15))
                Text(titre).font(.system(size: 10, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(survol ? Theme.surfaceSurvol : Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.filet, lineWidth: 1))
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
    let optionnel: Bool
    let enCours: Bool
    let actif: Bool
    let redemarrer: () -> Void
    @State private var survol = false

    private var enPanne: Bool { !optionnel && etat != nil && etat != "active" }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(etat == "active" ? Theme.succes : (etat == nil ? .gray : Theme.danger))
                .frame(width: 6, height: 6)
            Text(nom).font(.system(size: 12))
            if enPanne, let etat { Text(etat).font(.system(size: 10)).foregroundStyle(Theme.danger) }
            if optionnel, let etat, etat != "active" { Text("éteint").font(.system(size: 10)).foregroundStyle(Theme.texteDiscret) }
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
        .padding(.leading, 22)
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
