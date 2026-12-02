import AppKit
import SwiftUI

/// Fixed node geometry, so port positions can be computed without measuring views.
private enum NL {
    static let width: CGFloat = 196
    static let header: CGFloat = 26
    static let row: CGFloat = 22
    static let pad: CGFloat = 4

    static func rows(_ k: NodeKind) -> Int { k.inputs.count + k.fields.count + (k == .param ? 1 : k == .layer ? 2 : 0) }
    static func height(_ k: NodeKind) -> CGFloat { header + pad * 2 + CGFloat(rows(k)) * row }
    static func inPort(_ n: GraphNode, _ i: Int) -> CGPoint {
        CGPoint(x: n.x, y: n.y + header + pad + row * (CGFloat(i) + 0.5))
    }
    static func outPort(_ n: GraphNode) -> CGPoint { CGPoint(x: n.x + width, y: n.y + header / 2) }
}

extension NodeCategory {
    var color: Color {
        switch self {
        case .input: Color(red: 0.35, green: 0.85, blue: 0.55)
        case .generator: Color(red: 0.75, green: 0.5, blue: 1)
        case .modifier: Color(red: 0.4, green: 0.68, blue: 1)
        case .output: Color(red: 1, green: 0.62, blue: 0.3)
        }
    }
}

/// What a drag in the editor changes on every mouse move, kept out of `NodeEditorView`'s state like the pan: only the
/// wires, the moved cards' offsets and the rubber band read it, so a drag doesn't re-run the editor (and every card).
@Observable final class NodeDrag {
    /// Nodes being dragged (the whole selection) and how far.
    var moving: (ids: Set<UUID>, offset: CGSize)?
    /// The rubber band's rectangle (canvas space).
    var marquee: CGRect?
    /// A wire being dragged from an output: its node and its loose end (canvas space).
    var wire: (from: UUID, to: CGPoint)?
    /// Where the rubber band started and the selection it started from (⇧ adds to it).
    @ObservationIgnored var marqueeStart: (from: CGPoint, base: Set<UUID>)?

    func offset(_ id: UUID) -> CGSize {
        if let m = moving, m.ids.contains(id) { return m.offset }
        return .zero
    }
}

/// The editor's pan, kept out of `NodeEditorView`'s own state: only the grid, the wires and the offset of the card layer
/// read it, so scrolling doesn't re-run the editor's body (and every card's) for each scroll event.
@Observable final class NodePan {
    var offset = CGSize(width: 40, height: 40)
    /// The mouse position in the editor (where right-click adds a node). Not observed: it changes on every mouse move
    /// and nothing draws from it.
    @ObservationIgnored var hover = CGPoint(x: 200, y: 200)
}

/// One node's live readout (value text, meter, pinned warning) and whether it's selected. Each is set only when it
/// changes, so a card's small views redraw only for their own node.
@Observable final class NodeItem {
    var text = "–"
    var meter: Double = 0
    var pinned = false
    var selected = false
}

/// The per-node items and the selection, plus the live readouts of all nodes, refreshed by one 30 Hz timer (was two
/// `TimelineView`s per card, which kept the main thread busy re-running every card's header whether anything changed
/// or not). The selection lives here, not in the editor's view state: a change then redraws only the cards whose
/// `selected` flipped, not the whole editor (a rubber band changed it on every mouse move).
final class NodeItems {
    private var items: [UUID: NodeItem] = [:]
    private var timer: Timer?

    var selection: Set<UUID> = [] {
        didSet {
            guard selection != oldValue else { return }
            for id in oldValue.symmetricDifference(selection) { items[id]?.selected = selection.contains(id) }
        }
    }

    func item(_ id: UUID) -> NodeItem {
        if let i = items[id] { return i }
        let i = NodeItem()
        i.selected = selection.contains(id)
        items[id] = i
        return i
    }

    @MainActor func start(store: SettingsStore, engine: VizEngine) {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(store: store, engine: engine) }
        }
        RunLoop.main.add(t, forMode: .common)   // keeps running during drags and menu tracking
        timer = t
    }

    func stop() { timer?.invalidate(); timer = nil }

    @MainActor private func refresh(store: SettingsStore, engine: VizEngine) {
        let s = store.s
        let nodes = s.nodes.nodes
        if items.count > nodes.count + 8 {   // forget deleted nodes
            let ids = Set(nodes.map(\.id))
            items = items.filter { ids.contains($0.key) }
        }
        for n in nodes {
            let active = LayerNodes.active(n, mode: s.mode, layers: s.nodeLayers)
            let v = engine.nodes.values[n.id]
            let text: String
            if s.nodes.enabled, active, let v { text = abs(v) >= 100 ? String(format: "%.0f", v) : String(format: "%.2f", v) } else { text = "–" }
            // quantised to the meter's pixels, so a value that moves by less doesn't redraw the card
            let meter = (Self.meter(n, active: active, value: Double(v ?? 0)) * Double(NL.width)).rounded() / Double(NL.width)
            let pinned = engine.nodes.limited.contains(n.id)
            let i = item(n.id)
            if i.text != text { i.text = text }
            if i.meter != meter { i.meter = meter }
            if i.pinned != pinned { i.pinned = pinned }
        }
    }

    private static func meter(_ n: GraphNode, active: Bool, value v: Double) -> Double {
        guard active else { return 0 }
        func span(_ lo: Double, _ hi: Double, _ isLog: Bool) -> Double {
            let a = isLog ? log(lo) : lo, b = isLog ? log(hi) : hi
            let x = isLog ? log(max(1e-6, v)) : v
            return min(1, max(0, (x - a) / (b - a)))
        }
        if n.kind == .param, let p = ModParam.byID[n.target] { return span(p.range.lowerBound, p.range.upperBound, p.isLog) }
        if n.kind == .layer, let p = LayerParam.byID[n.target] { return span(p.range.lowerBound, p.range.upperBound, p.isLog) }
        if n.kind == .counter { return v - floor(v) }   // the count itself would pin the meter after a second
        return min(1, max(0, v))
    }
}

