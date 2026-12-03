import simd
import AppKit
import SwiftUI
import Foundation
import Observation

enum VizMode: String, Codable, CaseIterable, Identifiable {
    case sphere, oscilloscope, snippet, vectorscope, halo, spectrogram, cymatics, flow
    case attractor, harmonograph, drumhead, primitives, field, mushrooms
    case membrane, fan, glass, diamond, orbs, imageParticles, ferro, metaballs, infinity, forest, dreamcast, anime
    var id: String { rawValue }

    /// Newer, less polished modes: listed separately and marked "Experimental".
    var isExperimental: Bool { [.attractor, .harmonograph, .drumhead, .primitives, .field, .mushrooms, .membrane, .fan, .glass, .diamond, .orbs, .imageParticles, .ferro, .metaballs, .infinity, .forest, .dreamcast, .anime].contains(self) }
    static var stable: [VizMode] { allCases.filter { !$0.isExperimental } }
    static var experimental: [VizMode] { allCases.filter(\.isExperimental) }

    /// Modes drawn as 3D surfaces that offer the Render choice (lines / shaded / fresnel).
    var usesLook: Bool { self == .primitives || self == .mushrooms }

    /// Saved modes that no longer exist fall back to Sphere instead of resetting every setting.
    init(from decoder: Decoder) throws {
        self = VizMode(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .sphere
    }

    var title: String {
        switch self {
        case .sphere: "Sphere"
        case .oscilloscope: "Oscilloscope"
        case .snippet: "Snippet"
        case .vectorscope: "Vectorscope"
        case .halo: "Halo"
        case .spectrogram: "Spectrogram"
        case .cymatics: "Cymatics"
        case .flow: "Flow"
        case .attractor: "Attractor"
        case .harmonograph: "Harmonograph"
        case .drumhead: "Drumhead"
        case .primitives: "Primitives"
        case .field: "Field"
        case .mushrooms: "Mushrooms"
        case .membrane: "Membrane"
        case .fan: "Spectral Fan"
        case .glass: "Glass Stack"
        case .diamond: "Diamond"
        case .orbs: "Orbs"
        case .imageParticles: "Image Particles"
        case .ferro: "Splashs"
        case .metaballs: "Ferrofluid"
        case .infinity: "Infinity"
        case .forest: "Landscape"
        case .dreamcast: "Dreamcast"
        case .anime: "Anime"
        }
    }

    var symbol: String {
        switch self {
        case .sphere: "globe"
        case .oscilloscope: "waveform.path"
        case .snippet: "waveform"
        case .vectorscope: "scope"
        case .halo: "sun.max"
        case .spectrogram: "square.stack.3d.down.forward"
        case .cymatics: "circle.grid.cross"
        case .flow: "wind"
        case .attractor: "atom"
        case .harmonograph: "scribble.variable"
        case .drumhead: "circle.circle"
        case .primitives: "cube.transparent"
        case .field: "circle.grid.3x3"
        case .mushrooms: "leaf"
        case .membrane: "water.waves"
        case .fan: "rainbow"
        case .glass: "square.stack.3d.up"
        case .diamond: "diamond"
        case .orbs: "smallcircle.filled.circle"
        case .imageParticles: "photo.artframe"
        case .ferro: "water.waves"
        case .metaballs: "drop.fill"
        case .infinity: "infinity"
        case .forest: "mountain.2"
        case .dreamcast: "tv"
        case .anime: "wind"
        }
    }

    /// The "Detail" knob means something mode-specific.
    struct Detail {
        let label: String
        let range: ClosedRange<Double>
        let keyPath: WritableKeyPath<VizSettings, Double>
        let format: String
        var isLog = false
    }

    /// Detail of the Landscape's City scene.
    static let cityDetail = Detail(label: "Towers", range: 0.1...1, keyPath: \.cityTowers, format: "%.2f")

    var detail: Detail {
        switch self {
        case .sphere: Detail(label: "Points (= frequency bands)", range: 100...4_000_000, keyPath: \.spherePoints, format: "%.0f", isLog: true)
        case .oscilloscope: Detail(label: "Time window (ms)", range: 1...300, keyPath: \.scopeMs, format: "%.0f ms")
        case .snippet: Detail(label: "Time window (s)", range: 0.5...15, keyPath: \.snippetSeconds, format: "%.1f s")
        case .vectorscope: Detail(label: "Time window (ms)", range: 5...500, keyPath: \.vectorMs, format: "%.0f ms")
        case .halo: Detail(label: "Bands", range: 16...4096, keyPath: \.haloBands, format: "%.0f", isLog: true)
        case .spectrogram: Detail(label: "Bands", range: 64...2048, keyPath: \.spectroBands, format: "%.0f")
        case .cymatics, .flow: Detail(label: "Particles", range: 10_000...8_000_000, keyPath: \.particleCount, format: "%.0f", isLog: true)
        case .attractor: Detail(label: "Time window (ms)", range: 5...200, keyPath: \.attractorMs, format: "%.0f ms")
        case .harmonograph: Detail(label: "Swings", range: 2...10, keyPath: \.harmonoSwings, format: "%.1f")
        case .primitives: Detail(label: "Density", range: 0.2...3, keyPath: \.primDensity, format: "%.1f×")
        case .field: Detail(label: "Particles", range: 5_000...1_000_000, keyPath: \.fieldParticles, format: "%.0f", isLog: true)
        case .mushrooms: Detail(label: "Mushrooms", range: 4...150, keyPath: \.shroomCount, format: "%.0f")
        case .drumhead: Detail(label: "Points", range: 2_000...80_000, keyPath: \.drumPoints, format: "%.0f", isLog: true)
        case .membrane: Detail(label: "Bumps (at most at once)", range: 4...24, keyPath: \.membraneBumps, format: "%.0f")
        case .fan: Detail(label: "Arcs", range: 16...120, keyPath: \.fanArcs, format: "%.0f")
        case .glass: Detail(label: "Rings", range: 3...12, keyPath: \.glassRings, format: "%.0f")
        case .diamond: Detail(label: "Lights", range: 1...8, keyPath: \.diamondLights, format: "%.0f")
        case .orbs: Detail(label: "Orbs (= frequency bands)", range: 3...16, keyPath: \.orbCount, format: "%.0f")
        case .imageParticles: Detail(label: "Particles", range: 5_000...1_000_000, keyPath: \.imgParticles, format: "%.0f", isLog: true)
        case .ferro: Detail(label: "Fluid", range: 0.3...2, keyPath: \.ferroFluid, format: "%.2f")
        case .metaballs: Detail(label: "Fluid", range: 0.25...5, keyPath: \.mbFluid, format: "%.2f")
        case .infinity: Detail(label: "Bands", range: 2...16, keyPath: \.infBands, format: "%.0f")
        case .forest: Detail(label: "Trees", range: 0.1...1, keyPath: \.forTrees, format: "%.2f×")
        case .dreamcast: Detail(label: "Resolution (lines)", range: 96...720, keyPath: \.dcRes, format: "%.0f")
        case .anime: Detail(label: "Resolution (lines)", range: 360...2160, keyPath: \.anRes, format: "%.0f")
        }
    }

    /// Which shared settings affect this mode (others are greyed out in the panel).
    /// Low latency swaps the long FFT for short ones above ~200 Hz. Modes whose look comes from fine spectral
    /// detail (each Flow particle follows one narrow band; the spectrogram shows every bin) keep the full FFT.
    var supportsLowLatency: Bool { self != .spectrogram && self != .flow }

    func uses(_ k: Knob) -> Bool {
        switch self {
        case .sphere: return ![.stereo].contains(k)
        // Waveform modes work on raw samples, so the FFT settings don't apply to them.
        case .oscilloscope: return ![.floor, .tilt, .smoothing, .freqRange, .fft].contains(k)
        case .snippet: return ![.floor, .tilt, .smoothing, .freqRange, .motion, .fft].contains(k)
        case .vectorscope: return ![.floor, .tilt, .smoothing, .freqRange, .stereo, .fft].contains(k)
        case .halo: return ![.stereo].contains(k)
        case .spectrogram: return ![.style, .size, .persistence, .zoom, .stereo, .reach].contains(k)
        case .cymatics: return ![.style, .stereo, .mirror, .tilt].contains(k)
        case .flow: return ![.stereo, .mirror].contains(k)
        case .attractor: return ![.floor, .tilt, .smoothing, .freqRange, .fft, .mirror, .stereo].contains(k)
        case .harmonograph: return ![.stereo, .mirror, .floor, .tilt].contains(k)
        case .drumhead, .field: return ![.stereo, .mirror].contains(k)
        case .primitives, .mushrooms: return ![.stereo, .mirror, .style].contains(k)
        case .membrane: return ![.stereo, .mirror, .style, .persistence, .segmented, .colorBy].contains(k)
        case .fan: return ![.stereo, .style, .segmented].contains(k)
        case .glass: return ![.stereo, .mirror, .style, .segmented].contains(k)
        case .diamond: return ![.stereo, .mirror, .style, .segmented, .colorBy].contains(k)
        case .orbs: return ![.stereo, .mirror, .style, .segmented, .persistence].contains(k)
        case .imageParticles: return ![.stereo].contains(k)
        case .ferro: return ![.stereo, .mirror, .style, .segmented, .persistence, .colorBy, .glow, .size].contains(k)
        case .metaballs: return ![.stereo, .mirror, .style, .segmented, .persistence, .colorBy, .glow, .size, .motion].contains(k)
        case .infinity: return ![.stereo, .mirror, .style, .segmented, .persistence].contains(k)
        case .forest: return ![.stereo, .mirror, .style, .segmented, .persistence, .colorBy, .size].contains(k)
        case .dreamcast: return ![.stereo, .mirror, .style, .segmented, .persistence, .colorBy, .size, .motion, .zoom, .reach].contains(k)
        case .anime: return ![.stereo, .mirror, .style, .segmented, .persistence, .colorBy, .size, .motion, .zoom, .reach].contains(k)
        }
    }

    var hint: String {
        switch self {
        case .sphere: "A globe of points, one per frequency band, arranged by the chosen Layout."
        case .oscilloscope: "The waveform, held still by triggering on zero crossings."
        case .snippet: "A rolling waveform of the last few seconds, each slice tinted by its bass/treble balance."
        case .vectorscope: "The stereo field as a Lissajous figure: vertical is mono, horizontal is stereo width."
        case .halo: "The spectrum bent into a ring, bass at the bottom when mirrored."
        case .spectrogram: "A scrolling frequency waterfall."
        case .cymatics: "Sand on a vibrating plate that forms simple figures for low notes and intricate ones for high notes."
        case .flow: "Particles drifting through curl noise, each listening to its own frequency band."
        case .attractor: "The waveform plotted against its own past, so a pure tone draws a ring, a chord a knot and noise a cloud."
        case .harmonograph: "A pendulum drawing machine tuned by the strongest notes, calm for consonant intervals and knotted for dissonant ones."
        case .primitives: "3D shapes conjured by kicks, snares and hats that breathe with their band and fade away."
        case .field: "A ball of particles that invisible spheres pull in and pile up as the music plays, then let drift home."
        case .mushrooms: "Glowing mushrooms that sprout and grow on the hits in their own frequency range, linked by mycelium threads."
        case .membrane: "A rubber sheet lit from the side that kicks, snares and hats push up into swells, bumps and ripples."
        case .fan: "A split screen with a fan of spectral arcs on one side and rings sent out by the hits on the other."
        case .glass: "A stack of see-through glass rings, one per frequency band, that float, tilt and swell with their band."
        case .diamond: "A raytraced brilliant-cut diamond that the music reshapes, lit by coloured lights that follow the bands."
        case .orbs: "A chrome sphere circled by smaller chrome orbs, one per frequency band, that sink in and dent it when their band is loud."
        case .drumhead: "A 3D drum skin where each frequency band drives one of its real vibration modes."
        case .ferro: "A pool of ferrofluid over an electromagnet driven by the bass: the fluid gathers into a mound and, past the critical field, bristles into the hexagonal spikes of the Rosensweig instability. Drum hits splash it."
        case .metaballs: "Ferrofluid in water with an electromagnet behind it, like the ferrofluid speaker: one frequency band drives the coil, which pulls the fluid in; it stretches, bristles, tears into drops that push each other apart and merges again."
        case .infinity: "An endless flight through castles, vaults, bubbles or a city. Motion = base speed, Reach = how hard the bass pushes you forward; kicks reshape the structure (Morph). Patterns, windows and speaker cones each listen to their own frequency band."
        case .forest: "An endless flight through a landscape. Forest: down a river valley, bass gusts roll over the trees, the treble makes leaves flutter and the river ripple. City: through a city at night, lit windows climb with their band, light drones throw moving shadows, kicks send light waves down the streets."
        case .anime: "A stack of up to 10 animated anime layers (painted skies, cel clouds, meadows swept by wind, petals and snow, speed lines, slashes, auras, light wings, impact frames …) filmed by a camera that pans with parallax and can cut on the beat. Each layer is a card in 3D (drag to turn the stack; 3D layer spacing pulls them apart) with its own style, depth, speed and how much the music drives it."
        case .dreamcast: "A stack of up to 10 animated retro-console layers (sky, sun, skyline, road, grid, planet, 3D objects, a car, a jet, an equalizer, a HUD …), drawn at a low console resolution and shown on a CRT screen floating in 3D (drag to turn it). Each layer has its own speed, position, size, rotation and how much the music drives it."
        case .imageParticles: "Your picture as particles, each on a spring to its spot: its frequency band (by position, brightness, colour or at random) pushes it out and makes it shimmer, and drum hits send shock waves through the picture."
        }
    }
}

extension VizSettings {
    /// Modes that build real 3D geometry and apply the camera orbit themselves; the others are tilted as a flat plane.
    var isVolumetric: Bool {
        mode == .sphere || (mode.isExperimental && mode != .membrane && mode != .fan && mode != .dreamcast && mode != .anime) || (mode == .oscilloscope && scopeShape == .ridgeline)
    }
}

/// Anime: how the camera moves over the layers (each layer follows by its Depth: parallax).
enum AnimeCamera: String, Codable, CaseIterable, Identifiable {
    case still, pan, drift, pushIn, tiltUp
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = AnimeCamera(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .pan
    }
    var title: String {
        switch self {
        case .still: "Still"
        case .pan: "Pan sideways"
        case .drift: "Drift"
        case .pushIn: "Push in"
        case .tiltUp: "Tilt up"
        }
    }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// Anime: what an impact frame looks like (Rotate = a different one each time).
enum AnimeImpactLook: String, Codable, CaseIterable, Identifiable {
    case rotate, negative, ink, red, colourNegative, sketch, screentone
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = AnimeImpactLook(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .rotate
    }
    var title: String {
        switch self {
        case .rotate: "Rotate"
        case .negative: "Black & white negative"
        case .ink: "Ink + speed lines"
        case .red: "Red ink"
        case .colourNegative: "Colour negative"
        case .sketch: "Pencil sketch"
        case .screentone: "Manga screentone"
        }
    }
    /// The shader's look number (Rotate has none).
    var shaderIndex: Int { (Self.allCases.firstIndex(of: self) ?? 1) - 1 }
    static let looks = 6
}

/// Anime: drawings per second of the layers' own animation (the camera always moves smoothly, as in anime).
enum AnimeFrames: String, Codable, CaseIterable, Identifiable {
    case ones, twos, threes
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = AnimeFrames(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .twos
    }
    var title: String {
        switch self {
        case .ones: "Smooth"
        case .twos: "On twos (12 fps)"
        case .threes: "On threes (8 fps)"
        }
    }
    /// Drawings per second (0 = every frame).
    var fps: Double {
        switch self {
        case .ones: 0
        case .twos: 12
        case .threes: 8
        }
    }
}

/// Landscape: which world the flight goes through.
enum LandscapeScene: String, Codable, CaseIterable, Identifiable {
    case forest, city
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = LandscapeScene(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .forest
    }
    var title: String {
        switch self {
        case .forest: "Forest"
        case .city: "City at night"
        }
    }
}

/// Infinity: which fractal the endless structure is built from.
enum InfinityStructure: String, Codable, CaseIterable, Identifiable {
    case castle, vault, bubbles, city
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = InfinityStructure(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .castle
    }
    var title: String {
        switch self {
        case .castle: "Castle"
        case .vault: "Vault"
        case .bubbles: "Bubbles"
        case .city: "City"
        }
    }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// Infinity: what is drawn on the castle's surfaces.
enum InfinityPattern: String, Codable, CaseIterable, Identifiable {
    case seams, contours, circuit, blocks, plain
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = InfinityPattern(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .seams
    }
    var title: String {
        switch self {
        case .seams: "Seams"
        case .contours: "Contours"
        case .circuit: "Circuit"
        case .blocks: "Blocks"
        case .plain: "Plain"
        }
    }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// Infinity: what the castle is made of.
enum InfinitySurface: String, Codable, CaseIterable, Identifiable {
    case solid, mirror, glass, milky
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = InfinitySurface(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .solid
    }
    var title: String {
        switch self {
        case .solid: "Solid"
        case .mirror: "Reflective"
        case .glass: "Glass"
        case .milky: "Milky glass"
        }
    }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// Image Particles: how particles are assigned to frequency bands.
enum ImageBandMap: String, Codable, CaseIterable, Identifiable {
    case position, random, brightness, colour
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = ImageBandMap(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .position
    }
    var title: String {
        switch self {
        case .position: "Position"
        case .random: "Random"
        case .brightness: "Brightness"
        case .colour: "Colour"
        }
    }
}

enum Knob { case segmented, style, colorBy, gain, floor, tilt, smoothing, freqRange, size, glow, persistence, motion, zoom, stereo, mirror, fft, reach }

enum SphereLayout: String, Codable, CaseIterable, Identifiable {
    case poles, harmonics, ripples, terrain, cells, timeGlobe
    var id: String { rawValue }
    var title: String {
        switch self {
        case .poles: "Poles"
        case .harmonics: "Harmonics"
        case .ripples: "Ripples"
        case .terrain: "Terrain"
        case .cells: "Cells"
        case .timeGlobe: "Time globe"
        }
    }
    var hint: String {
        switch self {
        case .poles: "Bass at the bottom pole, treble at the top."
        case .harmonics: "The globe morphs into spherical-harmonic shapes: bass drives broad lobes, treble fine ridges."
        case .ripples: "The newest spectrum is born at the top pole and rolls down the globe as a ring; frequency runs around each ring."
        case .terrain: "A smooth noise map: bass fills the valleys, treble the peaks, so the spectrum flows across the surface like contour lines."
        case .cells: "Patches each repeat the full spectrum, bass at their centres."
        case .timeGlobe: "Latitude is frequency and longitude is time, so the recent past wraps around the globe."
        }
    }
    /// Layouts that read from the spectrum-history ring.
    var usesHistory: Bool { self == .timeGlobe || self == .ripples }
    /// Shader mode: 0 = static band per point, 1 = time globe, 2 = ripples, 3 = harmonics.
    var shaderMode: UInt32 {
        switch self {
        case .timeGlobe: 1
        case .ripples: 2
        case .harmonics: 3
        default: 0
        }
    }

