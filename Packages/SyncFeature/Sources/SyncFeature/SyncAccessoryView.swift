import SwiftUI

public extension View {
    /// Shows sync progress in a glass strip above the tab bar, or at the
    /// foot of the sidebar on iPad, whenever a sync runs: manual, automatic
    /// or one started in the background while the app is active.
    func syncProgressAccessory(_ model: SyncModel) -> some View {
        syncProgressAccessory(model, idleEnabled: false) { EmptyView() }
    }

    /// As ``syncProgressAccessory(_:)``, and while no sync strip shows, the
    /// accessory holds `idle` instead whenever `idleEnabled` is true (the
    /// Study action while cards are left). On iOS 26.0 and in the iPad
    /// sidebar, where the accessory is not used, `idle` is not shown: the
    /// screen offers it in its own place.
    func syncProgressAccessory<Idle: View>(
        _ model: SyncModel,
        idleEnabled: Bool,
        @ViewBuilder idle: () -> Idle
    ) -> some View {
        modifier(SyncAccessoryModifier(model: model, idleEnabled: idleEnabled, idle: idle()))
    }

    /// On iOS 26.0, where the tab view's bottom accessory cannot be hidden,
    /// shows the sync strip as glass at the bottom of this tab's content
    /// instead. Apply it to each tab's content inside `syncProgressAccessory`.
    func syncProgressInset() -> some View {
        modifier(SyncProgressInsetModifier())
    }
}

private struct SyncStripFallbackKey: EnvironmentKey {
    static var defaultValue: AnyView? { nil }
}

extension EnvironmentValues {
    /// The sync strip for tab content to show itself, when the system
    /// accessory is unavailable (iOS 26.0 on iPhone).
    var syncStripFallback: AnyView? {
        get { self[SyncStripFallbackKey.self] }
        set { self[SyncStripFallbackKey.self] = newValue }
    }
}

private struct SyncProgressInsetModifier: ViewModifier {
    @Environment(\.syncStripFallback) private var strip

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if let strip { strip }
        }
    }
}

private struct SyncAccessoryModifier<Idle: View>: ViewModifier {
    let model: SyncModel
    let idleEnabled: Bool
    let idle: Idle
    @State private var accessory: SyncAccessory?
    /// Set when Retry here may ask about a metered connection, which only the
    /// Sync screen can confirm.
    @State private var retrying = false
    @State private var showsSync = false
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var inSidebar: Bool { sizeClass == .regular }
    #else
    private let inSidebar = true
    #endif
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct SyncState: Equatable {
        let status: SyncModel.Status
        let media: MediaSyncStatus
    }

