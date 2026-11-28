import Foundation
import IOKit
import IOKit.ps

/// The battery and charger, as macOS reports them
struct PowerSource: Equatable, Sendable {
    var hasBattery: Bool
    /// 0...100, nil without a battery
    var percent: Int?
    var onAC: Bool
    var charging: Bool

    /// A desktop Mac: no battery, always on the mains
    static let none = PowerSource(hasBattery: false, percent: nil, onAC: true, charging: false)

    static func read() -> PowerSource {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return .none }
        let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        let onAC = providing != kIOPMBatteryPowerKey
        guard let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return PowerSource(hasBattery: false, percent: nil, onAC: onAC, charging: false)
        }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  description[kIOPSIsPresentKey] as? Bool ?? true else { continue }
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let percent = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            return PowerSource(hasBattery: true, percent: percent, onAC: onAC, charging: charging)
        }
        return PowerSource(hasBattery: false, percent: nil, onAC: onAC, charging: false)
    }
}

enum MacHardware {
    /// MacBooks report whether their lid is shut; desktops have no such thing
    static let hasLid: Bool = {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
        return value != nil
    }()

    /// Whether the lid is shut right now (false on desktops)
    static var lidClosed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
        return (value as? Bool) ?? false
    }
}