struct NodeEditorView: View {
    @Bindable var store: SettingsStore
    @Bindable var app: AppState
    let engine: VizEngine
    @State private var window: NSWindow?
    @State private var keyMonitor: Any?
    @State private var scrollMonitor: Any?
    /// The editor's frame in its window's content view (top-left origin), for the trackpad pan.
    @State private var frameInWindow = CGRect.zero

    @State private var panModel = NodePan()
    @State private var live = NodeItems()
    @State private var drag = NodeDrag()
    /// Read it only outside `body` (gestures, actions): a read in `body` makes every pan redraw the whole editor.
    private var pan: CGSize {
        get { panModel.offset }
        nonmutating set { panModel.offset = newValue }
    }
    private var selection: Set<UUID> {
        get { live.selection }
        nonmutating set { live.selection = newValue }
    }
    @State private var size = CGSize(width: 900, height: 320)
    @State private var showExamples = false
    @State private var droppedOnce = false   // AUDIOWATCH_NODEDRAG=…,drop

    /// What `body` lays out: the graph without field values, so dragging a node's slider doesn't re-run the editor.
    private var graph: NodeGraph { store.v.nodeLayout }
    /// The whole graph, for actions and gestures (not `body`: it changes with every value).
    private var graphNow: NodeGraph { store.v.nodes }

    /// AUDIOWATCH_NODEPAN: the harness pans every editor through these (same path as a scroll event).
    @MainActor static var debugPans: [(CGSize) -> Void] = []
    /// AUDIOWATCH_NODEDRAG: the harness drives a drag (move / marquee / scrub / wire) through these.
    @MainActor static var debugDrags: [(String, Double) -> Void] = []

