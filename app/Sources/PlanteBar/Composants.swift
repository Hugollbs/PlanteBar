import AppKit
import SwiftUI

enum Theme {
    static let plante = Color(red: 0.24, green: 0.72, blue: 0.45)
    static let recu = Color.blue
    static let envoye = Color.purple

    /// Vert sous 70 %, orange jusqu'à 90 %, rouge au-delà.
    static func niveau(_ part: Double) -> Color {
        part < 0.7 ? plante : (part < 0.9 ? .orange : .red)
    }
}

/// Fond commun des blocs du panneau.
struct Carte<Contenu: View>: View {
    @ViewBuilder var contenu: Contenu

    var body: some View {
        contenu
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct Jauge: View {
    let titre: String
    let part: Double
    let texte: String

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 4.5)
                Circle()
                    .trim(from: 0, to: min(max(part, 0.02), 1))
                    .stroke(Theme.niveau(part), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(texte)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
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
                .background(Circle().fill(Color.primary.opacity(survol ? 0.1 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { survol = $0 }
        .help(aide)
    }
}

/// Bouton principal : pastille pleine à la couleur de plante.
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
            .background(Capsule().fill(Theme.plante.opacity(actif ? (configuration.isPressed ? 0.75 : 1) : 0.35)))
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
                .fill(Color.primary.opacity(survol ? 0.1 : 0.05)))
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
                .fill(etat == "active" ? Theme.plante : (etat == nil ? .gray : .red))
                .frame(width: 6, height: 6)
            Text(nom).font(.system(size: 12))
            if enPanne, let etat { Text(etat).font(.system(size: 10)).foregroundStyle(.red) }
            Spacer()
            if enCours {
                ProgressView().controlSize(.mini)
            } else if survol || enPanne {
                Button(action: redemarrer) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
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

/// Cale la fenêtre du panneau sur la hauteur réelle du contenu, bord supérieur fixe.
/// macOS garde sinon l'ancienne hauteur quand le contenu rétrécit : le panneau flotte alors
/// sous la barre de menus, centré dans une fenêtre trop grande.
struct AjusteFenetre: NSViewRepresentable {
    let hauteur: CGFloat

    func makeNSView(context: Context) -> VueAjustement { VueAjustement() }

    func updateNSView(_ vue: VueAjustement, context: Context) { vue.hauteur = hauteur }
}

final class VueAjustement: NSView {
    var hauteur: CGFloat = 0 {
        didSet { if hauteur != oldValue { ajuster() } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        ajuster()
    }

    private func ajuster() {
        // Reporté d'un tour de boucle : la fenêtre est en cours de mise en page quand SwiftUI nous appelle.
        DispatchQueue.main.async { [weak self] in
            guard let self, let fenetre = self.window, self.hauteur > 0 else { return }
            let cadre = fenetre.frame
            let contenu = fenetre.contentRect(forFrameRect: cadre)
            guard abs(contenu.height - self.hauteur) > 0.5 else { return }
            Journal.ecrire("fenêtre : contenu \(Int(contenu.height)) pt -> \(Int(self.hauteur)) pt, haut à \(Int(cadre.maxY))")
            let cible = fenetre.frameRect(forContentRect: NSRect(origin: .zero,
                                                                  size: NSSize(width: contenu.width, height: self.hauteur)))
            fenetre.setFrame(NSRect(x: cadre.minX, y: cadre.maxY - cible.height,
                                    width: cadre.width, height: cible.height), display: true)
        }
    }
}
