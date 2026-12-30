import AnkiProto
@testable import DecksFeature
import Foundation
import SwiftUI
import Testing

@MainActor
@Suite("Rows of the deck list")
struct DeckRowTests {
    /// Where a deck's name and its due count are drawn in its row, in points.
    private struct Drawn {
        let width: CGFloat
        let name: CGRect
        let due: CGRect
    }

    /// Draws the row of the current deck, two levels deep, as wide as its
    /// inset, its count columns and `room` for the name. The name and the due
    /// count are found by drawing the row again with another text of the same
    /// measure in their place: what is not drawn, or cut off, is not found.
    private func draw(characters: Int, room: CGFloat) throws -> Drawn {
        let locale = Locale(identifier: "en")
        func row(_ character: String, due: UInt32) throws -> (width: CGFloat, image: CGImage) {
            let deck = DeckNode(Anki_Decks_DeckTreeNode.with {
                $0.name = String(repeating: character, count: characters)
                $0.newCount = 40
                $0.learnCount = 38
                $0.reviewCount = due
            })
            let columns = DeckColumns(decks: [deck], locale: locale, fonts: EnvironmentValues().fontResolutionContext)
            let width = 16 + 2 * 16 + 28 + columns.new + columns.learning + columns.due + room
            let renderer = ImageRenderer(content: DeckRow(
                item: DeckRowItem(deck: deck, depth: 2), isCurrent: true, hasChevronSlot: true, columns: columns,
                countsUnderName: false, study: { _ in }, setExpanded: { _, _ in }
            )
            .frame(width: width)
            .background(.white)
            .environment(\.colorScheme, .light)
            .environment(\.locale, locale))
            renderer.scale = 2
            return (width, try #require(renderer.cgImage))
        }
        let drawn = try row("漢", due: 1300)
        return Drawn(
            width: drawn.width,
            name: try difference(drawn.image, row("口", due: 1300).image),
            due: try difference(drawn.image, row("漢", due: 1388).image)
        )
    }

    /// The smallest rectangle around the pixels two pictures do not share. The
    /// first picture of a process is off by 1 of 255 here and there, so only
    /// what can be seen counts.
    private func difference(_ one: CGImage, _ other: CGImage) throws -> CGRect {
        func pixels(_ image: CGImage) throws -> [SIMD4<UInt8>] {
            var pixels = [SIMD4<UInt8>](repeating: .zero, count: image.width * image.height)
            try pixels.withUnsafeMutableBytes { buffer in
                let context = try #require(CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ))
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            return pixels
        }
        try #require(one.width == other.width && one.height == other.height)
        let (first, second) = (try pixels(one), try pixels(other))
        func differs(_ index: Int) -> Bool {
            let distance = SIMD4<Int16>(truncatingIfNeeded: first[index]) &- SIMD4<Int16>(truncatingIfNeeded: second[index])
            return distance.max() > 16 || distance.min() < -16
        }
        return first.indices.filter(differs).reduce(CGRect.null) { box, index in
            box.union(CGRect(x: CGFloat(index % one.width) / 2, y: CGFloat(index / one.width) / 2, width: 0.5, height: 0.5))
        }
    }

    // 14 pt is what a 320 pt wide screen leaves at the text size xxLarge.
    @Test("Where the count columns leave too little room, the whole name is shown, over its counts", arguments: [0, 14, 24, 36])
    func shortNameWithoutRoom(room: Double) throws {
        let roomy = try draw(characters: 2, room: 200)
        let narrow = try draw(characters: 2, room: room)
        #expect(narrow.name.size == roomy.name.size)
        #expect(narrow.name.minX == roomy.name.minX)
        #expect(narrow.name.maxY <= narrow.due.minY, "the counts are under the name")
        #expect(narrow.width - narrow.due.maxX == roomy.width - roomy.due.maxX, "the counts stay under their headings")
    }

    @Test("A name that fits beside its counts stays there, however short the room")
    func shortNameWithRoom() throws {
        let roomy = try draw(characters: 2, room: 200)
        let fitting = try draw(characters: 2, room: 48)
        #expect(fitting.name == roomy.name)
        #expect(fitting.due.minY == roomy.due.minY)
        #expect(fitting.due.minY < fitting.name.maxY, "the counts are beside the name")
        #expect(fitting.width - fitting.due.maxX == roomy.width - roomy.due.maxX)
    }

    @Test("A long name wraps beside its counts while it has room for a few words, and over them when it has not")
    func longName() throws {
        let beside = try draw(characters: 12, room: 116)
        #expect(beside.name.width <= 116)
        #expect(beside.name.minY < beside.due.minY && beside.due.maxY < beside.name.maxY)
        let above = try draw(characters: 12, room: 60)
        #expect(above.name.width > 116)
        #expect(above.name.maxY <= above.due.minY)
    }
}
