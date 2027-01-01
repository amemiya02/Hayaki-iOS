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

    @Test("Import and Export are as dark as the rows beside them, not in the accent")
    func menuColour() throws {
        let row = Menu {
            Button("Import Package") {}
        } label: {
            SettingsMenuLabel(icon: .importing) { Label("Import", systemImage: "square.and.arrow.down") }
        }
        #expect(try redPixels(in: row) == 0)
        // The picture does show red where the accent is used.
        #expect(try redPixels(in: Menu("Import") { Button("Import Package") {} }) > 0)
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

    /// The pixels in the accent when it is red and, as on iOS, a menu's label takes the accent.
    private func redPixels(in row: some View) throws -> Int {
        _ = NSApplication.shared
        let size = CGSize(width: 300, height: 44)
        let host = NSHostingView(
            rootView: row.menuStyle(.button).menuIndicator(.hidden).buttonStyle(AccentLabel())
                .tint(.red).frame(width: size.width, height: size.height)
        )
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        var count = 0
        for x in 0..<picture.pixelsWide {
            for y in 0..<picture.pixelsHigh {
                guard let colour = picture.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if colour.alphaComponent > 0.5, colour.redComponent > colour.blueComponent + 0.3 { count += 1 }
            }
        }
        return count
    }

    private struct AccentLabel: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label.foregroundStyle(.tint) }
    }
}
#endif
