import Foundation

/// What's new, per release. Shown once after the app has been updated (`ChangelogOverlay`), and from the menu
/// (soundwatch ▸ What's New…). **Add an entry for every user-facing change** to the release being worked on (the
/// first entry; create it with the next version number if the top one is already released). At release time set its
/// `date` to the release's date and time (local, "yyyy-MM-dd HH:mm"). Newest first.
enum Changelog {
    enum Kind: String {
        case new, improved, fixed, removed
        /// The tag's text.
        var label: String { self == .improved ? "IMPROVEMENT" : rawValue.uppercased() }
    }

    struct Item: Identifiable {
        let id = UUID()
        let kind: Kind
        /// Short upper-case tag beside the kind, e.g. "ANIME", "SETTINGS" (optional).
        var area: String? = nil
        let title: String
        let text: String
    }

    struct Release: Identifiable {
        var id: String { version }
        let version: String
        /// Local release time, "yyyy-MM-dd HH:mm".
        let date: String
        let items: [Item]
    }

    static let releases: [Release] = [
        Release(version: "1.52", date: "2026-12-05 12:00", items: [   // date: set at release
            Item(kind: .improved, area: "PERFORMANCE", title: "Faster small dots in Field and Image Particles",
                 text: "Small dots (Points style) cost a quarter of the drawing work. Ice Planet-style Field scenes: about 60 → 100 fps."),
            Item(kind: .improved, area: "LAYERS", title: "Faster layer stacking",
                 text: "Putting the layers together takes about half the time; Shared space layers no longer need an extra pass."),
        ]),
        Release(version: "1.51", date: "2026-12-03 17:10", items: [
            Item(kind: .new, area: "LAYERS", title: "Layers",
                 text: "Stack up to five modes. The tabs under Presets switch between layers; + adds one. Each layer has its own mode, shape, response, colour and feedback settings."),
            Item(kind: .new, area: "LAYERS", title: "Shared space or 2D overlay",
                 text: "A layer either sits in layer 1's 3D space, seen through the same camera, placed with X, Y, Depth, Turn, Tilt and Size and hidden behind nearer things, or lies on top as a flat picture with its own camera."),
            Item(kind: .new, area: "LAYERS", title: "Blend & position",
                 text: "Each layer has a blend (Normal, Add, Screen, Multiply, Overlay, Soft light, Difference, Lighten, Darken) and opacity. 2D overlays are moved, turned and sized like a picture; drag the picture while its tab is open to turn their own camera."),
            Item(kind: .fixed, area: "INTERFACE", title: "Sidebar stays dark",
                 text: "The settings could turn light after the mode picker had been open."),
            Item(kind: .new, area: "LAYERS", title: "Effects on layers below",
                 text: "A layer can bend the layers below it like glass (Distort, Softness), show them only where it is bright (Mask, Invert mask) or colour them (Tint). Independent of its own Opacity: at 0 it is only the effect."),
            Item(kind: .improved, area: "SETTINGS", title: "Shared settings grouped",
                 text: "Camera, the new Audio group (input, FFT size, low latency, A/V sync, lock to tempo), Media, Distortion, Post-processing and Window apply to all layers and sit below an \"All layers\" line. Global illumination moved from Camera to the Landscape mode's own settings."),
            Item(kind: .improved, area: "PRESETS", title: "Presets keep layers",
                 text: "A preset saves all layers, with each layer's camera view."),
        ]),
        Release(version: "1.50", date: "2026-12-02 08:26", items: [
            Item(kind: .new, title: "What's New",
                 text: "Shows what changed after an update. Also in soundwatch ▸ What's New…"),
            Item(kind: .improved, area: "INTERFACE", title: "Dark interface",
                 text: "Sidebar, detached windows, popovers and dialogs are always dark."),
            Item(kind: .improved, area: "SETTINGS", title: "Faster sliders",
                 text: "Moving a slider redraws only its row, not the whole panel."),
            Item(kind: .fixed, area: "NODES", title: "Smooth panning and dragging in the node editor",
                 text: "Panning, moving nodes, the selection rectangle, dragging wires and node sliders no longer stall the picture: from about 25–30 fps to 100–120 fps in light modes."),
            Item(kind: .improved, area: "ANIME", title: "Faster Anime mode",
                 text: "Particles layer and Old anime look are cheaper to draw. Shibuya Mountains: 61 → 78 fps."),
        ]),
        Release(version: "1.49", date: "2026-11-26 09:00", items: [
            Item(kind: .new, area: "MODE", title: "Anime",
                 text: "Stacked anime-style layers: skies, mountains, cities, silhouettes, slashes, impact frames, Japanese titles."),
            Item(kind: .new, area: "ANIME", title: "Layers in 3D",
                 text: "Each layer is a plane. Layer spacing sets the depth between them."),
            Item(kind: .new, area: "MODE", title: "Dreamcast",
                 text: "Up to 10 retro game layers with CRT styles and console colour palettes."),
            Item(kind: .improved, area: "PRESETS", title: "Built-in presets",
                 text: "24 presets, including Shibuya Mountains, Dreamcast V2 and Dreamcast Version 1."),
            Item(kind: .improved, area: "PERFORMANCE", title: "Rendering while editing",
                 text: "Heavy scenes drop to lower resolution while you use the controls, instead of 30 fps."),
        ]),
        Release(version: "1.48", date: "2026-11-25 12:33", items: [
            Item(kind: .improved, area: "PRESETS", title: "City Wave and Live Forest",
                 text: "Now use depth focus, focus range and blur noise."),
        ]),
        Release(version: "1.47", date: "2026-11-25 12:23", items: [
            Item(kind: .new, area: "CAMERA", title: "Focus range", text: "Sets how much stays sharp around the focus."),
            Item(kind: .fixed, area: "CAMERA", title: "Depth of field seams",
                 text: "No more straight line between sharp and blurred areas."),
            Item(kind: .improved, area: "PERFORMANCE", title: "Ray-marched modes",
                 text: "Render at higher resolution. Liquids, depth of field and Sphere are faster."),
        ]),
        Release(version: "1.46", date: "2026-11-23 10:54", items: [
            Item(kind: .new, area: "AUDIO", title: "Drum detection",
                 text: "Kick, snare and hats detected independent of Gain. Sensitivity on the Drum hit node."),
            Item(kind: .new, area: "LANDSCAPE", title: "Global illumination",
                 text: "Bounced light in Forest and City. On/off and intensity in Camera."),
            Item(kind: .new, area: "NODES", title: "Counter node", text: "Counts up by Speed per second."),
            Item(kind: .improved, area: "PRESETS", title: "New icon, 21 built-in presets",
                 text: "Fresh installs open on Ember Phase."),
        ]),
        Release(version: "1.45", date: "2026-11-22 10:17", items: [
            Item(kind: .new, area: "SETTINGS", title: "Group help", text: "? next to each settings group explains it."),
            Item(kind: .improved, area: "SETTINGS", title: "Camera group", text: "Moved up, after Mode."),
            Item(kind: .improved, area: "LANDSCAPE", title: "Forest in silence",
                 text: "Flight, camera and wind slow down when no music plays."),
            Item(kind: .removed, area: "SETTINGS", title: "Quick controls", text: "Colours morph and Intensity."),
        ]),
    ]