    /// Saved layouts that no longer exist fall back to Poles instead of resetting every setting.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SphereLayout(rawValue: raw) ?? .poles
    }
}

enum ScopeShape: String, Codable, CaseIterable, Identifiable {
    case line, circle, filled, ridgeline, bloom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .line: "Line"
        case .circle: "Circle"
        case .filled: "Filled"
        case .ridgeline: "Ridges"
        case .bloom: "Bloom"
        }
    }
    var hint: String {
        switch self {
        case .line: "Classic scope trace, triggered on zero crossings so it holds still."
        case .circle: "The trace wrapped around a ring, with L outside and R inside in stereo."
        case .filled: "Solid area between the trace and the centre line, like a DAW clip zoomed right in."
        case .ridgeline: "Recent traces stacked into a 3D ridge landscape that scrolls back in time."
        case .bloom: "The trace mirrored into a six-petal kaleidoscope flower that Motion spins."
        }
    }
    init(from decoder: Decoder) throws {
        self = ScopeShape(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .line
    }
}

enum SurfaceLook: String, Codable, CaseIterable, Identifiable {
    case lines, chrome = "shaded", fresnel   // "shaded" kept as the saved value, so old settings and presets map to Chrome
    var id: String { rawValue }
    var title: String {
        switch self {
        case .lines: "Lines"
        case .chrome: "Chrome"
        case .fresnel: "Fresnel"
        }
    }
    init(from decoder: Decoder) throws {
        self = SurfaceLook(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .lines
    }
}

/// What chrome reflects.
/// HDRIs from Poly Haven (CC0), converted by Resources/make_envmaps.swift.
enum ChromeEnvironment: String, Codable, CaseIterable, Identifiable {
    case studio, woodStudio, moonrise, night
    var id: String { rawValue }
    var title: String {
        switch self {
        case .studio: "Studio"
        case .woodStudio: "Wood"
        case .moonrise: "Moonrise"
        case .night: "Night"
        }
    }
    var fileName: String {
        switch self {
        case .studio: "ferndale_studio_12"
        case .woodStudio: "wooden_studio_09"
        case .moonrise: "qwantani_moonrise_puresky"
        case .night: "qwantani_night"
        }
    }
    /// The maps are normalised to the same median brightness; this evens out what's left by eye.
    var exposure: Float {
        switch self {
        case .studio, .woodStudio, .moonrise, .night: 1
        }
    }
    init(from decoder: Decoder) throws {
        self = ChromeEnvironment(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .studio
    }
}

/// How the media layer (image / video) is combined with the visuals.
enum MediaBlend: String, Codable, CaseIterable, Identifiable {
    case background, add, screen, overlay, multiply, mask, difference, hidden
    var id: String { rawValue }
    var title: String {
        switch self {
        case .background: "Behind"
        case .add: "Add"
        case .screen: "Screen"
        case .overlay: "Overlay"
        case .multiply: "Multiply"
        case .mask: "Mask"
        case .difference: "Difference"
        case .hidden: "Hidden (warp only)"
        }
    }
    var hint: String {
        switch self {
        case .background: "The media sits behind the visuals."
        case .add: "Media light is added on top of the visuals."
        case .screen: "Like Add, but softer: never blows out to white."
        case .overlay: "The visuals light up and tint the media (contrasty, like the Photoshop mode)."
        case .multiply: "The visuals are tinted by the media; dark parts of the media hide them."
        case .mask: "The visuals only show where the media is bright."
        case .difference: "Colours invert where visuals and media overlap."
        case .hidden: "The media isn't shown; use it only to warp the visuals with Displace."
        }
    }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
    init(from decoder: Decoder) throws {
        self = MediaBlend(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .background
    }
}

enum MediaTile: String, Codable, CaseIterable, Identifiable {
    case off, repeating, mirror
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: "Off"
        case .repeating: "Repeat"
        case .mirror: "Mirror"
        }
    }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
    init(from decoder: Decoder) throws {
        self = MediaTile(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .off
    }
}

enum MediaFit: String, Codable, CaseIterable, Identifiable {
    case fill, fit, stretch
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
    init(from decoder: Decoder) throws {
        self = MediaFit(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .fill
    }
}

enum WarpStyle: String, Codable, CaseIterable, Identifiable {
    case tunnel, vortex, ripple, spin, kaleido, implode
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Distortion group: displacement of the finished picture (None = off). Rain and Gravity lens also shade it.
enum DistortStyle: String, Codable, CaseIterable, Identifiable {
    case none, liquid, ripples, heat, melt, bubbles, eddies, rain, lens
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = DistortStyle(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .none
    }
    var title: String {
        switch self {
        case .none: "None"
        case .liquid: "Liquid"
        case .ripples: "Water ripples"
        case .heat: "Heat haze"
        case .melt: "Melt"
        case .bubbles: "Bubble glass"
        case .eddies: "Eddies"
        case .rain: "Rain on glass"
        case .lens: "Gravity lens"
        }
    }
    var help: String {
        switch self {
        case .none: "No distortion."
        case .liquid: "The picture floats on slowly folding oil: domain-warped noise."
        case .ripples: "Rings spreading from drifting points, like rain on a pond; the beat makes them stronger."
        case .heat: "Fine rising shimmer, stronger towards the bottom, like air over hot asphalt."
        case .melt: "The picture sags and drips downward in uneven streaks."
        case .bubbles: "Seen through drifting rounded glass cells, each a small lens."
        case .eddies: "Swirling vortices smear the picture along a flowing current."
        case .rain: "Raindrops on a window: each drop is a tiny lens that shows the picture upside down; some run down and leave a trail."
        case .lens: "Drifting black holes bend the picture around them (gravitational lensing, Einstein rings); the beat makes them heavier."
        }
    }
    /// The shader's style number (fixed: don't renumber when adding styles; 7 was 3D and 10 Shockwaves, both removed).
    var shaderIndex: Float {
        switch self {
        case .none: 0
        case .liquid: 1
        case .ripples: 2
        case .heat: 3
        case .melt: 4
        case .bubbles: 5
        case .eddies: 6
        case .rain: 8
        case .lens: 9
        }
    }
}

/// Camera group: where the lens focuses. Centre = a sharp middle and blur growing towards the edges (a screen-space
/// look, the same in every mode); Depth = real depth of field: sharp at the focus distance, blurrier in front and behind.
enum DofFocusMode: String, Codable, CaseIterable, Identifiable {
    case depth, centre
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = DofFocusMode(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .depth
    }
    var title: String { self == .depth ? "Depth" : "Centre" }
    var help: String {
        switch self {
        case .depth: "Real depth of field: sharp at the focus distance, blurring in front of it and behind it, out to infinity. Flat modes only show it when tilted with the orbit (drag)."
        case .centre: "A sharp circle in the middle, blurring towards the edges, whatever the scene's depth."
        }
    }
    var shaderIndex: Float { self == .depth ? 1 : 0 }
}

/// Camera group: the shape a defocused highlight takes (the lens' aperture / character).
enum BokehShape: String, Codable, CaseIterable, Identifiable {
    case circle, bubble, hexagon, pentagon, catseye, anamorphic, ring
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = BokehShape(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .circle
    }
    var title: String {
        switch self {
        case .circle: "Circle"
        case .bubble: "Soap bubble"
        case .hexagon: "Hexagon"
        case .pentagon: "Pentagon"
        case .catseye: "Cat's eye"
        case .anamorphic: "Anamorphic"
        case .ring: "Mirror ring"
        }
    }
    var help: String {
        switch self {
        case .circle: "Smooth, even discs: a modern lens wide open."
        case .bubble: "Discs with a bright rim, like old triplet lenses (soap-bubble bokeh)."
        case .hexagon: "Six aperture blades: hexagonal highlights."
        case .pentagon: "Five aperture blades: pentagonal highlights, like a cheap or vintage lens."
        case .catseye: "Towards the edges the discs are squeezed into lemon shapes around the centre: swirly vintage bokeh."
        case .anamorphic: "Tall ovals, like a cinema anamorphic lens."
        case .ring: "Hollow rings (doughnuts), like a mirror lens."
        }
    }
    /// The shader's shape number (fixed: don't renumber when adding shapes).
    var shaderIndex: Float {
        switch self {
        case .circle: 0
        case .bubble: 1
        case .hexagon: 2
        case .pentagon: 3
        case .catseye: 4
        case .anamorphic: 5
        case .ring: 6
        }
    }
}

enum DrawStyle: String, Codable, CaseIterable, Identifiable {
    case points, lines, both
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum ColorBy: String, Codable, CaseIterable, Identifiable {
    case frequency, amplitude
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct VizSettings: Codable, Equatable {
    var mode: VizMode = .sphere
    var style: DrawStyle = .points

    // Color
    var palette: PaletteKind = .phosphor
    var colorBy: ColorBy = .frequency
    var hueShift: Double = 0
    var colorCycle: Double = 0.2

    // Response
    var gain: Double = 1.2
    var floorDB: Double = -80
    var tilt: Double = 3
    var smoothing: Double = 0.7
    var fftSize: Double = 8192
    /// Multi-resolution spectrum: long FFT for bass detail, short FFTs above ~200 Hz for fast reaction.
    var lowLatency: Bool = true
    /// A/V sync offset in ms on top of the automatic speaker-latency match: + = picture later, − = earlier.
    /// Belongs to the machine/speakers, not the look: kept across presets and Reset look.
    var avSync: Double = 0
    /// Beat follows the tracked tempo (predicted, on time, steady through fills) while it's locked; else detected bass hits.
    var beatLock: Bool = true
    var minFreq: Double = 30
    var maxFreq: Double = 16_000

    // Shape & motion
    var size: Double = 1
    var glow: Double = 0.5
    var persistence: Double = 0.25
    var motion: Double = 0.3
    var zoom: Double = 1
    /// Reach per mode (mode name → multiplier on how far things move/displace); missing = 1×.
    var reachByMode: [String: Double] = [:]
    var stereo: Bool = false
    var mirror: Bool = false

    // Per-mode detail
    var spherePoints: Double = 20000
    var sphereLayout: SphereLayout = .poles
    var particleCount: Double = 400_000

    // Feedback warp + beat
    var warp: Double = 0
    var warpStyle: WarpStyle = .tunnel
    var beat: Double = 0.5
    var scopeMs: Double = 40
    var scopeShape: ScopeShape = .line
    var snippetSeconds: Double = 4
    var vectorMs: Double = 50
    var haloBands: Double = 160
    var spectroBands: Double = 512
    var attractorMs: Double = 30
    var harmonoSwings: Double = 6
    var drumPoints: Double = 20_000
    var primDensity: Double = 1
    var fieldParticles: Double = 60_000
    var shroomCount: Double = 40
    /// Render for surface modes (Primitives, Mushrooms).
    var look: SurfaceLook = .lines
    /// Field: how strongly particles are pulled back home (0 … 1).
    var fieldSpring: Double = 0.4
    /// Image Particles: the picture (empty = "soundwatch" lettering), particle count, brightness threshold, image colours
    /// vs. palette, pull back home, brightness → depth.
    var imgPath: String = ""
    var imgParticles: Double = 150_000
    var imgThreshold: Double = 0.08
    var imgColours: Bool = true
    var imgSpring: Double = 0.5
    var imgDepth: Double = 0.3
    /// Image Particles: which frequency band each particle listens to (and which drum waves move it).
    var imgBandMap: ImageBandMap = .position
    /// Splashs (ferrofluid pool): amount of fluid, magnet strength (how far past the critical field), how hard
    /// drum hits splash the surface. Reflections use the chrome settings (environment, turn, blur, tint).
    var ferroFluid: Double = 1
    var ferroSpikes: Double = 0.6
    var ferroSplash: Double = 0.5
    /// Ferrofluid (ferrofluid in water, simulated as particles): amount of fluid; Magnet = the device's dial
    /// (gain from the band envelope to the coil's PWM duty); which MSGEQ7-style band drives the coil (0 = 63 Hz …
    /// 6 = 16 kHz); the coil's L/R time constant in ms (how smoothed the motion is).
    var mbFluid: Double = 1
    var mbMagnet: Double = 1.4
    var mbMagnets: Double = 6
    var mbHold: Double = 0.6
    var mbLag: Double = 40
    var mbHome: Double = 0.45
    /// Bursts: strength (× the hit's size, 0 = off) and the trigger threshold (how big a sudden jump must be).
    var mbBurstAmt: Double = 1
    var mbBurstThr: Double = 0.4
    /// Infinity (an endless Mandelbox castle): how many frequency bands are dealt out, the fold (open monuments …
    /// dense machinery), fractal depth, how far kicks push the fold, the surface pattern and material, speakers on the walls.
    var infBands: Double = 8
    var infFold: Double = 0.35
    var infCastleDetail: Double = 9
    var infMorph: Double = 0.5
    var infStructure: InfinityStructure = .castle
    var infPattern: InfinityPattern = .seams
    var infSurface: InfinitySurface = .solid
    var infSpeakers: Bool = false
    /// Forest: tree density (Detail), time of day (0 dawn … 0.5 noon … 1 dusk), mist, clouds, how hard the music
    /// shakes the trees, how much each tree glows with its band, how much the palette colours the light and sky.
    var forTrees: Double = 0.85
    var forSun: Double = 0.78
    var forMist: Double = 0.25
    var forClouds: Double = 0.4
    var forWind: Double = 1
    var forGlow: Double = 0.3
    var forTint: Double = 0.2
    /// Forest: how often flocks of birds fly up (hits in the music set them off) and how big they are. 0 = none.
    var forBirds: Double = 0.5
    /// Forest: the day of the year (0 = 1 Jan … 1 = 31 Dec): snow, bare trees, blossom, flowers, autumn colours,
    /// falling leaves, river ice, how high the sun climbs. And the weather: rain (snowfall in winter), 0 = dry.
    var forSeason: Double = 0.5
    var forWeather: Double = 0
    /// Forest: day (0) … night (1): moonlight, a dark blue sky with stars; and how many fireflies fly at night.
    var forNight: Double = 0
    var forFireflies: Double = 0.6
    /// Landscape: which scene (Forest / City at night). Mist, Band light and Palette tint are shared by both scenes.
    var landScene: LandscapeScene = .forest
    /// City: tower height / density (Detail), camera altitude, light drones (count; they cast shadows), searchlights,
    /// traffic, wet streets (reflections), storm (lightning on snare hits).
    var cityTowers: Double = 0.6
    var cityAlt: Double = 0.3
    var cityLights: Double = 0.5
    var cityBeams: Double = 0.4
    var cityTraffic: Double = 0.6
    var cityWet: Double = 0.6
    var cityStorm: Double = 0.2
    /// City: how gloomy it is (dense lit haze, overcast, muted colours, more soft bounce light).
    var cityGloom: Double = 0.6
    /// City: how strongly the window glass mirrors the city (traced reflections; 0 = only a faint sky sheen).
    var cityReflect: Double = 0.5
    /// City: how blurry the window reflections are (a cone of rays: rough glass).
    var cityReflBlur: Double = 0.25
    /// City: how often a light drone shoots past close to the camera (0 = never).
    var cityFlyby: Double = 0.4
    /// City: how bright the rings of light that kicks send running along the streets are (0 = off).
    var cityPulse: Double = 1
    /// City: how much the music pushes the camera (loudness → speed and drift, kicks → surges forward). 0 = steady flight.
    var cityDrive: Double = 0.5
    /// City: how much architectural detail the buildings get (cornices, pilasters, balconies, fire escapes, AC units,
    /// quoins, rusticated bases, facade floodlights, glass fins, rooftop penthouses and water tanks). 0 = plain boxes.
    var cityArch: Double = 0.6
    /// Dreamcast: the layer stack (bottom first, at most 10), the CRT look (scanlines, mask, glow), how much the
    /// screen bulges (Warp), and the console resolution in lines (pixelation).
    var dcLayers: [DCLayer] = DCScene.defaultLayers
    var dcCRT: Double = 0.6
    var dcWarp: Double = 0.35
    var dcRes: Double = 240
    /// Dreamcast: which console's screen it imitates (colours, pixel shape; picking one sets Resolution to its lines).
    var dcConsole: DCConsole = .dreamcast
    /// Dreamcast: the screen's width and height as a share of the window (1 = fills it; the picture's shape follows).
    var dcWidth: Double = 1
    var dcHeight: Double = 1
    /// Anime: the layer stack (bottom first, at most 10), resolution in lines, the camera's move and its speed,
    /// impact frames, how often it cuts on the beat, the layers' frame rate (on ones / twos / threes), film look,
    /// letterbox bars.
    var anLayers: [DCLayer] = DCScene.defaultAnimeLayers
    var anRes: Double = 720
    var anCamStyle: AnimeCamera = .pan
    var anCamSpeed: Double = 0.5
    var anImpact: Double = 0.3
    var anImpactLook: AnimeImpactLook = .rotate
    /// Old anime: hand-drawn cel look (ink lines that boil, flat paint, faded film, dust, halation).
    var anRetro: Double = 0
    var anCuts: Double = 0
    var anFrames: AnimeFrames = .twos
    var anFilm: Double = 0.5
    var anLetterbox: Double = 0
    /// Anime: the shot's own framing (was dragging / scrolling the picture): zoom and pan inside the layers (parallax by depth).
    var anZoom: Double = 1
    var anPanX: Double = 0
    var anPanY: Double = 0
    /// Anime: gap between the layers' planes in 3D (screen heights × 0.4 per layer; 0 = one flat card). The orbit camera
    /// (drag / scroll / pan) moves around the stack; at rest the picture looks the same whatever the spacing.
    var anSpacing: Double = 0
    /// Membrane: most bumps alive at once, palette tint of the grey sheet, media picture pushed up as relief.
    var membraneBumps: Double = 14
    var membraneTint: Double = 0
    var membraneRelief: Double = 0
    /// Spectral Fan: number of arcs.
    var fanArcs: Double = 56
    /// Glass Stack: number of rings, depth-of-field softness.
    var glassRings: Double = 7
    var glassSoft: Double = 0.4
    /// Diamond: number of orbiting lights, total facet count (5…50), how much the stone moves with the music,
    /// colour dispersion (shown as "Rainbow").
    var diamondLights: Double = 4
    var diamondFacets: Double = 33
    var diamondMove: Double = 0.3
    var diamondFire: Double = 0.5
    /// Orbs: how many orbs (one per band), how far loud orbs swell out (Spread), how much they melt together (Goo).
    var orbGoo: Double = 0.5
    /// Tint: how much the palette
    /// colours chrome (Orbs and the Chrome surface look).
    var orbCount: Double = 8
    var orbPress: Double = 0.6
    var chromeTint: Double = 0.15
    /// Chrome finish: blur (soft, satin reflections), what it reflects and how that environment is turned (0…1 = a full turn).
    var chromeBlur: Double = 0.3
    var chromeTurn: Double = 0
    var chromeEnv: ChromeEnvironment = .studio
    /// The node patch (Nodes window): music features → modifiers → parameters.
    var nodes = NodeGraph()
    /// Layers 2… (this struct is layer 1 + the settings shared by all layers): each a 2D overlay with its own mode
    /// and look, drawn over layer 1 in list order. At most `VizLayer.maxCount` − 1. Always empty inside a layer.
    var layers: [VizLayer] = []

    // Post-processing (colour grade + effects on the final image)
    var brightness: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var hueRotate: Double = 0
    var aberration: Double = 0
    var pixelate: Double = 0
    var posterize: Double = 0
    var invert: Double = 0
    /// Soft focus (wide blur mixed in), vertical light streaks, colour fringes on edges, film grain.
    var softFocus: Double = 0
    var streak: Double = 0
    var fringe: Double = 0
    var filmGrain: Double = 0
    /// Grain size: 1 = about one pixel; larger = coarser, clumpier grain.
    var grainSize: Double = 1
    /// Distortion: displacement of the whole picture (style + amount; the music speeds it up and the beat pushes it).
    var distort: DistortStyle = .none
    var distortAmt: Double = 0.4
    /// Size of the distortion's features (×, 0.25…4) and how fast it moves (×, 0…3).
    var distortScale: Double = 1
    var distortSpeed: Double = 1
    /// Camera: depth of field. The lens focuses on the middle of the picture and blurs more towards the edges
    /// (screen space: most modes have no per-pixel depth). Amount 0 = off; bokeh = the shape of defocused highlights;
    /// blur noise = grain that grows with the blur (like a lens render with too few samples).
    var dofAmount: Double = 0
    var dofFocusMode: DofFocusMode = .depth
    /// Focus distance (Depth): 0 = at the camera, 0.5 = the subject (the orbit centre), 1 = infinity.
    var dofFocus: Double = 0.5
    /// How much stays sharp: Centre = the size of the sharp middle, Depth = the depth span around the focus
    /// (0 = the old look: sharp only right at the centre / the focus plane).
    var dofRange: Double = 0.3
    var dofBokeh: BokehShape = .circle
    var dofNoise: Double = 0
    /// Camera: global illumination for the Landscape scenes (Forest / City): light bouncing between surfaces, sky light
    /// blocked by the canopy / the towers, glowing things lighting their surroundings (split radiance cascades, LandGI).
    var landGI: Bool = false
    var landGIAmount: Double = 1

    // Media layer (an image or video file combined with the visuals)
    var mediaPath: String = ""
    var mediaBlend: MediaBlend = .background
    var mediaFit: MediaFit = .fill
    var mediaOpacity: Double = 0.6
    var mediaDisplace: Double = 0
    var mediaBlur: Double = 0
    // media transform
    var mediaScale: Double = 1
    var mediaX: Double = 0
    var mediaY: Double = 0
    var mediaRotate: Double = 0
    var mediaTile: MediaTile = .off
    var mediaKaleido: Double = 0
    // media motion
    var mediaDrift: Double = 0
    var mediaDriftDir: Double = 0
    var mediaSpin: Double = 0
    var mediaWander: Double = 0
    var mediaBeatZoom: Double = 0
    var mediaBreathe: Double = 0
    var mediaShake: Double = 0
    var mediaJump: Double = 0
    var mediaSpeed: Double = 1
    var mediaPulse: Double = 0

    // Window
    // CRT treatment (shown under Post-processing)
    var scanlines: Double = 0.5
    var vignette: Double = 0.6
    var flicker: Double = 0.3
    var segmented: Bool = false

    var bgOpacity: Double = 1
    var bgRed: Double = 0
    var bgGreen: Double = 0
    var bgBlue: Double = 0
    var showFPS: Bool = false
    /// Smooth edges: 4× multisampling for lines and surfaces, supersampling for the raytraced modes when the GPU has
    /// time to spare. Belongs to the machine, not the look: kept across presets and Reset look.
    var antialias: Bool = true

    // Auto-loop through presets on the beat (kept when a preset is applied, like the window settings)
    var presetLoop: Bool = false
    var presetLoopBeats: Double = 16
    var presetLoopRandom: Double = 0

    /// "Always overwrite" (kept across presets and Reset look): when on, this background colour and opacity are drawn
    /// instead of the ones the look / preset carries. Render-time only (`applyingOverwrite`), the look's own values stay.
    var owOn: Bool = false
    var owRed: Double = 0
    var owGreen: Double = 0
    var owBlue: Double = 0
    var owOpacity: Double = 1
    /// Audio source (belongs to the machine): "" = system audio (the process tap), else the UID of an input device
    /// (microphone, interface). The name is kept to show a device that isn't connected right now.
    var audioInput: String = ""
    var audioInputName: String = ""
}

/// How a layer is put over the layers below it (fixed shader numbers: don't renumber).
enum LayerBlend: String, Codable, CaseIterable, Identifiable {
    case normal, add, screen, multiply, overlay, softLight, difference, lighten, darken
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = LayerBlend(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .normal
    }
    var title: String {
        switch self {
        case .normal: "Normal"
        case .add: "Add"
        case .screen: "Screen"
        case .multiply: "Multiply"
        case .overlay: "Overlay"
        case .softLight: "Soft light"
        case .difference: "Difference"
        case .lighten: "Lighten"
        case .darken: "Darken"
        }
    }
    var help: String {
        switch self {
        case .normal: "Covers what's below where it's bright (black is see-through)."
        case .add: "Adds its light to the layers below: everything gets brighter."
        case .screen: "Like Add, but bright areas don't burn out to white as fast."
        case .multiply: "Darkens the layers below with its colours: only its own bright parts show through."
        case .overlay: "More contrast: brightens the bright parts below and darkens the dark ones, tinted by this layer."
        case .softLight: "A gentle version of Overlay."
        case .difference: "Subtracts: where both are bright the colours flip, like a negative."
        case .lighten: "Keeps the brighter of this layer and the layers below."
        case .darken: "Keeps the darker of this layer and the layers below."
        }
    }
    var shaderIndex: Float {
        switch self {
        case .normal: 0
        case .add: 1
        case .screen: 2
        case .multiply: 3
        case .overlay: 4
        case .softLight: 5
        case .difference: 6
        case .lighten: 7
        case .darken: 8
        }
    }
}

/// A layer above layer 1: its own look (`s`; only the per-layer settings are used, the shared ones come from layer 1,
/// see `VizSettings.globalFields`), how it's put over the layers below, and where it sits on screen (a 2D overlay:
/// the main camera doesn't move it; it has its own camera for its mode).
/// Where a layer (2…) lives. Shared space: in layer 1's world, seen by its camera, placed there in 3D and hidden behind
/// nearer things of the other shared layers. 2D overlay: a finished picture put on top, with its own camera.
enum LayerSpace: String, Codable, CaseIterable, Identifiable {
    case shared, overlay
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        self = LayerSpace(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .overlay
    }
    var title: String { self == .shared ? "Shared space" : "2D overlay" }
    var symbol: String { self == .shared ? "cube" : "square.on.square" }
    var help: String {
        self == .shared
            ? "Shared space: the layer sits in the same 3D space as layer 1, seen through layer 1's camera (dragging the picture turns them all). Place it with X, Y, Depth, Turn, Tilt and Size; where it is behind another shared layer it is hidden by it."
            : "2D overlay: the layer is a finished picture laid on top, with its own camera (drag the picture while its tab is open). Move, turn and size it like a picture."
    }
}

struct VizLayer: Codable, Equatable, Identifiable {
    static let maxCount = 5   // layers in all, layer 1 included
    var id = UUID()
    var s = VizSettings()
    var space: LayerSpace = .shared
    /// Shared space only: towards (+) / away from the viewer (window heights), turn and tilt (degrees).
    var z: Double = 0
    var turn: Double = 0
    var tilt: Double = 0
    var blend: LayerBlend = .normal
    var opacity: Double = 1
    /// Offset as a share of the window (1 = a whole width / height; + = right / up), turn in degrees, size (1 = the window).
    var x: Double = 0
    var y: Double = 0
    var rotate: Double = 0
    var scale: Double = 1
    var hidden = false
    /// What it does to the layers below it (each 0…1, independent of its own Opacity): bends them along its light
    /// (Softness = how wide a slope it measures), shows them only where it is bright (inverted: cuts them out there),
    /// colours them with its colours.
    var distort: Double = 0
    var distortSoft: Double = 0.3
    var mask: Double = 0
    var maskInvert = false
    var tint: Double = 0

    init(s: VizSettings = VizSettings()) { self.s = s; self.s.layers = [] }

    /// Draws anything at all (its own picture or an effect on the layers below).
    var isVisible: Bool { !hidden && (opacity > 0.001 || distort > 0.001 || mask > 0.001 || tint > 0.001) }

    private enum K: String, CodingKey { case id, s, space, z, turn, tilt, blend, opacity, x, y, rotate, scale, hidden, distort, distortSoft, mask, maskInvert, tint }
    /// Tolerant: missing fields take their defaults, and the look is merged over the defaults like saved settings
    /// (so layers saved before a setting existed still load).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        if let raw = try? c.decode(JSONValue.self, forKey: .s), case .object = raw,
           let dict = raw.any as? [String: Any], let merged = VizSettings.decodeMerged(dict) { s = merged }
        s.layers = []
        space = (try? c.decode(LayerSpace.self, forKey: .space)) ?? .overlay   // layers saved before Shared space were overlays
        z = (try? c.decode(Double.self, forKey: .z)) ?? 0
        turn = (try? c.decode(Double.self, forKey: .turn)) ?? 0
        tilt = (try? c.decode(Double.self, forKey: .tilt)) ?? 0
        blend = (try? c.decode(LayerBlend.self, forKey: .blend)) ?? .normal
        opacity = (try? c.decode(Double.self, forKey: .opacity)) ?? 1
        x = (try? c.decode(Double.self, forKey: .x)) ?? 0
        y = (try? c.decode(Double.self, forKey: .y)) ?? 0
        rotate = (try? c.decode(Double.self, forKey: .rotate)) ?? 0
        scale = (try? c.decode(Double.self, forKey: .scale)) ?? 1
        hidden = (try? c.decode(Bool.self, forKey: .hidden)) ?? false
        distort = (try? c.decode(Double.self, forKey: .distort)) ?? 0
        distortSoft = (try? c.decode(Double.self, forKey: .distortSoft)) ?? 0.3
        mask = (try? c.decode(Double.self, forKey: .mask)) ?? 0
        maskInvert = (try? c.decode(Bool.self, forKey: .maskInvert)) ?? false
        tint = (try? c.decode(Double.self, forKey: .tint)) ?? 0
    }
}

/// Any JSON value (decodes whatever is there; `any` = Foundation objects for JSONSerialization).
enum JSONValue: Decodable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let t = try? c.decode(String.self) { self = .string(t) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
    var any: Any {
        switch self {
        case .null: NSNull()
        case .bool(let b): b
        case .number(let n): n
        case .string(let t): t
        case .array(let a): a.map(\.any)
        case .object(let o): o.mapValues(\.any)
        }
    }
}

extension VizSettings {
    /// Settings shared by all layers (audio analysis, node patch, camera lens, distortion, post-processing, media,
    /// window, presets): kept in layer 1's struct; a layer's own copies are ignored. Everything else is per layer.
    static let globalFields: [(key: AnyKeyPath, copy: (inout VizSettings, VizSettings) -> Void)] = {
        func g<T>(_ kp: WritableKeyPath<VizSettings, T>) -> (key: AnyKeyPath, copy: (inout VizSettings, VizSettings) -> Void) {
            (kp, { $0[keyPath: kp] = $1[keyPath: kp] })
        }
        return [
            // audio analysis (one analyser for all layers)
            g(\.fftSize), g(\.lowLatency), g(\.avSync), g(\.beatLock), g(\.audioInput), g(\.audioInputName),
            g(\.nodes),
            // camera lens (depth of field)
            g(\.dofAmount), g(\.dofFocusMode), g(\.dofFocus), g(\.dofRange), g(\.dofBokeh), g(\.dofNoise),
            // distortion + post-processing
            g(\.distort), g(\.distortAmt), g(\.distortScale), g(\.distortSpeed),
            g(\.brightness), g(\.contrast), g(\.saturation), g(\.hueRotate), g(\.aberration), g(\.pixelate),
            g(\.posterize), g(\.invert), g(\.softFocus), g(\.streak), g(\.fringe), g(\.filmGrain), g(\.grainSize),
            g(\.scanlines), g(\.vignette), g(\.flicker),
            // media layer
            g(\.mediaPath), g(\.mediaBlend), g(\.mediaFit), g(\.mediaOpacity), g(\.mediaDisplace), g(\.mediaBlur),
            g(\.mediaScale), g(\.mediaX), g(\.mediaY), g(\.mediaRotate), g(\.mediaTile), g(\.mediaKaleido),
            g(\.mediaDrift), g(\.mediaDriftDir), g(\.mediaSpin), g(\.mediaWander), g(\.mediaBeatZoom), g(\.mediaBreathe),
            g(\.mediaShake), g(\.mediaJump), g(\.mediaSpeed), g(\.mediaPulse),
            // window, presets, always overwrite
            g(\.bgOpacity), g(\.bgRed), g(\.bgGreen), g(\.bgBlue), g(\.showFPS), g(\.antialias),
            g(\.presetLoop), g(\.presetLoopBeats), g(\.presetLoopRandom),
            g(\.owOn), g(\.owRed), g(\.owGreen), g(\.owBlue), g(\.owOpacity),
        ]
    }()
    static let globalKeys: Set<AnyKeyPath> = Set(globalFields.map(\.key))
    /// Never read from a layer's own look by the settings views: the shared settings and the node patch's views.
    static let unroutedKeys: Set<AnyKeyPath> = globalKeys.union([\VizSettings.layers, \VizSettings.nodeLayout,
        \VizSettings.nodesEnabled, \VizSettings.modeLayers, \VizSettings.nodeLayers])

