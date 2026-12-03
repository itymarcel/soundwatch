import SwiftUI

// Layers: layer 1 + up to four 2D overlays, one settings tab each (see VizLayer). The tab bar sits under Presets;
// the groups below it (Mode … Feedback & beat) show the active tab's layer, the ones after the "All layers" line
// are shared by every layer (`VizSettings.globalFields`).

extension VizSettings {
    /// What the tab bar shows of each overlay (only changes when a mode or visibility does: the bar isn't redrawn
    /// while a layer's sliders move).
    var layerTabs: [LayerTabInfo] { layers.map { LayerTabInfo(id: $0.id, mode: $0.s.mode, hidden: $0.hidden, space: $0.space) } }

    /// Overlay `i` (1… = `layers[i − 1]`); a layer that no longer exists reads as a blank one, writes are dropped.
    subscript(layerAt i: Int) -> VizLayer {
        get { i >= 1 && i <= layers.count ? layers[i - 1] : VizSettings.blankLayer }
        set { if i >= 1 && i <= layers.count { layers[i - 1] = newValue } }
    }
    static let blankLayer = VizLayer()
}

struct LayerTabInfo: Equatable {
    let id: UUID
    let mode: VizMode
    let hidden: Bool
    let space: LayerSpace
}

extension SettingsStore {
    var canAddLayer: Bool { s.layers.count < VizLayer.maxCount - 1 }

    /// A new overlay on top (Halo, in layer 1's palette, listening like layer 1), and its tab opened.
    func addLayer() {
        guard canAddLayer else { return }
        var look = VizSettings()
        look.mode = .halo
        look.palette = s.palette
        look.gain = s.gain; look.floorDB = s.floorDB; look.tilt = s.tilt; look.smoothing = s.smoothing
        look.minFreq = s.minFreq; look.maxFreq = s.maxFreq
        s.layers.append(VizLayer(s: look))
        activeLayer = s.layers.count
    }

    /// A copy of tab `i`'s layer (0 = layer 1: its look becomes an overlay) put right above it, its tab opened.
    /// Returns the new layer's id.
    @discardableResult func duplicateLayer(_ i: Int) -> UUID? {
        guard canAddLayer, i >= 0, i <= s.layers.count else { return nil }
        var copy: VizLayer
        if i == 0 { copy = VizLayer(s: s) } else { copy = s.layers[i - 1]; copy.id = UUID() }
        s.layers.insert(copy, at: i)
        activeLayer = i + 1
        return copy.id
    }

    func removeLayer(_ i: Int) {
        guard i >= 1, i <= s.layers.count else { return }
        s.layers.remove(at: i - 1)
        if activeLayer >= i { activeLayer = max(0, activeLayer - 1) }
    }

    /// Moves overlay `i` up (+1, towards the front) or down (−1) the stack; layer 1 stays at the bottom.
    func moveLayer(_ i: Int, by d: Int) {
        let j = i + d
        guard i >= 1, i <= s.layers.count, j >= 1, j <= s.layers.count else { return }
        s.layers.swapAt(i - 1, j - 1)
        if activeLayer == i { activeLayer = j } else if activeLayer == j { activeLayer = i }
    }

    func toggleLayerHidden(_ i: Int) {
        guard i >= 1, i <= s.layers.count else { return }
        s.layers[i - 1].hidden.toggle()
    }
}

/// The layer tabs: one per layer (number + mode icon; the open one also shows its mode's name) and +.
struct LayerTabs: View {
    @Bindable var store: SettingsStore
    @Bindable var app: AppState