    var body: some View {
        ZStack(alignment: .topLeading) {
            background
            NodeWires(graph: graph, pan: panModel, drag: drag).allowsHitTesting(false)
            // cards and ports sit at their graph positions in one layer that the pan only offsets; a dragged card (and
            // its ports) only gets an offset (`NodeMoveLayer`), so moving it doesn't re-run the editor or the card
            NodePanLayer(pan: panModel) {
                ZStack(alignment: .topLeading) {
                    ForEach(graph.nodes) { n in
                        NodeMoveLayer(drag: drag, id: n.id) {
                            NodeCard(store: store, app: app, item: live.item(n.id), n: n,
                                     onSelect: { tapNode(n.id) },
                                     onMove: { t in dragNode(n.id, t) },
                                     onMoveEnd: { t in commitMove(t) })
                                .equatable()
                                .position(center(of: n))
                        }
                    }
                    ForEach(graph.nodes) { n in
                        NodeMoveLayer(drag: drag, id: n.id) { ports(n) }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            NodeMarquee(drag: drag)
            if graph.nodes.isEmpty {
                Text("Click + (or right-click) to add nodes, or try \u{201C}Add example patch\u{201D}.\nDrag from a node's output (right dot) to an input (left dot).")
                    .multilineTextAlignment(.center)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }
            toolbar
        }
        .coordinateSpace(.named("canvas"))
        .onContinuousHover(coordinateSpace: .named("canvas")) { phase in
            if case .active(let p) = phase { panModel.hover = p }
        }
        .background(Color(white: 0.075))
        .background(GeometryReader { g in
            Color.clear.onAppear { size = g.size; frameInWindow = g.frame(in: .global) }
                .onChange(of: g.size) { _, new in size = new }
                .onChange(of: g.frame(in: .global)) { _, new in frameInWindow = new }
        })
        .clipped()
        .sheet(isPresented: $showExamples) {
            ExamplePatchDialog { patch in
                showExamples = false
                if let patch { addExample(patch) }
            }
        }
        .environment(\.colorScheme, .dark)
        .background(WindowAccessor { w in window = w })
        .onAppear {
            installKeyMonitor()
            live.start(store: store, engine: engine)
            if ProcessInfo.processInfo.environment["AUDIOWATCH_NODEPAN"] != nil {
                Self.debugPans.append { d in panBy(d) }
            }
            if ProcessInfo.processInfo.environment["AUDIOWATCH_NODEDRAG"] != nil {
                Self.debugDrags.append { what, t in debugDrag(what, t) }
            }
            DispatchQueue.main.async { takePendingParams() }   // after the size reader has measured the editor
        }
        .onChange(of: app.pendingParamNodes) { _, _ in takePendingParams() }
        .onDisappear {
            live.stop()
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
            keyMonitor = nil
            scrollMonitor = nil
        }
    }

    // MARK: - Layers

    private var background: some View {
        NodeGridDots(pan: panModel, size: size)
        .contentShape(Rectangle())
        // drag on the grid = rubber-band selection (⇧ adds to it); panning is two-finger scroll / the wheel
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("canvas"))
            .onChanged { g in marqueeTo(from: g.startLocation, g.location) }
            .onEnded { _ in drag.marquee = nil; drag.marqueeStart = nil })
        .onTapGesture {
            if !NSEvent.modifierFlags.contains(.shift) { selection = [] }
            endTyping()
        }
        .contextMenu { addMenu(atCursor: true) }
    }

    /// The list of node kinds: the right-click menu drops the node at the cursor, the + button in the middle.
    @ViewBuilder private func addMenu(atCursor: Bool) -> some View {
        ForEach(NodeKind.menu, id: \.category) { section in
            Section(section.category.rawValue) {
                ForEach(section.items, id: \.title) { item in
                    Button(item.title) { add(item.kind, values: item.values, atCursor: atCursor) }
                }
                if section.category == .output { layerMenu(atCursor: atCursor) }
            }
        }
    }

    /// Output → Layer ▸ layer ▸ value: only in modes with layers (Dreamcast, Anime), listed front first like the Layers group.
    @ViewBuilder private func layerMenu(atCursor: Bool) -> some View {
        let layers = store.v.modeLayers
        Menu("Layer") {
            ForEach(Array(layers.enumerated().reversed()), id: \.element.id) { i, l in
                Menu("\(layers.count - i). \(l.kind.title)") {
                    ForEach(LayerParam.of(store.v.mode)) { p in
                        Button(p.title) { add(.layer, values: [:], atCursor: atCursor, target: p.id, layer: l.id) }
                    }
                }
            }
        }
        .disabled(layers.isEmpty)
        .help(store.v.mode.hasLayers ? "Drive a value of one of the layers" : "Only in modes with layers (Dreamcast, Anime)")
    }

    /// A node's ports, at its stored position (a drag offsets them with the card).
    private func ports(_ n: GraphNode) -> some View {
        let active = LayerNodes.active(n, mode: store.v.mode, layers: store.v.nodeLayers)
        return ZStack(alignment: .topLeading) {
            if n.kind.hasOutput {
                PortDot(color: n.kind.category.color, filled: graph.links.contains { $0.from == n.id })
                    .position(NL.outPort(n))
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("canvas"))
                        .onChanged { g in drag.wire = (n.id, g.location) }
                        .onEnded { g in connect(from: n.id, at: g.location); drag.wire = nil })
                    .help("Drag to an input")
            }
            ForEach(n.kind.inputs.indices, id: \.self) { i in
                let link = graph.link(into: n.id, port: i)
                PortDot(color: link.flatMap { graph.node($0.from) }?.kind.category.color ?? .gray, filled: link != nil)
                    .opacity(active ? 1 : 0.5)
                    .allowsHitTesting(active)
                    .position(NL.inPort(n, i))
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("canvas"))
                        .onChanged { g in
                            // pulling a connected input detaches the wire and keeps it on the cursor
                            if drag.wire == nil, let l = graphNow.link(into: n.id, port: i) {
                                store.v.nodes.links.removeAll { $0 == l }
                                drag.wire = (l.from, g.location)
                            } else if let w = drag.wire { drag.wire = (w.from, g.location) }
                        }
                        .onEnded { g in
                            if let w = drag.wire { connect(from: w.from, at: g.location) }
                            drag.wire = nil
                        })
                    .help(link == nil ? "Input" : "Drag to disconnect or re-route")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Menu { addMenu(atCursor: false) } label: { Image(systemName: "plus") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Add a node (or right-click the grid)")
            Button("Add example patch…") { showExamples = true }
                .help("Ready-made little patches to start from")
            Toggle("Patch active", isOn: store.b.nodesEnabled)
                .toggleStyle(.switch)
                .controlSize(.mini)
            Text("Drag: select · ⇧-click: add / remove · scroll: pan · ⌫: delete selected")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button("Reset view") { pan = CGSize(width: 40, height: 40) }
            Button("Clear all") {
                store.v.nodes.nodes = []
                store.v.nodes.links = []
                selection = []
            }
            .disabled(graph.nodes.isEmpty)
            Button {
                withAnimation(.easeOut(duration: 0.25)) { app.nodesDetached.toggle() }
            } label: {
                Image(systemName: app.nodesDetached ? "rectangle.bottomthird.inset.filled" : "macwindow.on.rectangle")
            }
            .help(app.nodesDetached ? "Put the nodes back into the main window" : "Detach: show the nodes in a window of their own")
            Button { app.toggleNodes() } label: { Image(systemName: "xmark") }
                .help("Hide nodes (N)")
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.regularMaterial)
    }

    // MARK: - Geometry

    private func view(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + pan.width, y: p.y + pan.height) }
    /// A card's centre in graph space (the pan layer offsets it).
    private func center(of n: GraphNode) -> CGPoint {
        CGPoint(x: n.x + NL.width / 2, y: n.y + NL.height(n.kind) / 2)
    }
    private func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    // MARK: - Editing

    /// Clicking a node or the grid finishes any number being typed (so ⌫ deletes nodes again).
    private func endTyping() {
        if window?.firstResponder is NSText { window?.makeFirstResponder(nil) }
    }

    /// Click = select only this node; ⇧-click adds it to / removes it from the selection.
    private func tapNode(_ id: UUID) {
        if NSEvent.modifierFlags.contains(.shift) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        } else {
            selection = [id]
        }
        endTyping()
    }

    /// Rubber band from `from` to `to` (canvas space): selects the nodes it touches (⇧ at the start: adds to the selection).
    private func marqueeTo(from: CGPoint, _ to: CGPoint) {
        if drag.marqueeStart == nil {
            drag.marqueeStart = (from, NSEvent.modifierFlags.contains(.shift) ? selection : [])
            endTyping()
        }
        guard let start = drag.marqueeStart else { return }
        let r = rect(start.from, to)
        drag.marquee = r
        selection = start.base.union(graphNow.nodes.filter { n in
            r.intersects(CGRect(origin: view(CGPoint(x: n.x, y: n.y)), size: CGSize(width: NL.width, height: NL.height(n.kind))))
        }.map(\.id))   // NodeItems only passes on a real change
    }

    /// AUDIOWATCH_NODEDRAG: one step of a simulated drag at time `t` (s), through the same functions the gestures call.
    private func debugDrag(_ what: String, _ t: Double) {
        switch what {
        case "marquee":
            marqueeTo(from: CGPoint(x: 20, y: 50), CGPoint(x: 360 + 300 * sin(t * 2), y: 200 + 120 * cos(t * 2)))
        case "scrub":   // through the same binding as the field's ScrubField
            guard let n = graphNow.nodes.first(where: { $0.kind.fields.contains { !$0.free && $0.options.isEmpty } }),
                  let f = n.kind.fields.first(where: { !$0.free && $0.options.isEmpty }) else { return }
            let r = f.range
            store.binding(\VizSettings.[nodeValue: n.id, field: f.key]).wrappedValue =
                r.lowerBound + (r.upperBound - r.lowerBound) * (0.5 + 0.4 * sin(t * 3))
        case "wire":
            if let n = graphNow.nodes.first(where: { $0.kind.hasOutput }) {
                drag.wire = (n.id, CGPoint(x: 400 + 250 * sin(t * 2), y: 160 + 90 * cos(t * 2)))
            }
        case "drop":    // once: drag the first node 150 pt right and let go
            guard let n = graphNow.nodes.first, n.x < 1e5, drag.moving == nil, !droppedOnce else { return }
            droppedOnce = true
            dragNode(n.id, CGSize(width: 150, height: 0))
            commitMove(CGSize(width: 150, height: 0))
        default:
            if let n = graphNow.nodes.first { dragNode(n.id, CGSize(width: 90 * sin(t * 2), height: 40 * sin(t * 4))) }
        }
    }

    /// Dragging a node's header moves the whole selection; a node outside it becomes the selection (⇧: joins it).
    private func dragNode(_ id: UUID, _ t: CGSize) {
        if drag.moving == nil {
            if !selection.contains(id) {
                if NSEvent.modifierFlags.contains(.shift) { selection.insert(id) } else { selection = [id] }
            }
            endTyping()
        }
        drag.moving = (selection, t)
    }

    /// ⌫ / ⌦ deletes the selected nodes, unless a number box is being typed in.
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            guard e.keyCode == 51 || e.keyCode == 117, let w = window, e.window === w,
                  !(w.firstResponder is NSText), !selection.isEmpty else { return e }
            for id in selection { delete(id) }
            return nil
        }
        // Two-finger scroll (or the mouse wheel) over the editor pans the grid. SwiftUI has no scroll gesture, so a
        // local monitor takes the scroll events that land inside the editor's frame.
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            guard let w = window, e.window === w, let cv = w.contentView else { return e }
            let p = cv.convert(e.locationInWindow, from: nil)
            let pt = CGPoint(x: p.x, y: cv.isFlipped ? p.y : cv.bounds.height - p.y)
            guard frameInWindow.contains(pt) else { return e }
            let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 10
            panBy(CGSize(width: e.scrollingDeltaX * k, height: e.scrollingDeltaY * k))
            return nil
        }
    }

    private func panBy(_ d: CGSize) {
        pan = CGSize(width: pan.width + d.width, height: pan.height + d.height)
        Renderer.markUIActive()   // the event is swallowed here, so the renderer's own monitor may never see it
    }

    private func add(_ kind: NodeKind, values: [String: Double], atCursor: Bool, target: String? = nil, layer: UUID? = nil) {
        // from the + button: the middle of the visible grid, stepping down-right so several adds don't stack
        let step = CGFloat(graphNow.nodes.count % 6) * 22
        let at = atCursor ? panModel.hover : CGPoint(x: size.width / 2 - NL.width / 2 + step, y: size.height / 2 - 40 + step)
        var n = GraphNode(kind: kind, x: at.x - pan.width - 20, y: at.y - pan.height - 12, values: values)
        if kind == .param { n.target = "size" }
        if let target { n.target = target }
        n.layer = layer
        store.v.nodes.nodes.append(n)
        selection = [n.id]
    }

    /// Parameter nodes asked for by the settings' workflow buttons: each goes to a free spot in view, selected.
    private func takePendingParams() {
        let ids = app.pendingParamNodes
        guard !ids.isEmpty else { return }
        app.pendingParamNodes = []
        for id in ids {
            let at = freeSpot(.param)
            var n = GraphNode(kind: .param, x: at.x, y: at.y)
            n.target = id
            store.v.nodes.nodes.append(n)
            selection = [n.id]
        }
    }

    /// Grid position for a new node: the middle of the visible editor, else the nearest place around it that doesn't
    /// overlap another node (still in view if possible).
    private func freeSpot(_ kind: NodeKind) -> CGPoint {
        let w = Double(NL.width), h = Double(NL.height(kind))
        let cx = Double(size.width / 2 - pan.width) - w / 2, cy = Double(size.height / 2 - pan.height) - h / 2
        let view = CGRect(x: -pan.width, y: -pan.height, width: size.width, height: size.height)
        let nodes = graphNow.nodes
        func free(_ x: Double, _ y: Double) -> Bool {
            let r = CGRect(x: x - 12, y: y - 12, width: w + 24, height: h + 24)
            return !nodes.contains { r.intersects(CGRect(x: $0.x, y: $0.y, width: w, height: Double(NL.height($0.kind)))) }
        }
        var best: (CGPoint, Double)?
        for gy in -4...4 { for gx in -4...4 {
            let x = cx + Double(gx) * (w + 24), y = cy + Double(gy) * 60
            guard free(x, y) else { continue }
            let inView = view.contains(CGRect(x: x, y: y, width: w, height: min(h, Double(size.height) - 8)))
            let d = Double(gx * gx) + Double(gy * gy) * 0.5 + (inView ? 0 : 1000)
            if best == nil || d < best!.1 { best = (CGPoint(x: x, y: y), d) }
        } }
        guard let p = best?.0 else { return CGPoint(x: cx, y: cy) }
        // out of view: scroll so it is
        if !view.contains(CGRect(x: p.x, y: p.y, width: w, height: min(h, Double(size.height) - 8))) {
            pan = CGSize(width: size.width / 2 - p.x - w / 2, height: size.height / 2 - p.y - h / 2)
        }
        return p
    }

    /// Adds an example below whatever is already there, switches the patch on and scrolls to it.
    private func addExample(_ patch: ExamplePatch) {
        let x = graphNow.nodes.map(\.x).min() ?? 0
        let y = graphNow.nodes.map { $0.y + Double(NL.height($0.kind)) + 40 }.max() ?? 0
        let built = patch.build(x: x, y: y)
        var g = store.v.nodes
        g.nodes += built.nodes
        g.links += built.links
        g.enabled = true
        store.v.nodes = g
        selection = []
        pan = CGSize(width: 40 - x, height: 60 - y)
    }

    private func delete(_ id: UUID) {
        store.v.nodes.links.removeAll { $0.from == id || $0.to == id }
        store.v.nodes.nodes.removeAll { $0.id == id }
        selection.remove(id)
    }

    private func commitMove(_ t: CGSize) {
        guard let m = drag.moving else { return }
        var nodes = store.v.nodes.nodes
        for i in nodes.indices where m.ids.contains(nodes[i].id) {
            nodes[i].x += t.width
            nodes[i].y += t.height
        }
        store.v.nodes.nodes = nodes
        drag.moving = nil
    }

    /// Connects `from` to the input under `p`: the nearest port, or the first free input of the node under it.
    private func connect(from: UUID, at p: CGPoint) {
        var best: (id: UUID, port: Int, d: CGFloat)?
        let graph = graphNow
        for n in graph.nodes where n.id != from && !n.kind.inputs.isEmpty && LayerNodes.active(n, mode: store.v.mode, layers: store.v.nodeLayers) {
            for i in n.kind.inputs.indices {
                let q = view(NL.inPort(n, i))
                let d = hypot(q.x - p.x, q.y - p.y)
                if d < 18, d < (best?.d ?? .infinity) { best = (n.id, i, d) }
            }
            if best == nil {
                let o = view(CGPoint(x: n.x, y: n.y))
                if CGRect(x: o.x, y: o.y, width: NL.width, height: NL.height(n.kind)).contains(p) {
                    let free = n.kind.inputs.indices.first { graph.link(into: n.id, port: $0) == nil } ?? 0
                    best = (n.id, free, 0)
                }
            }
        }
        guard let b = best, !reaches(b.id, from) else { return }
        store.v.nodes.links.removeAll { $0.to == b.id && $0.port == b.port }
        store.v.nodes.links.append(NodeLink(from: from, to: b.id, port: b.port))
    }

    /// True if `a`'s output already flows (directly or not) into `b`: connecting b → a would make a loop.
    private func reaches(_ a: UUID, _ b: UUID) -> Bool {
        if a == b { return true }
        let links = graphNow.links
        var stack = [a], seen: Set<UUID> = []
        while let x = stack.popLast() {
            if x == b { return true }
            guard seen.insert(x).inserted else { continue }
            stack += links.filter { $0.from == x }.map(\.to)
        }
        return false
    }
}

