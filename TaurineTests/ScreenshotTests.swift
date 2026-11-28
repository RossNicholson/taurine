import XCTest
import SwiftUI
@testable import Taurine

/// Renders the panel and its popovers with demo state, for the website and
/// for checking the design, and draws the app icon. Skipped unless
/// SCREENSHOTS (or ICON_DIR) names an output folder: `make screenshots`, `make icon`.
@MainActor
final class ScreenshotTests: XCTestCase {
    private let suite = "TaurineScreenshots"

    private func outputFolder(_ variable: String) throws -> URL {
        guard let dir = ProcessInfo.processInfo.environment[variable], !dir.isEmpty else {
            throw XCTSkip("Set \(variable) to render")
        }
        let url = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func freshPrefs() -> Preferences {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return Preferences(defaults: defaults)
    }

    private enum Scene { case sleeping, timer, forever, automatic, battery }

    private func demo(_ scene: Scene) -> (AwakeController, Preferences) {
        let prefs = freshPrefs()
        let controller = AwakeController(prefs: prefs, power: .none, closedLid: ClosedLid())
        let now = Date()
        Demo.show(on: controller, prefs: prefs, now: now)
        let laptop = PowerSource(hasBattery: true, percent: 64, onAC: false, charging: false)
        switch scene {
        case .sleeping:
            var triggers = TriggerSettings()
            triggers.add(.command)
            triggers.commands = ["claude", "xcodebuild"]
            triggers.add(.power)
            prefs.triggers = triggers
            controller.showDemo(timer: nil, power: laptop)
        case .timer:
            break
        case .forever:
            controller.showDemo(timer: AwakeTimer(started: now.addingTimeInterval(-65 * 60), ends: nil))
        case .automatic:
            controller.showDemo(timer: nil, holds: [Hold(pid: 99_999, label: "make release", since: now.addingTimeInterval(-6 * 60))],
                                triggers: [Reason(source: .trigger(.command), text: "claude is working"),
                                           Reason(source: .trigger(.appOpen), text: "Xcode is open"),
                                           Reason(source: .trigger(.network), text: "Network busy", windingDown: true)])
        case .battery:
            controller.showDemo(timer: nil, holds: [], triggers: [],
                                power: PowerSource(hasBattery: true, percent: 18, onAC: false, charging: false),
                                pausedForBattery: true)
        }
        return (controller, prefs)
    }

    private func panel(_ controller: AwakeController, _ prefs: Preferences) -> some View {
        PanelView()
            .environmentObject(controller)
            .environmentObject(prefs)
            .environmentObject(SelfUpdater(app: .taurine))
    }

    func testRenderPanel() throws {
        let out = try outputFolder("SCREENSHOTS")
        let size = NSSize(width: 320, height: 760)
        for dark in [false, true] {
            let (controller, prefs) = demo(.timer)
            try Snapshot.panel(dark: dark, size: size, to: out.appendingPathComponent("panel\(dark ? "-dark" : "-light").png")) {
                panel(controller, prefs)
            }
        }
        for (name, scene) in [("sleeping", Scene.sleeping), ("forever", .forever), ("automatic", .automatic), ("battery", .battery)] {
            let (controller, prefs) = demo(scene)
            try Snapshot.panel(size: size, to: out.appendingPathComponent("panel-\(name).png")) {
                panel(controller, prefs)
            }
        }
    }

    func testRenderPopovers() throws {
        let out = try outputFolder("SCREENSHOTS")
        // As they'd look on a MacBook with Taurine installed
        CommandLineTool.appURLForScreenshots = URL(fileURLWithPath: "/Applications/Taurine.app")
        UserDefaults.standard.set(true, forKey: "pretendLaptop")
        defer {
            CommandLineTool.appURLForScreenshots = nil
            UserDefaults.standard.removeObject(forKey: "pretendLaptop")
        }
        for tab in [SettingsView.Tab.general, .power, .extras] {
            for dark in [false, true] {
                let (controller, prefs) = demo(.timer)
                prefs.hotKey = HotKeyCombo(keyCode: 17, modifiers: UInt32(0x0100 | 0x0800 | 0x1000), key: "T")
                prefs.closedLid = tab == .power
                prefs.lookActive = tab == .power
                let name = "settings-\(tab)\(dark ? "-dark" : "")"
                try Snapshot.panel(dark: dark, to: out.appendingPathComponent("\(name).png")) {
                    SettingsView(tab: tab)
                        .environmentObject(controller)
                        .environmentObject(prefs)
                        .environmentObject(controller.closedLid)
                        .environmentObject(SelfUpdater(app: .taurine))
                        .environmentObject(ShortcutCenter.shared)
                }
            }
        }
        for kind in [TriggerKind.command, .appOpen, .network, .schedule, .wifi] {
            let (controller, prefs) = demo(.timer)
            prefs.triggers.wifiNetworks = ["Home", "Studio 5G"]
            try Snapshot.panel(to: out.appendingPathComponent("trigger-\(kind.rawValue).png")) {
                TriggerEditor(kind: kind) {}
                    .environmentObject(controller)
                    .environmentObject(prefs)
            }
        }
        try Snapshot.panel(to: out.appendingPathComponent("about.png")) {
            AboutPopover(app: .taurine, hidingInstalledApps: false) { Mascot(size: 56) }
        }
    }

    func testRenderMascot() throws {
        let out = try outputFolder("SCREENSHOTS")
        try Snapshot.png(Mascot(size: 560, disc: nil).frame(width: 560, height: 560), size: NSSize(width: 560, height: 560),
                         to: out.appendingPathComponent("mascot.png"), transparent: true, exactPixels: true)
        let moods = HStack(spacing: 16) {
            Mascot(mood: .sleepy, size: 120)
            Mascot(mood: .awake, size: 120)
            Mascot(mood: .awake, size: 120, fizz: 0.7)
            Mascot(mood: .sleepy, size: 40)
            Mascot(mood: .awake, size: 40)
        }.padding(20).background(AppColors.ground)
        try Snapshot.png(moods, size: NSSize(width: 660, height: 160), to: out.appendingPathComponent("mascot-moods.png"))
        let levels: [Double?] = [nil, 1, 0.75, 0.5, 0.2, 0.05]
        let icons = VStack(spacing: 10) {
            HStack(spacing: 12) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                    Image(nsImage: MenuBarIcon.image(level: level))
                }
            }
            HStack(spacing: 12) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                    Image(nsImage: MenuBarIcon.image(level: level)).renderingMode(.template).foregroundStyle(.white)
                        .scaleEffect(3).frame(width: 60, height: 60)
                }
            }
            .background(Color(hex: 0x2B2F40))
        }.padding(10).background(Color.white)
        try Snapshot.png(icons, size: NSSize(width: 420, height: 120), to: out.appendingPathComponent("menubar-icon.png"))
    }

    /// Pieces for the website: the menu bar strip and the share card
    func testRenderWebsiteImages() throws {
        let out = try outputFolder("SCREENSHOTS")
        try Snapshot.png(MenuBarStrip(), size: NSSize(width: 336, height: 34), to: out.appendingPathComponent("menubar.png"),
                         transparent: true)
        try Snapshot.png(ShareCard(), size: NSSize(width: 1200, height: 630), to: out.appendingPathComponent("og-image.png"),
                         exactPixels: true)
    }

    /// The app icon: the can on a butter squircle, at every size
    func testAppIcon() throws {
        let dir = try outputFolder("ICON_DIR")
        let sizes: [(String, CGFloat)] = [
            ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
            ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
            ("icon_512x512", 512), ("icon_512x512@2x", 1024),
        ]
        for (name, pixels) in sizes {
            try Snapshot.png(AppIconView().frame(width: pixels, height: pixels), size: NSSize(width: pixels, height: pixels),
                             to: dir.appendingPathComponent("\(name).png"), transparent: true, exactPixels: true)
        }
    }
}

