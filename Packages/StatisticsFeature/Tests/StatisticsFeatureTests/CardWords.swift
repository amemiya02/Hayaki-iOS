import Foundation
import PDFKit
@testable import StatisticsFeature
import SwiftUI
import Testing

/// The words of a section's card on the screen when it is `width` wide, with every run of white space as one space.
@MainActor
func cardWords(_ section: some View, width: CGFloat) throws -> String {
    let card = ForEach(sections: section) { StatisticsCard(section: $0) }
        .frame(width: width)
        .environment(\.locale, Locale(identifier: "en"))
    let data = NSMutableData()
    ImageRenderer(content: card).render { size, draw in
        var page = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &page, nil) else { return }
        context.beginPDFPage(nil)
        draw(context)
        context.endPDFPage()
        context.closePDF()
    }
    let text = try #require(PDFDocument(data: data as Data)?.page(at: 0)?.string)
    return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}