// MARK: - Pieces

/// Offsets its content by the pan. Only this body reads the pan, so a scroll step changes one offset; the content (built
/// by the editor) is passed in unchanged and isn't re-evaluated.
private struct NodePanLayer<Content: View>: View {
    let pan: NodePan
    @ViewBuilder let content: Content
    var body: some View { content.geometryGroup().offset(pan.offset) }
}

/// Offsets one node's card (or its ports) while it's being dragged; the content isn't re-evaluated.
private struct NodeMoveLayer<Content: View>: View {
    let drag: NodeDrag
    let id: UUID
    @ViewBuilder let content: Content
    var body: some View { content.geometryGroup().offset(drag.offset(id)) }
}

/// The rubber band.
private struct NodeMarquee: View {
    let drag: NodeDrag
    var body: some View {
        if let r = drag.marquee {
            Rectangle().fill(Color.white.opacity(0.06))
                .overlay(Rectangle().strokeBorder(Color.white.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .frame(width: r.width, height: r.height)
                .position(x: r.midX, y: r.midY)
                .allowsHitTesting(false)
        }
    }
}

/// The dotted grid, shifted with the pan: drawn once a step larger than the editor on every side and only offset by
/// the pan modulo the grid step (redrawing ~1000 dots on every scroll step was a good part of a pan's cost).
private struct NodeGridDots: View {
    let pan: NodePan
    let size: CGSize
    var body: some View {
        let o = pan.offset, step = NodeGridCanvas.step
        Color.clear.overlay(alignment: .topLeading) {
            NodeGridCanvas(size: CGSize(width: size.width + 2 * step, height: size.height + 2 * step))
                .offset(x: Self.wrap(o.width) - step, y: Self.wrap(o.height) - step)
        }
    }

    private static func wrap(_ v: CGFloat) -> CGFloat {
        let r = v.truncatingRemainder(dividingBy: NodeGridCanvas.step)
        return r < 0 ? r + NodeGridCanvas.step : r
    }
}

private struct NodeGridCanvas: View {
    static let step: CGFloat = 22
    let size: CGSize
    var body: some View {
        Canvas { ctx, size in
            let step = Self.step
            var dots = Path()
            var y: CGFloat = 0
            while y <= size.height {
                var x: CGFloat = 0
                while x <= size.width {
                    dots.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8))
                    x += step
                }
                y += step
            }
            ctx.fill(dots, with: .color(Color(white: 0.28)))
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

/// The links between nodes (and the wire being dragged, whose end is in editor space), drawn in editor space.
private struct NodeWires: View {
    let graph: NodeGraph
    let pan: NodePan
    let drag: NodeDrag

    var body: some View {
        let o = pan.offset, moving = drag.moving, wire = drag.wire
        Canvas { ctx, _ in
            func node(_ id: UUID) -> GraphNode? {
                guard var n = graph.node(id) else { return nil }
                if let m = moving, m.ids.contains(id) { n.x += m.offset.width; n.y += m.offset.height }
                return n
            }
            func view(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + o.width, y: p.y + o.height) }
            for l in graph.links {
                guard let a = node(l.from), let b = node(l.to) else { continue }
                ctx.stroke(curve(view(NL.outPort(a)), view(NL.inPort(b, l.port))),
                           with: .color(a.kind.category.color.opacity(0.8)), lineWidth: 2)
            }
            if let w = wire, let a = node(w.from) {
                ctx.stroke(curve(view(NL.outPort(a)), w.to), with: .color(.white.opacity(0.7)),
                           style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            }
        }
    }

    private func curve(_ a: CGPoint, _ b: CGPoint) -> Path {
        let dx = max(40, abs(b.x - a.x) * 0.5)
        var p = Path()
        p.move(to: a)
        p.addCurve(to: b, control1: CGPoint(x: a.x + dx, y: a.y), control2: CGPoint(x: b.x - dx, y: b.y))
        return p
    }
}

/// "Add example patch": a short list to pick from. Calls `done` with the choice, or nil for Cancel.
private struct ExamplePatchDialog: View {
    let done: (ExamplePatch?) -> Void
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add example patch").font(.system(size: 14, weight: .semibold))
            Text("Pick one to drop it into the editor. It is added below your own nodes, nothing is replaced.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 4) {
                ForEach(ExamplePatch.all) { p in
                    Button { done(p) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title).font(.system(size: 12, weight: .medium))
                                Text(p.summary).font(.system(size: 11)).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "plus.circle").font(.system(size: 14)).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(hovered == p.id ? 0.14 : 0.06)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovered = $0 ? p.id : (hovered == p.id ? nil : hovered) }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { done(nil) }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 420)
        // The sheet's own backdrop follows the system appearance: in light mode the dark-scheme (white) text sat on a
        // light sheet and nothing could be read. So the dialog brings its own dark ground.
        .background(Color(white: 0.13))
        .environment(\.colorScheme, .dark)
    }
}

/// A card's live value (with the pinned warning); redraws only when the ticker changes its text.
private struct NodeLiveValue: View {
    let live: NodeItem
    var body: some View {
        let pinned = live.pinned
        HStack(spacing: 3) {
            if pinned { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 8)) }
            Text(live.text).font(.system(size: 10).monospacedDigit())
        }
        .foregroundStyle(pinned ? AnyShapeStyle(Color.yellow) : AnyShapeStyle(.secondary))
        .help(pinned ? "Pinned at the end of its range: lower Amount, or put a Map range before it." : "")
    }
}

