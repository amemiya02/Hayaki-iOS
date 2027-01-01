import HayakiAppearance
import SwiftUI

struct HelpScreen: View {
    var body: some View {
        List {
            Section {
                Link(destination: URL(string: "https://docs.ankiweb.net/")!) {
                    Text("Desktop Anki Manual", bundle: .module)
                }
                Link(destination: URL(string: "https://docs.ankidroid.org/manual.html")!) {
                    Text("AnkiDroid Manual", bundle: .module)
                }
            } header: {
                Text("Manuals", bundle: .module)
            }
            Section {
                Link(destination: URL(string: "https://forums.ankiweb.net/")!) {
                    Text("Anki Forums", bundle: .module)
                }
                Link(destination: AboutScreen.repository.appending(path: "issues")) {
                    Text("Report a Hayaki Issue", bundle: .module)
                }
            }
        }
        .hayakiScrollBackground()
        .navigationTitle(Text("Help", bundle: .module))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
