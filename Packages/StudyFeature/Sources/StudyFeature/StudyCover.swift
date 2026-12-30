import HayakiAppearance
import Observation
import SwiftUI

/// The study session over a window, as the app behind it sees it. Nothing
/// else can be presented in the window until the session has closed, so what
/// is asked for from outside the app goes through the reviewer: it opens a
/// screen over the session, or says above the card what waits. The app keeps
/// one for each window and puts it in the environment.
@MainActor
@Observable
public final class StudyCover {
    /// What the reviewer says above the card until the learner answers it.
    public enum Notice: Equatable {
        /// Files wait to be imported, in this order, until the session closes.
        case importWaits(fileNames: [String])
        case problem(String)
    }

    public var notice: Notice?

    /// Whether a session covers the window: from when it is asked for until
    /// its closing animation has ended.
    public var isInPlace: Bool { isPresented || screenID != nil }
    /// Whether the reviewer can open a screen over the session now, rather
    /// than after the one that is already there.
    public var canOpen: Bool { isPresented && screenID != nil && reviewerIsFree }

    /// Whether the session is open: not from when it begins to close, although
    /// it still covers the window then.
    public internal(set) var isPresented = false
    var reviewerIsFree = false
    /// The study screen shown. A session that replaces another may appear
    /// before that one has gone.
    private var screenID: UUID?
    private(set) var destination: ReviewerDestination?

    public init() {}

    /// Has the reviewer open a screen over the session; see `canOpen`.
    public func open(_ destination: ReviewerDestination) {
        self.destination = destination
    }

    func takeDestination() -> ReviewerDestination? {
        defer { destination = nil }
        return destination
    }

    func screenAppeared(_ id: UUID) { screenID = id }

    func screenDisappeared(_ id: UUID) {
        if screenID == id { screenID = nil }
    }

    /// Nothing covers the window any more. SwiftUI does not always tell the
    /// study screen that it disappeared, and the app would then count as
    /// studying for ever.
    func sessionClosed() {
        isPresented = false
        screenID = nil
    }
}

/// The notice as a card of its own above the study card, which moves down for
/// it: nothing is ever drawn over the study card.
struct StudyCoverNotice: View {
    let notice: StudyCover.Notice
    /// Closes the session, after which the import goes on.
    let importNow: () -> Void
    let dismiss: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        // At the accessibility text sizes the message needs the width.
        let isStacked = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if !isStacked {
                    Image(systemName: systemImage)
                        .foregroundStyle(SemanticColor.secondaryInk)
                        .accessibilityHidden(true)
                }
                message
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                if isImport, !isStacked { importButton }
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(SemanticColor.secondaryInk)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel(Text("Close", bundle: .module))
            }
            if isImport, isStacked { importButton }
        }
        .buttonStyle(.plain)
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(theme.surface, in: .rect(cornerRadius: 26))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("study-notice")
    }

    @ViewBuilder
    private var message: some View {
        switch notice {
        case .importWaits(let fileNames):
            VStack(alignment: .leading, spacing: 1) {
                // Cut in the middle, since its end says what kind of file it is.
                Text(verbatim: fileNames.formatted(.list(type: .and)))
                    .fontWeight(.medium)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize || fileNames.count > 1 ? 2 : 1)
                    .truncationMode(.middle)
                Text(verbatim: StudyCover.Notice.readyToImport)
                    .foregroundStyle(SemanticColor.secondaryInk)
            }
        case .problem(let problem):
            Text(verbatim: problem)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var importButton: some View {
        Button(action: importNow) {
            Text("Import Now", bundle: .module)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.accent)
                .fixedSize()
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityIdentifier("import-now")
    }

    private var isImport: Bool {
        if case .importWaits = notice { true } else { false }
    }

    private var systemImage: String {
        switch notice {
        case .importWaits: "square.and.arrow.down"
        case .problem: "exclamationmark.triangle"
        }
    }
}

extension StudyCover.Notice {
    static let readyToImport = String(
        localized: "Ready to import",
        bundle: .module,
        comment: "Above the card in a study session, under the name of a file, such as \"Spanish.apkg\", or the names of several, opened from another app. Their import waits until the session closes."
    )

    /// What VoiceOver says as the notice appears.
    var announcement: String {
        switch self {
        case .importWaits(let fileNames): "\(fileNames.formatted(.list(type: .and))), \(Self.readyToImport)"
        case .problem(let problem): problem
        }
    }
}
