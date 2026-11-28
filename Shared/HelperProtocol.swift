import Foundation

/// How the app talks to TaurineHelper, the small root helper behind closed-lid
/// mode. The helper only ever runs `pmset -a disablesleep 0|1`.
@objc protocol TaurineHelperProtocol {
    /// Turns macOS's "never sleep" setting on or off. Replies whether it
    /// worked, and why not if it didn't.
    func setSleepDisabled(_ disabled: Bool, reply: @escaping @Sendable (Bool, String?) -> Void)
    /// Whether "never sleep" is on right now
    func sleepDisabled(reply: @escaping @Sendable (Bool) -> Void)
    /// The helper's version, so the app can tell when it needs updating
    func version(reply: @escaping @Sendable (String) -> Void)
}

enum HelperInfo {
    static let machService = "com.rossnicholson.Taurine.Helper"
    static let plistName = "com.rossnicholson.Taurine.Helper.plist"
    /// Bump when the helper changes, so an older registered copy is replaced
    static let version = "1"
    static let teamID = "5HQ5V9NP82"

    /// Only Taurine itself may talk to the helper
    static let appRequirement =
        "anchor apple generic and identifier \"com.rossnicholson.Taurine\" and certificate leaf[subject.OU] = \"\(teamID)\""
    /// And the app only talks to the real helper
    static let helperRequirement =
        "anchor apple generic and identifier \"com.rossnicholson.Taurine.Helper\" and certificate leaf[subject.OU] = \"\(teamID)\""
}