/// The level bar along the bottom of a card's header.
private struct NodeLiveMeter: View {
    let live: NodeItem
    let color: Color
    var body: some View {
        Rectangle().fill(color).frame(width: NL.width * CGFloat(live.meter), height: 3)
    }
}

private struct PortDot: View {
    let color: Color
    let filled: Bool
    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.1))
            Circle().strokeBorder(color, lineWidth: 2)
            if filled { Circle().fill(color).padding(4) }
        }
        .frame(width: 13, height: 13)
        .padding(5)               // bigger hit area
        .contentShape(Circle())
    }
}

/// A node's card. It gets its node without field values (`n`, from the editor's layout) and is `Equatable` on that, so
/// it's redrawn only when its own kind / target / layer / place changes; each field row reads only its own value, so
/// dragging a slider redraws only that slider (it used to re-run the whole editor and every card on each move).
private struct NodeCard: View, Equatable {
    let store: SettingsStore
    let app: AppState
    let item: NodeItem
    let n: GraphNode
    let onSelect: () -> Void
    let onMove: (CGSize) -> Void
    let onMoveEnd: (CGSize) -> Void

    static func == (a: NodeCard, b: NodeCard) -> Bool { a.n == b.n && a.item === b.item }

    private var id: UUID { n.id }

    /// Changes this node in the store (looked up now: the card may be older than the last change to the list).
    private func edit(_ f: (inout GraphNode) -> Void) {
        if let i = store.v.nodes.nodes.firstIndex(where: { $0.id == id }) { f(&store.v.nodes.nodes[i]) }
    }

