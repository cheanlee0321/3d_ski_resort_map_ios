import SwiftUI

struct WatchSessionSheet: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var labelText = "Ski / BC Session"
    @State private var durationMinutes = 120

    var body: some View {
        let s = viewModel.strings
        let watch = viewModel.watchSessionManager

        NavigationStack {
            Form {
                if let session = watch.activeSession {
                    Section(s.watchActive) {
                        LabeledContent(s.watchLabel, value: session.label)
                        LabeledContent(
                            s.watchRemaining,
                            value: watch.remainingSec >= 0
                                ? UnitFormatter.formatDuration(watch.remainingSec)
                                : "OVERDUE (\(UnitFormatter.formatDuration(-watch.remainingSec)))"
                        )
                        Button(s.watchExtend) {
                            watch.extendSession(minutes: 30)
                        }
                        Button(s.watchStop, role: .destructive) {
                            watch.stopSession()
                        }
                    }
                } else {
                    Section(s.watchStartTitle) {
                        TextField(s.watchLabel, text: $labelText)
                        Stepper(value: $durationMinutes, in: 15...720, step: 15) {
                            Text("\(durationMinutes) min")
                        }
                        Button(s.watchStart) {
                            watch.startSession(label: labelText, durationMinutes: durationMinutes)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle(s.watchTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(s.close) { dismiss() }
                }
            }
        }
    }
}
