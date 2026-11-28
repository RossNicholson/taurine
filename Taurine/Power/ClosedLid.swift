import AppKit
import ServiceManagement

/// Closed-lid mode: keeps a MacBook running with its lid shut, without the
/// charger, screen and keyboard Apple's clamshell mode needs. macOS only
/// allows that through its "never sleep" setting, which needs root, so a
/// small helper (TaurineHelper, installed with your approval) switches it.
///
/// Safety: the setting is only on while Taurine is keeping the Mac awake.
/// The connection to the helper stays open while it's on; if Taurine quits or
/// crashes, the helper sees the connection go and switches it off. The helper
/// also switches it off whenever it starts, e.g. after a restart.
@MainActor
final class ClosedLid: ObservableObject {
    enum Status: Equatable {
        /// Not set up yet
        case notInstalled
        /// Waiting for you in System Settings → General → Login Items
        case needsApproval
        case ready
        case failed(String)
    }

    @Published private(set) var status: Status = .notInstalled
    /// "Never sleep" is on right now
    @Published private(set) var isActive = false
    @Published private(set) var lastError: String?

    private let service = SMAppService.daemon(plistName: HelperInfo.plistName)
    private var connection: NSXPCConnection?
    /// What we last asked the helper for, so repeated calls don't go out
    private var wanted = false
    /// Reconnections since the last success, so a helper that can't start isn't retried forever
    private var retries = 0
    /// Retries ran out: don't ask again until closed-lid mode is next switched off
    private var gaveUp = false

    init() {
        refreshStatus()
    }

    func refreshStatus() {
        switch service.status {
        case .enabled: status = .ready
        case .requiresApproval: status = .needsApproval
        case .notRegistered, .notFound: status = .notInstalled
        @unknown default: status = .notInstalled
        }
    }

    /// Installs the helper. macOS then asks you to allow it in Login Items.
    func install() {
        lastError = nil
        do {
            try service.register()
        } catch {
            // "Operation not permitted" here means it's waiting for approval
            if service.status != .requiresApproval {
                lastError = "Couldn't install the helper: \(error.localizedDescription)"
            }
        }
        refreshStatus()
        if status == .needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func uninstall() {
        set(false)
        do {
            try service.unregister()
        } catch {
            lastError = "Couldn't remove the helper: \(error.localizedDescription)"
        }
        refreshStatus()
    }

    /// Switches "never sleep" on or off through the helper
    func set(_ on: Bool) {
        if !on { gaveUp = false; retries = 0 }
        if on && gaveUp { return }
        guard on != wanted || (on && connection == nil) else { return }
        wanted = on
        // The helper may have been approved in System Settings since we last looked
        if status != .ready { refreshStatus() }
        guard status == .ready else {
            if !on { isActive = false }
            return
        }
        if on {
            let proxy = helperProxy()
            proxy?.setSleepDisabled(true) { [weak self] ok, message in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isActive = ok && self.wanted
                    if ok { self.retries = 0 }
                    self.lastError = ok ? nil : "Closed-lid mode didn't start: \(message ?? "unknown error")"
                }
            }
        } else {
            guard let proxy = connection.flatMap({ helperProxy(on: $0) }) else {
                isActive = false
                return
            }
            proxy.setSleepDisabled(false) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self, !self.wanted else { return }
                    self.isActive = false
                    // Nothing more to ask: closing the connection is safe now
                    self.connection?.invalidate()
                    self.connection = nil
                }
            }
        }
    }

    private func helperProxy() -> TaurineHelperProtocol? {
        if connection == nil {
            let new = NSXPCConnection(machServiceName: HelperInfo.machService, options: .privileged)
            new.remoteObjectInterface = NSXPCInterface(with: TaurineHelperProtocol.self)
            new.setCodeSigningRequirement(HelperInfo.helperRequirement)
            // Only this connection's end counts: an older one closing late mustn't drop a newer one
            new.invalidationHandler = { [weak self, weak new] in
                Task { @MainActor in self?.connectionLost(new) }
            }
            new.interruptionHandler = { [weak self, weak new] in
                Task { @MainActor in self?.connectionLost(new) }
            }
            new.resume()
            connection = new
        }
        return connection.flatMap { helperProxy(on: $0) }
    }

    private func helperProxy(on connection: NSXPCConnection) -> TaurineHelperProtocol? {
        connection.remoteObjectProxyWithErrorHandler { [weak self] error in
            Task { @MainActor in
                self?.lastError = "Couldn't reach the closed-lid helper: \(error.localizedDescription)"
                self?.isActive = false
            }
        } as? TaurineHelperProtocol
    }

    /// The helper went away (or was restarted): it has switched "never sleep"
    /// off, so ask again if it's still wanted
    private func connectionLost(_ lost: NSXPCConnection?) {
        guard let lost, lost === connection else { return }
        connection = nil
        isActive = false
        guard wanted else { return }
        wanted = false
        retries += 1
        if retries <= 3 {
            set(true)
        } else {
            gaveUp = true
            lastError = "The closed-lid helper keeps stopping. Try turning closed-lid mode off and on."
        }
    }
}