/// macOS icon grid: an 824/1024 rounded square with a soft shadow
struct AppIconView: View {
    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width
            let tile = side * 824 / 1024
            ZStack {
                RoundedRectangle(cornerRadius: tile * 0.225, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xF8EAB9), AppColors.butter],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: tile, height: tile)
                    .shadow(color: .black.opacity(0.22), radius: side * 0.012, y: side * 0.01)
                Mascot(mood: .awake, size: tile * 0.98, disc: nil, fizz: 0.55)
                    .offset(y: tile * 0.0)
            }
            .frame(width: side, height: side)
        }
    }
}

/// A slice of a dark menu bar with Taurine's can and time left
private struct MenuBarStrip: View {
    var body: some View {
        HStack(spacing: 18) {
            HStack(spacing: 2) {
                Image(nsImage: MenuBarIcon.image(level: 0.62)).renderingMode(.template)
                Text("1:22").font(.system(size: 12, weight: .medium)).monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
            Image(systemName: "wifi").font(.system(size: 13, weight: .semibold))
            Image(systemName: "battery.75percent").font(.system(size: 15))
            Text("Sat 28 Nov   14:20").font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(width: 336, height: 34, alignment: .trailing)
        .background(LinearGradient(colors: [Color(hex: 0x3A3F55), Color(hex: 0x2B2F40)], startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 8))
    }
}

/// The 1200×630 card shown when the page is shared
private struct ShareCard: View {
    var body: some View {
        HStack(spacing: 40) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Taurine").font(.display(44, relativeTo: .title)).textCase(.uppercase).opacity(0.7)
                Text("Keeps your\nMac awake").font(.display(96, relativeTo: .largeTitle)).textCase(.uppercase)
                    .lineSpacing(-6)
                Text("A menu bar app for your Mac").font(.mono(22))
            }
            Spacer(minLength: 0)
            Mascot(mood: .awake, size: 420, disc: Color.white.opacity(0.45))
        }
        .foregroundStyle(AppColors.ink)
        .padding(.horizontal, 80)
        .frame(width: 1200, height: 630)
        .background(AppColors.butter)
    }
}
