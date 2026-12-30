import SwiftUI

/// The weights FSRS uses for the preset, open to be typed over.
struct WeightsRow<Title: View>: View {
    @Bindable var model: DeckOptionsModel
    @ViewBuilder let title: Title

    var body: some View {
        DisclosureGroup {
            Text("Changing the weights manually can make scheduling less accurate.", bundle: .module)
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField(text: $model.fsrsParameterText, prompt: Text("Use default weights", bundle: .module), axis: .vertical) {
                Text("Weights", bundle: .module)
            }
            .font(.system(.body, design: .monospaced))
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
        } label: {
            title
        }
        .offerOptionDefault { model.fsrsParameterText = "" }
    }
}

struct OptimizeAllRow<Title: View>: View {
    let model: DeckOptionsModel
    @ViewBuilder let title: Title
    @State private var isConfirming = false

    var body: some View {
        Button {
            isConfirming = true
        } label: {
            title
        }
        .disabled(!model.canSave)
        .confirmationDialog(Text("Save changes and optimize all presets?", bundle: .module), isPresented: $isConfirming, titleVisibility: .visible) {
            Button {
                Task { await model.saveAndOptimizeAllFSRS() }
            } label: {
                Text("Save and Optimize", bundle: .module)
            }
            Button(role: .cancel) {} label: { Text("Cancel", bundle: .module) }
        }
    }
}

struct SimulatorRow<Title: View>: View {
    let model: DeckOptionsModel
    let workload: Bool
    @ViewBuilder let title: Title
    @State private var isShown = false

    var body: some View {
        Button {
            isShown = true
        } label: {
            title
        }
        .disabled(!model.canSimulateFSRS)
        .sheet(isPresented: $isShown) {
            FSRSSimulatorScreen(model: model, workload: workload)
        }
    }
}

/// How far an optimization is, the button that stops it, and what came of the last one.
struct FSRSOptimizationStatus: View {
    let model: DeckOptionsModel

    var body: some View {
        if model.isOptimizingFSRS {
            if let progress = model.fsrsProgress, progress.total > 0, progress.current < progress.total {
                ProgressView(value: Double(progress.current), total: Double(progress.total)) {
                    if progress.totalPresets > 1 {
                        Text("Preset \(progress.currentPreset) of \(progress.totalPresets) · \(progress.reviews) reviews", bundle: .module)
                    } else {
                        Text("Processing \(progress.reviews) reviews", bundle: .module)
                    }
                }
            } else {
                ProgressView {
                    if model.isCancellingFSRS {
                        Text("Cancelling…", bundle: .module)
                    } else if model.fsrsProgress?.total ?? 0 > 0 {
                        Text("Checking for improvement…", bundle: .module)
                    } else {
                        Text("Preparing optimization…", bundle: .module)
                    }
                }
            }
            Button(role: .cancel) {
                model.cancelFSRSOptimization()
            } label: {
                Text("Cancel Optimization", bundle: .module)
            }
            .disabled(model.isCancellingFSRS)
        }
        if let outcome = model.fsrsOutcome {
            outcomeMessage(outcome)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func outcomeMessage(_ outcome: DeckOptionsModel.FSRSOutcome) -> some View {
        switch outcome {
        case .optimized(let passed):
            Text("Parameters optimized. Save to apply them.", bundle: .module)
            healthCheck(passed)
        case .alreadyOptimal(let passed):
            Text("The current parameters already fit your review history.", bundle: .module)
            healthCheck(passed)
        case .savedAndOptimized:
            Text("Deck options saved and all presets optimized.", bundle: .module)
        case .evaluated(let logLoss, let rmse):
            Text("Log loss \(logLoss, format: .number.precision(.fractionLength(4))) · RMSE \(rmse, format: .percent.precision(.fractionLength(2)))", bundle: .module)
        case .insufficientHistory:
            Text("There is not enough review history for this search. Keep reviewing or broaden the search.", bundle: .module)
        case .cancelled:
            Text("Optimization cancelled. Your parameters were kept.", bundle: .module)
        case .failed(let message):
            Text(verbatim: message)
        }
    }

    @ViewBuilder
    private func healthCheck(_ passed: Bool?) -> some View {
        if passed == true {
            Text("The parameters fit your review history.", bundle: .module)
        } else if passed == false {
            Text("The parameters may fit your review history poorly.", bundle: .module)
        }
    }
}

struct RetentionStepper<Label: View>: View {
    @Binding var value: Float
    @ViewBuilder let label: Label

    var body: some View {
        Stepper(value: Binding {
            Int((DeckOptionsModel.validDesiredRetention(value) * 100).rounded())
        } set: { value = Float($0) / 100 }, in: 70...99) {
            LabeledContent {
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .fixedSize()
            } label: {
                label
            }
        }
    }
}
