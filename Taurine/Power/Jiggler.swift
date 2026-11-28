import AppKit
import CoreGraphics

/// "Look active": chat apps such as Teams and Slack mark you away when the
/// Mac has had no input for a while. Keeping the Mac awake doesn't change
/// that, so while it's on, Taurine posts a mouse move to where the pointer
/// already is whenever you've been idle for a minute. The pointer doesn't
/// move. Posting input needs the Accessibility permission.
@MainActor
final class Jiggler {
    private var timer: Timer?
    /// Seconds without input before a nudge
    static let idleBeforeNudge: TimeInterval = 50

    var isRunning: Bool { timer != nil }

    /// Whether macOS lets Taurine post input
    static var hasPermission: Bool { CGPreflightPostEventAccess() }

    /// Asks for the permission; macOS shows its own prompt the first time
    @discardableResult
    static func requestPermission() -> Bool { CGRequestPostEventAccess() }

    static func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func setRunning(_ running: Bool) {
        if running, timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
                MainActor.assumeIsolated { Self.nudgeIfIdle() }
            }
        } else if !running {
            timer?.invalidate()
            timer = nil
        }
    }

    static var idleSeconds: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
    }

    private static func nudgeIfIdle() {
        // Not when the screen's been put to sleep on purpose (hot corner, ⌃⇧⏏): a nudge would wake it
        guard idleSeconds >= idleBeforeNudge, hasPermission, CGDisplayIsAsleep(CGMainDisplayID()) == 0,
              let location = CGEvent(source: nil)?.location,
              let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: .mouseMoved,
                                  mouseCursorPosition: location, mouseButton: .left) else { return }
        event.post(tap: .cghidEventTap)
    }
}
