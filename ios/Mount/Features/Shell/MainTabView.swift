import SwiftUI

/// The hub: four places, one header. The tab bar stays put. iOS 26's
/// minimize-on-scroll made it rise and sink with every scroll, and a tap on
/// the shrunken bar only expanded it, so tabs wouldn't switch.
///
/// Each tab carries its own atmosphere: a TabView paints an opaque system
/// background behind every tab, which would otherwise hide the gradient set
/// at the root.
struct MainTabView: View {
    let zoomNamespace: Namespace.ID

    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            Tab("Journey", systemImage: "mountain.2", value: AppModel.HubTab.journey) {
                JourneyView(zoomNamespace: zoomNamespace)
                    .zoeAtmosphere(glow: 0.6)
            }
            Tab("Bible", systemImage: "book.closed", value: AppModel.HubTab.bible) {
                BibleView()
                    .zoeAtmosphere(glow: 0.3)
            }
            Tab("Companion", systemImage: "text.bubble", value: AppModel.HubTab.companion) {
                CompanionView()
                    .zoeAtmosphere(glow: 0.3)
            }
            Tab("Library", systemImage: "books.vertical", value: AppModel.HubTab.library) {
                LibraryView()
                    .zoeAtmosphere(glow: 0.3)
            }
        }
        .tint(Zoe.peach)
        .sheet(isPresented: $model.isProfilePresented) {
            ProfileView()
        }
    }
}