    func body(content: Content) -> some View {
        content
            // The strip while a sync shows; otherwise the idle content, such
            // as the Study action, which comes back when the strip hides.
            .bottomAccessory(isEnabled: !inSidebar && (accessory != nil || idleEnabled)) {
                if accessory != nil {
                    strip
                } else {
                    idle
                }
            }
            .environment(\.syncStripFallback, fallbackStrip)
            .tabViewSidebarBottomBar {
                if accessory != nil, inSidebar {
                    strip
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .glassEffect(.regular, in: .rect(cornerRadius: 18))
                }
            }
            .onChange(of: SyncState(status: model.status, media: model.mediaStatus), initial: true) { _, state in
                let next = SyncAccessory.next(after: accessory, status: state.status, mediaStatus: state.media)
                guard next != accessory else { return }
                announce(next)
                withAnimation(reduceMotion ? nil : .smooth) { accessory = next }
            }
            .task(id: accessory == .succeeded) {
                guard accessory == .succeeded else { return }
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, accessory == .succeeded else { return }
                withAnimation(reduceMotion ? nil : .smooth) { accessory = nil }
            }
            .onChange(of: model.needsMeteredConfirmation) { _, needed in
                if needed, retrying { showsSync = true }
            }
            .sheet(isPresented: $showsSync, onDismiss: model.dismissMeteredConfirmation) {
                NavigationStack {
                    SyncScreen(model: model)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button {
                                    showsSync = false
                                } label: {
                                    Text("Done", bundle: .module)
                                }
                            }
                        }
                }
            }
    }

    @ViewBuilder
    private var strip: some View {
        if let accessory {
            SyncAccessoryStrip(
                accessory: accessory,
                cancel: model.cancel,
                retry: { retry(accessory) },
                dismiss: { withAnimation(reduceMotion ? nil : .smooth) { self.accessory = nil } }
            )
        }
    }

    /// The strip as a floating glass capsule over the tab content, on iOS
    /// 26.0 where the bottom accessory is not used.
    private var fallbackStrip: AnyView? {
        #if os(iOS)
        if #available(iOS 26.1, *) { return nil }
        guard accessory != nil, !inSidebar else { return nil }
        return AnyView(
            strip
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        )
        #else
        return nil
        #endif
    }

    private func retry(_ accessory: SyncAccessory) {
        guard case .failed(_, let action) = accessory else { return }
        retrying = true
        Task {
            defer { retrying = false }
            switch action {
            case .collection: await model.sync()
            case .media: await model.retryMediaSync()
            }
        }
    }

    private func announce(_ accessory: SyncAccessory?) {
        switch accessory {
        case .succeeded:
            AccessibilityNotification.Announcement(String(localized: "Synced", bundle: .module)).post()
        case .failed(let failure, _):
            AccessibilityNotification.Announcement(failure.message).post()
        case .running, nil:
            break
        }
    }
}

private extension View {
    /// The tab view's bottom accessory, which the system draws as glass above
    /// the tab bar. iOS 26.0 cannot hide it, so it starts at 26.1.
    @ViewBuilder
    func bottomAccessory<Accessory: View>(isEnabled: Bool, @ViewBuilder content: () -> Accessory) -> some View {
        #if os(iOS)
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isEnabled, content: content)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// One line of sync status with its control: circular progress and Cancel
/// while running, a checkmark after success, the reason and Retry after a failure.
struct SyncAccessoryStrip: View {
    let accessory: SyncAccessory
    let cancel: () -> Void
    let retry: () -> Void
    let dismiss: () -> Void
    @State private var bounce = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            icon
                .frame(width: 24, height: 24)
            Text(verbatim: line)
                .font(.subheadline)
                .monospacedDigit()
                .lineLimit(isFailure ? 2 : 1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            controls
        }
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Sync Progress", bundle: .module))
        .accessibilityIdentifier("sync-accessory")
    }

    private var isFailure: Bool {
        if case .failed = accessory { true } else { false }
    }

    private var line: String {
        switch accessory {
        case .running(let progress): progress.line
        case .succeeded: String(localized: "Synced", bundle: .module)
        case .failed(let failure, _): failure.message
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch accessory {
        case .running(let progress):
            Group {
                if let fraction = progress.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView()
                }
            }
            .progressViewStyle(.circular)
            .controlSize(.small)
            .accessibilityHidden(true)
        case .succeeded:
            // A neutral check: green means Due, not done.
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(.secondary)
                .symbolEffect(.bounce, value: bounce)
                .onAppear { if !reduceMotion { bounce.toggle() } }
                .accessibilityHidden(true)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch accessory {
        case .running:
            Button(action: cancel) {
                Label {
                    Text("Cancel Sync", bundle: .module)
                } icon: {
                    Image(systemName: "xmark")
                }
                .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("sync-accessory-cancel")
        case .succeeded:
            EmptyView()
        case .failed:
            Button(action: retry) {
                Text("Retry", bundle: .module)
            }
            .buttonStyle(.borderless)
            .fontWeight(.semibold)
            .accessibilityIdentifier("sync-accessory-retry")
            Button(action: dismiss) {
                Label {
                    Text("Dismiss", bundle: .module)
                } icon: {
                    Image(systemName: "xmark")
                }
                .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("sync-accessory-dismiss")
        }
    }
}