    var body: some View {
        let color = n.kind.category.color
        // a Layer node outside a mode with layers (or whose layer is gone) is shown dimmed and can only be moved
        let active = LayerNodes.active(n, mode: store.v.mode, layers: store.v.nodeLayers)
        VStack(spacing: 0) {
            header(color)
            VStack(spacing: 0) {
                ForEach(Array(n.kind.inputs.enumerated()), id: \.offset) { _, name in
                    Text(name).font(.system(size: 10)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 12)
                        .frame(height: NL.row)
                }
                if n.kind == .param { targetPicker.frame(height: NL.row) }
                if n.kind == .layer {
                    layerPicker.frame(height: NL.row)
                    layerValuePicker.frame(height: NL.row)
                }
                ForEach(n.kind.fields, id: \.key) { f in
                    NodeFieldRow(store: store, app: app, n: n, field: f)
                }
            }
            .padding(.vertical, NL.pad)
            .padding(.horizontal, 8)
            .allowsHitTesting(active)
        }
        .opacity(active ? 1 : 0.5)
        .frame(width: NL.width, height: NL.height(n.kind), alignment: .top)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.14)))
        .overlay(NodeSelectBorder(item: item, color: color))
        // a cheap stand-in for a blurred drop shadow: a real `.shadow` made the window server re-render every card
        // each time one moved or its live value changed (panning ran at ~70 instead of ~100 fps)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 11).fill(Color.black.opacity(0.16)).padding(-3)
                RoundedRectangle(cornerRadius: 9.5).fill(Color.black.opacity(0.22)).padding(-1.5)
            }
            .offset(y: 2)
            .allowsHitTesting(false))
        .onTapGesture { onSelect() }
        .contextMenu {
            if active {
                Button("Duplicate") {
                    guard var c = store.v.nodes.node(id) else { return }
                    c.id = UUID(); c.x += 24; c.y += 24
                    store.v.nodes.nodes.append(c)
                }
                Button("Disconnect") { store.v.nodes.links.removeAll { $0.from == id || $0.to == id } }
                Divider()
            }
            Button("Delete", role: .destructive) {
                store.v.nodes.links.removeAll { $0.from == id || $0.to == id }
                store.v.nodes.nodes.removeAll { $0.id == id }
            }
        }
    }

    private func header(_ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            NodeCardTitle(store: store, n: n)
            Spacer(minLength: 4)
            NodeLiveValue(live: item)
        }
        .padding(.horizontal, 10)
        .frame(height: NL.header)
        .background(color.opacity(0.16))
        .overlay(alignment: .bottomLeading) {
            // live level of this node's output
            NodeLiveMeter(live: item, color: color)
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("canvas"))
            .onChanged { g in onMove(g.translation) }
            .onEnded { g in onMoveEnd(g.translation) })
        .help(LayerNodes.active(n, mode: store.v.mode, layers: store.v.nodeLayers) ? n.kind.help
              : LayerNodes.title(n.layer, in: store.v.nodeLayers) == nil ? "Its layer is gone: this node does nothing. Delete it, or move it out of the way."
              : "Inactive: its layer isn't in this mode. It drives it again in its own mode (Dreamcast or Anime); until then it can only be moved.")
    }

    private var targetPicker: some View {
        Menu {
            ForEach(ModParam.groups, id: \.self) { g in
                Section(g) {
                    ForEach(ModParam.all.filter { $0.group == g }) { p in
                        Button(p.title) { edit { $0.target = p.id } }
                    }
                }
            }
        } label: {
            Text(ModParam.byID[n.target]?.title ?? "Choose…").font(.system(size: 10))
        }
        .menuStyle(.borderlessButton)
        .controlSize(.mini)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Which layer a Layer node drives (the current mode's layers, front first).
    private var layerPicker: some View {
        let layers = store.v.nodeLayers
        return HStack(spacing: 4) {
            Text("Layer").font(.system(size: 10)).foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Menu {
                ForEach(Array(layers.enumerated().reversed()), id: \.element.id) { k, l in
                    Button("\(layers.count - k). \(l.kind.title)") { edit { $0.layer = l.id } }
                }
            } label: {
                Text(LayerNodes.title(n.layer, in: layers) ?? "Missing").font(.system(size: 10))
            }
            .menuStyle(.borderlessButton)
            .controlSize(.mini)
            .fixedSize()
        }
    }

    /// Which of the layer's values it drives.
    private var layerValuePicker: some View {
        HStack(spacing: 4) {
            Text("Value").font(.system(size: 10)).foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Menu {
                ForEach(LayerParam.of(store.v.mode)) { p in
                    Button(p.title) { edit { $0.target = p.id } }
                }
            } label: {
                Text(LayerParam.byID[n.target]?.title ?? "Choose…").font(.system(size: 10))
            }
            .menuStyle(.borderlessButton)
            .controlSize(.mini)
            .fixedSize()
        }
    }
}

/// The selection outline (redrawn only when this card's selection changes).
private struct NodeSelectBorder: View {
    let item: NodeItem
    let color: Color
    var body: some View {
        let selected = item.selected
        RoundedRectangle(cornerRadius: 8)
            .strokeBorder(selected ? Color.white.opacity(0.8) : color.opacity(0.35), lineWidth: selected ? 1.5 : 1)
            .allowsHitTesting(false)
    }
}

/// A card's title; Band and Drum hit names follow their values, so this reads those (and only those) itself.
private struct NodeCardTitle: View {
    let store: SettingsStore
    let n: GraphNode

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
    }

    private func value(_ key: String) -> Double { store.v[\VizSettings.[nodeValue: n.id, field: key]] }

    private var title: String {
        switch n.kind {
        case .param: return ModParam.byID[n.target]?.title ?? "Parameter"
        case .layer:
            let what = LayerParam.byID[n.target]?.title ?? "Layer"
            return (LayerNodes.title(n.layer, in: store.v.nodeLayers).map { "\($0) · " } ?? "Missing layer · ") + what
        case .band:
            let lo = value("lo"), hi = value("hi")
            if lo <= 40 && hi <= 200 { return "Bass" }
            if lo >= 250 && hi <= 2500 && lo < hi { return "Mids" }
            if lo >= 3000 { return "Highs" }
            return n.kind.title
        case .hit: return ["Kick", "Snare", "Hats"][min(2, max(0, Int(value("drum"))))] + " hit"
        default: return n.kind.title
        }
    }
}

