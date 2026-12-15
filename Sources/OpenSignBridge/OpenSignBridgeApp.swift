import OSBCore
import SwiftUI

@main
struct OpenSignBridgeApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuView().environmentObject(model)
        } label: {
            Image(systemName: model.isActive ? "hand.raised.fill" : "hand.raised")
        }
        .menuBarExtraStyle(.window)

        Window("OpenSignBridge Vocabulary", id: "vocabulary") {
            VocabularyView().environmentObject(model)
        }
        .defaultSize(width: 900, height: 620)
    }
}