    /// What layer `layer` draws with: its own look + the shared settings from here (layer 1).
    func settings(for layer: VizLayer) -> VizSettings {
        var o = layer.s
        for f in Self.globalFields { f.copy(&o, self) }
        o.layers = []
        return o
    }

    /// The look of layer `i` (0 = layer 1 = this struct itself is not meant here: 1… = `layers[i − 1]`). Reading a
    /// layer that no longer exists gives the defaults; writing it does nothing (stale bindings after a delete).
    subscript(layerLook i: Int) -> VizSettings {
        get { i >= 1 && i <= layers.count ? layers[i - 1].s : VizSettings.blank }
        set { if i >= 1 && i <= layers.count { layers[i - 1].s = newValue } }
    }
    static let blank = VizSettings()

    /// Merges saved values over defaults so new settings fields never break old saves or presets.
    static func decodeMerged(_ saved: [String: Any]) -> VizSettings? {
        guard let defData = try? JSONEncoder().encode(VizSettings()),
              var merged = (try? JSONSerialization.jsonObject(with: defData)) as? [String: Any] else { return nil }
        merged.merge(saved) { _, new in new }
        // Depth of field had only the Centre focus before the Depth one existed: looks saved with it keep it
        if saved["dofAmount"] != nil && saved["dofFocusMode"] == nil { merged["dofFocusMode"] = DofFocusMode.centre.rawValue }
        guard let data = try? JSONSerialization.data(withJSONObject: merged) else { return nil }
        return try? JSONDecoder().decode(VizSettings.self, from: data)
    }
}

@Observable
final class SettingsStore {
    // Keys keep the app's old name (AudioViz) so existing settings and presets carry over.
    private static let key = "AudioViz.settings.v2"
    private static let presetsKey = "AudioViz.presets.v1"
    private static let presetCamerasKey = "AudioViz.presetCameras.v1"
    private static let presetLayerCamerasKey = "AudioViz.presetLayerCameras.v1"
    /// Names of the built-in presets already offered once, so deleting one keeps it gone.
    private static let seededKey = "AudioViz.defaultPresetsSeeded.v1"
    /// Debug runs (AUDIOWATCH_SETTINGS) never write anything back.
    private static let persist = ProcessInfo.processInfo.environment["AUDIOWATCH_SETTINGS"] == nil
        && ProcessInfo.processInfo.environment["AUDIOWATCH_PRESET"] == nil

