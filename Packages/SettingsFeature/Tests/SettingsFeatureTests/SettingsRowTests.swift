#if os(macOS)
import AppKit
@testable import SettingsFeature
import SwiftUI
import Testing

@MainActor
@Suite("Rows on More")
struct SettingsRowTests {
    @Test("The value stands beside the title, at accessibility sizes under it")
    func valueUnderTitle() {
        #expect(height(value: "Match System", at: .large) == height(value: nil, at: .large))
        #expect(height(value: "Match System", at: .xxxLarge) == height(value: nil, at: .xxxLarge))
        #expect(height(value: "Match System", at: .accessibility1) > height(value: nil, at: .accessibility1) * 1.5)
        #expect(height(value: "Match System", at: .accessibility3) > height(value: nil, at: .accessibility3) * 1.5)
    }

    private func height(value: String?, at size: DynamicTypeSize) -> CGFloat {
        let row = LabeledContent {
            value.map { Text(verbatim: $0) }
        } label: {
            Label("Appearance", systemImage: "circle")
        }
        .settingsIcon(.appearance)
        .frame(width: 360)
        .environment(\.dynamicTypeSize, size)
        return NSHostingView(rootView: row).fittingSize.height
    }
}
#endif
