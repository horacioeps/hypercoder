import SwiftUI

@main
struct HypercoderApp: App {
    @State private var link = MacLink()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView().environment(link).tint(Color(red: 0.85, green: 0.34, blue: 0.19))
                .onChange(of: phase, initial: true) { _, p in
                    // Only while it is in front: in the background the system would cut it anyway.
                    switch p {
                    case .active: link.wake()
                    case .background: link.rest()
                    default: break
                    }
                }
        }
    }
}

struct RootView: View {
    @Environment(MacLink.self) private var link
    @State private var columns = NavigationSplitViewVisibility.automatic

    var body: some View {
        @Bindable var link = link
        if link.pairing == nil { PairView() } else {
            NavigationSplitView(columnVisibility: $columns) {
                HomeView().navigationSplitViewColumnWidth(min: 300, ideal: 350, max: 420)
            } detail: {
                if let id = link.selected { ChatView(id: id).id(link.stable(id)) } else {
                    ContentUnavailableView("No session chosen", systemImage: "bubble.left.and.text.bubble.right", description: Text("Choose one from the list."))
                }
            }
        }
    }
}