/// One field of a card: a slider (ScrubField), a typed number or a menu, bound to just this value of this node.
private struct NodeFieldRow: View {
    let store: SettingsStore
    let app: AppState
    let n: GraphNode
    let field: NodeField

    private func value(_ key: String) -> Double { store.v[\VizSettings.[nodeValue: n.id, field: key]] }

    var body: some View {
        let f = field
        // in Set mode the input spans the whole range, so Amount has no effect; a synced LFO ignores Rate
        let idle = (n.kind.category == .output && f.key == "amount" && value("mode") >= 0.5)
            || (n.kind == .lfo && f.key == "rate" && value("sync") >= 0.5)
        let ignored = n.kind == .lfo && f.key == "beats" && value("sync") < 0.5
        control.frame(height: NL.row)
            .opacity(idle || ignored ? 0.35 : 1)
            .allowsHitTesting(!idle)
    }

    @ViewBuilder private var control: some View {
        let f = field
        // made untracked (see `SettingsStore.binding`): only the control that shows the value redraws when it changes
        let binding = store.binding(\VizSettings.[nodeValue: n.id, field: f.key])
        if f.free {
            HStack(spacing: 4) {
                Text(f.label).font(.system(size: 10)).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                NumberBox(field: f, value: binding, app: app, autofocus: false, onDone: {})
                    .frame(width: 90)
            }
        } else if f.options.isEmpty {
            ScrubField(field: f, value: binding, app: app)
        } else {
            HStack(spacing: 4) {
                Text(f.label).font(.system(size: 10)).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Picker(f.label, selection: Binding(get: { Int(binding.wrappedValue.rounded()) },
                                                   set: { binding.wrappedValue = Double($0) })) {
                    ForEach(f.options.indices, id: \.self) { Text(f.options[$0]).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.mini)
                .fixedSize()
            }
        }
    }
}

/// A number you change by dragging sideways (⌥ = fine). Double-click resets it.
private struct ScrubField: View {
    let field: NodeField
    @Binding var value: Double
    let app: AppState
    @State private var start: Double?
    @State private var editing = false

