import AppKit
import Combine
import SwiftUI

/// Keeps the keyboard shortcut in Settings registered with macOS
@MainActor
final class ShortcutCenter: ObservableObject {
    static let shared = ShortcutCenter()

    /// macOS refused the shortcut, usually because another app has it
    @Published private(set) var failed = false
    private var cancellable: AnyCancellable?

    func start(prefs: Preferences, action: @escaping () -> Void) {
        cancellable = prefs.$hotKey.removeDuplicates().sink { [weak self] combo in
            self?.failed = !HotKey.shared.register(combo, action: action)
        }
    }
}

/// Click, then press the shortcut you want. Esc cancels; Delete clears it.
struct ShortcutRecorder: View {
    @Binding var combo: HotKeyCombo?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Type it…" : combo?.display ?? "Record")
                    .font(.mono(11, weight: .semibold))
                    .foregroundStyle(recording ? AppColors.onSolid : AppColors.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(recording ? AppColors.solid : AppColors.ground, in: Capsule(style: .circular))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .help(recording ? "Press the keys, Esc to cancel, Delete to clear" : "Click, then press the shortcut")
            if combo != nil && !recording {
                Button {
                    combo = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(AppColors.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Clear the shortcut")
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        // Our own shortcut would fire instead of being recorded
        HotKey.shared.unregister()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                switch Int(event.keyCode) {
                case 53:            // Esc
                    stop()
                case 51, 117:       // Delete, forward delete
                    combo = nil
                    stop()
                default:
                    if let new = HotKeyCombo(event: event) {
                        combo = new
                        stop()
                    } else {
                        NSSound.beep()
                    }
                }
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            // Put back whatever is set now
            let current = combo
            combo = nil
            combo = current
        }
    }
}