    // MARK: when to show it

    private static let d = UserDefaults.standard
    private static let lastRunKey = "AudioViz.lastRunVersion"
    private static let fromKey = "AudioViz.updatedFrom"
    private static let atKey = "AudioViz.updatedAt"
    private static let pendingKey = "AudioViz.changelogPending"

    static var currentVersion: String { Updater.currentVersion }
    /// The version this one replaced at the last update ("" = unknown: updated from a build before the changelog).
    static var updatedFrom: String? { d.string(forKey: fromKey) }
    /// When the app first ran after the last update.
    static var updatedAt: Date? { d.object(forKey: atKey) as? Date }

    /// Harness runs (any AUDIOWATCH_* variable) never show it on their own or record anything.
    private static var debugRun: Bool {
        ProcessInfo.processInfo.environment.keys.contains { $0.hasPrefix("AUDIOWATCH_") }
    }

    /// Called once at launch: notes an update (a newer version than at the last run) and returns whether the
    /// changelog should open. It stays pending until closed, so an update seen only briefly shows again next launch.
    static func checkOnLaunch() -> Bool {
        if debugRun { return false }
        let cur = currentVersion, last = d.string(forKey: lastRunKey)
        if last != cur {
            d.set(cur, forKey: lastRunKey)
            // No version recorded: a fresh install (the intro shows instead) or an update from a build that didn't record
            // versions yet (its user has closed the intro before; saved settings alone can't tell, they may be written
            // during this first launch already).
            let updated = last.map { Updater.isNewer(cur, than: $0) } ?? d.bool(forKey: "AudioViz.introSeen")
            if updated {
                d.set(last ?? "", forKey: fromKey)
                d.set(Date(), forKey: atKey)
                d.set(true, forKey: pendingKey)
            }
        }
        return d.bool(forKey: pendingKey)
    }

    /// Closed: not shown again until the next update.
    static func markSeen() {
        if !debugRun { d.set(false, forKey: pendingKey) }
    }

    /// The releases that came with the last update (newer than the version it replaced, up to this one), and the rest.
    /// Unknown previous version: the newest release only.
    static func split(from: String?) -> (new: [Release], earlier: [Release]) {
        let cur = currentVersion
        // a development build may already list the next version: count it as part of this one
        let shown = releases.filter { !Updater.isNewer($0.version, than: cur) || $0.version == releases.first?.version }
        guard !shown.isEmpty else { return ([], []) }
        var new: [Release]
        if let from, !from.isEmpty { new = shown.filter { Updater.isNewer($0.version, than: from) } } else { new = [] }
        if new.isEmpty { new = [shown[0]] }
        return (new, Array(shown.dropFirst(new.count)))
    }

    static func releaseDate(_ r: Release) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: r.date)
    }
}