    var s: VizSettings {
        didSet {
            if s != oldValue { scheduleSave(); notifyFields(from: oldValue) }
            // later, not at once: resetToDefault swaps in a blank look for a moment and puts this one back
            if activeLayer > s.layers.count {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.activeLayer > self.s.layers.count else { return }
                    self.activeLayer = self.s.layers.count
                }
            }
        }
    }

    // MARK: per-setting observation
    // Observation tracks `s` as one property, so a view that reads any setting through `store.s` is redrawn when *any*
    // setting changes: one slider tick re-ran and re-laid out the whole settings panel (~150 rows, main thread 100 %
    // busy, the picture stuttered). Views read settings through `store.v.<name>` and bind controls with `store.b.<name>`
    // instead: that tracks only the settings they read. (`$store.v.<name>` works too, but making that binding reads the
    // value in the view that builds the row, so the whole group around it is redrawn on every change.) Writes still go
    // to `s` (saving, the renderer and other code use it as before).

    /// The settings as views should read them (per-setting change tracking). Writable: `store.v.glow = 1` sets `s`.
    var v: SettingsFields {
        get { SettingsFields(store: self) }
        set {}
    }
    /// Every setting a view has read through `v`, with how to tell whether it changed.
    @ObservationIgnored private var watched: [AnyKeyPath: (VizSettings, VizSettings) -> Bool] = [:]
    /// One observation key per setting (key paths with different arguments are different keys).
    private subscript(field kp: AnyKeyPath) -> Int { 0 }

