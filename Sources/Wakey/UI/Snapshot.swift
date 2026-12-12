import AppKit
import SwiftUI
import WakeyCore

/// `Wakey --snapshot <dir>` renders the menu panel, the menu bar icon and the Settings window to PNG
/// files in every language and appearance. Everything is drawn from made-up scenarios
/// (`AppModel.freeze`), so the pictures don't depend on what this Mac is doing. Nothing is changed on
/// the system: the models never apply or save anything.
@MainActor
enum Snapshot {
    /// A named state of the Mac and of Wakey's switches.
    private struct Shot {
        var name: String
        var scenario: AppModel.Scenario
        /// Preferences and switches, set before the model is frozen.
        var prepare: @MainActor (AppModel) -> Void = { _ in }
        var advanced = false
    }

    static func run(directory: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        for shot in shots {
            let model = frozenModel(shot)
            var sheets: [Bool: [NSBitmapImageRep]] = [:]
            for language in AppLanguage.allCases {
                model.language = language
                for dark in [false, true] {
                    guard let panel = bitmap(panel(model, advanced: shot.advanced), dark: dark) else { continue }
                    write(panel, to: folder.appendingPathComponent("\(shot.name)-\(language.rawValue)-\(appearance(dark)).png"))
                    sheets[dark, default: []].append(panel)
                }
            }
            // The three languages side by side, to compare wrapping and height at a glance.
            for (dark, panels) in sheets {
                write(row(panels, gap: 48), to: folder.appendingPathComponent("\(shot.name)-\(appearance(dark)).png"))
            }
        }

        // The README pictures: "working on AC", rounded like the real menu, light and dark side by side.
        let working = frozenModel(shots[0])
        for language in AppLanguage.allCases {
            working.language = language
            let rounded = [false, true].compactMap { dark in
                bitmap(panel(working, advanced: false).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)), dark: dark)
            }
            write(row(rounded, gap: 64), to: folder.appendingPathComponent("readme-menu-\(language.rawValue).png"))
        }

        writeSettings(to: folder)
        writeWelcome(to: folder)
        writeMenuBarSheets(to: folder)
        print("Saved snapshots to \(folder.path)")
    }

    // MARK: Scenarios

    /// "working" comes first: the README pictures are made from it.
    private static var shots: [Shot] {
        let working = AIStatus(working: [.claude, .chatGPT], running: [.claude, .chatGPT])
        let idle = AIStatus(running: [.claude, .chatGPT])
        // Claude Code holds a sleep assertion of its own, as it does on a real Mac.
        let othersBlock = AIStatus(running: [.claude, .chatGPT], holdingSleep: [.claude])
        var clamshell = laptop()
        clamshell.lidClosed = true
        clamshell.externalDisplay = true
        var desktop = SystemState()
        desktop.hasLid = false
        desktop.externalDisplay = true
        let lidAway: @MainActor (AppModel) -> Void = { $0.lidAway = true }
        return [
            Shot(name: "working", scenario: .init(system: laptop(), ai: working)),
            Shot(name: "working-advanced", scenario: .init(system: laptop(), ai: working), advanced: true),
            Shot(name: "idle", scenario: .init(system: laptop(), ai: idle)),
            Shot(name: "off", scenario: .init(system: laptop(), ai: working), prepare: { $0.setAuto(false) }),
            Shot(
                name: "off-manual", scenario: .init(system: laptop(), ai: idle),
                prepare: { $0.setAuto(false); $0.manualIdle = true }, advanced: true
            ),
            Shot(name: "others-block", scenario: .init(system: laptop(), ai: othersBlock)),
            Shot(name: "release-wait", scenario: .init(system: laptop(), ai: idle, lastWorkMinutesAgo: 2)),
            Shot(name: "paused-on-battery", scenario: .init(system: laptop(onBattery: true), ai: working)),
            Shot(name: "idle-on-battery", scenario: .init(system: laptop(onBattery: true), ai: idle)),
            Shot(
                name: "battery-floor", scenario: .init(system: laptop(onBattery: true, percent: 15), ai: working),
                prepare: { $0.keepOnBattery = true }
            ),
            Shot(name: "timer-running", scenario: .init(system: laptop(), ai: working, timer: .hours2, timerMinutesLeft: 85)),
            Shot(name: "timer-ended", scenario: .init(system: laptop(), ai: idle, pausedByTimer: true)),
            Shot(name: "timer-ended-others-block", scenario: .init(system: laptop(), ai: othersBlock, pausedByTimer: true)),
            Shot(name: "clamshell", scenario: .init(system: clamshell, ai: working)),
            Shot(name: "clamshell-no-helper", scenario: .init(system: clamshell, ai: working, helper: .notInstalled)),
            Shot(name: "lid-needs-install", scenario: .init(system: laptop(), ai: idle, helper: .notInstalled), prepare: lidAway),
            Shot(name: "lid-needs-approval", scenario: .init(system: laptop(), ai: idle, helper: .needsApproval), prepare: lidAway),
            Shot(name: "lid-failed", scenario: .init(system: laptop(), ai: working, helperFailing: true), prepare: lidAway),
            Shot(
                name: "manual", scenario: .init(system: laptop(), ai: idle),
                prepare: { $0.manualIdle = true; $0.manualDisplay = true }, advanced: true
            ),
            Shot(name: "standby", scenario: .init(system: laptop(), ai: idle), prepare: { $0.remoteStandby = true }),
            Shot(
                name: "standby-remote", scenario: .init(system: laptop(), ai: idle, remote: [.ssh]),
                prepare: { $0.remoteStandby = true; $0.standbyScope = .whileConnected }
            ),
            Shot(name: "desktop", scenario: .init(system: desktop, ai: working)),
            Shot(name: "desktop-advanced", scenario: .init(system: desktop, ai: working), advanced: true)
        ]
    }

    /// A MacBook with the lid open and no external display.
    private static func laptop(onBattery: Bool = false, percent: Int? = nil) -> SystemState {
        var system = SystemState()
        system.hasBattery = true
        system.onBattery = onBattery
        system.batteryPercent = percent ?? (onBattery ? 64 : 80)
        return system
    }

    /// A fresh model each time, with Wakey's defaults rather than this Mac's saved preferences.
    private static func frozenModel(_ shot: Shot) -> AppModel {
        let model = AppModel(applyEffects: false)
        model.setAuto(true)
        model.lidAway = false
        model.keepOnBattery = false
        model.remoteStandby = false
        model.standbyScope = .always
        model.clamshellAuto = true
        model.thermalGuard = true
        model.batteryFloor = 20
        model.releaseMinutes = 5
        model.watch = WatchSettings()
        model.customAgents = ""
        shot.prepare(model)
        model.freeze(shot.scenario)
        model.refresh()
        return model
    }

    private static func panel(_ model: AppModel, advanced: Bool) -> some View {
        MenuPanel(showAdvanced: advanced)
            .environmentObject(model)
            .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Settings and Welcome

    /// Every tab in every language at the window's fixed size, to see that nothing is cut: as all is
    /// well, and with every hint and error a tab can show. Then a desktop Mac, without lid or battery.
    private static func writeSettings(to folder: URL) {
        var troubled = AppModel.Scenario(system: laptop(), ai: AIStatus(running: [.claude]), helper: .needsApproval)
        troubled.helperError = "The operation couldn’t be completed. Operation not permitted"
        troubled.notifications = .denied
        troubled.launchAtLoginFailed = true
        troubled.hooksError = .invalidSettings
        var desktop = SystemState()
        desktop.hasLid = false
        let models: [(String, AppModel)] = [
            ("", frozenModel(shots[0])),
            ("-troubled", frozenModel(Shot(name: "troubled", scenario: troubled, prepare: {
                $0.lidAway = true
                $0.customAgents = "aider, opencode"
                $0.watch.terminal = false
            }))),
            ("-desktop", frozenModel(Shot(name: "desktop", scenario: .init(system: desktop, ai: AIStatus(), helper: .notInstalled))))
        ]
        let tabs: [(SettingsTab, String)] = [(.general, "general"), (.lid, "lid"), (.detection, "detection"), (.about, "about")]
        for (variant, model) in models {
            for language in AppLanguage.allCases {
                model.language = language
                for (tab, tabName) in tabs {
                    // The other states change only General, Lid mode and Detection; the desktop is checked in English.
                    if variant == "-troubled", tab == .about { continue }
                    if variant == "-desktop", tab != .general || language != .english { continue }
                    model.settingsTab = tab
                    for dark in [false, true] where !dark || (variant.isEmpty && language == .english) {
                        let view = SettingsView().environmentObject(model).background(Color(nsColor: .windowBackgroundColor))
                        let name = "settings-\(tabName)\(variant)-\(language.rawValue)-\(appearance(dark))"
                        write(bitmap(view, dark: dark), to: folder.appendingPathComponent("\(name).png"))
                    }
                }
            }
        }
    }

    /// The Welcome window of a new install on a laptop, in every language; unplugged, where the
    /// battery row asks for attention; and with the hints and errors its rows can show.
    private static func writeWelcome(to folder: URL) {
        var newInstall = AppModel.Scenario(system: laptop(), ai: AIStatus(running: [.claude]), helper: .notInstalled)
        newInstall.notifications = .notAsked
        var unplugged = newInstall
        unplugged.system = laptop(onBattery: true)
        var troubled = newInstall
        troubled.helper = .needsApproval
        troubled.launchAtLoginFailed = true
        let shots: [(String, AppModel.Scenario, [AppLanguage], [Bool])] = [
            ("welcome", newInstall, AppLanguage.allCases, [false, true]),
            ("welcome-on-battery", unplugged, [.english], [false]),
            ("welcome-troubled", troubled, AppLanguage.allCases, [false])
        ]
        for (name, scenario, languages, appearances) in shots {
            let model = frozenModel(Shot(name: name, scenario: scenario))
            for language in languages {
                model.language = language
                for dark in appearances {
                    let view = WelcomeView {}.environmentObject(model).background(Color(nsColor: .windowBackgroundColor))
                    let suffix = dark ? "-dark" : ""
                    write(bitmap(view, dark: dark), to: folder.appendingPathComponent("\(name)-\(language.rawValue)\(suffix).png"))
                }
            }
        }
    }

    // MARK: Menu bar icon

    /// Every icon state plus lid mode, without and with the time left on the timer, on a light and a dark
    /// menu bar at 1x and 2x. The `-zoom` copies are blown up without smoothing, to check the pixels.
    private static func writeMenuBarSheets(to folder: URL) {
        let states: [(MenuBarPresence, Bool)] = [(.off, false), (.armed, false), (.holding, false), (.attention, false), (.holding, true)]
        let texts: [String?] = [nil] + AppLanguage.allCases.map { AppModel.shortDuration(minutes: 65, language: $0) }
        let rows = texts.map { text in states.map { MenuBarIcon.image(presence: $0.0, lidMode: $0.1, text: text) } }
        for dark in [false, true] {
            for scale in [1, 2] {
                guard let sheet = iconSheet(rows, scale: CGFloat(scale), dark: dark) else { continue }
                let name = "menubar-states-\(appearance(dark))@\(scale)x"
                write(sheet, to: folder.appendingPathComponent("\(name).png"))
                write(magnified(sheet, by: 4 / scale), to: folder.appendingPathComponent("\(name)-zoom.png"))
            }
        }
    }

    /// Tinted as macOS tints template images: black on a light menu bar, white on a dark one.
    private static func iconSheet(_ rows: [[NSImage]], scale: CGFloat, dark: Bool) -> NSBitmapImageRep? {
        let columns = rows[0].indices.map { column in rows.map { $0[column].size.width }.max() ?? 18 }
        let gap: CGFloat = 16, rowHeight: CGFloat = 26
        let width = columns.reduce(gap) { $0 + $1 + gap }
        let height = CGFloat(rows.count) * rowHeight + 8
        // The point size has to be set before the context is made: the context takes its scale from it.
        guard let canvas = canvas(width: Int(width * scale), height: Int(height * scale)) else { return nil }
        canvas.size = NSSize(width: width, height: height)
        guard let context = NSGraphicsContext(bitmapImageRep: canvas) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor(white: dark ? 0.16 : 0.94, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        let ink = dark ? NSColor.white : NSColor.black
        for (index, images) in rows.enumerated() {
            var x = gap
            for (column, image) in images.enumerated() {
                let tinted = NSImage(size: image.size, flipped: false) { rect in
                    image.draw(in: rect)
                    ink.set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                let y = height - 4 - CGFloat(index + 1) * rowHeight + (rowHeight - image.size.height) / 2
                tinted.draw(in: NSRect(origin: NSPoint(x: x, y: y), size: image.size))
                x += columns[column] + gap
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        return canvas
    }

    private static func magnified(_ bitmap: NSBitmapImageRep?, by factor: Int) -> NSBitmapImageRep? {
        // Drawn as a CGImage, pixel for pixel: the rep's point size would shrink a 2x sheet to a quarter.
        guard let bitmap, let image = bitmap.cgImage,
              let canvas = canvas(width: bitmap.pixelsWide * factor, height: bitmap.pixelsHigh * factor),
              let context = NSGraphicsContext(bitmapImageRep: canvas) else { return nil }
        context.cgContext.interpolationQuality = .none
        context.cgContext.draw(image, in: CGRect(x: 0, y: 0, width: canvas.pixelsWide, height: canvas.pixelsHigh))
        context.flushGraphics()
        return canvas
    }

    // MARK: Rendering

    /// Checkboxes and switches draw in their inactive colors here: the binary is linked as built with the
    /// macOS 13 SDK, and AppKit then wants a real key window of an active app. A window subclass that
    /// claims to be key and an app that claims to be active don't change that.
    private static func bitmap<V: View>(_ view: V, dark: Bool) -> NSBitmapImageRep? {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        NSApp.appearance = appearance
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
        host.appearance = appearance
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap
    }

    private static func row(_ bitmaps: [NSBitmapImageRep], gap: Int) -> NSBitmapImageRep? {
        guard !bitmaps.isEmpty else { return nil }
        let width = bitmaps.reduce(-gap) { $0 + $1.pixelsWide + gap }
        let height = bitmaps.map(\.pixelsHigh).max() ?? 0
        guard let canvas = canvas(width: width, height: height), let context = NSGraphicsContext(bitmapImageRep: canvas) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        var x = 0
        for bitmap in bitmaps {
            bitmap.draw(in: NSRect(x: x, y: height - bitmap.pixelsHigh, width: bitmap.pixelsWide, height: bitmap.pixelsHigh))
            x += bitmap.pixelsWide + gap
        }
        NSGraphicsContext.restoreGraphicsState()
        return canvas
    }

    private static func canvas(width: Int, height: Int) -> NSBitmapImageRep? {
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )
    }

    private static func appearance(_ dark: Bool) -> String { dark ? "dark" : "light" }

    private static func write(_ bitmap: NSBitmapImageRep?, to url: URL) {
        try? bitmap?.representation(using: .png, properties: [:])?.write(to: url)
    }
}