    var body: some View {
        let tabs = store.v[\.layerTabs]
        let active = store.activeLayer
        HStack(spacing: 4) {
            tab(0, mode: store.v[\.mode], hidden: false, space: nil, active: active == 0, count: tabs.count)
            ForEach(Array(tabs.enumerated()), id: \.element.id) { k, t in
                tab(k + 1, mode: t.mode, hidden: t.hidden, space: t.space, active: active == k + 1, count: tabs.count)
            }
            Button { store.addLayer() } label: {
                Image(systemName: "plus").font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(!store.canAddLayer)
            .help(store.canAddLayer ? "Add a layer on top: another mode drawn over the picture (up to \(VizLayer.maxCount) layers)."
                                    : "At most \(VizLayer.maxCount) layers.")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
    }

    private func tab(_ i: Int, mode: VizMode, hidden: Bool, space: LayerSpace?, active: Bool, count: Int) -> some View {
        HStack(spacing: 4) {
            Text("\(i + 1)").font(.system(size: 10, weight: .bold)).monospacedDigit()
            Image(systemName: hidden ? "eye.slash" : mode.symbol).font(.system(size: 10))
            if space == .overlay {   // 2D overlays are marked; shared layers look like layer 1
                Image(systemName: LayerSpace.overlay.symbol).font(.system(size: 8)).opacity(0.7)
            }
            if active { Text(mode.title).font(.system(size: 11, weight: .medium)).lineLimit(1) }
        }
        .padding(.horizontal, 7).frame(height: 20)
        .foregroundStyle(active ? Color.primary : Color.secondary)
        .opacity(hidden && !active ? 0.5 : 1)
        .background(RoundedRectangle(cornerRadius: 5).fill(active ? Color.accentColor.opacity(0.45) : Color.white.opacity(0.07)))
        .contentShape(RoundedRectangle(cornerRadius: 5))
        .onTapGesture { store.activeLayer = i }
        .help(i == 0 ? "Layer 1: \(mode.title), at the bottom; its camera is the shared camera. Click to edit it; right-click for more."
                     : space == .overlay ? "Layer \(i + 1): \(mode.title), a 2D overlay over the layers left of it. Click to edit it; right-click for more."
                     : "Layer \(i + 1): \(mode.title), in the shared space with layer 1. Click to edit it; right-click for more.")
        .contextMenu {
            if i > 0 {
                Button(hidden ? "Show" : "Hide") { store.toggleLayerHidden(i) }
            }
            Button("Duplicate") { duplicate(i, mode: mode) }.disabled(!store.canAddLayer)
            if i > 0 {
                Button("Move Left (further back)") { store.moveLayer(i, by: -1) }.disabled(i <= 1)
                Button("Move Right (further in front)") { store.moveLayer(i, by: 1) }.disabled(i >= count)
                Divider()
                Button("Delete Layer") { store.removeLayer(i) }
            }
        }
    }

    /// Duplicates the layer and gives the copy the same camera view.
    private func duplicate(_ i: Int, mode: VizMode) {
        let src = i == 0 ? nil : store.s.layers[i - 1].id
        let cam = app.camera.state(for: mode, layer: src)
        if let id = store.duplicateLayer(i) { app.camera.set(cam, for: mode, layer: id) }
    }
}

/// Tab 2…: where the layer lives (Shared space / 2D overlay), how it is blended and where it sits.
struct LayerPlacementSection: View {
    @Bindable var store: SettingsStore

    var body: some View {
        let i = store.activeLayer
        let shared = store.v[\.[layerAt: i].space] == .shared
        FoldSection("Blend & position", icon: "square.on.square") {
            Picker("Space", selection: store.binding(\.[layerAt: i].space)) {
                ForEach(LayerSpace.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .controlSize(.small)
            .help(LayerSpace.shared.help + "\n\n" + LayerSpace.overlay.help)
            Picker("Blend", selection: store.binding(\.[layerAt: i].blend)) {
                ForEach(LayerBlend.allCases) { Text($0.title).tag($0) }
            }
            .controlSize(.small)
            .help(store.v[\.[layerAt: i].blend].help)
            SliderRow("Opacity", store.binding(\.[layerAt: i].opacity), 0...1, "%.2f")
            SliderRow("X", store.binding(\.[layerAt: i].x), -1...1, "%+.2f")
                .help(shared ? "Moves the layer sideways in the shared space (±1 = a window width at layer 1's distance); it moves with the camera."
                             : "Moves the layer sideways: ±1 = a whole window width.")
            SliderRow("Y", store.binding(\.[layerAt: i].y), -1...1, "%+.2f")
                .help(shared ? "Moves the layer up (+) or down (−) in the shared space (±1 = a window height)."
                             : "Moves the layer up (+) or down (−): ±1 = a whole window height.")
            if shared {
                SliderRow("Depth", store.binding(\.[layerAt: i].z), -1...1, "%+.2f")
                    .help("Moves the layer towards you (+) or away (−): it grows or shrinks with the perspective, and goes in front of or behind layer 1 and the other shared layers.")
                SliderRow("Turn", store.binding(\.[layerAt: i].turn), -180...180, "%+.0f°")
                    .help("Turns the layer around its upright axis, on top of the camera's orbit.")
                SliderRow("Tilt", store.binding(\.[layerAt: i].tilt), -90...90, "%+.0f°")
                    .help("Tilts the layer towards or away from you, on top of the camera's orbit.")
            } else {
                SliderRow("Rotation", store.binding(\.[layerAt: i].rotate), -180...180, "%+.0f°")
            }
            SliderRow("Size", store.binding(\.[layerAt: i].scale), 0.1...3, "%.2f×")
                .help(shared ? "1 = the size the mode has on its own." : "1 = the layer fills the window.")
            HStack(spacing: 8) {
                Toggle("Hidden", isOn: store.binding(\.[layerAt: i].hidden))
                Spacer()
                Button("Reset position") {
                    var l = store.s[layerAt: i]
                    l.x = 0; l.y = 0; l.z = 0; l.rotate = 0; l.turn = 0; l.tilt = 0; l.scale = 1
                    store.s[layerAt: i] = l
                }
            }
        }
    }
}

/// Tab 2…: what the layer does to the layers below it (independent of its own Opacity).
struct LayerEffectsSection: View {
    @Bindable var store: SettingsStore

    var body: some View {
        let i = store.activeLayer
        FoldSection("Effects on layers below", icon: "square.3.layers.3d.down.right") {
            SliderRow("Distort", store.binding(\.[layerAt: i].distort), 0...1, "%.2f")
                .help("Bends the layers below like glass: they are pushed along the slopes of this layer's light, so its shapes show as ripples and lenses in them. Set Opacity to 0 to see only the bending.")
            SliderRow("Softness", store.binding(\.[layerAt: i].distortSoft), 0...1, "%.2f")
                .disabled(store.v[\.[layerAt: i].distort] <= 0.001)
                .help("How smooth the bending is: low = sharp, thin edges; high = broad, soft lenses.")
            SliderRow("Mask", store.binding(\.[layerAt: i].mask), 0...1, "%.2f")
                .help("Shows the layers below only where this layer is bright (with Invert: cuts them out there instead). Outside this layer's frame they disappear. 0 = no mask.")
            Toggle("Invert mask", isOn: store.binding(\.[layerAt: i].maskInvert))
                .disabled(store.v[\.[layerAt: i].mask] <= 0.001)
            SliderRow("Tint", store.binding(\.[layerAt: i].tint), 0...1, "%.2f")
                .help("Colours the layers below with this layer's colours where it is bright, keeping their light and shade.")
        }
    }
}