    fileprivate func read<T: Equatable>(_ kp: KeyPath<VizSettings, T>) -> T {
        if watched[kp] == nil { watched[kp] = { $0[keyPath: kp] != $1[keyPath: kp] } }
        _$observationRegistrar.access(self, keyPath: \.[field: kp as AnyKeyPath])
        return _s[keyPath: kp]
    }
    /// The setting's value without registering a read (no view is redrawn for it).
    fileprivate func peek<T>(_ kp: KeyPath<VizSettings, T>) -> T { _s[keyPath: kp] }
    fileprivate func read<T>(_ kp: KeyPath<VizSettings, T>) -> T {
        if watched[kp] == nil { watched[kp] = { _, _ in true } }   // can't compare: changes with any setting
        _$observationRegistrar.access(self, keyPath: \.[field: kp as AnyKeyPath])
        return _s[keyPath: kp]
    }

    private func notifyFields(from old: VizSettings) {
        for (kp, changed) in watched where changed(old, _s) {
            _$observationRegistrar.withMutation(of: self, keyPath: \.[field: kp]) {}
        }
    }
    /// Slider drags change `s` many times a second; encoding + writing every tick made dragging (and the sidebar) stutter.
    /// Saves are coalesced to one per 0.4 s and flushed when the app quits.
    @ObservationIgnored private var saveWork: DispatchWorkItem?
    @ObservationIgnored private var quitObserver: NSObjectProtocol?

