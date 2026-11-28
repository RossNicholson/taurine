import Foundation
import IOKit.pwr_mgt

/// The power assertions that keep the Mac (and optionally its screen) from
/// idle sleep, the same way `caffeinate` does. They show in `pmset -g
/// assertions` under Taurine's name, and macOS drops them if Taurine quits.
@MainActor
final class PowerAssertion {
    private var system: IOPMAssertionID?
    private var display: IOPMAssertionID?
    private var name = ""

    private(set) var holdsSystem = false
    private(set) var holdsDisplay = false

    /// Hold (or let go of) each assertion. `name` is what `pmset` shows.
    func update(system wantSystem: Bool, display wantDisplay: Bool, name newName: String) {
        if newName != name {
            // Renamed in place: letting go and taking new ones would leave a
            // moment with nothing holding the Mac awake
            name = newName
            for id in [system, display].compactMap({ $0 }) {
                IOPMAssertionSetProperty(id, kIOPMAssertionNameKey as CFString, name as CFString)
            }
        }
        if wantSystem, system == nil {
            system = Self.create(kIOPMAssertionTypePreventUserIdleSystemSleep, name: name)
        } else if !wantSystem, let id = system {
            IOPMAssertionRelease(id)
            system = nil
        }
        if wantDisplay, display == nil {
            display = Self.create(kIOPMAssertionTypePreventUserIdleDisplaySleep, name: name)
        } else if !wantDisplay, let id = display {
            IOPMAssertionRelease(id)
            display = nil
        }
        holdsSystem = system != nil
        holdsDisplay = display != nil
    }

    func release() {
        if let system { IOPMAssertionRelease(system) }
        if let display { IOPMAssertionRelease(display) }
        system = nil
        display = nil
        holdsSystem = false
        holdsDisplay = false
    }

    private static func create(_ type: String, name: String) -> IOPMAssertionID? {
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 name as CFString, &id)
        return result == kIOReturnSuccess ? id : nil
    }
}
