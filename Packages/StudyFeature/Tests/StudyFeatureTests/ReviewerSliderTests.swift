import AppKit
@testable import StudyFeature
import SwiftUI
import Testing

@MainActor
@Suite("Slider rows in Reviewer settings", .timeLimit(.minutes(1)))
struct ReviewerSliderTests {
    @Test("Minus and plus go to the next multiple, also from a value between two steps")
    func steps() {
        #expect(SliderSteps.minimumPress.above(130) == 150)
        #expect(SliderSteps.minimumPress.below(130) == 100)
        #expect(SliderSteps.minimumPress.above(150) == 200)
        #expect(SliderSteps.minimumPress.below(150) == 100)
        #expect(SliderSteps.swipeSensitivity.above(100) == 105)
        #expect(SliderSteps.cardZoom.below(100) == 90)
    }

    @Test("The slider stops at multiples only")
    func slider() {
        #expect(SliderSteps.minimumPress.nearest(to: 137.4) == 150)
        #expect(SliderSteps.minimumPress.nearest(to: 124.9) == 100)
        #expect(SliderSteps.swipeSensitivity.nearest(to: 51) == 50)
        #expect(SliderSteps.doubleTap.nearest(to: 1000) == 1000)
    }

    @Test("Minus and plus stop at the bounds", arguments: [
        SliderSteps.swipeSensitivity, .cardZoom, .imageZoom, .answerButtonSize, .minimumPress, .doubleTap,
    ])
    func bounds(steps: SliderSteps) {
        #expect(steps.below(steps.bounds.lowerBound) == steps.bounds.lowerBound)
        #expect(steps.above(steps.bounds.upperBound) == steps.bounds.upperBound)
        // A step at a time from one end to the other, and back.
        #expect(values(from: steps.bounds.lowerBound, steps.above) == values(from: steps.bounds.upperBound, steps.below).reversed())
    }

    @Test("A saved value between two steps is kept while the row is only looked at")
    func savedValueKept() async throws {
        let saved = SavedValue()
        let host = NSHostingView(rootView: SavedRow(saved: saved).frame(width: 360))
        let window = NSWindow(
            contentRect: NSRect(x: -9000, y: -9000, width: 360, height: 120), styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        #expect(saved.value == 130)
        #expect(saved.writes == 0)
        window.contentView = nil
        window.close()
    }

    private func values(from start: Int, _ next: (Int) -> Int) -> [Int] {
        var all = [start]
        while let last = all.last, next(last) != last { all.append(next(last)) }
        return all
    }

    private final class SavedValue {
        var writes = 0
        var value = 130 { didSet { writes += 1 } }
    }

    private struct SavedRow: View {
        let saved: SavedValue

        var body: some View {
            ReviewerSliderRow(
                title: "Minimum Answer Press", value: Binding(get: { saved.value }, set: { saved.value = $0 }),
                steps: .minimumPress, unit: .milliseconds
            )
        }
    }
}