    private func scheduleSave() {
        guard Self.persist else { return }
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Named looks. A preset stores every setting except the window ones (see `windowOnly`).
    private(set) var presets: [String: VizSettings] = [:]
    /// The camera view (for the preset's mode) saved with each preset.
    private(set) var presetCameras: [String: CameraState] = [:]
    /// The overlays' own camera views saved with each preset: preset → layer id → view.
    @ObservationIgnored private var presetLayerCameras: [String: [String: CameraState]] = [:]
    var presetNames: [String] { presets.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    /// The built-in preset a fresh install starts with.
    static let firstLaunchPresetName = "Ember Phase"
    /// The preset shown in the picker (not saved). Picking one applies it; launch and auto-loop set it after applying.
    var selectedPreset = ""
    /// The settings tab being edited: 0 = layer 1, 1… = `s.layers[i − 1]` (not saved).
    var activeLayer = 0

    /// Where the settings panel reads and writes `kp`: layer 1's struct for shared settings (`VizSettings.globalKeys`,
    /// the node patch) and on layer 1's tab, else the active layer's own look. Reading this tracks the active tab.
    func routed<T>(_ kp: WritableKeyPath<VizSettings, T>) -> WritableKeyPath<VizSettings, T> {
        let i = activeLayer
        guard i > 0, !VizSettings.unroutedKeys.contains(kp) else { return kp }
        return (\VizSettings.[layerLook: i]).appending(path: kp)
    }
    func routed<T>(_ kp: KeyPath<VizSettings, T>) -> KeyPath<VizSettings, T> {
        if let w = kp as? WritableKeyPath<VizSettings, T> { return routed(w) }
        let i = activeLayer
        guard i > 0, !VizSettings.unroutedKeys.contains(kp) else { return kp }
        return (\VizSettings.[layerLook: i] as KeyPath<VizSettings, VizSettings>).appending(path: kp)
    }
    /// Set on a fresh install: that preset's camera view, for the main view to apply once (it clears this).
    var launchCamera: CameraState?

    /// The app's one store (for controls that need the defaults, e.g. double-click reset).
    @ObservationIgnored static weak var shared: SettingsStore?

    init() {
        defer { Self.shared = self }
        let fresh = UserDefaults.standard.data(forKey: Self.key) == nil
        s = Self.load()
        presets = Self.loadPresets()
        if let data = UserDefaults.standard.data(forKey: Self.presetCamerasKey),
           let cams = try? JSONDecoder().decode([String: CameraState].self, from: data) { presetCameras = cams }
        if let data = UserDefaults.standard.data(forKey: Self.presetLayerCamerasKey),
           let cams = try? JSONDecoder().decode([String: [String: CameraState]].self, from: data) { presetLayerCameras = cams }
        seedDefaultPresets()
        if fresh && Self.persist, presets[Self.firstLaunchPresetName] != nil {
            launchCamera = applyPreset(Self.firstLaunchPresetName)
            selectedPreset = Self.firstLaunchPresetName
            save()   // observers don't run inside init
        }
        // Debug aid: AUDIOWATCH_PRESET="Ember Phase" applies that preset and its camera, as picking it does (never saved).
        // AUDIOWATCH_PAN_SCALE=0.3 scales its camera pan (pan is in points: a small recording window needs less of it).
        if let name = ProcessInfo.processInfo.environment["AUDIOWATCH_PRESET"], presets[name] != nil {
            launchCamera = applyPreset(name)
            if let k = ProcessInfo.processInfo.environment["AUDIOWATCH_PAN_SCALE"].flatMap({ Float($0) }) { launchCamera?.pan *= k }
            selectedPreset = name
        }
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                              object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flushSave() }
        }
    }

