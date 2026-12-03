import AppKit
import SwiftUI

@main
struct AudioWatchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = SettingsStore()
    @State private var app = AppState()
    @State private var engine = VizEngine()

    init() { Updater.runSelfTestIfAsked() }

    var body: some Scene {
        Window("soundwatch", id: "main") {
            ContentView(store: store, app: app, engine: engine)
                .frame(minWidth: 420, minHeight: 300)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.checkNow() }
                Button("What's New…") { app.startChangelog() }
            }
            VizCommands(store: store, app: app)
            CommandGroup(replacing: .help) {
                Button("How to Use soundwatch") { app.startIntro() }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The app's own UI (settings sidebar, detached windows, popovers, dialogs) is always dark, whatever the
        // system appearance (user, 2026-12-01). The mode gallery sets its own light look.
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A few seconds in, so the window (and first-launch intro) is up before any update prompt.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            Updater.shared.checkOnLaunch()
        }
    }
}

struct VizCommands: Commands {
    @Bindable var store: SettingsStore
    @Bindable var app: AppState

    var body: some Commands {
        CommandMenu("Visualizer") {
            ForEach(Array(VizMode.stable.prefix(9).enumerated()), id: \.element) { i, mode in
                Button(mode.title) { store.v.mode = mode }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
                    .disabled(app.textEditing)
            }
            Menu("Experimental") {
                ForEach(VizMode.experimental) { mode in
                    Button(mode.title) { store.v.mode = mode }
                }
            }
            Divider()
            Button("Next Preset") { app.stepPreset(1, store) }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(app.textEditing || store.presetNames.isEmpty)
            Button("Previous Preset") { app.stepPreset(-1, store) }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(app.textEditing || store.presetNames.isEmpty)
            Divider()
            Button(app.showSettings ? "Hide Settings" : "Show Settings") { app.showSettings.toggle() }
                .keyboardShortcut("s", modifiers: [])
                .disabled(app.textEditing || (app.overlay && !app.settingsDetached))
            Button(app.frozen ? "Unfreeze" : "Freeze Frame") { app.frozen.toggle() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(app.textEditing)
            Button(app.showNodes ? "Hide Nodes" : "Show Nodes") { app.toggleNodes() }
                .keyboardShortcut("n", modifiers: [])
                .disabled(app.textEditing || (app.overlay && !app.nodesDetached))
            Button("Centre View") { app.camera.centre() }
                .keyboardShortcut("r", modifiers: [])
                .disabled(app.textEditing)
            Button("Toggle Full Screen") { app.window?.toggleFullScreen(nil) }
                .keyboardShortcut("f", modifiers: [])
                .disabled(app.textEditing)
            Button("Overlay Mode (Esc to Exit)") { app.overlay = true }
                .keyboardShortcut("t", modifiers: [])
                .disabled(app.textEditing || app.overlay)
        }
    }
}

/// Grabs the hosting NSWindow so we can make it transparent / floating.
struct WindowAccessor: NSViewRepresentable {
    var onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let v = WindowView()
        v.onWindow = onWindow
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class WindowView: NSView {
        var onWindow: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { DispatchQueue.main.async { self.onWindow?(window) } }
        }
    }
}
