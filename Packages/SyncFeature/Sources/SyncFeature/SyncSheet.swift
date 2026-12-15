import SwiftUI

/// The Sync screen as a sheet with Done, for a sync started elsewhere: the
/// Decks toolbar, the account card or the welcome.
public struct SyncSheet: View {
    private let model: SyncModel
    @Environment(\.dismiss) private var dismiss

    public init(model: SyncModel) {
        self.model = model
    }

    public var body: some View {
        NavigationStack {
            SyncScreen(model: model)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Text("Done", bundle: .module)
                        }
                    }
                }
        }
    }
}