    /// Writes a pending (debounced) save now.
    func flushSave() {
        guard let work = saveWork else { return }
        work.cancel()
        saveWork = nil
        save()
    }

    /// Adds the built-in presets (DefaultPresets.swift) that haven't been offered before.
    private func seedDefaultPresets() {
        guard let data = DefaultPresets.json.data(using: .utf8),
              let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return }
        var seeded = Set(UserDefaults.standard.stringArray(forKey: Self.seededKey) ?? [])
        var changed = false
        for item in list {
            guard let name = item["name"] as? String, !seeded.contains(name) else { continue }
            seeded.insert(name)
            guard presets[name] == nil, let dict = item["settings"] as? [String: Any],
                  let settings = Self.decodeMerged(dict) else { continue }
            presets[name] = settings
            if let cam = item["camera"] as? [String: Any],
               let camData = try? JSONSerialization.data(withJSONObject: cam),
               let state = try? JSONDecoder().decode(CameraState.self, from: camData) { presetCameras[name] = state }
            changed = true
        }
        guard Self.persist else { return }
        UserDefaults.standard.set(seeded.sorted(), forKey: Self.seededKey)
        if changed { savePresets() }
    }

    func resetLook() {
        var d = VizSettings()
        d.mode = s.mode
        d.bgOpacity = s.bgOpacity
        d.avSync = s.avSync
        d.beatLock = s.beatLock
        d.antialias = s.antialias
        d.nodes = s.nodes
        d.owOn = s.owOn; d.owRed = s.owRed; d.owGreen = s.owGreen; d.owBlue = s.owBlue; d.owOpacity = s.owOpacity
        d.audioInput = s.audioInput; d.audioInputName = s.audioInputName
        s = d
    }

    // MARK: - Presets

    /// Creates or overwrites the preset `name` with the current settings and camera view.
    func savePreset(_ name: String, camera: CameraState) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        presets[n] = s
        presetCameras[n] = camera
        var layerCams: [String: CameraState] = [:]
        if let cam = AppState.shared?.camera {
            for l in s.layers { let c = cam.state(for: l.s.mode, layer: l.id); if !c.isDefault { layerCams[l.id.uuidString] = c } }
        }
        presetLayerCameras[n] = layerCams.isEmpty ? nil : layerCams
        savePresets()
    }

    func deletePreset(_ name: String) {
        presets[name] = nil
        presetCameras[name] = nil
        presetLayerCameras[name] = nil
        savePresets()
    }

    /// Applies the preset's settings and returns its camera view (nil for presets saved before views were stored).
    func applyPreset(_ name: String) -> CameraState? {
        guard var p = presets[name] else { return nil }
        Self.keepWindow(from: s, into: &p)
        s = p
        // the overlays' own views (layer 1's view is returned: the caller sets it)
        if let cam = AppState.shared?.camera {
            let saved = presetLayerCameras[name] ?? [:]
            for l in p.layers { cam.set(saved[l.id.uuidString] ?? CameraState(), for: l.s.mode, layer: l.id) }
        }
        return presetCameras[name]
    }

    /// True when the current look matches the preset (window settings ignored).
    func matches(_ name: String) -> Bool {
        guard var p = presets[name] else { return false }
        Self.keepWindow(from: s, into: &p)
        return p == s
    }

    /// Window behaviour belongs to the machine, not the look.
    private static func keepWindow(from cur: VizSettings, into p: inout VizSettings) {
        p.showFPS = cur.showFPS
        p.antialias = cur.antialias
        p.avSync = cur.avSync
        p.beatLock = cur.beatLock
        p.presetLoop = cur.presetLoop
        p.presetLoopBeats = cur.presetLoopBeats
        p.presetLoopRandom = cur.presetLoopRandom
        p.owOn = cur.owOn
        p.owRed = cur.owRed; p.owGreen = cur.owGreen; p.owBlue = cur.owBlue
        p.owOpacity = cur.owOpacity
        p.audioInput = cur.audioInput
        p.audioInputName = cur.audioInputName
    }

    // MARK: - Auto-loop

    // Written every frame by the renderer: not observed, so they never notify SwiftUI.
    @ObservationIgnored private var loopLastBeat = -1
    @ObservationIgnored private var loopBeats = 0
    @ObservationIgnored private var loopTarget = 0

