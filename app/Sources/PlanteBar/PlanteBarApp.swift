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