    private func norm(_ v: Double) -> Double {
        let r = field.range
        if field.isLog { return (log(v) - log(r.lowerBound)) / (log(r.upperBound) - log(r.lowerBound)) }
        return (v - r.lowerBound) / (r.upperBound - r.lowerBound)
    }
    private func denorm(_ t: Double) -> Double {
        let r = field.range, t = min(1, max(0, t))
        if field.isLog { return exp(log(r.lowerBound) + t * (log(r.upperBound) - log(r.lowerBound))) }
        return r.lowerBound + t * (r.upperBound - r.lowerBound)
    }

    /// The field's width: a card's fixed width minus its padding. (A GeometryReader here re-ran on every pan step,
    /// since its proxy follows the global position.)
    private static let width = NL.width - 16

    var body: some View {
        let width = Self.width
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.2))
            RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.12))
                .frame(width: max(0, width * min(1, max(0, norm(value)))))
            HStack {
                Text(field.label).foregroundStyle(.secondary)
                Spacer()
                if editing {
                    NumberBox(field: field, value: $value, app: app, autofocus: true) { editing = false }
                        .frame(width: 70)
                } else {
                    Text(String(format: field.format, value)).monospacedDigit()
                }
            }
            .font(.system(size: 10))
            .padding(.horizontal, 6)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1)
            .onChanged { g in
                if start == nil { start = norm(value) }
                let fine = NSEvent.modifierFlags.contains(.option) ? 0.1 : 1
                var v = denorm(start! + g.translation.width / width * fine)
                if field.format.hasPrefix("%.0f") { v = v.rounded() }
                value = v
            }
            .onEnded { _ in start = nil })
        .simultaneousGesture(TapGesture(count: 2).onEnded { editing = true })
        .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
        .frame(width: width, height: 18)
        .help("Drag sideways to change (⌥ for fine steps). Double-click to type a value.")
    }
}

/// Typed number entry. Enter or clicking elsewhere commits, Escape cancels.
private struct NumberBox: View {
    let field: NodeField
    @Binding var value: Double
    let app: AppState
    let autofocus: Bool
    let onDone: () -> Void
    @State private var text = ""
    @FocusState private var focus: Bool

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 10).monospacedDigit())
            .multilineTextAlignment(.trailing)
            .padding(.horizontal, 4)
            .frame(height: 16)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color(white: focus ? 0.24 : 0.19)))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(focus ? 0.4 : 0), lineWidth: 1))
            .focused($focus)
            .onAppear {
                text = Self.show(value)
                if autofocus { DispatchQueue.main.async { focus = true } }
            }
            .onChange(of: value) { _, v in if !focus { text = Self.show(v) } }
            .onChange(of: focus) { _, f in
                // single-key menu shortcuts (S, F, N, Space, digits) are off while typing
                app.textEditing = f
                if !f { commit(); onDone() }
            }
            .onSubmit { focus = false }
            .onExitCommand { text = Self.show(value); focus = false }
    }

    private func commit() {
        let t = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let v = Double(t), v.isFinite else { text = Self.show(value); return }
        value = min(field.range.upperBound, max(field.range.lowerBound, v))
        text = Self.show(value)
    }

    private static func show(_ v: Double) -> String {
        v == v.rounded() && abs(v) < 1e9 ? String(format: "%.0f", v) : String(format: "%g", v)
    }
}