    /// Called every frame with the analyzer's beat counter. With auto-loop on, counts beats and, once the wait
    /// (Beats + random 0…Random) is over, applies the next preset in list order. Returns its camera view when it switched.
    func presetLoopStep(beatCount: Int) -> (switched: Bool, camera: CameraState?) {
        defer { loopLastBeat = beatCount }
        guard s.presetLoop, presets.count > 1, loopLastBeat >= 0, beatCount >= loopLastBeat else {
            loopBeats = 0; loopTarget = 0
            return (false, nil)
        }
        if loopTarget == 0 {
            loopTarget = max(1, Int(s.presetLoopBeats.rounded())) + Int.random(in: 0...max(0, Int(s.presetLoopRandom.rounded())))
        }
        loopBeats += beatCount - loopLastBeat
        guard loopBeats >= loopTarget else { return (false, nil) }
        loopBeats = 0; loopTarget = 0
        return (true, stepPreset(1))
    }

    /// Applies the next (+1) or previous (−1) preset in list order, wrapping around, and shows it as picked.
    /// Returns its camera view, if it saved one.
    @discardableResult func stepPreset(_ dir: Int) -> CameraState? {
        let names = presetNames
        guard !names.isEmpty else { return nil }
        let i = names.firstIndex(of: selectedPreset).map { $0 + dir } ?? (dir > 0 ? 0 : names.count - 1)
        let next = names[(i % names.count + names.count) % names.count]
        let cam = applyPreset(next)
        selectedPreset = next
        return cam
    }

    private func savePresets() {
        guard Self.persist else { return }
        if let data = try? JSONEncoder().encode(presets) { UserDefaults.standard.set(data, forKey: Self.presetsKey) }
        if let data = try? JSONEncoder().encode(presetCameras) { UserDefaults.standard.set(data, forKey: Self.presetCamerasKey) }
        if let data = try? JSONEncoder().encode(presetLayerCameras) { UserDefaults.standard.set(data, forKey: Self.presetLayerCamerasKey) }
    }

    private static func loadPresets() -> [String: VizSettings] {
        guard let data = UserDefaults.standard.data(forKey: presetsKey),
              let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: Any]] else { return [:] }
        return saved.compactMapValues { decodeMerged($0) }
    }

    // MARK: - Current settings

    private func save() {
        saveWork = nil
        guard Self.persist else { return }
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    private static func load() -> VizSettings {
        var saved: [String: Any] = [:]
        // Debug aid: AUDIOWATCH_CLEAN=1 ignores the saved values (defaults + AUDIOWATCH_SETTINGS only; mode previews)
        if ProcessInfo.processInfo.environment["AUDIOWATCH_CLEAN"] == nil, let data = UserDefaults.standard.data(forKey: key),
           let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { saved = d }
        // Debug aid: AUDIOWATCH_SETTINGS='{"mode":"cymatics"}' overrides saved values for this run.
        if let json = ProcessInfo.processInfo.environment["AUDIOWATCH_SETTINGS"]?.data(using: .utf8),
           let over = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] {
            saved.merge(over) { _, new in new }
        }
        return decodeMerged(saved) ?? VizSettings()
    }

    private static func decodeMerged(_ saved: [String: Any]) -> VizSettings? { VizSettings.decodeMerged(saved) }
}

@Observable
final class AppState {
    var showSettings = false
    /// The node editor panel along the bottom of the main window (not saved).
    var showNodes = false
    /// Settings / Nodes live in their own window instead of the sidebar / bottom panel (remembered).
    var settingsDetached = UserDefaults.standard.bool(forKey: "AudioViz.settingsDetached") {
        didSet { UserDefaults.standard.set(settingsDetached, forKey: "AudioViz.settingsDetached") }
    }
    var nodesDetached = UserDefaults.standard.bool(forKey: "AudioViz.nodesDetached") {
        didSet { UserDefaults.standard.set(nodesDetached, forKey: "AudioViz.nodesDetached") }
    }
    func toggleNodes() {
        withAnimation(.easeOut(duration: 0.25)) { showNodes.toggle() }
    }
    /// The app's state (for views deep in the settings panel, like the sliders' node buttons).
    @ObservationIgnored static weak var shared: AppState?
    init() { AppState.shared = self }
    /// Parameter ids waiting for a Parameter node (the workflow button beside a setting); the node editor takes them
    /// as soon as it's on screen.
    var pendingParamNodes: [String] = []
    /// Adds a Parameter node driving this setting to the node editor, and opens the editor if it's closed.
    func addParamNode(_ id: String) {
        pendingParamNodes.append(id)
        if !showNodes { toggleNodes() }
    }
    /// The "how to use" overlay (first launch, or the ? button).
    var showIntro = false

    /// Shows the intro with the settings sidebar open, so its tips can point at it.
    func startIntro() {
        overlay = false
        showSettings = true
        showIntro = true
    }
    /// The "what's new" overlay (`ChangelogOverlay`): once after an update, or from soundwatch ▸ What's New….
    var showChangelog = false

    func startChangelog() {
        overlay = false
        showIntro = false
        showChangelog = true
    }
    var frozen = false
    /// Overlay mode: only the canvas, floating above other windows: no HUD, sidebar, window buttons or shadow.
    /// Not saved (the app always starts as a normal window); entered with T or the Window toggle, left only with Esc.
    var overlay = false
    var status: String?
    /// While a text field is being edited, single-key shortcuts are switched off so typing works.
    var textEditing = false

    /// Next / previous preset (arrow keys, the arrows beside the preset menu), with its camera view.
    func stepPreset(_ dir: Int, _ store: SettingsStore) {
        if let cam = store.stepPreset(dir) { camera.set(cam, for: store.s.mode) }
    }
    /// Bumped by the media "Stop all motion" / "Reset transform" buttons: clears accumulated spin, drift, wander…
    @ObservationIgnored var mediaMotionReset = 0
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored let camera = Camera()
}

extension VizSettings {
    /// How far things move/displace in the current mode (sphere bulge, spoke length, particle steps, trace height).
    /// Stored per mode, so turning it down for one mode doesn't shrink the others.
    var reach: Double {
        get { reachByMode[mode.rawValue] ?? 1 }
        set { reachByMode[mode.rawValue] = newValue }
    }

    /// The palette actually drawn (was blended by the removed Quick controls' colour morph; call sites kept).
    var effectivePalette: Palette { palette.palette }

    var effectiveInk: SIMD3<Float> {
        let h = palette.ink
        return SIMD3(Float((h >> 16) & 0xFF), Float((h >> 8) & 0xFF), Float(h & 0xFF)) / 255
    }

    /// "Always overwrite": the fixed background colour / opacity replaces the look's own while it is switched on.
    func applyingOverwrite() -> VizSettings {
        guard owOn else { return self }
        var o = self
        o.bgRed = owRed; o.bgGreen = owGreen; o.bgBlue = owBlue
        o.bgOpacity = owOpacity
        return o
    }
}

/// `store.v`: reads a setting and tracks only that setting (see `SettingsStore.v`); writes go to `store.s`.
/// Bindings to single settings for controls: `store.b.glow`. Unlike `$store.v.glow`, creating one doesn't count as
/// reading the setting (a `Binding` reads its value once when it's made), so the view that builds a row isn't redrawn
/// when the setting changes; only the control that shows the value (it reads it in its own body) is.
@dynamicMemberLookup
struct SettingsBindings {
    unowned let store: SettingsStore
    subscript<T: Equatable>(dynamicMember kp: WritableKeyPath<VizSettings, T>) -> Binding<T> { store.binding(store.routed(kp)) }
}

extension SettingsStore {
    var b: SettingsBindings { SettingsBindings(store: self) }

    func binding<T: Equatable>(_ kp: WritableKeyPath<VizSettings, T>) -> Binding<T> {
        let first = FirstRead()
        return Binding(get: { [unowned self] in
            // the first read is the Binding's own (at creation): untracked; the control's reads are tracked
            if first.on { first.on = false; return self.peek(kp) }
            return self.read(kp)
        }, set: { [unowned self] in self.s[keyPath: kp] = $0 })
    }
}

private final class FirstRead { var on = true }

@dynamicMemberLookup
struct SettingsFields {
    unowned let store: SettingsStore

    // `store.v.<name>`: the settings tab being edited (its layer's look; shared settings from layer 1, see `routed`).
    // `store.v[kp]` with an explicit key path is always layer 1's struct (node patch views use that).
    subscript<T: Equatable>(dynamicMember kp: WritableKeyPath<VizSettings, T>) -> T {
        get { store.read(store.routed(kp)) }
        nonmutating set { store.s[keyPath: store.routed(kp)] = newValue }
    }
    subscript<T>(dynamicMember kp: WritableKeyPath<VizSettings, T>) -> T {
        get { store.read(store.routed(kp)) }
        nonmutating set { store.s[keyPath: store.routed(kp)] = newValue }
    }
    subscript<T: Equatable>(dynamicMember kp: KeyPath<VizSettings, T>) -> T { store.read(store.routed(kp)) }
    subscript<T>(dynamicMember kp: KeyPath<VizSettings, T>) -> T { store.read(store.routed(kp)) }
    subscript<T: Equatable>(_ kp: WritableKeyPath<VizSettings, T>) -> T {
        get { store.read(kp) }
        nonmutating set { store.s[keyPath: kp] = newValue }
    }
    /// Read-only key paths with arguments (e.g. `\.[nodeValue: id, field: "rate"]`), tracked on their own.
    subscript<T: Equatable>(_ kp: KeyPath<VizSettings, T>) -> T { store.read(kp) }
}
