import HayakiAppearance
import SwiftUI

/// A count, with its share of the whole. A zero is quiet and has no share, so
/// that the numbers that are there stand out.
struct CountText: View {
    let count: Int
    var fraction: Double?

    init(_ count: Int, fraction: Double? = nil) {
        self.count = count
        self.fraction = fraction
    }

    var body: some View {
        Group {
            if count == 0 {
                Text(count, format: .number)
                    .foregroundStyle(SemanticColor.tertiaryInk)
            } else if let fraction {
                Text("\(count, format: .number) (\(fraction, format: .percent.precision(.fractionLength(0))))", bundle: .module)
            } else {
                Text(count, format: .number)
            }
        }
        .monospacedDigit()
    }
}
