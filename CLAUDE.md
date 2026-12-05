# soundwatch — notes for picking the work back up

Native macOS audio visualizer (Swift + SwiftUI + Metal). Captures system audio through a Core Audio
process tap and renders music-reactive scenes. Named "soundwatch" (lowercase) since 2026-11-11; formerly AudioViz, then AudioWatch.
The bundle id and UserDefaults keys still say `audioviz` **on purpose** (renaming them would wipe saved settings/presets).
The Swift target/module, `Sources/AudioWatch` and the `AUDIOWATCH_*` debug env vars keep the AudioWatch name (internal only).

User-facing docs are in `README.md` (modes, settings, Nodes, media layer, debug variables).

## Build & run

```bash
./build.sh                      # swift build -c release → build/soundwatch.app (codesign --force --deep --sign -); --universal = arm64+x86_64
./release.sh                    # universal build → build/soundwatch-<CFBundleShortVersionString>.zip for GitHub releases
open build/soundwatch.app       # normal launch — quit the running copy first, or the user keeps seeing the old build
swift Resources/make_icon.swift _input/icon.png   # regenerate Resources/AppIcon.icns (+ AppIcon.png) from square artwork
swift Resources/make_envmaps.swift                # Resources/hdr/*.exr → Resources/env/*.envmap (chrome environments)
```

There are no tests. "It builds" is **not** enough: the Metal shaders in `Metal/Shaders.swift` are
compiled at runtime, so a shader error only shows up when the app runs (no frame is produced).
A Swift/MSL struct mismatch compiles fine and fails silently (e.g. a post effect that does nothing), so check field order.

## Checking visuals from the terminal

`screencapture` is blocked here (no Screen Recording permission). Use the app's own harness, running the
binary directly:

```bash
AUDIOWATCH_WAV=/path/test.wav \
AUDIOWATCH_SETTINGS='{"mode":"canvas","zoom":1}' \
AUDIOWATCH_SNAPSHOT=/tmp/claude-…/scratchpad/shot AUDIOWATCH_SNAPSHOT_FRAMES=10,240 \
build/soundwatch.app/Contents/MacOS/soundwatch
```

- `AUDIOWATCH_SETTINGS` is merged over the user's **saved** settings and never persisted. Their saved
  values leak in (zoom, gain, post-processing, media layer, node patch…), so override what matters —
  e.g. `"nodes":{"nodes":[],"links":[],"enabled":false}`, `"mediaPath":""`. Always pass at least `'{}'`.
- `AUDIOWATCH_WAV` feeds a file instead of the system tap (nothing plays on the speakers).
- `AUDIOWATCH_NODES_SNAPSHOT=/path.png` renders the Nodes panel off-screen, saves it after ~3 s and quits.
- `AUDIOWATCH_PERF=1` prints CPU/GPU ms per frame (`t=` = GPU end time: fps = frames / time span). There is no `timeout` command on this Mac.
- **Launch the binary with `-ApplePersistenceIgnoreState YES`** (after the env vars): once a harness run had been killed, later
  launches opened no window at all (saved window state) and just sat idle with no output.
- `AUDIOWATCH_PROF=1` = per-pass GPU times of the main frame (`FRAMEPROF scene= scene.v= dof.* bloom= composite=`, medians of
  60 frames; `.v` = vertex/tiling stage) and **one frame in flight**, so passes of two frames don't overlap and inflate each other
  (with two in flight, per-pass and `rm=` numbers were up to 2× too high). `AUDIOWATCH_CITY_PROFILE=1` / `AUDIOWATCH_FOREST_PROFILE=1`
  for those passes (all `GPUProfiler` in ForestGPU.swift; same-named passes in a frame are summed).
- `AUDIOWATCH_FIXED_FPS=60` = virtual clock (frame n at n / 60 s) with the WAV fed up to it before each frame: old and new builds
  render the same frames, so A/B stills compare exactly (most modes pixel-identical run to run; Primitives / Field / Mushrooms /
  Image Particles / Ferrofluid / Membrane are not: random spawns, background sampling, fluid). Pin `AUDIOWATCH_RMSCALE` too.
- For A/B: build HEAD in a scratchpad copy (`rsync` without `.build`/`build`, `git checkout -- .`), alternate old/new runs twice.
- Don't use the user's personal files (e.g. Desktop videos) as test media; generate test clips with ffmpeg.
- Things a still frame can't prove (motion over time, button clicks, typing) — say so when reporting.
- Also test with the user's **own** saved settings (`AUDIOWATCH_SETTINGS='{}'`), not only clean overrides: their values
  (e.g. Motion 0, Gain 3.6, small Size/Zoom, Goo 1, Blur 1) have hidden problems that clean tests missed.
- **GIFs / recordings:** `AUDIOWATCH_RECORD=start,seconds,fps` saves evenly timed frames (`<prefix>-0000.png` …; PNGs are
  encoded off the completion handler, or the frames repeat), `AUDIOWATCH_PRESET=<name>` applies a preset + camera (never saved),
  `AUDIOWATCH_PAN_SCALE` scales its pan (pan is in points: the user's window is 3008×1667 pt), `AUDIOWATCH_WINDOW=800x500` sets
  the window size (frame not autosaved). The README GIFs: 800×500 pt window, pan scale 0.3, a generated loud stereo 124 BPM track
  (a near-mono test WAV makes the vectorscope a line), 5 s build-up, 2 s at 25 fps, 480 px, bayer dither (`diff_mode=rectangle`).
- Several frames a fraction of a second apart (`AUDIOWATCH_SNAPSHOT_FRAMES=200,215,230,…`), tiled with ffmpeg `hstack`/`vstack`,
  show whether something actually reacts to the music.

## Code map (`Sources/AudioWatch`)

| File | What it is |
|---|---|
| `AudioWatchApp.swift` | App, menus, the main window |
| `ContentView.swift` | Main view, HUD (mode bar, top centre) + corner buttons ? / Nodes / Settings (top right), all fade when idle; `IntroOverlay` |
| `Changelog.swift`, `ChangelogView.swift` | Release notes (data, newest first) + the "what's new" overlay shown once after an update |
| `DefaultPresets.swift` | Built-in presets as JSON; `SettingsStore.seedDefaultPresets` adds each once (`AudioViz.defaultPresetsSeeded.v1`), so deleted ones stay gone |
| `SystemAudioTap.swift`, `AudioRing.swift`, `Analyzer.swift` | Audio capture → FFT bands, loudness, beat, onsets, pitch |
| `DrumDetector.swift`, `DrumModel.swift` | Kick / snare / hats onsets on the audio (fed per chunk by `Analyzer.processColumns`); the trained nets as base64. Offline training / scoring tools: `Tools/DrumTraining` |
| `VizEngine.swift` | Per-frame `prepare(settings:)`: analyzer update, then `NodeRuntime.apply` → modulated settings `rc.s` |
| `Settings.swift` | `VizSettings` (everything saved/presets, incl. node graph), enums, `AppState` |
| `SettingsPanel.swift` | Settings sidebar in foldable groups (`FoldSection`): Always overwrite, Presets (+ auto-loop), layer tabs (+ Blend & position / Effects on layers below on tabs 2+), Mode, Shape & motion, Response, Colour, Feedback & beat, then below the "All layers" line: Camera, Audio, Media, Distortion, Post-processing, Window |
| `Camera.swift` | Orbit camera |
| `Visualizers/*.swift` | One file per mode family (Canvas = mushrooms etc., Scope, Sphere, Halo, …). `ImageParticlesViz.swift` = Image Particles. `FerroViz.swift` = Splashs, `MetaballsViz.swift` + `Metal/FerroGPU.swift` = Real Metaballs. `ShaderModesViz.swift` = Membrane / Spectral Fan / Glass Stack / Diamond / Orbs: CPU keeps the music state, a full-screen fragment shader draws them (`ShaderModeUniforms` ↔ `ShaderModeU`) |
| `Metal/Renderer.swift` | Frame loop: preset auto-loop step → media blur → (Glass / Orbs raymarch ⅓ res, Diamond raytrace ½ res) → scene → feedback → depth of field → bloom / soft-focus / streak blurs → composite |
| `Metal/Shaders.swift` | All MSL source (runtime-compiled). `CompU` must match Swift `CompositeUniforms` in `FrameBuilder.swift` field-for-field (`DofU` ↔ `DofUniforms` likewise) |
| `Metal/EnvMaps.swift` | Loads the chrome HDR environments (`*.envmap` in the app's Resources) into mipmapped textures, lazily |
| `Metal/MediaLayer.swift` | User image/video → texture (AVPlayer muted + looping), media motion (drift, spin, wander, shake, beat jump) |
| `Metal/DebugSnapshot.swift` | The env-var snapshot harness |
| `Nodes/NodeGraph.swift` | Node model, node kinds, `ModParam` list (what can be modulated), `NodeRuntime` evaluator |
| `Nodes/NodeEditorView.swift` | Node editor UI (grid, wires, cards, scrub/number fields) |

## Conventions & gotchas

- **Adding a modulatable parameter:** add it to `VizSettings`, then a `ModParam` in `NodeGraph.swift`
  (mark `cyclic` for angles/hues so they wrap instead of pinning at the range end; `isLog` for scale-like), and put
  `.node("<id>")` on its `SliderRow` (before `.knob`/`.help`).
- **Node buttons** (2026-11-25, user): `SliderRow.node(id)` shows `NodeAddButton` (Lucide "workflow" icon drawn as `WorkflowIcon`,
  orange while a Parameter node targets it) after the value; rows without one get a blank of the same width. Click →
  `AppState.addParamNode(id)` (appends to `app.pendingParamNodes`, opens the Nodes panel); `NodeEditorView.takePendingParams`
  (onChange + onAppear) adds a Parameter node for it at `freeSpot` (middle of the visible grid, else the nearest non-overlapping
  grid spot, panning to it if needed), selected. `AppState.shared` / `SettingsStore.shared` are how the rows reach them. The Detail
  row looks its id up with `ModParam.id(for: keyPath)`. Checked off-screen only (sidebar still; nodes panel with injected requests).
- **Views read settings through `store.v.<name>` / bind controls with `store.b.<name>`, never `store.s`** (2026-11-25, user: dragging Glow
  lagged "massively" even in Ridges). Observation tracks `s` as one property, so any view reading `store.s.x` was redrawn on every
  change: one slider tick re-ran and re-laid out the whole sidebar (all groups open = ~150 rows), the main thread was 100 % busy
  with 100-780 ms stalls and the picture fell to **12 fps** (Ridges). `SettingsStore.v` (`SettingsFields`, dynamic member lookup)
  tracks each setting on its own (observation key `\.[field: keyPath]`; `s`'s didSet fires only the fields whose value changed);
  writes through `v` go to `s`. Now 120 fps while sliding, worst main-thread pass ~5-15 ms. SettingsPanel, DreamcastPanel,
  ContentView/HUD and NodeEditorView use `v`; non-view code (Renderer, engine, actions) keeps `store.s`. A view that reads
  `store.s` in its body brings the whole-panel redraw back. Creating a binding reads its value, so with `$store.v.x` a FoldSection's
  content was re-run when one of its own sliders moved; **since 2026-12-01 the panel binds with `store.b.x`** (`SettingsBindings`:
  a `Binding(get:set:)` whose first read, the one made at creation, is untracked; the control's own reads are tracked), so only
  the row redraws: slider drag with all groups open 78-81 % → 61-65 % main-thread busy. Checked that controls still follow outside
  changes: `AUDIOWATCH_SIDEBAR_APPLY=<preset>` (applies it 1 s into a sidebar snapshot) gives a byte-identical PNG to a run started
  on that preset. Use `store.b` for new controls. `PixelStack` caches its row heights per layout pass.
  `AUDIOWATCH_SLIDE=<s>` opens the sidebar and moves Glow at 120 Hz from s seconds on, printing `MAINBUSY` (busy share incl.
  drawable waits, longest pass); with `AUDIOWATCH_PERF=1` count frames. A real mouse drag was not tried (no clicks from here).
- **Changelog** (2026-12-01, user): **record every user-facing change** as an `Item` in `Changelog.releases`
  (`Changelog.swift`) under the release being worked on (the first entry; start a new one with the next version if the top one is
  released): kind new / improved / fixed / removed, optional area tag, title, one or two plain sentences for users. At release set
  its `date` to the release time ("yyyy-MM-dd HH:mm", local); `release.sh` refuses a version without an entry. Entries before 1.50
  were written afterwards from the commit messages. Style (user): short, dry, direct; no selling. `ChangelogOverlay` (ContentView, like the intro): `Changelog.checkOnLaunch`
  compares `AudioViz.lastRunVersion` with the bundle version; newer → `updatedFrom` / `updatedAt` stored and `changelogPending`
  set until the overlay is closed (✕, Esc, backdrop click), so it shows once per update. No recorded version + `introSeen` =
  updated from a build before the changelog; fresh installs get the intro only. Shown: releases newer than `updatedFrom` (unknown:
  the newest), older ones behind "Show earlier versions"; a dev build counts a not-yet-bumped top entry as its own. Menu:
  soundwatch ▸ What's New… (`app.startChangelog()`). Debug runs (any `AUDIOWATCH_*`) never show or record it.
  `AUDIOWATCH_CHANGELOG_SNAPSHOT=/path.png` (+ `_FROM=<version>`, `_EXPANDED=1`, `AUDIOWATCH_WINDOW=WxH`) renders it off-screen.
- **3D modes:** view matrix order is `rotX(modeTilt) * rc.camera.rotation * …` (tilt before camera = proper turntable).
- **Single-key menu shortcuts** are suppressed while a text field is active via `app.textEditing`.
- **Quick controls** (Colours morph + Intensity macro, with `paletteMix` / `intensity` / their node params) were **removed** 2026-11-22
  at the user's request. `s.effectivePalette` / `s.effectiveInk` remain as plain accessors of the palette (call sites kept).
- **Intro overlay** (`IntroOverlay` in ContentView): `app.startIntro()` (first launch via `AudioViz.introSeen`, the ? button, Help menu) also opens the settings sidebar; the overlay covers the canvas only and scales its cards to the canvas size.
  Debug runs (any `AUDIOWATCH_*` input var) never show it or mark it seen.
- **Capturing SwiftUI UI:** `NSView.cacheDisplay` on the main window silently drops some SwiftUI layers (top-aligned views
  came out missing); `ImageRenderer` on the view itself gives the true layout (native controls show as placeholders).
- **Mode name:** `VizMode.metaballs` is shown as **Ferrofluid** since 2026-11-15 (was "Real Metaballs"; raw value, `mb*` settings and these notes keep the old name).
- **Double-click a slider or its label** = back to its default (labels: plain `onTapGesture(count: 2)`; sliders: `resetOnDoubleClick` in SettingsPanel: an NSView behind the slider with a local
  mouse-down monitor, since SwiftUI gestures don't reach NSSlider; the default is read through the binding while the store briefly holds
  `VizSettings()`). Not testable from the terminal (needs real clicks).
- **Settings groups** fold (`FoldSection(title, icon:)`: SF Symbol left, bold title, chevron right, contents in a darker rounded box); state per title in `AudioViz.settingsGroupState.v3`, all closed by default.
  A **?** after each title opens a popover explaining the group (`SettingsGroupInfo.text[title]`, or `FoldSection(…, info:)`;
  a new group needs a line there). The header toggles by `onTapGesture`, not a Button, so the ? button inside it gets its clicks.
  The panel is a `ScrollView` + `VStack`, **not** a grouped `Form`: Form rows keep a minimum height, so a group couldn't really shrink.
  Folding animates `FoldReveal`/`RevealLayout` (height × progress, clipped, top pinned): open = insert at 0 then animate to 1 on the
  next runloop; close = animate to 0, remove in the `withAnimation` completion. A removal *transition* doesn't work here (the box
  stays full height while the next group slides over it).
- **Dark UI** (2026-12-01, user): `NSApp.appearance = .darkAqua` in `AppDelegate.applicationWillFinishLaunching`: sidebar, detached
  windows, popovers and dialogs are dark whatever the system setting (the mode gallery still forces its own light look). Group
  boxes are `Color.black.opacity(0.2)` (0.07 vanished on the dark panel). Seen in a sidebar snapshot only.
- **Sidebar snapshot:** `AUDIOWATCH_SIDEBAR_SNAPSHOT=/path.png` (+ `AUDIOWATCH_SIDEBAR_OPEN=1` for all groups open) renders the
  settings panel in an off-screen window, saves it and quits. Mid-animation frames can only be checked in a standalone prototype.
- **Main-thread rendering:** `Renderer.draw` runs on the main thread; it skips a tick (no blocking wait) when both frames are still
  in flight, so the sidebar keeps scrolling in heavy modes. Settings saves are debounced (0.4 s, flushed on quit).
- **UI throttle** (2026-11-18, user: settings / node editor laggy in heavy scenes): the cause was the GPU kept 100 % busy
  (20-35 ms frames, two always queued; CPU per frame only 0.5-2 ms), so the UI's own drawing waited behind them. A local event
  monitor in `Renderer` (clicks / drags / scroll off the canvas incl. detached panels and popovers, typing while `app.textEditing`)
  keeps `uiActiveUntil` 0.6 s ahead; while it's on and the whole-frame GPU EMA (of non-throttled frames) is > 10 ms, the throttle is on.
  **Since 2026-11-25** (user: the old 30 fps cap + half raymarch scale felt like the renderer stopping while changing values):
  the **whole frame renders at ⅓ resolution** (`Renderer.uiResDiv`): `applyUIResolution` turns `autoResizeDrawable` off and sets
  `drawableSize` = backing size / 3 (the layer scales it up); `scale` (px per pt) is derived from drawable / bounds, so line widths,
  pixelate, aberration … keep their size in points. The raymarched pass keeps the absolute resolution of the old throttle (half its
  scale of the full size = rmScale × 0.5 × 3 relative to the small px): at plain ⅓ × scale Infinity's cone hits filled its empty gap
  with haze. `makeTargets` copies the last frame into the new scene targets (`copyScenePipe`, bicubic `copyFrag`), so trails carry
  over every size change (also window resizes), and skips same-size calls. Right after a size change MTKView still hands out one
  drawable of the old size: frames whose drawable ≠ target size are skipped (else the picture sat in a corner for a frame). 30 fps cap
  only if even the reduced frames (`uiGpuEMA`) are > 10 ms. Harness (6016×3334): Infinity 35 → 9.8 ms at 72 fps (was capped at 30),
  Sphere 25 → 4.6 ms. UI code that swallows its events must call `Renderer.markUIActive()` itself (the node editor's scroll pan does).
  `AUDIOWATCH_UIBUSY=1` forces it, `AUDIOWATCH_UIBUSY=4,8` only from 4 to 8 s after launch (switch in / out); PERF lines end in ` ui`.
  The layer's upscaling on a real screen was not seen (snapshots save the drawable itself).
- **Nodes panel** (2026-11-15, was a separate window): `app.showNodes` (not saved; N / corner button / the panel's ✕, `app.toggleNodes()`
  animates) puts `NodesPanel` (ContentView) under the canvas in a `VStack`, sliding in from the bottom; the canvas shrinks. Its top edge
  drags to resize (`AudioViz.nodesPanelHeight`, 160 pt … window − 140). Hidden in overlay mode. The slide and the drag were not checked
  live (only an off-screen still of the panel).
- **Preset stepping:** ← / → (Visualizer menu items, off while `app.textEditing`) and the chevron buttons beside the preset menu call
  `app.stepPreset(dir, store)` → `store.stepPreset` (list order, wraps, applies the camera); auto-loop uses the same function.
  Sidebar order: see `SettingsPanel.swift` in the code map (Camera moved below the "All layers" line with the layers, 2026-12-03).
- **Preset auto-loop:** `presetLoop`/`presetLoopBeats`/`presetLoopRandom` in VizSettings (kept across preset changes by `keepWindow`); `SettingsStore.presetLoopStep(beatCount:)` runs per frame from `Renderer.draw` and applies the next preset in list order. The picked preset is `store.selectedPreset` (the picker's setter applies; setting it elsewhere only shows it).
- **First launch** (no saved settings) applies the built-in preset `SettingsStore.firstLaunchPresetName` (Ember Phase since v1.46, was Acid Garden) and its camera; the preset picker shows it selected.
- **Media blur** pads the image into a transparent margin before blurring so edges soften; the shader
  samples the padded texture (`media2.zw` = pad fraction). With Tile on, no padding.
- **Media motion** accumulates (spin angle, drift). It's cleared by bumping `app.mediaMotionReset`
  (Reset transform / Stop all motion) or loading a new file — setting a slider to 0 deliberately keeps the pose.
- Mushrooms (Canvas): no bounce; they grow slowly toward a `target` raised by hits in their frequency band.
- **Shader modes** (Membrane, Spectral Fan, Glass Stack, Diamond, Orbs): the visualizer fills `f.shaderMode` with
  `ShaderModeUniforms` + a float list; the renderer draws one full-screen fragment pass. Glass and Orbs (⅓ res) and Diamond (½ res)
  render off-screen first, then are added into the scene. Membrane/Fan are 2D (tilt via `camInv`, not volumetric).
- **Diamond** = a convex solid, i.e. a list of facet planes `n·x ≤ w` (raytraced: entry = max over front planes,
  exit = min over back planes; RGB traced at 3 IORs for "Rainbow"). Facets 5–50 = total count, split into rings by
  `DiamondViz.rings(total:)`; every cut is rescaled to outer radius 1.05. Movement = how much the music reshapes it
  (per-side tilt/push from 16 bands, stretch, bass drift, slow turn). Rotate/stretch the *planes*, not the view, so
  the stone moves under the lights. Keep the shader's bounding sphere (√4.4) larger than the stone can grow.
- **Chrome** (Shaders.swift, "chrome" section): reflects an HDRI (equirectangular, view space, `chromeTurn` rotates it).
  Source HDRIs (Poly Haven, CC0) live in `Resources/hdr` (git-ignored, ~90 MB); `swift Resources/make_envmaps.swift` makes
  `Resources/env/*.envmap` (1024×512 half floats, LZFSE, median-normalised; ~2.5 MB each), which build.sh copies into the app.
  `EnvMaps.swift` loads one lazily into a mipmapped texture; the shader gamma-encodes it (maps are linear, the scene is display-referred).
  `chromeShade` = Schlick Fresnel + Blur (mip level + 4 jittered samples; the user wanted blurred, not brushed).
  Used by `triFrag` (SurfaceLook `.chrome`, saved as "shaded"; Painter passes view normal + eye vector per vertex, the rest via
  `ChromeU` ↔ `ChromeUniforms` at fragment buffer 0 + env texture 0 — keep it all floats, a float3's 16-byte alignment breaks the
  match) and by `orbsFrag` (env texture 1). Settings: chromeEnv / chromeTurn / chromeBlur / chromeTint.
- **Orbs** = chrome metaballs (⅓ res, in `halfTex`): SDF = smooth-min of the orbs only (no central sphere: `R0` = 0; blend radius
  ∝ orb size, from Goo). Orbs wander (per-orb phase, faster when the band is loud, so they move even at Motion 0) and swell / push
  out when their band rises above its own running average (relative to its peak), so they react whatever Gain is.
  Reflections: 1 ray (Blur 0) or 3–4 jittered rays in a cone, each hitting another blob (one blurred env sample × Fresnel) or the
  environment (mip level ∝ Blur), averaged: real blur of the inter-reflections (the user asked for this). Per-ray orb mask culls
  the marches; start reflection rays `eps*6` off the surface or they re-hit it (ring artefacts); AO in the necks.
  GPU: ~5 ms with typical settings, ~14 ms zoomed in with 12 big orbs at Blur 1 (Retina).
- **Removed / renamed settings:** the CRT `grain` is gone (node patches targeting "grain" are aliased to `filmGrain`);
  Diamond's facet count is `diamondFacets` (the old `diamondCut` key meant symmetry and is ignored).
- **Performance** (GPU ms at 3600×2250, `AUDIOWATCH_PERF=1`): baseline ~5, Membrane ~9, Glass ~13, Diamond 8–18
  (Movement and Rainbow cost the most), Orbs 5–14. Keep new per-pixel work under ~16 ms there.
- **Intel builds:** no `Float16` on x86_64 — `./build.sh` (arm64) passes but `./release.sh` (universal) fails. Use raw `UInt16` half bits.
- **Mushrooms** chrome/fresnel meshes: stem 20×18, cap 16×48 (× lod for small ones); 150 mushrooms ≈ 2 ms CPU.
- **Beat tracker** (`BeatTracker.swift`, fed per 256-sample chunk from `Analyzer.processColumns`): onset strength = rectified
  log-energy rise in low/mid/high (averaged 48/32/16 ms - shorter windows read chord-tone beating as onsets; rises < 0.25 ln
  ignored); tempo 4×/s = autocorrelation of 8 s (recent ~4 s weighted more), comb over 1…4 periods × broad 120 BPM prior,
  a new tempo must win 4 estimates in a row (3 when unlocked); phase = 8-beat comb template + PLL beat clock (2nd order:
  nudges the period), `odfDelay` 13 ms corrects the onset-measure lag. Confidence = min(template sharpness, onsets on ≥ ~6 of
  8 beats standing out ×1.8 from the gaps, autocorrelation at the period, newest-bar agreement); lock > 0.5, unlock < 0.25.
  `Analyzer.updateBeats`: with `beatLock` (setting "Lock to tempo", kept across presets) and locked, `beatCount`/`beatPulse`
  come from the clock evaluated at `beatLookahead` (= buffer + 1.5 frames − outputLatency − avSync: the sound heard when the
  frame shows), else from detected kicks (DrumDetector, normal level, ≥ 0.15 s apart; snares count after 2.5 s without a kick).
  `beatRamp` 0→1 per beat → Tempo node (Beat ramp / BPM / Confidence).
  Tested only on synthetic WAVs (kit at 124, breakbeat 90, 128→140 change, beatless pads; generator + evaluator were in the
  session scratchpad): beats within ±2 ms once locked, lock after ~5 s, tempo change re-locked in ~4 s (~1.5 s of drifting
  beats first), pads still false-lock ~10-20 % of the time. Downbeats were tried (kick-band accent) and dropped as unreliable.
  `AUDIOWATCH_TRACE=1` prints `BEAT readEnd= pos= phase= bpm= conf= per= hits= locked= count= look=` per frame.
- **Overlay mode** (`app.overlay`, not saved; replaced the saved "Always on top" setting, whose key is gone): T / Window toggle
  enter, only Esc leaves (local key monitor in `ContentView.installEscape`). `applyOverlay` sets level .floating, no shadow,
  hidden traffic lights, all Spaces, and removes `.titled` (a titled window keeps a 1 px highlight rim on its top edge).
  Untitled windows can't become key, so `OverlayKey` patches `canBecomeKey/Main` on SwiftUI's window class (the instance
  is already KVO-subclassed - don't isa-swizzle it) to say yes for the overlay window. HUD, corner buttons, FPS, status and
  the sidebar are hidden (sidebar restored on exit). `AUDIOWATCH_OVERLAY=1` enters at 1 s, leaves at 2.5 s, prints window state.
- **Image Particles** (`Visualizers/ImageParticlesViz.swift`, settings `img*`): the image is decoded (≤ 1600 px, EXIF-rotated,
  un-premultiplied) and sampled on a background queue; the grid is sized from the share of pixels passing the threshold, so
  the count is right for any image. Threshold uses the strongest channel (luminance dropped pure blue). A "Keep dark parts"
  option was removed at the user's request. No / unreadable image →
  "soundwatch" lettering. New samples: old particles fly to the new homes. Physics per particle on all cores (`step`, a
  static func: the nested-closure version made the type checker give up): spring to home + Depth·luminance + band level
  (band by x, Mirror = by |x|) toward the viewer + shimmer; onsets spawn expanding ring waves (kick 1.0 / snare 0.6 /
  hats 0.3). **Reacts by** (`imgBandMap`): Position (x; Mirror = |x|), Random (splitmix hash of the index), Brightness /
  Colour (rank of luminance / hue among all particles, computed with the sample, so every band gets its share; greys sort
  after the colours). Except for Position, waves push 5× harder on their own band group (kick → bass particles).
  `AUDIOWATCH_TRACE=1` prints `IMGP bass= mid= treble=` (mean distance from home per group) every 30 frames; with a
  bass-only WAV, Colour/Brightness/Random gave bass 0.30 vs treble 0.05, Position 0.32 vs 0.19. Lines style: still particles must still draw as dots (the user's saved style is Lines). 1M particles ≈ 8 ms CPU,
  10-15 ms GPU. Checked in stills only (test pattern, the lettering, palette colours, user settings).
- **Cymatics modes:** each (n, m) exists as cos(nπx)cos(mπy) + s·cos(mπx)cos(nπy) with s = −1, −0.5, 0.5, 1 (same resonant
  frequency). Picking "the first of equals" always chose s = −1, which is antisymmetric about the diagonal → a diagonal nodal
  line in every figure (user: "the diagonal line is always there"). Now the equals are rotated on each mode change (`switches`).
  Square plate: no true circles. Debug: `AUDIOWATCH_CYMATICS_MODE="n,m,s"` pins a mode; TRACE prints `CYMATICS mode`.
- **Capture:** the aggregate device lists its sub-device's own inputs (an interface's mic/line ins) before the tap, so
  `AudioRing.write` reads the tap from the **last** buffer(s). The FPS overlay says "(mono: left = right)" when L and R are identical
  (`Analyzer.stereoWidth`): a one-line vectorscope then means the audio itself is mono.
- **Splashs** (`VizMode.ferro`, raw value still "ferro"; was called Real Metaballs until 2026-11-13; `Visualizers/FerroViz.swift` + `ferroFrag`;
  settings `ferroFluid` (= Detail), `ferroSpikes` (shown as "Magnet"), `ferroSplash`, plus the chrome environment / turn / blur / tint).
  A pool of ferrofluid as a height field, only the fluid is drawn (the white dish was removed at the user's request). Model, radius 1, y up, grid 128² over ±0.72 (`FerroViz.extent`):
  coil current = bass rise over its own average; Langevin magnetisation L(4·H), dipole falloff (1 + r²/0.16)^-1.5. Mound
  (1 − r²/w²)^1.5 with fixed volume narrows as the field rises (fluid gathers over the coil), slumps back with a lag.
  Ripples η: Cowley–Rosensweig dispersion ω² = g k + s k³ − m k² (g 17, s 0.0063 → k꜀ ≈ 52, spikes ~0.12 apart), linear part per
  Fourier mode (vDSP 2D FFT, exact oscillator rotation, damping 2.5 + 0.0015 k²), forcing in real space low-passed at 2.6 k꜀:
  −m(x)(1 + 50 η)∇²η − 2·10⁶ η³ + noise. **The (1 + βη) field-focusing term is what makes hexagonal spikes** (tested offline in a
  numpy copy: an η² term only lifts the whole fluid, nothing at all gives stripes). m peak = 0.9…1.6 × critical (Magnet 0…1).
  CPU ~2-3 ms (main thread). `AUDIOWATCH_TRACE=1` → `FERRO coil= width= eta= hmax=`; `AUDIOWATCH_FERRO_DUMP=/path.pgm` dumps the height map.
- **Real Metaballs** (`VizMode.metaballs`, `Visualizers/MetaballsViz.swift` (drive) + `Metal/FerroGPU.swift` (GPU fluid) + `metaballsFrag`;
  settings `mbFluid` (= Detail, volume ∝ Fluid^0.75), `mbMagnet` (the dial), `mbMagnets` (3…24 coils on a Fibonacci sphere of radius 1.6 around
  the glass sphere, each pointing at the centre), `mbHold`, bands = 30 Hz–17 kHz log-spaced, one slice per coil in a fixed shuffled order (`MetaballsViz.shuffledBands`, seeded by the count; the Band slider / `mbBand` was removed at the user's request), `mbLag`, `mbHome` (Centre pull),
  `mbBurstAmt` / `mbBurstThr` (Burst strength / threshold)).
  References: the user's videos `_input/videoplayback.mp4`, `_input/ferro.mp4`. **History:** CPU particle fluid (rejected: jittery, same-size
  bubbles) → parametric blob `FerroBlobSim` (rejected: "always the same shapes", too flat) → CPU thin-film fluid (fragile, slow) → 2026-11-14 the
  user chose a real fluid on the GPU with magnets on a sphere in 3D. Old sims are in the session scratchpad `old/`.
  **FerroGPU** = position-based fluid (Macklin & Müller), d0 = 0.017 → ~23k particles at Fluid 1, h = 2 d0, fixed substeps (now 1/120 s, see below; a tiny
  first-frame dt blew it up: PBF velocity = Δx/dt), 2 Jacobi iterations; once per frame a GPU counting sort by cell (scan of cell counts) - the
  shuffled order made neighbour reads random (~99 ms → ~6 ms); bucket grid (cap 16) per substep. Forces: gravity 0.08 (the user: liquid in
  liquid, near-neutral buoyancy), drag, XSPH 0.3, Akinci cohesion 15 + **surface tension inside the solve** (negative pressure × 0.7; explicit
  cohesion ≥ 100 shattered it into sand, tension 1.0 too), coil dipole fields (softened, coilW 0.5, normalised |H| = 1 at the centre for one coil),
  Langevin M, Kelvin M∇|H| (kelvin 0.6), dipole–dipole between neighbours (0.25), clamps maxAccel 10 / maxVel 4 (strong fields collapsed it to a
  point → NaN). s_corr must be scaled into λ's units (`lamScale`), unscaled it exploded. Physics note: |H| of outside coils has no maximum inside the
  sphere and inward-facing coils cancel at the centre, so strong coils always pull the fluid onto the glass.
  Drawing: splat (fixed-point atomics) into 128³ r16F, `metaballsFrag` raymarches it inside the unit sphere. The fluid runs in its own command
  buffer **after** the raymarch (draws last frame's volume) so the adaptive raymarch scale isn't fooled by the fluid's time. `AUDIOWATCH_PERF`
  prints `fluid=` (GPU ms); `AUDIOWATCH_TRACE` prints `FERRO` particle stats; `AUDIOWATCH_FERRO='{"kelvin":1,"test":0.8,…}'` overrides tunables
  (`test` = one coil at a time, seconds each). Harness scripts: scratchpad `grun.sh`, `tile.sh`. Cost (harness, ~1.5× live): fluid 5–8 ms,
  raymarch 1–3 ms. **Centre pull** (`mbHome` 0…1 → home = 6·value, a spring −home·p per particle; maxAccel 10): without it the coils
  dragged the fluid onto the glass and it stayed there (user: "it really is just going to the outside"); with it the fluid floats as a mass,
  stretches into arms/dumbbells towards the coils, threads snap into drops and come back. Debug runs can't hear the system audio from the
  terminal (all coil currents 0) - test with `AUDIOWATCH_WAV` and the user's saved values instead.
  **Bursts** (`mbBurstAmt` strength 0…2, default 1; `mbBurstThr` threshold 0…1, default 0.4; replaced `mbBurst`): the user liked what happens when Fluid jumps (new particles inside the old ones → over-dense → the
  pressure solve blows it apart) and wanted music to do that "sometimes". Per coil a hit = envelope jump above a 50 ms follower, relative to
  its peak; only the hardest one fires above 0.25 + 0.9·threshold, cool-down 0.5 + 2·threshold s; it overdrives that coil (+1.5 × pulse, τ 0.12 s) and multiplies the
  density target by 1 + 0.22·pulse⁴ (a short kick; a long or strong one shattered the fluid into dust). Strength scales the coil overdrive and the pulse sent to FerroGPU,
  but the density kick is capped at the strength-1 level (strength 2 with an uncapped kick turned the liquid into lasting sand). Trace prints `MBALLS burst`.
  Slider ranges narrowed around the user's values at their request, later raised slightly: Magnet 1…2 (default 1.4; the dial's tanh limit is flat by 1.8, so 1.8…2 adds 0.75·(m − 1.8) on top), Centre pull 0.25…0.75 (0.45), Fluid up to 5 (≈ 77k particles, fluid ~15 ms in the harness).
  **Performance/smoothness pass:** the coils' field is built once per frame into a 32³ texture (H, ∇|H|) and sampled per particle (was
  13 coils × 7 evaluations per particle per substep); the dipole forces and the velocity update are folded into `fe_final` (one neighbour loop,
  dipole force applied next substep; `dip` is reordered with the sort); substeps 1/120 s (stable with the user's settings, Fluid 3 = 52k
  particles: fluid 16.4 → 10.6 ms). Smoothness: particles are splatted at Laplacian-smoothed positions (`spos` = mix(p, neighbour mean, 0.6))
  and the 128³ volume gets a separable [1 4 6 4 1] blur (3 passes). Drawing skips empty 16³ blocks (`occupancy`, marked in `fe_splat` incl.
  the blur's reach, fragment buffer 3 — the name `occ` clashed with the AO variable in the shader). Harness at 40k: volume 2.7 ms, raymarch
  1.3 ms alone; the rest is the solver (~1.3 ms per iteration per substep). The rest of the frame (bloom, composite) is ~9 ms in the harness.
  **"Less wavy, more surface tension"** (user): Akinci curvature term (normal n = h·Σ∇W/ρ0, computed in `fe_lambda`, force −curv·Σ(nᵢ−nⱼ)
  in `fe_final`, curv 1; 2+ got lumpier) + the **wide 9-tap blur** of the volume (`blurPasses = 2`, by far the biggest visual win). More
  cohesion barely helped; stronger position smoothing (0.9) opened holes. Remaining pits/foam come from bursts (they heal in ~0.5 s).
  Overrides: `curv`, `blur` (1/2), `smooth`. Compare surfaces with `mbBurstAmt` 0 (bursts make runs incomparable).
  d0 = 0.017 (Fluid 2.1 ≈ 40k particles). The raymarch scale is floored at 0.5 for metaballs: the fluid's GPU load made the pass look slow
  and the scale fell to 0.2 (user: "very pixelated").
  **At rest = a perfect sphere** (user: no audio → "absolutely not moving" and "perfectly smooth sphere, this is what i mean by
  tension"). PBF never settles by itself (mean speed ~0.4 at rest: half-solved constraints; drag doesn't help, 4 iterations only halve it).
  A dead band that froze slow particles was tried and rejected ("stops in a weird shape"; code kept, off: overrides `still`/`stillBase`).
  Now: `MetaballsViz` counts how long every coil current + pulse is < 0.05; `rest` rises 0 → 1 from 0.3 s to 2.5 s of quiet (smoothstep)
  and drops in 0.12 s at the first current. FerroGPU at rest: home × (1 + 4·rest), drag + 8·rest (the liquid gathers into a ball);
  `metaballsFrag` blends the density into an analytic sphere (`ShaderModeU.p2` y = rest, z = radius, w = centre y), radius =
  cbrt(3n/4π)·d0·1.02 (`restScale`, calibrated against the settled particles' silhouette; `restDraw` 0 hides the sphere for that).
  Trace: `MBALLS f= rest=`, `FERRO vmean=`.
  **Black needs coverage**: `CompU.mediaKal.z = 1` (set for metaballs and Splashs) makes the scene's alpha cover the background colour.
- **Infinity** (`VizMode.infinity`, `Visualizers/InfinityViz.swift` + `infinityFrag`, one raymarch pass in `rmTex`, `mediaKal.z = 1`):
  a flight between endless Mandelbox castles, inspired by photism.app's Citadel (own code). First version (2026-11-16) had three scenes
  (Diamonds = log-polar gem rosette, Castle, Heads = SDF busts); the user had Diamonds and Heads removed the same day ("only leave castle"),
  they are in git history only if committed before (they were not: see the session scratchpad `inf.metal` for the old shader).
  Motion = speed with a base (0.3 + Motion: the user keeps Motion at 0) pushed by the bass; Detail = Bands (`infBands`; levels relative to
  each band's own average / peak like Orbs, sent as the float list). Mandelbox scale 2…2.9 = Fold; a kick pushes the fold one way and it
  eases back (Morph; the slider's 0…1 = 0…0.3 of the first version, above that was "way too crazy"). Mirrored tiling with half period =
  box half-size 2(S+1)/(S−1) + 0.22: the camera flies in that always-free gap (inside the box is solid = black). The camera's z is kept
  as a fraction of the period (`castleU`): in world units every kick rescaled its place and the scenery lurched back and forth.
  `infPattern` (Seams / Contours / Circuit / Blocks / Plain: all drawn from the orbit trap = min r², min axis-plane distance, fold index),
  `infSurface` (Solid / Reflective = one reflection ray into the castle or the env map / Glass = up to 3 surfaces along the ray, walking
  through the solid with fixed steps since the DE is useless inside / Milky = the same with thickness scattering and depth jitter),
  `infSpeakers` (drivers in a 0.3 grid of the folded coordinate, 45 % of cells; where a driver's sphere cuts the surface the SDF is
  displaced into cone + cap + surround and pumped by its band; march step ×0.75 then). Uniforms: p0 = pattern, scale, minR², iterations;
  p1 = half, surface, speakers; `view*.w` = eye; `M.bass` = chrome tint, `p2.yz` = chrome turn / blur. MSL: reference parameters need
  `thread float &x` (no `out`). `rmVariant` restarts the adaptive scale when the surface changes. `AUDIOWATCH_TRACE=1` prints `INF …`.
  **Structure** (`infStructure`, `p2.w`; 2026-11-17, user: "another dropdown … what kind of structure"): Castle = Mandelbox scale 2…2.9;
  Vault = Mandelbox scale −1.5…−2.4 (×2.2 in size). 2026-11-17 later: the user kept Castle + Vault, Sponge / Shards (Menger variants)
  were removed, and asked for "actual different types of core structure": **Bubbles** = Apollonian sphere inversion (fract fold + `reach`/r²,
  `reach` 1.08…1.3 = Fold; low values are sparse spikes on flat sheets, high = round arches), shells thickened by 0.004, clipped to the 4.4 box.
  **City** = `infCity`: lots 0.5775 (16 per period), street every 2nd lot line, setback towers (3 tiers over 1.3, a mast over 2.8), 8 % squares,
  height = Fold (`reach`) + band level × `p0.z` (= Morph slider × 2 × Reach); x/z from p (not mirrored), y mirrored, another city per
  ground plane (`m`); z hashed mod 256 lots and the camera wraps after 16 periods (`wrap` in InfinityViz), so the jump is seamless.
  Steps are capped at the lot edge + 0.035 (neighbours may be taller) unless above `hMax` (the tallest tower possible now): without that cap
  the City cost 1.6× Castle, with it less than Castle. trap: x = height² (Seams = floor bands), y = window rectangles (Circuit = lit windows), z = tower hash.
  `p0.y` = per-fold scale for `infLod` (2 for Bubbles). All write the same trap triple, so every Pattern works on each.
  Bubbles barely morphed (a kick moved its strength by ~0.015): now + 0.6 × the kick's fold push + 0.12 × Morph × the smoothed bass push.
  A raymarched Forest structure was tried and removed the same day; the user wanted AAA detail → its own mode (Forest, below).
  Seen in stills only; Vault is mostly a flat patterned face with pits at Fold 0.4.
  **Performance pass** (user: "quite jaggy", then "improve the performance rather than making visual quality worse"). The jaggies were
  the adaptive scale sitting near 0.2: the castle fills every pixel with ~23 DE evaluations × 8 folds. What worked, measured back-to-back
  at a pinned scale (timings between sessions differ 2-3× with machine load: only compare runs made together, `med.sh`-style medians):
  (1) `infStart`: the camera's gap slab (±0.18 around the mirror plane) is empty by construction, rays jump to its exit (horizon rays
  crawled along it for 100 steps): −25 %. (2) **Quarter-size pre-pass** `infinityPreFrag` → `infPreTex` (r32Float, same command buffer):
  one cone per 4×4 block marched until the castle is within 1.5 of its pixels; the main pass starts at the min of the 4 nearest texels
  (`gather`) × 0.99: −27 %, and exact (debug view 7: 99.99 % of pixels identical once both marches converge; the differences before were
  the old path running out of steps at the horizon). (3) Reflection ray: 18 steps, pixel footprint × (3 + 16·Blur) for hit test and
  `infLod`, 3-tap normal: mirror + speakers 28 → 17 ms at 0.4. (4) Speakers: one hash per cell, step factor 0.82.
  What did nothing (removed): skipping folds when a coarse DE says "far", stretching steps along grazing walls. `infLod` (fewer folds for
  far walls) is kept: no speed at Depth 8, less shimmer. Scale floor 0.4 (0.3 glass / milky) in `updateRaymarchScale`.
  Debug: `AUDIOWATCH_INF_STEPS=1` step count / hit / depth view, `5` no pre-pass (timing A/B), `7` pre-pass error view.
  Harness at 3600×2250 (bigger than the user's 3024×1964 screen), pinned 0.4, same session: solid 6.5 ms, solid + speakers ~9,
  reflective 10.5, reflective + speakers 17, glass ~30 (the glass layers get no pre-pass and are still the heavy ones).
  **Example patch dialog** (node editor) "not really showing anything": the system runs in light mode and the sheet's backdrop is the
  system's, so the dark-scheme white text sat on a light sheet; the dialog now has its own dark background (not seen live).
  Checked in stills only. Cost in the (loaded) harness at scale 0.2: solid ~6 ms, reflective ~9, glass / milky ~26: the glass modes are
  heavy. Speakers sometimes show as saucers where a driver's sphere cuts a thin feature. The user asked for "new modes" from photism.app
  and so far named only this one.
- **Forest** (`VizMode.forest`, 2026-11-17, user: "remove forest from infinity and make new mode forest"; reference
  github.com/Braffolk/fable5-world-demo, "make it our own"). **Rasterised, not raymarched**: `Visualizers/ForestViz.swift` (music,
  flight, sun/sky colours) → `ShaderModeDraw.forest: ForestInput` → `Metal/ForestGPU.swift` draws the whole frame into `rmTex` inside the
  raymarch command buffer (so the adaptive scale and timing work as for the other modes; floor 0.5, max 1 since it has 4× MSAA).
  MSL in `Metal/ForestShaders.swift` (own library), assets generated in code in `Metal/ForestAssets.swift`.
  World: metres, y up, flight towards −z, everything periodic in z with 8192 m (noise texture tiles, `valley(z)` = sum of sines
  with whole periods, tree hashes use the cell z mod 2048) so the camera's z wraps without a jump; positions camera-relative.
  - Noise: 1024² rgba32Float periodic Perlin (32 cells) with its **analytic derivatives** in g/b (smooth exact normals from bilinear
    samples) + a second noise in a. Terrain = eroded fbm (iq) → hills (180·u²) beyond a meadow and river bed along `valley(z)`
    (also in `ForestViz.valley`: keep equal). Vertex height always 8 octaves (same everywhere: no cracks); fragment normals up to 11.
  - Terrain mesh: CDLOD on the CPU (`selectNodes`: 16 m leaf patches, ranges 40 m × 2^L, 3×3 roots of 4096 m), 32² grid per patch or 16²
    over a quarter drawn at the parent's level; vertex shader morphs odd vertices near a level's outer range. Non-indexed, vertex_id → grid.
  - Trees: compute `forestScatter` (one thread per 4 m cell, ±900 m): density noise, no trees within 12 m of the river, slope < 1, species
    by height, frustum cull (planes widened 25 m for shadow casters), 4 LODs (45 / 160 / 380 m; beyond 380 m up to 60 % thinned out), atomic
    counts → `forestFinalize` writes the indirect args (bark + leaves per species × LOD, 16 draws). Spruce = trunk + whorls of drooping
    frond cards (2 crossed per branch near), broadleaf = trunk + limbs + crossed leaf-cluster cards; leaf normals spherical (soft volume).
    Foliage = alpha to coverage with the alpha sharpened by fwidth (keeps far density). Atlas 1024×512 (frond | leaves).
  - Light: 2 shadow cascades (2048², ±45 m ahead, ±420 m), texel-snapped; near cascade = trees only, far = coarse terrain (range × 0.25)
    + leaf cards, LOD 2/3 cast as solid cards (no alpha test). Sky drawn **last** where the depth is still cleared; trees before the
    terrain (early-Z). Reversed-Z infinite projection. Filmic (ACES fit) + gamma in each shader.
  - Music: bass gusts roll over the canopy (vertex bend × a travelling wave), treble = leaf flutter + water roughness, each tree's band ×
    Band light brightens it, the beat lifts the sun 12 %. Motion / Reach = speed (2.5 + 10·Motion m/s, bass push × Reach), like Infinity.
    **Silence = rest** (2026-11-22, user: "moving too much even when no music is playing"): `act` = RMS (2048) × Gain in dBFS,
    −60 → 0, ≥ −20 → 1 (smoothstep, up 0.5 s / down 2 s) scales speed (× 0.04 + 0.96·act: ~0.3 m/s in silence), the camera weave
    clock (0.1 + 0.9·act) and Wind (× 0.15 + 0.85·act, trees / grass / flutter / precipitation drift); unprompted bird flocks need act > 0.3.
    Water ripples keep their clock. TRACE `FOREST act=`.
  - Settings `forTrees` (Detail), `forSun` (elevation 2 + 55·sin(πt)³: most of the range is low sun), `forMist`, `forClouds`, `forWind`,
    `forGlow`, `forTint` (palette into sun / sky / mist). **Brightness** goes into the Forest's exposure and **Glow** × 0.2 (Renderer): the
    user's look (Brightness 0.9, Glow 0.75, made for dark scenes) turned the daylight picture pure white.
  - Cost (harness 3600×2250, scale 0.5, noisy): ~9 ms min / ~14 median; shadows ~3.5 (were ~12 with full terrain in both cascades),
    leaves ~4, terrain ~2.5, sky ~1-3. `AUDIOWATCH_FOREST_SKIP=shadow,terrain,bark,leaves,water,sky` drops passes for A/B timing.
  - **Round 2** (user: "DO next steps. Wind movement is unnatural… edge from water to land too straight… bird swarms… on audio input"):
    - River: its middle line = valley + 6 m of noise, width 6.5…10 m (noise), the bank's distance frayed by two noise octaves (7 m, 2.3 m):
      `riverDist` in the shader, `ForestTerrain.riverCenter / riverWidth / height` on the CPU (`Metal/ForestTerrain.swift` owns the noise
      array now; ForestAssets only uploads it — keep the CPU formulas equal to the shader's). The camera follows `riverCenter`.
      Shore: thin pebble strip, wet darkening, a dark river bed; foam only within ~3.5 cm of the waterline (at 18 cm it was a wide grey band).
      Water mirrors the tree wall along the banks (the reflected ray's height where it reaches the tree line vs. ~13-18 m treetops).
    - Wind: a gust field = noise drifting downwind (neighbouring trees move alike), × (0.3 + 1.2 × the bass gust, smoothed with omega 1.6
      on the CPU; 6 made the trees twitch); trunks lean + rock at their own frequency (0.42 Hz × (12 m / H)^½), branches bob with a phase
      travelling through the crown, only broadleaf leaves flutter (small). The old version: one sine shear for all trees + 7 Hz flutter.
    - Grass: compute `grassScatter` (0.32 m cells, ±38 m, thinner at the edge and under trees, none in water / on steep ground) → indirect
      draw of 3-blade clumps (27 vertices), same gust field, colours matched to the meadow. Costs ~nothing measurable.
    - Birds (`forBirds`, panel "Birds"): CPU boids in ForestViz (`Flock`: separation 2.4 m, neighbours 8 m, goal sweeping over the river
      ~70 m ahead at 26 m up, ground avoidance via `ForestTerrain.height`, leave after 14-28 s). A hit (onset > 0.6) starts a flock
      (30…290 birds by Birds × hit strength; cooldown 6-30 s; one comes anyway after 40-80 s), hits during the flight swerve it.
      Drawn as 7-triangle birds with beating wings (outer part lags; glide when diving). The camera's z wrap moves them along.
  - **Round 3** (user: "visual quality can be improved more… floor and water and trees… keep performance. Also trees are changing,
    appearing/re-appearing while they're in view"):
    - **Popping**: caps were never hit (`AUDIOWATCH_TRACE` prints `FORESTGPU trees=[per species × LOD] grass=`). Causes were the hard
      LOD swaps (each LOD was also grown from a different seed = a different tree: now one seed per species), the hard far thinning
      and the scatter edge. Now `TreeI.f` = (threshold, side, visibility): within ±6 / 16 / 35 m of the 45 / 160 / 380 m boundaries a
      tree is emitted into both LOD lists and `fadeKeep` (interleaved gradient noise) draws complementary pixels of the two meshes;
      thinning and the far edge fade the same way. Bark and leaves (and rocks) use alpha to coverage with alpha-to-one, so the dither
      costs no discard. Shadows: only the near mesh (side +1) and visible (> 0.5) instances cast.
    - Trees: per-cluster leaf tint (TreeV p.w = 1 + tint), slight sheen on broadleaf, bluer darker spruces.
    - Ground: 45 m dry / lush patches, a meadow glow towards the sun, flowers (5 % of grass clumps: white / yellow / violet tips).
      Shore: pebbles = nearest of 4 jittered points in a 12 cm grid (only some cells hold a stone, the rest wet sand), within 60 m.
      Underwater the river bed colour must win over the "rock on steep slopes" rule (that showed through the shallows as a grey band).
    - Water: three ripple layers (one stretched along the current), clouds in the reflection, glare + small glitter, no glare where
      the bank's trees are mirrored.
    - Rocks: `rockScatter` (8 m cells, 4 candidates each, ±320 m; river stones on the banks, mossy boulders on slopes / under trees),
      icosphere mesh with lumps, fractured flat cuts and bumps (`ForestAssets.rockMesh`), sunk deeper on slopes, near shadow cascade.
    - Light shafts: the sky pass writes alpha 0.98 (everything else 1, alpha-to-one on the A2C pipelines) → quarter-size mask of bright
      sky near the sun → 48-tap radial blur towards the sun → added to the picture; strength ∝ low sun × sun on / near screen × beat.
    - Timing could not be measured cleanly in that session: the GPU was busy with something else (Castle, 22-27 ms before, took 107);
      shafts + rocks looked like ~2 ms in a same-moment A/B. `AUDIOWATCH_FOREST_SKIP` also takes `grass`, `rocks`, `shafts`.
  - **Performance pass** (2026-11-17, user: "improve performance without making visual quality worse"): rm median 20 → 11.8 ms
    (harness 6016×3334, scale 0.5, same-session A/B). What worked: noise texture rgba32Float → **rgba16Float** (vImage
    conversion; ~15 %); `terrain()` skips the fbm in the river bed / banks (ae ≤ 1.6·width and |x − valley| ≤ 30: hills and
    meadow bumps are multiplied by zero there, so it's exact) and hands back its river distance (terrainFrag / waterFrag no
    longer call riverDist again); clouds stop adding octaves once the rest (≤ 2a, noise is within ±1) can't reach the cover's edge;
    scatter kernels reject cells with a conservative column-vs-frustum test (`columnOutside`) before any noise (compute 0.52 →
    0.23 ms); terrain grids are indexed (16-bit) instead of 6 vertices per quad. **Tried and reverted:** a depth-only leaf
    pre-pass + depth-equal shading (6.7 → 8.0 ms: the cost of the leaves is the alpha-to-coverage layers, not their shading).
    `AUDIOWATCH_FOREST_PROFILE=1` prints per-pass GPU medians (`FORESTPROF compute= shadow0= m2leaves= m4terrain= …`, stage-
    boundary timestamps; it splits the main pass into stored segments, so the total is a bit above the normal path). Last
    split (ms): leaves ~2, terrain ~1.7, water ~1 (+ resolve), sky ~1.1, near shadows ~1, trees' bark 0.4, rocks/grass 0.45.
  - **Season** (`forSeason` 0…1 = 1 Jan … 31 Dec, label `forestSeasonLabel` "d.m.", node param cyclic) + **Weather** (`forWeather`, 0 = dry;
    2026-11-17, user: "season slider … leaves, maybe rain, snow, snow on the surface and the trees, autumn colours, blooming flowers").
    `ForestSeason` (ForestViz.swift) turns the day into 0…1 curves (`window(d, a, b, c, e)`, wraps over New Year): snow, foliage, autumn,
    fresh, flowers, blossom, dry grass, ice, late flowers, temp (−cos, coldest ~20 Jan), litter, leaf fall, petals → `ForestU.seasonA/B/C`,
    `precip` (rain, snow = Weather × (0.55 + 0.45 loudness) split by temp; leaves / petals × gusts), `drift` (wind carry integrated on
    the CPU + wind velocity), `vel` (camera velocity, radians per pixel). Noon sun elevation 15…57° by temp; Weather greys the sky,
    dims the sun, adds clouds and mist. Shaders: terrain snow (patchy by noise, flat open ground first), straw, leaf litter; grass
    buried by snow (scatter skips), flower heads = 6 extra vertices per clump (33, collapsed when not flowering; colours early vs late);
    broadleaf clusters (`leafSeason`: per tree timing) fall → drawn as thinned grey "twig" cards, no shadow; autumn colour per tree
    (yellow / orange / red / brown); 40 % of trees blossom; snow on crowns, limbs, rocks; river ice from the banks (+ rain rings).
    `precipVert/Frag`: 27k instanced quads, positions = hash in a world-tiled box (32 m near, 128 m far) wrapped around the camera,
    no state; drawn last in the main pass (blend, no depth write); sub-pixel particles widen + fade. Cost not measurable (rm ~15 ms
    either way in the harness). Seen in stills only (clean + the user's settings); falling motion, drift and twig look up close not seen moving.
  - **Day / night** (`forNight`, 2026-11-18): night = the sun becomes a dim cold moon (sunCol × 0.1, elevation ≥ 22°), dark blue
    zenith / horizon, exposure × (1 + 1.3·night), dark clouds and ground ambient, light shafts × (1 − 0.85·night), stars in
    `skyColor` (hashed grid in atan/asin space, `ForestU.night.x` — appended at the end of ForestU / ForestUniforms).
    **Fireflies** (`forFireflies`, count = 1200 × value, visible from night 0.3, full by 0.8): CPU swarm in ForestViz
    (`stepFireflies`: box ±40 m round the river, 5 m behind … 120 m ahead, 0.3–3.5 m over ground/water, random-walk headings),
    music: speed / turning × loudness, hits flash a share of them (kick 25 %, others 12 % × strength) and nudge them, bass gust
    lifts, beat brightens; slow glow rhythm per firefly. Drawn as additive glow sprites (`fireflyVert/Frag`, pipe `add:` keeps the
    sky-mask alpha) after the precipitation. `AUDIOWATCH_FOREST_SKIP=fireflies`. Stills only (night 0.5 / 1, user settings).
    2026-11-18 (user: "fully at night we still have a day sky… lighting too day time"): sun / zenith / horizon blend to night
    **geometrically** (log space, `dusk()` in ForestViz; a linear mix stayed daylight until ~0.9), exposure lift 1 + 0.9·night,
    clouds / ground ambient × 0.06^night / 0.12^night, and `tonemap(c, U)` applies a night grade (desaturate + blue-shift,
    0.75·night) to everything except the fireflies. Fireflies take palette colours (2 float4 each: pos + brightness, colour
    normalised to its max channel, golden-ratio spread over the palette).
    Loudness → fireflies (user: quieter = less visible): `flyOn` = RMS (2048) × Gain in dBFS, −65 → 0, ≥ −15 → 1 (smoothstep),
    up 0.3 s / down 1.2 s; each firefly has a hashed threshold (0…0.7), so quiet music shows fewer and dimmer ones, silence none.
  - Not done: spruce silhouettes could be fuller, AO under trees. Seen in stills only; fades, wind, birds and foam only show moving.
- **Landscape** (2026-11-17): `VizMode.forest` is shown as **Landscape** (raw value, `for*` settings and ForestViz keep the old name);
  `landScene` (Forest / City at night) picks the scene. ForestViz hands the City scene to `CityViz` (its own `city` instance).
  Forest-only controls are hidden in the City and vice versa; Mist (= Haze), Band light and Palette tint are shared. The Detail
  slider for the City is `VizMode.cityDetail` (Towers, `cityTowers`), chosen in `SettingsPanel.detailRow`.
- **City at night** (`Visualizers/CityViz.swift` + `Metal/CityGPU.swift` + `Metal/CityShaders.swift`, own library; `ShaderModeKind.city`,
  `ShaderModeDraw.city: CityInput`, drawn into `rmTex` in its own command buffer like the Forest; adaptive scale floor 0.45, may supersample).
  User: "city at night, lights that illuminate and cast shadows, camera travelling through it"; the reference image was for the look
  (dark glassy towers, lit windows, colourful glowing streets), **not** the perspective (it was a floating diorama). Then: "gloomy, with a
  slider … kinda global illumination style. windows way too big. slider for camera height".
  - **One full-screen ray-traced pass**: rays walk a 2D grid of 16 m lots (DDA); blocks = 4×4 lots + a 16 m street (period 5). A lot
    holds one building of up to 3 nested boxes (setbacks) + a spire, or (5 %) a park; a 2×2 quadrant may merge into one tower
    (more likely downtown: `district()` = smooth noise over blocks). All from integer hashes of the world cell; positions are relative
    to the camera's cell (`U.cell`), so floats stay small. Shadows = the same walk towards the light (drones: 24 steps, lightning: 48).
  - Speed: whole blocks the ray passes over are skipped (`blockBound` from the district); `building()` computes geometry only,
    `bldLook` adds id / style / band for shading; rays stop where the haze hides everything (`tFar`); drone shadows only when the
    light's contribution is ≥ 0.004. Integer division in the walk was replaced by `blockOf` (no measurable change).
    `AUDIOWATCH_CITY_DEBUG=1` draws only the walk, `2` skips the lighting (timing A/B).
    Timing (that session the harness was ~4× slower than documented: Infinity solid at 0.4 measured 26.7 ms vs 6.5): City at 0.5 with
    everything on ~35 ms there, walk alone ~19 → roughly 9 ms normally, about the cost of Infinity solid.
  - Camera: down the avenue at x = 4.5 lots (street column 4), y = 3 + 160·alt^1.6 m (`cityAlt`, "Camera height"), pitched down more
    the higher it flies; the user's orbit turns the view as in the Forest. Speed (4 + 14·Motion) m/s × (1 + 1.5·bass·Reach).
  - Music: 8 bands (relative to own average / peak, like Forest) → each tower's band: lit windows below the band's level turn the band's
    palette colour and brighten (meter; Band light = `forGlow`); light drones (`cityLights` × 8, one band each: brightness, speed, height)
    fly along street lines (never inside buildings) and are shadowed point lights + core glow + haze in-scattering (closed form);
    searchlights (`cityBeams` × 4) at crossings ahead, new angles on each beat (glow = closest approach of ray and beam, only if in front
    of the hit); kick onsets → rings of light running out from a crossing ahead (ground emission + lower facades); snare onsets with
    `cityStorm` → lightning (2–3 flickers, random high direction, hard shadows; cooldown shorter with Storm); mids → traffic speed;
    treble → window flicker + puddle ripples; beat → crown lights.
  - Look: windows are procedural per bay (14–30 bays per 16 m lot, floors 2.3–2.8 m; the user found ~3 m windows "way too big"),
    fading to their average when smaller than ~a pixel; crowns on some tall towers' top tier, neon corners on a few. Traffic = pairs
    of head / tail light spots in 4 lanes, smeared towards the viewer on wet streets (brightness normalised without the smear, or they
    vanished). Wet streets: puddle mask + one reflection walk (56 steps, windows at their average). **Gloom** (`cityGloom`): denser,
    greyer haze, low overcast, fewer and dimmer windows, desaturation, exposure × (1 − 0.3·gloom), and bounce-light terms (window
    light spilling onto the wall, the street's warm glow on the lower floors, haze ambient, canyon AO) — a first version made it
    pastel and bright; keep the bounce small. Lightning lifting the haze washed the picture white: the flash mostly lights surfaces.
  - **Facade variety** (2026-11-17, user: "more details varying between buildings, portrait / landscape windows, reflections"):
    `Look lookOf(Bld)` (hashes 21–31 of the owner cell) = window kind (portrait 10–13 bays per lot / landscape 5–7 / square 7–9 /
    curtain wall 20–30), floor height, margins, mullions (centre bar, 3 panes, cross), solid piers every 3–5 bays, louvred plant
    floors on tall towers, spandrel band, wall material (brick / concrete / pale stone / dark), glass tint + reflectivity, shop
    fronts (70 %: 2–3 shops per lot, bars, door, ceiling-lit interiors with shelves, signs on the band, shutters when closed).
    Also blinds, aircraft lights, blade signs, roofs (plant boxes, skylights, parapet, garden terraces, helipad ring).
    Lights go on in **zones** (~6 bays of a floor: dark / normal / busy). Far field: bays and floors fade to their averages
    separately (`farU` / `farV`); a single 2D fade turned distant curtain walls into flat grey slabs.
  - **Window reflections** (`cityReflect`, "Window reflections", `cfg3.z`): glass panes (each tilted by `jit`, so the mirror image
    breaks up) shoot one ray (18 steps, ≤ 350 m, traced only for facades within ~220–310 m, else sky / haze) through the same
    shared reflection block as the wet streets; hits shaded cheaply (no shadows). 0 = the old faint sky sheen only. Cost in the
    harness (scale 0.5, street level): ~+8–10 ms over 20 (any amount > 0); step count barely matters — a 6-step walk cost nearly the same.
  - **Loudness → lit windows** (user: silence = almost all windows off, quiet = a few): `CityViz.lightsOn` = RMS (2048 samples)
    × Gain in dBFS, −70 dB → 0.02, ≥ −12 dB → 1 (smoothstep), on in 0.4 s / off in 1.5 s → `music2.w`; scales `occ` (windows,
    their far averages, spill), open shops and the band meter (× √). Band levels are relative, so without that the meter lit quiet music.
  - **Fly-bys** (`cityFlyby`): extra drones (≤ 2) after the regular ones in the light buffer (now 10 drone slots: DRONES 4…23,
    BEAMS 24…31, `CityGPU.lightCount` 32, `CityViz.maxDrones`): across the next cross street, overtaking from behind or head-on,
    2.5–7.5 m above / 3–7 m beside the camera; interval (2 + 28·(1−f)^1.5) × 0.5…1.5 s, hard hits shorten it. Close passes not seen moving.
  - **Reflection blur** (`cityReflBlur`, `cfg3.w`): cone footprint (`rCone` 0.3·blur added to the reflected hit's fp and to rayGlow) +
    pane tilt × (1 + 2.5·blur) + a small per-pixel jitter (0.04·blur). A big per-pixel jitter (0.22) made speckles (one ray per pixel);
    stars fade out of blurred reflections (`sky(…, stars)`) for the same reason.
  - Seen in stills only (incl. the user's own saved settings, a frame sequence and one lightning frame); motion, drones passing close
    and the shadows sweeping were not seen moving. No mode preview change (the Landscape thumbnail is still the forest).
- **Mode picker** (2026-11-17, `ModePicker.swift`, replaced the Mode `Picker` in the Mode group): a select with the current mode's
  thumbnail; it opens a light popover (`ModeGallery`, forced `.light`): search field (Return picks the first match) + Thumbs / List
  (`AudioViz.modePickerList`), 3-column grid of 4:3 rounded thumbnails with the name below, "Experimental" as a section, scrolled to
  the current mode. `app.textEditing` is on while it's open. Previews: `Resources/modes/<raw value>.jpg` (360×270), made by
  `Resources/make_mode_previews.sh [modes…]` (default settings via `AUDIOWATCH_CLEAN=1` = ignore saved settings, a generated
  40 s WAV, frame 900, per-mode palette / gain / zoom in its `extra()`); build.sh copies them to Contents/Resources/modes.
  A new mode needs a line there and a rerun. `AUDIOWATCH_MODEPICKER_SNAPSHOT=/path.png` (+ `AUDIOWATCH_MODEPICKER_LIST=1`)
  renders the gallery off-screen. The popover opening, hover and clicks were not checked live.
- **Window drag / node pan** (2026-11-17): a mouse-down in the transparent title-bar strip (`locationInWindow.y ≥ contentLayoutRect.maxY`,
  titled windows only) moves the window in `DraggableMTKView.mouseDown`; a double-click there zooms / minimises per `AppleActionOnDoubleClick`.
  The node editor pans with two-finger scroll / the wheel via a local `.scrollWheel` monitor limited to its global frame. Not checked live.
  City **Kick pulses** (`cityPulse`, 0…1, default 1) scales the kick rings' strength and the fog lift (`kickGlow`).
- **City Architecture** (`cityArch`, 0…1, default 0.6, `CityU.cfg4.x`; 2026-11-17, user: "more details to the buildings and a slider … architectural
  details"): the slider is the share of suitable buildings that get each detail (`Look` fields from hashes 32–43 of the owner cell, 0 = the old look).
  Geometry: rooftop penthouse / plant room (box, louvres, door + lamp, lit window strip) on towers, water tank (cylinder on a dark base) on low
  buildings (`Bld.rk/rb/ry`, `Hit.part` 4, `roofBox`); the walk tests `b.bound` (incl. them), shading keeps `b.top`. Helipad roofs stay clear.
  Facade (shading only, in `facade`, fake relief by bending the lighting normal `nB` + albedo; own colours via `ov`): cornice with dentils and
  soffit shadow at every tier top, pilasters, curtain-wall glass fins / sunshades, balconies with railings (some with a lamp), AC units with drip
  stains, fire escapes on brick buildings (platforms, railings, zigzag stairs), quoins, rusticated base + string course, floodlights washing up the
  facade (breathing with the building's band). Every detail fades by `vis(size, fp)` before it aliases.
  Cost: arch 1 ≈ +12 % rm time vs 0 (harness). `AUDIOWATCH_CITY_Z=<m>` pins the camera z for A/B stills. Seen in stills only.
- **City Music drive** (`cityDrive`, 0…1, default 0.5, "Music drive"; 2026-11-18, user: camera "influenced more by the music loudness" + a slider):
  speed = (4 + 14·Motion) × (1 + drive·(3·bass×Reach rush + 2.4·loud² + 3·swell)) + drive·36·kick surge m/s; loud = −50…−8 dBFS (× Gain)
  smoothed (omega 2.5), swell = loud above its 2.5 s average, surge = onsets (kick 1, others 0.35) decaying 0.3 s. **Speed only**: a kick lift,
  view dip and loudness-scaled drift were tried and removed the same day (user: "weird movement upwards/downwards or rotation"). Measured with a WAV:
  silence ~3.5 m/s, loud ~27 m/s (~40 on the swell). **Traffic** speed × `flow` (loudness −62…−28 dB → 0.02…1, on 0.5 s / off 1.5 s): cars
  nearly stop in silence. TRACE `CITY` prints `loud=` / `surge=`. Motion not seen live, only trace numbers + a still.
- **City "pixelated light" fix** (2026-11-18): `building()` returned early for streets / parks without setting `bound`, `fp`, `h`…; the
  drone-shadow walk tested those garbage values and found phantom buildings in SIMD-group-sized blocks (dark rectangles on lit wet
  streets, a checkered band near the camera). Everything in `Bld` is initialised now. Also the glass panes' tilt (`jit`) was cut
  (0.035/0.05 × (1 + 2.5·blur) → 0.01/0.016 × (1 + 0.8·blur)): bright drones in curtain walls broke into pane-sized blocks.
- **City: camera-cell-relative coordinates** (2026-11-17 fix, user: "floor texture seems to move … like cloud shadows"): shader positions are
  relative to the camera's 16 m lot, so any pattern sampled from raw `p` jumps 16 m whenever the camera enters the next lot. The puddle noise
  did. Textures must use `worldXZ(p, U)` (wrapped every 4096 m) with `vnoiseP` (integer-hash noise, lattice period = 4096 × frequency, so
  frequency × 4096 must be whole), or cell-indexed hashes. Same for patterns along facades (`uW`).
- **City cars** (2026-11-17, user: "flat floating boxes slightly above ground … should illuminate light", then "not completely flat"): replaced the
  painted head/tail-light spots (`traffic()` is gone). Glowing boxes 4.4 × 1.7 × 0.74 m hovering 0.38 m up (`CAR_*`), same lanes / 14 m slots /
  hashes as before (`CAR_LOOP` macro, variadic: the body has commas). Hit kind 3 in the walk (street cells, only when the ray is below the car tops),
  so they show in wet-street and window reflections; `carShade` = dim body + light band round the sides + lit top rim; `carLight` = soft area light
  on the road / sidewalks (no light on facades, no shadows). Warm white / red by direction, 20 % palette colours. Not timed; stills only.
- **Distortion** (own settings group just before Post-processing, 2026-11-17, user: "displaces the image in different ways, organic",
  then "something that distorts more in a 3d way"): `distort` (DistortStyle) + `distortAmt` / `distortScale` (0.25…4, features ×) /
  `distortSpeed` (0…3), all greyed at None; node params in group "Distortion". Styles (shader numbers fixed in `shaderIndex`, not the case
  order): 1 Liquid = iq domain-warped fbm, 2 Water ripples = rings from 5 drifting sources (analytic gradient), 3 Heat haze, 4 Melt = drips
  anchored at the top, 5 Bubble glass = animated Voronoi dome lenses, 6 Eddies = 4 steps along curl noise, 8 Rain on glass (own code, not BigWings' Heartfelt, which is CC BY-NC-SA: resting drops + running drops with
  trails; each drop flips the picture, darker rim, highlight), 9 Gravity lens (3 drifting point masses, thin-lens β = θ − θE²θ/|θ|², black
  core + photon ring; deflection clamped at 0.6). 7 "3D" (refracting water surface + caustics) and 10 Shockwaves were removed at the
  user's request (old settings decode to None). Rain's Scale maps lower than the rest (cell 0.11 × 0.15 × Scale, laid out in unscaled `p0`
  so the lens offset shrinks too: 0.25 = near-pixel mist); most drops run (user): resting drops in 12 % / 8 % of cells, running drops in 4 column layers (widths 2…4.1 cells, 85 % of columns) and it gets a **full-size** field (`distTexHi`), the others ¼. `distortFrag` writes the field into `distTex` (rgba16Float, ¼ size): rg = offset (screen
  heights), b = added light, a = multiplier. The composite samples it, mirrors at the edges (media, bloom, soft focus move too) and applies
  b/a after the media layer, before the colour grade. `CompU.dist` = style, amount, phase, beat push; `dist2.x` = scale. The phase runs
  Speed × (0.5 + 1.5·bass) per second; the beat adds up to 60 % (decays 4/s). 2D styles' offsets × √Scale. At full res Eddies cost tens of ms;
  at ¼ size every style is in the noise. Checked in stills only (test images, a kick WAV frame sequence, user's saved settings).
- **City realism pass** (2026-11-18, user: "looks more N64 than Unreal… real mesh details?"; agreed items: materials, reflections,
  real geometry). **Geometry** (Architecture, `bldDetails` in `building()`, fields `Bld.corn` / `Bld.bal`, `Hit.sub` 1 = cornice, 2 = balcony):
  cornices = a real box round every tier top (sticks out ≤ lot margin − 0.1, so it stays in its lot for the DDA); balconies = strips on tier 0's
  two faces along one axis (`hitBalcony`: slab + solid balustrade per floor, ray followed through the shell analytically; `balconyShade`:
  frosted glass or railing). `det` = only the primary walk / its shading build them (shadow and reflection walks skip them), and only within
  300 m (farther the facade paints the cornice). Soffits (n.y < 0) are shaded plain. **Window recesses** in `facade()` (now takes `rd`):
  the glass sits 0.14–0.32 m back, the pane pattern is drawn where the ray meets the glass plane, otherwise the reveal (own normal, AO).
  **Materials**: world-anchored weathering (blotches, rain streaks, sill drips, splash zone), bevelled box edges (normal bend), curtain-wall
  pane variation; streets: asphalt blotches / patches / sealed cracks / wheel tracks, wet gutters, sidewalk slab joints, kerb. Use
  `vnoiseM` (power-of-two period, bit mask) for new noise; `vnoiseP`'s integer `%` is slow. **Reflections**: ripples = two octaves faded
  by footprint (single value noise showed its square lattice as blocky smears); the resolve is split into `cityReflShade` (radiance +
  signed reflected distance → `reflTex`) and `cityFinal` (10-tap filter, size = roughness × reflected distance / (t + dist) in pixels,
  street ellipse stretched vertically, depth + kind aware, weights ÷ (1 + luminance), then haze / glow / tone mapping). Street rays are
  **not** jittered (one ray per pixel → speckles); roughness only sizes the filter. Cost (harness 3600×2250, scale 0.5, replayed frames):
  28.4 → 33.6 and 32.8 → 38.1 ms (geometry ~2.5, filter ~1.3, weathering ~1, recesses ~0.4). A/B: `AUDIOWATCH_SHADER_DEFS=NO_DET,NO_BAL,
  NO_CORN,NO_FILT,NO_MAT,NO_REV`. Seen in stills only (replays of the user's settings + street-level Architecture 1).
- **Camera group / depth of field** (2026-11-20, user: "camera settings section that we'll expand later": DOF strength, bokeh type,
  blur noise = "noise that becomes more visible the more blurry it becomes"). Settings `dofAmount` (0 = off, node param), `dofBokeh`
  (`BokehShape`: circle, soap bubble, hexagon, pentagon, cat's eye, anamorphic, mirror ring; shader numbers fixed in `shaderIndex`),
  `dofNoise` (node param); SettingsPanel `FoldSection("Camera", icon: "camera.aperture")` (first group below "All layers" since 2026-12-03); node group
  "Camera" (with the orbit params). **Screen space**: no mode has per-pixel depth (most project to 2D on the CPU), so the circle of
  confusion is `dofCoc(uv)` = 0 in the middle, rising towards edges / corners (max radius = Amount × 0.06 × height); real depth
  (raymarched modes, Forest, City) could feed the same passes later. `Renderer.depthOfField` (after the scene, before bloom; `cur`
  stays sharp for the trails, everything after reads `dofOut`): `dofDownFrag` → half-size mipmapped copy (blit mips) →
  `dofGatherFrag` twice (half size for radii < 36 px, quarter size above 22 px, same mip chain; `DofU.c` = the pass's range) →
  `dofCombineFrag` (full size: sharp → blurred by radius, the two passes blended, then blur-noise grain ∝ radius).
  Gather = Vogel spiral, 8 + 2.4·radius(half px) taps ≤ 128, bent into the shape (polygon: apothem / cos of the angle in the blade;
  cat's eye: intersection of two discs offset ± along the radius; ring: hollow; bubble / ring brightness `g` scales the *value*,
  not the weight). Lessons: `linClamp` has no mip filter (`level()` was ignored, every tap read full detail → dotted discs:
  use `dofMip`); taps must read a mip level wider than the gap between them (+0.9) or the discs are lumpy; small highlights
  vanish when spread (energy / area), so taps much brighter than the disc's mean (one wide mip read) get most of the weight and
  that share is lifted ×2.5; a fixed spiral gave toothed edges, interleaved gradient noise gave diagonal hatching → per-pixel
  hash turn + a combine tent ≈ half a tap gap wide; the noise grain needs a fixed cell size (one that varied with the radius made
  `floor(px / cell)` run in streaks away from the corner). Blur noise also turns the spiral every frame and reads finer mips.
  Cost (harness 3600×2250): Sphere +2 ms whatever the amount / shape (the single-pass version was +12, hexagon via a normals
  array +29); Forest at pinned scale +2.5 ms (+ its raymarch timing rises ~2.5 from GPU overlap). Debug:
  `AUDIOWATCH_SHADER_DEFS=DOF_TEST` replaces the scene inside the DOF passes with sparse bright dots (judge the bokeh shapes).
  Seen in stills only (test pattern, user settings in Sphere / Orbs / Infinity / Forest / Halo); motion and the slider not live.
  **Depth focus** (2026-11-21, user: the radial look "isn't really DOF … keep this as central mode and add an actual depth of
  field … from camera to infinity"): `dofFocusMode` (Depth / Centre; saved looks that have `dofAmount` but no mode decode as
  Centre in `decodeMerged`), `dofFocus` 0…1 (node param; inverse focus depth = (1 − f) / f: ½ = the subject, 1 = ∞; label
  `focusLabel` = multiple of the subject's distance). **Depth = inverse depth w** (1 = the subject / orbit centre, 0 = ∞,
  > 1 nearer); blur radius = 0.07·H·amount·(w − w_focus), signed (> 0 = in front), capped 0.1·H·amount.
  - Sources: every scene-pass pipeline declares attachment 1 (`Renderer.depthFormat` rg16Float; `pipe(depth:)`: off / add /
    over / write) = (Σ w·coverage, Σ coverage); a real texture only while Depth is on (`depthTarget(role:…)`, else memoryless [since 2026-11-25: no attachment 1 at all, `noDepth` twins];
    MSAA frames resolve it). CPU 3D modes pass `project()`'s k as `Seg.w` / `TriVert.depth.x` (FrameBuilder `depth:` params,
    `polyline(depths:)`); Sphere computes it in its vertex shaders; flat modes write nothing and use the tilted scene plane
    (`planeW`, analytic) — in 3D modes (`isVolumetric`) empty pixels are infinitely far instead. Off-screen modes: every
    ray-marched fragment returns `RmOut` via `rmOut(c, tz_, dz_)` (tz_ = hit distance; Glass = glow-weighted), into the rm
    pass's depth target, carried into the scene by `copyFrag` (texture 1; also the big-dot splat's). Forest: MSAA depth resolved
    (sample 0) into `ForestGPU.depthTexture` → `forestDepthFrag` (reversed-Z: w = depth·25 m / near). City: G-buffer distance →
    `cityDepthFrag` (60 m = the subject). Infinity: `INF_DOF_REF` 2.
  - Passes (`depthOfFieldDepth`): `dofPrepFrag` (half: light + signed radius, mips of both) → `dofTileFrag` (16 px tiles: max
    radius of *lit* pixels) → `dofDilateFrag` ×2 (separable: how far blur reaches) → `dofDepthGatherFrag` at half (R ≤ 36 px),
    quarter (22…90) and eighth (≥ 70) size → `dofDepthCombineFrag` (sharp vs blur by own radius or `m` = blur of nearer things
    spilling over; tents ≈ half a tap gap). Gather = scatter-as-gather in two rings (`dofRing`): a dense disc of the pixel's
    own blur + a sparse ring out to the reach R for bigger blurs (one spiral over R drew the own disc with ~6 taps: rings and
    ovals); a tap counts when its own disc covers the pixel in the aperture's shape; farther taps can't spread over a pixel by
    more than twice its own blur; rim brightness / ring hole follow the tap's own disc.
  - Lessons: one mip level ~1 tap gap wide (`dofMipN`, nearest mip: the gather is texture-bound; wider levels turned dim
    highlights into ovals / rings by the texel grid); highlight = tap > 1.5 × the surroundings' mean read ~3× wider than the
    disc (a disc-sized mean made dim highlights hollow); highlights get weight and a brightness boost — no "plain + (weighted −
    plain)·k" extrapolation (darker where more taps caught the highlight = hollow centres); out-of-range gather texels hold a mip
    stand-in, not black (stepped dark outlines along tile edges); the combine never reads a level with weight 0 (stale NaN × 0).
  - Cost (harness 3600×2250): Sphere / Field +3 ms at any amount (first version +10–12: quarter-size gather over a whole screen
    of big blur); Forest about the same as Centre. DOF off: no cost (memoryless depth targets).
  - Debug: `AUDIOWATCH_SHADER_DEFS=DOF_SHOWDEPTH` (red = nearer than the focus, blue = farther, green = spill), `DOF_SKIPGATHER`
    (timing), `DOF_TEST` works in Depth too (on the plane); `AUDIOWATCH_CAMERA='{"yaw":0.4,"pitch":0.9,"zoom":1}'` pins the orbit.
  - Seen in stills only (test pattern on a tilted plane, Harmonograph, Field, Image Particles, Orbs, Forest / City focus pulls,
    the user's City look); focus pulls in motion and the sidebar controls not used live.
  **Range** (`dofRange` 0…1, default 0.3, node param "Focus range"; 2026-11-25, user: "the sharp range is way too small … already
  at 0.07"): `DofU.e.y`. Centre: the sharp disc's radius 0.22 → 0.22 + 0.95·range half-heights, ramp ÷ (1.45 − 0.6·range) so the
  edges still blur. Depth: a dead zone of ±range in inverse depth round the focus (`dofCocW`: blur ∝ |Δw| − range), e.g. 0.3 = sharp
  from 0.77× to 1.43× the subject's distance. 0 = the old look; looks saved before it get 0.3. Stills only (DOF_TEST, DOF_SHOWDEPTH,
  the user's Centre look).
  **Seams fix** (same day, user: "straight lines … cuts between the blurry and the sharp bits"): in Depth focus the spill `m` flipped
  0 → 1 within 2-3 rows on surfaces whose blur grows ~1 px per px (a street running away from a low camera: every pixel is just
  reached by the rims of the discs below it) → a straight cut from the full-res sharp picture to the gathered blur. Now a nearer tap
  counts towards `m` by smoothstep(0, max(2, 0.25·ct), ct − rad) (only fully where its disc reaches well past the pixel). Also: tap
  weights × R²/ct² (`dofRing`'s `R2`: a tap's light is spread over its own disc), so spill and the near-focus blend no longer depend
  on the tile's reach R, and the level choice (half / quarter / eighth) uses R interpolated between tile centres (`linClamp`) in both
  the gather and the combine (was nearest: switched at 16 px tile edges). Centre focus has no tiles (radial ramp: no straight seams).
  Left: a soft edge where a nearer strip (a pilaster) meets the wall inside heavy blur (old and new alike). Stills only.
- **Landscape global illumination** (2026-11-22, user: "computational incredible GI … setting to turn it on and intensity, under
  camera", inspired by jacktollenaar.top/articles/split-rc.html). Settings `landGI` (toggle) + `landGIAmount` (0…3, node param
  "GI intensity"), in the Mode group since 2026-12-03 (was Camera), shown only in Landscape; part of the look (not kept across presets). Forest: `ForestInput.gi`;
  City: `CityU.cfg4.y`. Code: `Metal/LandGI.swift` (Swift class + MSL core `landGICoreSource`, pasted into the Forest's and the
  City's libraries at `//@GI_CORE@`), `Metal/ForestGI.swift`, `Metal/CityGI.swift` (each scene's ray kernel).
  - **Split radiance cascades, world space, sparse:** probes only where pixels see surfaces, in a bucketed hash table per cascade
    (8 slots per bucket, 2 slots per probe; probe index via a free list; freed after 30 frames unseen). Clipmap LOD: level L =
    cells of 0.25·2^L m, used within ±28 cells of the camera (±14 vertically), so probes are ~70-130 px on screen; 9 levels.
    Cascades 0…3: cell ×2, octahedral bins 4², 8², 16², 32², interval ×4 (cascade 0 = 1.6 cells). Capacities 32k / 8k / 2k / 512
    probes (512k bins each; ~5.5k / 1.2k / 350 / 125 used in a typical Forest frame — 8k was too few: it filled up).
  - One ray per 6 × 6 pixels (City 8 × 8), jittered, cosine around the depth-reconstructed normal (Forest) / the hit normal
    (City). The ray is **split** over the intervals: per interval its radiance relative to entering it, its transmittance and its
    entry weight go into the bin of its direction in the pixel's cell's probe at that cascade (fixed-point uint atomics ×4096);
    a ray that ended stops depositing. Merge top-down: own + T × the 4 finer parent bins, trilinear over 8 parent probes (missing
    skipped); top cascade → `giEnv` fallback colours. History = the deposits decay ×0.82 in the merge (never cleared).
  - Bake: cascade 0 → L1 SH (E/π = a + ⅔ b·n per colour) into 4 rgba16Float 3D textures 64 × 32 × (64 · 9 levels, z stacked,
    toroidal), weight in g0.a (trilinear renormalises over missing probes; the shaders fade from the old ambient by it). A 5th
    texture holds the **fireflies'** light (point lights, 5 m reach, `misc.z` strength 3): kept apart so the shaders add it after
    the night grade (`tonemap(c, U, extra)`), otherwise it turned grey. Shaders read last frame's bake.
  - Forest world for the rays: `giForestTrees` (the trees of ±512 m, same placement as forestScatter, not culled) →
    `giForestField` (512² × 2 m: ground height + canopy as a volume: bottom, top, leaf density 0.55 spruce / 0.05 + 0.45·foliage
    broadleaf, leaf colour with the season, Band light glow), rebuilt every 3rd frame. March: height field + canopy (in-scattered
    leaf light with shadow map + sky above, density skipped for the first 0.5 m: "crowns have gaps"), river = sky mirror, ground hits
    shaded with sun × shadow map + last frame's GI (multi-bounce). Forest GI → ambient scale 0.5 (matches the old `ambient()`).
    Trees sample GI **per vertex** (`TreeOut.amb/.fly`), terrain / grass / rocks per fragment.
  - City rays: `trace()` through the lot grid, hit shaded like cityReflShade (cheap lighting, fp × 6 = window averages) + haze.
    Replaces the street-glow / haze bounce stand-ins (cityFrag buildings, `ground(…, gi)`); spill stays. Scale 2.2 (keeps the old
    brightness: luma 74.6 off vs 66.4 at 1.0).
  - **Performance lessons** (harness 3600×2250, scale 0.5): Forest ~+4-5 ms (11-13 → 17-18), City ~+3-5 (36-37 → 40-41).
    (1) Forest GI is encoded at the **start of the next frame's command buffer** (`GIPending` / `encodeGITail`): it reads that
    frame's resolved depth + shadow map. (2) Deposits are summed per SIMD group (`giSplatSimd`: simd_sum per distinct bin) and the
    probe look-up is done once per distinct cell per SIMD group; plain (non-atomic) loads for the bucket scan. (3) Merge / bake
    run only over the live probes (list + indirect dispatch from `giMaintain` / `giArgs`). (4) Clearing the whole clipmap each
    frame cost ~2.4 ms: only last frame's baked texels are zeroed (`giUnbake`). (5) Everything in one compute encoder. The
    profiler's per-pass sums under-report the cost; compare `AUDIOWATCH_PERF` rm medians of alternating runs (run noise ±1 ms).
  - Debug: `AUDIOWATCH_GI_DEBUG=1` (GI light only, on grey; both scenes), `AUDIOWATCH_GI_FLY=n`, `AUDIOWATCH_FOREST_SKIP=` also
    `gimaint, gifield, gitrace, giresolve, gisample`; TRACE prints `LANDGI probes=` (used per cascade) and `FORESTGI flies=`.
    Forest / City replay dumps keep GI on/off live (A/B stills). Seen in stills only (day, sunset/autumn, night + fireflies, City,
    the user's own settings) and one 4-frame moving sequence; flicker over time / live feel not checked. Not done: the ForestGPU
    keeps its GI memory (~100 MB) while the City scene is shown; a probe smaller than ~70 px doesn't exist (no contact shadows:
    the meshes' own AO does that).
- **Drum hits** (2026-11-23, user: kick / snare detection "not working well"). The old `Onsets` (CanvasViz) was spectral flux per
  *picture frame* on the gain-scaled display bands (`analyzer.bands`, clamped at 1.5) with a fixed +0.015 threshold: frame-rate and
  Gain dependent (the user's Gain 0.2 found 5 % of the snares in real mixes), and bands-only rules fired kicks on bass notes and hats,
  snares on hats. Now `DrumDetector` runs on every 256-sample chunk: 6 bands/octave from 2048/1024/512-sample FFTs, log energy with a
  floor 50 dB under the running mix level, SuperFlux-style rise (max filter over neighbouring bands, a quarter window back) →
  features [band over its 1 s average, rise t / t−1 / t−2, band vs mix level] (5 × 54) → 3 small nets (32 ReLU, sigmoid ×3, averaged)
  → per drum and **sensitivity level** (5; thresholds `baseThreshold` 0.82 / 0.7 / 0.65 + `levelOffset`) fire on the crossing, refractory
  90 / 70 / 50 ms. Strength = band loudness (time-domain filters: < 150 Hz, 1–8 kHz, > 6 kHz; last 3 hops) in dB against the drum's
  recent hits (usual = 0.65, ±20 dB → 0…1). `Analyzer` keeps numbered `DrumEvent`s (`drumSeq`, `drumHits(after:level:maxAge:)`,
  0.25 s max age so paused consumers don't get a burst); every `Onsets` / the node runtime reads them with its own cursor, so all modes
  share one detector. Drum hit node: new field `sens` (Very low … Very high, default Normal). TRACE prints `DRUM kick strength= levels=`.
  Lessons (measured, `Tools/DrumTraining`): the band-vs-mix-level input was the biggest single gain (hats no longer read as kicks in
  sparse loops); the −50 dB relative floor next; more bands per octave, logistic regression and tuning adaptive thresholds didn't help;
  training on many synthetic tracks overfit to the synth (8 of 60 was the sweet spot); IDMT is CC BY-NC-ND → test only. Results in the
  DrumDetector header (unseen music: kick F 0.90, snare 0.71, hats 0.89 vs 0.64 / 0.37 / 0.75). Kicks show ~12 ms after the onset
  (median; the old one ~10 ms). Clicky broadband techno kicks are the known gap (IDMT TechnoDrum01_06/07/09: missed).
  Licence note: the nets are trained on MDB Drums (CC BY-NC-SA 4.0); attribution is in DrumModel.swift. Checked in the harness,
  in app traces (WAV) and a nodes-panel still; not felt live with real music yet.
- **Dreamcast** (`VizMode.dreamcast`, 2026-11-25, user: "up to 10 layers of moving/animated graphics based on the screenshots in
  `_input/dreamcast`", general settings only CRT style / Warp / Resolution). Everything is drawn **procedurally in our own designs**
  (the screenshots are real games: genre reference only — no game art, names or characters). Files: `DreamcastLayers.swift` (model:
  `DCKind` 16 kinds with fixed `shaderIndex` + style lists, `DCLayer` with tolerant decoding, `DCScene` = ready-made stacks, the
  first is the default), `DreamcastPanel.swift` (Layers group: add / scenes menu / per-layer cards, top of the list = front; the saved
  array `dcLayers` is bottom-first), `Visualizers/DreamcastViz.swift` (16 relative band levels like the City, bass / mid / treble,
  loudness, drum pulses, equalizer caps, per-layer clocks = Speed × (1 − Music + Music·(0.2 + 1.6·drive)), HUD text layout),
  `Metal/DreamcastGPU.swift` + `Metal/DreamcastShaders.swift` (own library). Goes through the off-screen (rm) route at a fixed scale 1:
  `dcLayersFrag` draws the stack at `dcRes` lines (front-to-back, early out when opaque, RGB555 + Bayer dither) into a small
  rgba8 texture, `dcCrtFrag` warps (barrel) and shows it full size (sharp-bilinear pixels, or gaussian scanline beams, aperture
  grille, halation, vignette, noise). Layer coords: y up, screen y ±0.5, horizon y = 0; X/Y are half-screens. HUD text = `DCTextItem`s
  (16 chars, 5×7 font generated from `DreamcastFont.glyphs` into the MSL at `//@FONT@`); text corners are snapped to console pixels
  (pixel centres on the glyph cell edges garbled centred text). Trails and the post Scanlines are off in this mode, Glow × 0.3.
  Cost at 6016×3334: ~3 ms GPU at 240 lines, ~6.7 at 720. Seen in stills / a 4-frame sequence only (all kinds + styles, the user's
  settings); the Layers UI only in an off-screen sidebar still (cards folded), not clicked live. No built-in preset uses it yet.
  **Consoles + eras** (same day, user: "range through oldschool stuff like atari dreamcast sega drive nintendo"): `dcConsole`
  (`DCConsole`: Atari 2600 / NES / Game Boy / Mega Drive / SNES / Dreamcast; picking one sets `dcRes` to its lines) = the colour
  quantisation at the end of `dcLayersFrag` (`consoleColour`: 2600 = 16 hues × 8 lumas via YIQ, no dither; NES = nearest of the
  54-colour 2C02 table `DreamcastNESPalette`; GB = 4 greens; MD = 3 bits/channel + Bayer; SNES 5 bits; DC RGB565) and the 2600's
  2:1 wide pixels (`pixelAspect` → texture width ÷ 2, `outp.z`; HUD font pixel = max(1/240, pxA/H)). Layer kinds have an `era`
  (Add / Type menus grouped by it; enum case order = menu order, `shaderIndex` fixed). New kinds 16–21: Alien formation, Brick
  breaker, Platformer, Raster bars, Sine scroller (`DCLayer.text`, text field sets `app.textEditing`), Demo effect (plasma / tunnel
  / rotozoom). Our own 8×8 2-bit sprites in `DreamcastSprites` (generated into `dcSpr`). The little games keep CPU state per layer
  (`Aliens`, `Breaker`, `Runner` in DreamcastViz) passed in `DCL.d` (uint4) / `DCL.e`; their geometry constants are duplicated
  on CPU and GPU (keep equal). Scenes carry a console. Rainbow (not palette) for raster bars / scroller letters. MSL gotcha: `half`
  is a type — a variable named `half` broke the whole library (all-black frame). Stills only.
  **Transparency + 3D** (same day): the layer pass writes premultiplied colour + alpha (uncovered = transparent; console colours are
  applied to the un-premultiplied colour), the CRT pass keeps alpha (outside the screen = transparent), and with `mediaKal.z = 1`
  the composite shows soundwatch's background where the alpha is low. `dcCrtFrag` ray-casts the screen as a surface in 3D: the
  orbit camera (`rc.camera` rotation rows in `DCU.cam`, zoom / pan in `DCU.view`), camera at distance 3, at rest exactly the flat
  full-window picture; Warp bulges the surface towards the viewer (0.4·warp, `dcSurf`, 6 fixed-point steps) + a glass sheen, and
  still adds the image barrel (× 0.9). Console pixels per output pixel come from derivatives (scanlines / sharp edges follow the
  turned screen). The back shows the picture at 45 %. The UI calls the ready-made stacks "Presets" (`DCScene` in code).
- **Dreamcast screen size** (2026-11-25, user): `dcWidth` / `dcHeight` (0.1…1, share of the window; node params). Sent as
  `DCU.outp.w` / `DCU.view.w`; the low-res texture's width and the HUD layout follow the screen's own aspect, `dcCrtFrag` uses
  `ext` = half extents (x ±asp·w, y ±h) for the surface, the warp, the edge and the sheen. A very narrow screen makes the HUD's
  top line overlap (it's laid out for wide screens). Stills only.
- **Anime** (`VizMode.anime`, 2026-11-25, user: "new mode, similar to Dreamcast, but with anime", references in `_input/anime`
  (real shows: genre/look reference only — every layer is our own procedural design, no show's characters, mecha or ships)).
  Shares Dreamcast's layer system: `DCLayer` / `DCKind` (anime kinds `an*`, eras `animeSky … animeSpace`, `DCEra.mode` picks
  the mode's kinds), saved in `anLayers`; `DCScene.anime` = ready-made stacks (no console; `DCScene.console` is optional now);
  `DreamcastLayersSection(mode:)` serves both (Depth slider only in Anime). `DCLayer.depth` = parallax (0 = fixed on screen, no
  camera at all; 1 = the subject; > 1 in front), default `DCKind.defaultDepth`. Layer nodes: `VizSettings.layersKeyPath` /
  `modeLayers` / `nodeLayers` (Dreamcast's or Anime's stack), `LayerParam.of(mode)` (Depth anime-only); `dropOrphanLayerNodes`
  keeps nodes of either stack. Files: `Visualizers/AnimeViz.swift` (music, wind, clocks, one-shots, camera, impact frames),
  `Metal/AnimeGPU.swift`, `Metal/AnimeShaders.swift` (own library; `ANU` ↔ `ANUniforms`, `ANL` ↔ `ANLayerUniforms`).
  - GPU: `anLayersFrag` at `anRes` lines (default 720; rgba16Float, mipmapped) → `anPostFrag` full size: 5-tap Catmull-Rom
    upscale, Film look (diffusion glow from mips 3 / 5, grain, gate weave per drawing, faded warm blacks, corner fringe,
    vignette), impact frames (ink / inverted / red, radial lines), letterbox. Layer functions return premultiplied colour;
    alpha 0 + rgb = added light (glows, stars, flares).
  - Camera (`AnimeCamera`: Still / Pan / Drift / Push in / Tilt up, `anCamSpeed`, music pushes it): per layer
    `zoom / (1 − push·depth)` and `cam.xy · depth`; the endless pan (`cam2.w`) moves only `DCKind.repeatsSideways` scenery
    (`L.f.w = 1`) so one-off objects (figure, sun, aura …) never leave the frame. Ground kinds (Meadow, Sea / Night lake) do
    their own perspective from `pg` + `panX` (camera height H = 0.25). The shot's zoom / pan are sliders (`anZoom` 0.1…3, `anPanX`,
    `anPanY`; were mouse drag / scroll until 2026-11-26).
  - **Layers as cards in 3D** (2026-11-26, user: mouse = the usual camera moving in space, "each layer is a plane … 3D layer
    spacing"): `anLayersFrag` ray-casts every layer as its own plane, z = gap × (index − middle) (front of the list nearest),
    `anSpacing` × 0.4 = gap (capped so the front card stays ≥ 0.4·D in front of the camera), orbit camera at D = 3 like
    Dreamcast's screen (`ANU.rot[3]` / `view` = zoom, pan, gap; appended at the end of ANU / ANUniforms). Each card is scaled
    by (D − z) / D, so head-on it covers exactly the window: at rest any spacing gives the flat picture (90 dB A/B). Cards are
    clipped to the window rectangle (antialiased by the pixel footprint `fq`, which also replaces `c.px`); order along the ray
    flips when seen from behind. Letterbox now crops the cards (the bars show the window background, no longer drawn black);
    impact frames, light leaks, dust and scratches only cover the cards (`cv` in `anPostFrag`). Vignette / grain / weave stay
    screen-space (the lens). Stills only (head-on, turned, from behind, letterbox, forced impact); dragging live not tried.
    `anCuts`: new framing (zoom / offset / Dutch roll) every 32 … 4 beats (by time without beats). Shake (`anShake`, kicks + bass →
    shake and zoom punch) was removed 2026-11-26 at the user's request (`cam2.yz` unused). `anImpact`: kick / snare above 0.9 − 0.55·amount, cooldown 3 − 2.6·amount s, ~0.1 s.
  - `anFrames` (Smooth / On twos / On threes): the layers' clocks, music uniforms and one-shot ages are held between drawings
    (`held` in AnimeViz); camera, shake and post stay smooth. Redrawn effects (speed lines, lightning) use `c.seed`.
  - One-shots (`Shots`): Slashes (3 at once, on kicks / snares × Music, else every 1 + 2.5·Music s), Impact burst (kicks /
    snares), shooting stars (hats / snares). Ages × layer Speed.
  - Cost at the user's window (6016×3334, 720 lines): anime pass 8–9.5 ms (post ~3.5 of it), whole frame ~15 ms; at 1080
    lines it was ~18 ms. Mountains shade faces only near the ridge, cloud cells are skipped by a bound (> 0.02 away).
  - Debug: `AUDIOWATCH_ANIME_SCENE=<preset name>` shows a ready-made stack instead of the saved layers (never saved).
  - Seen in stills and one 16-frame sequence only (all 11 presets, the user's own settings): slashes, impact frames, shake
    and speed-line redraws confirmed frame to frame; the synthetic test kick is barely detected (snares drive most of it).
    The live feel, the Layers UI clicks and the on-twos look in motion were not checked. Aura flames are the weakest layer.
  - **2026-11-26 round** (user): presets Angel descent / Space cowboy / Snow town removed; Shrine dusk + City pop added.
    **Silhouettes** rebuilt (were boxes): tapered capsules (`sdCapT`), ellipses, curved tapered strands (`sdStrand`, quadratic
    Bézier in 6 capsules, bbox early-out), joints by `sdLimb`, blended with `smin`. `sdPerson(look 0 coat+spiky hair, 1 skirt+long
    hair, 2 hakama+kimono sleeves+ponytail, 3 hooded cloak; hand positions; scarf)` is shared by 7 of the 10 styles (Lone figure,
    Giant robot, Figure on a cliff, Swordsman, Girl with umbrella, Two figures, Cat on a wall, Hooded wanderer, Lone tree, Shrine
    gate). Figures are seen from behind, wind towards +x. Rim light = a thin line where the outline faces the light (gradient by
    two extra taps, only in the rim band, from **one** `silShape` call site in a loop). Lessons: an inner second tone made them look
    embossed/rubbery; anything thick at shoulder height reads as an arm (the scarf is two thin tapering ribbons from the neck);
    regular lobes on the tree's clumps looked like flowers, noise holes like donuts. Cost: any layer ~1 ms at the user's size,
    a normal-size silhouette ~+2 on top, a 2.5× figure ~+6 (∝ its bbox area).
    **Impact look** (`anImpactLook`, `AnimeImpactLook`: Rotate or one of 6; `post.w` = look index): B&W negative flickering
    every 2 frames, ink + radial lines, red ink, colour negative with a split, pencil sketch (edges + hatching), screentone
    dots. Rotate steps 1–2 looks on per hit. `AUDIOWATCH_ANIME_IMPACT=<0…5>` forces one on every frame.
    **Old anime** (`anRetro`, `outp.w`, in `anPostFrag`): SD softness (mip towards 480 lines), luminance posterised into 5 cel
    bands, one-sided ink lines (max neighbour luma − own, so bright windows/lights stay whole; a two-sided gradient made halos)
    that boil per drawing, faded plum shadows / warm highlights, paper texture, red halation, flicker, warm light leaks sweeping
    diagonally every few 7 s slots, dust, scratches. Inspired by the user's clip `_input/anime/Screen Recording 2026-11-26…mov`
    (80s/90s city-pop night car scene). The post pass now scales over-bright colours by their max channel instead of clipping.
    The green ring round the Red sun in the user's runs comes from their own saved colour settings (clean runs: orange).
    **Japanese titles** layer (`DCKind.anTitle`, shader 20, era Action, depth 0): `DCLayer.text` = lines split by "/" (default
    `AnimeTitles.defaultText`: the user's 8 titles in Japanese; "Shadows of the Demon Realm" isn't a known show, translated as
    魔界の影). `Metal/AnimeTitles.swift` draws each character with CoreText (Hiragino Mincho W6 → r, Hiragino Sans W8 → g) into
    128 px cells, 16 per row, a row per line, max 24 rows, and turns it into a signed distance (Felzenszwalb EDT, spread 12 px,
    rg8). Built on a background queue when the lines change (`AnimeGPU.updateTitles`); until ready the layers get e.x = −1.
    Each layer's lines are a contiguous block of rows. Styles: Vertical title (Mincho, stamped in per character, red rule, seal;
    ー etc. turned 90° and small kana shifted by bit masks from `AnimeTitles.masks`), Title card (Sans, wipe + rules), Ticker
    (all lines end to end; `x0` kept on the CPU, line lengths − 1 packed 4 bits × 6 per float in f.x/f.y, up to 12 lines),
    Giant kanji (one character of the line, next on every beat). Next line: on a beat after (2.5 + 9·(1 − Music)) / Speed s.
    Titles are drawn in plain system fonts, never the shows' logos. Stills only (also a 3-frame ticker sequence).
- **Node editor selection** (2026-11-25, user): dragging on the grid = rubber-band selection (⇧ adds), click a card = select it,
  ⇧-click toggles; dragging a header moves the whole selection (`moving.ids`), ⌫ deletes all selected. Panning is only two-finger
  scroll / the wheel now. Not clicked live (no clicks from the terminal).
- **Node editor panning** (2026-12-01, user: scrolling the node editor "super laggy" and it "stops/lags the visual"). The pan was
  `@State` on `NodeEditorView`: every scroll event re-ran the whole editor body and every card (main thread 100 %, 37-46 ms passes,
  light mode 75 → 23 fps while panning, Landscape 26 → 21). Now: the pan lives in `NodePan` (@Observable, not view state); only
  `NodeGridDots`, `NodeWires` and `NodePanLayer` (`content.geometryGroup().offset(pan)`) read it; cards and ports are placed in
  **graph** coordinates inside that layer (gesture locations stay in the "canvas" = editor space; `view()` / `pan` are for
  gestures and actions only — **never read `pan` in `body`**). Also: `.geometryGroup()` (the moved subtree's geometry no longer
  dirties every child), card `.shadow` → two static rounded rects (a real shadow made the window server re-render every card, which
  delayed drawables: the renderer then sat in `nextDrawable` half the time), the grid Canvas is drawn once a step larger and only
  offset, ScrubField has no GeometryReader (it re-ran on every move: its proxy follows the global position), the 2 × N
  `TimelineView`s (live value + meter) are one 30 Hz timer (`NodeLiveStore`) setting per-node `NodeLiveItem`s only when they change,
  and the hover point is `@ObservationIgnored`. Result (harness, user's 13-node patch): light mode 19-24 → 94-120 fps while panning,
  passes ~6 ms; Landscape holds the UI throttle's 30 fps. Left: per step, SwiftUI still updates the moved display-list items and
  the native pop-up buttons' tracking areas (~3-5 ms).
  **Drags** (2026-12-02, user: same lag for the rubber band, moving nodes, node sliders): each re-ran the whole editor and
  every card per mouse move (~27 of 120 steps/s applied, 30 fps, 35-40 ms passes; wire drags too). Now: `NodeDrag`
  (@Observable: `moving`, `marquee` rect, `wire`) is read only by `NodeWires`, `NodeMarquee` and per-node `NodeMoveLayer`s
  (offset of a dragged card / its ports, `geometryGroup`); the selection lives in `NodeItems` (per-node `NodeItem.selected`,
  set only when it flips; only `NodeSelectBorder` reads it); the editor body reads `store.v.nodeLayout` (graph **without field
  values**), cards are `Equatable` on that node (`.equatable()`, closures ignored) and each `NodeFieldRow` binds with
  `store.binding(\.[nodeValue: id, field: key])` (per-node-per-field tracking key; `NodeCardTitle` reads lo / hi / drum the
  same way). The sidebar's `NodeAddButton` reads `store.v[\.[nodeDrives: param]]` (it read `store.v.nodes`: every node edit
  redrew all its buttons). Rule: **in the editor's views never read `store.v.nodes` in a body** (use `graphNow` in actions).
  Result (harness, light mode): all four drags 30 → 120 fps, every step applied, passes ≤ 6-10 ms; user's Landscape 30-33 →
  ~54 fps (GPU-bound). `AUDIOWATCH_NODEDRAG=<s>,<move|marquee|scrub|wire|drop>` drives one through the same functions the
  gestures call (`NodeEditorView.debugDrags`; `drop` = move the first node 150 pt once), printing `MAINBUSY` / `DRAGSTEPS`;
  works with `AUDIOWATCH_NODES_SNAPSHOT` (a live off-screen window, so incremental updates show). `AUDIOWATCH_NODEPAN=<s>` opens the Nodes panel and pans every editor at 120 Hz from s seconds
  (`NodeEditorView.debugPans`), printing `MAINBUSY` and `PANSTEPS` (steps applied per second); `=closed` = meter only, panel
  closed; with `AUDIOWATCH_NODES_SNAPSHOT` it snapshots a panned editor. Real trackpad scrolling / mouse drags not tried (no input from here).
- **LFO sync** (2026-11-25): LFO fields `sync` (Free / Music tempo) + `beats` (index into `NodeKind.lfoBeats`, ¼ beat … 8 bars; a bar
  = 4 beats from wherever the tracker started, no downbeats). Synced: runs at the tracked BPM and is pulled onto
  `Analyzer.beatClock` (continuous tracker position at the lookahead; jumps > 0.2 cycle taken at once). Checked with a 124 BPM WAV:
  phase = beat fraction within ~0.01.
- **Layer nodes** (2026-11-25, user): `NodeKind.layer` (Output → Layer ▸ layer ▸ value; menu disabled outside `VizMode.hasLayers`,
  only Dreamcast). `GraphNode.layer` = `DCLayer.id`, `target` = `LayerParam` id (opacity, x, y, scale, rotation, hue, speed, react).
  Runtime applies them to `s.dcLayers` only in modes with layers. Inactive (other mode or layer gone, `LayerNodes.active`):
  card at 50 %, controls / input port / Duplicate locked, value "–"; it can still be moved or deleted. Removing a layer or loading
  a Layers preset calls `dropOrphanLayerNodes()` (its nodes and wires go). Checked in off-screen stills.
- **Layers** (2026-12-03, all 4 steps of the agreed plan; design in memory `layer-tabs-design`): layer 1 = `VizSettings`
  itself, layers 2…5 = `s.layers: [VizLayer]` (own look `s` + space / blend / opacity / x / y / z / rotate / turn / tilt (°) /
  scale / hidden + effects; tolerant decode merges the look like saved settings). Every layer renders its whole scene into its own targets, then
  `layerStackFrag` (one full-screen pass, ≤ 4 overlay textures) blends them over layer 1 before DOF / bloom / composite.
  Coverage = alpha for `Renderer.coverageKinds` (solid-surface modes), else max(r,g,b). Glow per layer: `layerGlowFrag` builds a
  ¼-res bloom source weighted by each layer's glow. Shared settings = `VizSettings.globalFields` (audio analysis, nodes, DOF,
  distortion, post, media, window, preset loop, always overwrite): `settings(for:)` copies them from layer 1 into each layer.
  - Renderer: per-layer GPU state lives in `LayerGPUState` (scenes, rm pass + adaptive scale, splat, heavy GPU renderers,
    FrameBuilder); the old stored properties forward to `L` (the layer being built / encoded). `encodeLayer` (nested in `draw`)
    is the old per-frame scene encoding; DOF depth is layer 1's only. ~2 × 160 MB of targets per overlay at the user's window.
  - Engine / camera: `VizEngine.visualizer(for:layer:)` / `context(for:…)` (own visualizer state + colour clock per layer id);
    `Camera` keyed by (layer id?, mode); `camera.active` (set per frame from `store.activeLayer`) gets the canvas drag.
  - UI (`LayerTabs.swift`): tabs under Presets (`store.activeLayer`, not saved; context menu Hide / Duplicate / Move / Delete),
    "Blend & position" group on tabs 2+. **Panel routing:** `store.v.x` / `store.b.x` go through `store.routed(kp)` →
    `\.[layerLook: i].x` on overlay tabs, except `VizSettings.unroutedKeys` (globals, node views); `store.v[kp]` with an explicit
    key path is **not** routed (node editor, layer-1-only reads like the HUD camera: use `store.v[\.mode]` for layer 1's mode).
    Groups below the "All layers" line are global (Camera = DOF only; GI moved into Mode; new Audio group). Node buttons are
    hidden on overlay tabs for per-layer params (nodes drive layer 1 + globals only). The HUD mode bar / 1–8 keys change the
    active tab's mode. Presets carry layers (part of VizSettings) + each overlay's camera (`AudioViz.presetLayerCameras.v1`).
  - **Effects on layers below** (step 2, same day; `VizLayer.distort` / `distortSoft` / `mask` / `maskInvert` / `tint`, group
    "Effects on layers below" in LayerTabs.swift; `isVisible` = drawn if opacity *or* any effect > 0). `stackEval` (Shaders.swift
    end) walks the overlays top-down to find where each layer is read (each Distort moves the read point of everything below it),
    then composites bottom-up applying mask (× coverage, or 1 − coverage) and tint (luminance × the layer's normalised colour)
    to the accumulated picture before blending the layer itself; the glow source runs the same chain. Distort: per distorting
    layer, once a frame, box4 → ¼ copy → box4 → 1/16 copy → `layerBendFrag` = slope field (rg16Float, ¼ size, layer frame;
    8 taps on a ring of radius Softness, height = 1 − e^(−5·luma) so thin lines count) → the stack reads one texel. Measuring
    the slope per pixel in the stack pass cost +8.5 ms at 3600×2250; the field costs +1.5–3 ms (with mask + tint).
  - **Shared space** (steps 3–4, same day; `VizLayer.space` .shared (new layers) / .overlay (layers saved without the key),
    `z` / `turn` / `tilt`): no mode is changed. `Renderer.sharedCamera` draws the layer with layer 1's (shown, node-modulated)
    camera moved to its place: position (x, y = window widths / heights, z = heights towards the viewer) turned by the orbit,
    projected with the flat modes' perspective (P = 2.5 × short side) → pan offset, zoom × Size × k, yaw / pitch + Turn / Tilt;
    k also scales its inverse depths. Layer 1 and shared layers keep real depth targets (`LayerJob.keepDepth`; `depthTargets`
    is per layer now); the stack shader turns each into inverse depth in the shared world (`sharedW()`, from the depth
    target + `StackDepthU` P / scene uniforms per layer; nothing written: 3D modes = their place, flat modes = their scene
    plane; until 2026-12-05 a separate r16Float pass per layer, `layerDepthFrag`). In `stackEval` a shared layer is drawn fully where it is
    nearer than the shared content so far (`wAcc`), else only through that content's gaps (× (1 − covAcc)); 2D overlays
    don't touch wAcc. With Depth focus the stack also writes the combined depth (`layerStackDepthFrag`) and DOF reads it.
    Canvas drag on a shared tab turns the shared camera. Every mode works as a shared layer (step 4's "greyed until
    supported" wasn't needed); worlds ignore pan, so their X / Y do little. Checked in stills: Sphere / Orbs in front of and
    behind each other, Orbs over the Forest valley and hidden behind its near bank, the user's look + DOF depth.
    `AUDIOWATCH_SHADER_DEFS=STACK_SHOWDEPTH` shows layer 1's (red) and layer 2's (green) inverse depth × 0.5.
  - **Mode gallery** used `.preferredColorScheme(.light)`, which can switch the whole main window (the sidebar went light,
    seen after switching layer tabs): now `WindowAppearance(.aqua)` sets only the popover's window. Not clicked live.
  - Debug: `AUDIOWATCH_SETTINGS='{"layers":[{"s":{"mode":"halo"},"blend":"add","scale":0.5}]}'`; `AUDIOWATCH_LAYER_TAB=<n>`
    opens tab n 1 s into a sidebar snapshot. Single-layer frames A/B'd against the pre-layers build (identical within run noise).
    Seen in stills and sidebar snapshots only: tab clicks, context menu, dragging an overlay's camera not tried live.
- **Harness caution:** never `pkill -f MacOS/soundwatch` (it also kills the user's running app); kill the PID you started.
- **Updater** (`Updater.swift`): on launch (3 s in, at most every 20 h; never in `AUDIOWATCH_*` runs) or *Check for Updates…*
  reads GitHub `releases/latest`, compares `tag_name` (minus `v`) with CFBundleShortVersionString, asks (Install / Later / Skip),
  downloads the `soundwatch*.zip` asset, unzips next to the app, checks bundle id + version + `codesign --verify` (and, when the
  running app isn't ad-hoc, that the new one meets its designated requirement), swaps the bundles, quits; a detached `sh` waits
  for the pid, `open`s the new app and deletes the old copy. Presets live in UserDefaults, so they survive. Translocated /
  read-only locations → opens the release page instead. Headless test: copy the app, lower its version, re-sign,
  `AUDIOWATCH_UPDATE_SELFTEST=1 <copy>/Contents/MacOS/soundwatch` (runs the whole pipeline on the copy, no relaunch).
  **Release tag must be `v<CFBundleShortVersionString>`** and the zip must be attached, or the updater can't install it.
- **Anti-aliasing** (`antialias`, Window group, default on, kept across presets / Reset look): 4× MSAA for frames with shaded triangles
  (before: always); the raymarched modes' adaptive scale may go up to 1.5 (supersampling, reduced by `copyFrag`) when the budget allows,
  else max 1. Lines/dots are soft in their own shaders; the other scene pipelines have no 4× variants, so don't widen the MSAA condition.
- **Signing:** `build.sh` signs with the keychain identity "soundwatch self-signed" (`Resources/make_signing_cert.sh`, one-time,
  needs the user's password to trust it) or `SOUNDWATCH_SIGN_ID`, else ad-hoc. Ad-hoc = new identity every build = macOS asks
  for the audio permission again after each update. codesign refuses an untrusted self-signed cert ("item could not be found").
- Commit only when the user asks. Commit messages so far are short ("update").

## Where things stand (2026-11-12)

Everything up to here is committed on `master` (user commits "killer", "update"). Release prep is done: `./release.sh` makes
`build/soundwatch-<version>.zip` (~13 MB, mostly the 4 env maps); the user creates the GitHub release themselves (`gh` is logged in,
but only run `gh release create` when asked).

Done in the 2026-11-11/12 sessions: README (screenshot, download button, Buy Me a Coffee), app icon (`make_icon.swift`), universal
build, corner buttons + intro overlay, 15 built-in presets (fresh install starts on Acid Garden), foldable settings groups with
icons (all closed by default), creative controls (Colours morph, Intensity), film grain size, preset auto-loop on the beat,
Orbs mode (chrome metaballs), Chrome surface look (replaced "Shaded") with HDR environments, Blur, Turn and Tint.

Not yet confirmed by the user / possible next steps:
- Orbs motion and blurred inter-reflections were last changed after the user said they barely reacted; confirmed only in
  stills with the user's own settings (frames 0.25 s apart clearly differed). Grain at high Blur may need more rays.
- Auto-loop switches presets instantly (no crossfade); offered a blend if it feels abrupt.
- The user's own presets 018/019 (Desktop photos + node patches) were left out of the built-ins and not renamed.
- Diamond Movement responsiveness (~0.4 s glide); presets saving the camera view — never explicitly confirmed.
- Ideas (nothing agreed): a light "paper" background mode, text layer, several media layers, MIDI/OSC input nodes,
  recording/exporting the output.

## 2026-11-14/15 session (uncommitted at the time of writing; the last commits are "real metaballs", "fluids", "good")

- Real Metaballs rebuilt as the GPU fluid (`FerroGPU`, above): magnets on a sphere, Centre pull, Bursts (strength + threshold),
  surface-tension/smoothness pass, at rest a perfect sphere. User reactions: "quite sick", bursts "sick"; the cymatics fix confirmed live.
- Oscilloscope Time window now 1…300 ms (was 5…300; also the node range).
- Cymatics diagonal fixed (see Cymatics modes). Vectorscope "only one line": the code is fine with stereo input (tested with a 220/330 Hz
  L/R WAV); live L = R was not explained yet. Added the mono flag in the FPS overlay and the last-buffer tap read; waiting for the user
  to report whether the overlay says mono with stereo music.
- Anti-aliasing setting (Window group), see Conventions.
- Not done: no commit, no v1.3 release (only on request). Ideas left open: a round Chladni plate (real circles), less foamy bursts,
  Rosensweig spikes on the metaballs, per-substep sorting for more fluid speed.

## 2026-11-12 performance / quality / latency pass (uncommitted; checked in stills and timings only, not yet by the user's eye)

- Dots (Sphere dots, Cymatics/Flow points) are point sprites (`makeDot` / `dotFrag`, slim flat varyings); quads are only `hw + 0.5` px
  wide; Flow streaks use the slim `StreakOut`. The GPU cost of millions of primitives is the tiler, so keep per-vertex output tiny.
  A compute-shader splatter was tried and was slower (random atomic writes) - don't retry it. A fragment can't read `[[point_size]]`.
- Flow streak length is time-based (`d.streak` ∝ 1/dtScale): per-frame length made slow frames draw longer streaks → even slower frames.
- Glass / Diamond / Orbs render into `rmTex` at an adaptive scale (`Renderer.updateRaymarchScale`: own command buffer so the pass is timed
  alone, budget 3.3 ms for 120 fps else 9.5 ms [since 2026-11-25: frame time × 0.92 − the measured rest of the frame, see the
  11-24/25 pass], drops at once, rises slowly and not above a remembered ceiling - without the ceiling it
  hunted up and down every ~30 frames). `AUDIOWATCH_RMSCALE=0.5` pins it; PERF lines print `rm=` and `scale=`. Upsampled bicubic
  (`copyFrag`). Orbs and Diamond have antialiased silhouettes (no `fwidth` in Diamond: it made every pixel run the full trace).
  `ShaderModeU.p2.x` = target pixels per point.
- Bloom is a pyramid (`box4Frag` → `bloomDownFrag` → `bloomUpFrag` / `bloomTopFrag`); soft focus and streak start from the ¼-size copy.
  Composite dithers to 8 bit. Frames with shaded triangles use 4× MSAA (`*Pipe4`, `msaaTex`).
- Field: simulation and dot building run on all cores (points style) [since 2026-11-25 on the GPU: `fieldKernel`]. Caps raised: particles 8M, sphere 4M, field 1M, orbs 16.
- **Sound → picture delay** (measured from a hit entering the ring until the analysis shows half of it; the user's FFT is 16384):
  kick 157 → 27 ms, snare 44 → 20 ms, beat pulse 35 → 16 ms, buffering 17 → 6 ms. How:
  - `Analyzer` transient gain (only with Low latency on): each part of the spectrum is scaled by (band energy over the last few chunks) /
    (band energy as the FFT window weights it), for low / mid / high bands from the 256-sample chunks. Steady sounds: ratio 1.
    `AUDIOWATCH_NOGAIN=1` turns it off. `processColumns()` now runs before the FFT (the gains need the newest chunks).
  - **Never shrink the aggregate device's IO buffer.** 128 frames was tried: the aggregate wraps the real output device, so
    the speakers ran at 128 frames for every app and playback glitched (shipped in 1.1/1.2, removed). Analyzer margin = burst × 1.25 + 2 ms.
  - Renderer: 2 frames in flight (was 3) and the drawable is taken before the audio is analysed.
  - **A/V sync** (`Analyzer.update`): the tap hears audio before the speaker plays it (`AudioRing.outputLatency` = device + safety +
    stream latency + buffer; built-in MacBook Pro speakers 28 ms at a 512 buffer). The picture's own path is estimated as buffer
    margin + 8 ms analysis (Low latency; 35 ms without) + 1.5 smoothed frame intervals ≈ 26 ms, measured: a snare shows ~5 ms after
    it's read. Hold-back = max(0, outputLatency − own path) + the user's `avSync` (ms, slider in the Audio group, −30…+200, kept across
    presets / Reset look); total clamped ≥ −margin (can't show audio that hasn't arrived). Built-in speakers → auto ≈ 0, so the
    slider does the work there; Bluetooth → latency − 26 ms. The old rule (hold only above a fixed 45 ms) predated the latency pass.
    TRACE lines print `hold=` and `out=`. Untested on a real Bluetooth device; the user's preferred offset isn't known yet.
  - To measure: a WAV with a kick every second, `AUDIOWATCH_TRACE=1` prints `LEVEL written= readEnd= snare= bass= beats=` per frame.
- Snapshot runs draw from a timer, so the harness works with the screen locked (GPU times are then ~1.5× higher than on a live display).
- Not done: Glass per-pixel cost unchanged (only the adaptive scale helps it); Flow lines at 4M is still ~130 ms.

## 2026-11-15 session: released v1.3

Committed, pushed and released as v1.3 (`gh release create v1.3` with `build/soundwatch-1.3.zip`, at the user's request). In it: everything
from the 11-14/15 session plus: mode renamed Ferrofluid (Band slider removed, shuffled bands, up to 24 magnets, Fluid up to 5), double-click
reset on sliders and labels, preset stepping (← / →, chevrons), Nodes as a bottom panel, hints removed under the mode / warp / media controls,
Mode above Quick controls. `StickmenViz.swift.disabled` is a leftover of an undone session (doesn't compile: its `stick*` settings are gone).

## 2026-12-03: released v1.51 (Layers: up to 5 modes, shared 3D space / 2D overlay, effects on layers below, Audio group)

## 2026-11-26: released v1.49 (Anime mode, layers as 3D cards, shake removed, built-in presets = the user's whole list of 24)

`DefaultPresets.json` regenerated from the user's saved presets + cameras (sorted by name; `imgPath` / `mediaPath` / audio input
blanked; "Magnets with Fluid" had a Desktop image path). New built-ins: Shibuya Mountains (Anime), Dreamcast V2, Dreamcast Version 1.
Gold Loop has no saved camera. Existing installs only get the new names (seeding is once per name).

## 2026-11-25: released v1.48 (built-in City Wave + Live Forest replaced by the user's edits: Depth focus / Range / Blur noise)

## 2026-11-25: released v1.47 (DOF Range slider, DOF seam fix, the 11-24/25 performance pass)

## 2026-11-22: released v1.45 (Quick controls removed, Camera group after Mode, ? info popovers on every settings group, Forest rests in silence)

## 2026-11-17: released v1.41 (City at night: loudness-lit windows, Fly-bys, Reflection blur; versions now have two decimals — the updater compares parts as integers, so always 1.50, never 1.5)

## 2026-11-16 session: released v1.4 (at the user's request; checked in off-screen stills only, nothing clicked live)

- **Node ports follow a dragged card** (`ports` used the stored position while wires/cards used `node()` with the drag offset).
- **Node editor toolbar:** `+` menu (same list as right-click; drops in the middle of the visible grid) and **Add example patch…**
  (sheet `ExamplePatchDialog`; `ExamplePatch.all` in NodeGraph.swift, 5 patches; appended below the existing nodes, patch switched on,
  view panned to it). `AUDIOWATCH_NODES_EXAMPLES=1` with the nodes snapshot shows them.
- **Detach** (`app.settingsDetached` / `app.nodesDetached`, UserDefaults `AudioViz.settingsDetached` / `.nodesDetached`): the button at the
  top of the settings panel / in the nodes toolbar moves them into an `NSWindow` (`DetachedPanel.swift`, frame autosaved) and back.
  `ContentView.syncDetached` opens/closes the windows from the flags; `showSettings` / `showNodes` (S / N) still mean "visible", the red
  button hides. Detached windows stay open (floating) in overlay mode; closing the main window closes them. The intro's sidebar tip is
  hidden while the settings are detached.
- **Always overwrite** (first settings group, closed by default): `owOn` + `owRed/Green/Blue` + `owOpacity`, kept across presets / Reset
  look; applied render-time in `VizEngine.prepare` (`applyingOverwrite()`), so the look's own `bg*` values stay untouched. The Window
  group's Background / Opacity are greyed while it's on.
- **Input source** (`audioInput` = device UID, "" = system audio; `audioInputName`; kept across presets / Reset look; picker at the top of
  the Audio group since 2026-12-03, was Response): `SystemAudioTap.startInput` runs an IOProc directly on the input device (`AudioRing.write(_, first: true)` = first stream /
  first two channels; output latency 0). Needs the microphone permission (`NSMicrophoneUsageDescription`, `AVCaptureDevice.requestAccess`).
  A device-list listener restarts capture when the chosen input comes back and refreshes the picker (`AudioInputs.changed`).
  **Not tested with real input**: the terminal has no microphone permission, so only the device list and the UI were checked.
- The repo folder was moved (was `temp-work/audio-analyser`): a stale `.build` fails with "PCH was compiled with module cache path…"; delete `.build`.
- README: 2-column grid of preset GIFs (since v1.46: `docs/ember-phase|city-wave|acid-garden|green-chladni.gif`) + the demo video link.

## 2026-11-17 performance pass (uncommitted; A/B-verified with exact replays, not seen live)

Main lesson: **on this GPU the big shaders were register-bound** (fewer pixels in flight), so code that merely *exists* in a
shader slows it even when it never runs. Check with a compile-time switch (`AUDIOWATCH_SHADER_DEFS=A,B` defines macros in
the main and City libraries) vs the runtime off-switch; if compiled-out is much faster, split passes or specialise.
- **City**: 4 passes (`CityGPU`): `cityWalk` (primary DDA only → rgba32F t / lamps / lot·4+kind / lot) → `cityFrag` (re-tests
  that one lot via `primaryHit`, shades, writes G-buffer: colour+t, reflection origin, dir+cone, weight) → `cityReflWalk`
  (reflection DDA, same texture) → `cityResolve` (reflection shading, haze, glow, ACES). Light buffer is `constant`.
  Rooftop hashes are skipped when the ray is > `ROOF_MAX` above the roof. 67.6 → 32 ms at scale 0.5 (harness).
  Tile memory (memoryless + framebuffer fetch) was tried for the G-buffer: ~5 % slower than plain textures.
- **Infinity**: pipelines specialised by function constants `INF_KIND/INF_SURF/INF_SPK/INF_DEBUG` (`Renderer.infinityPipe`,
  ~25 ms compile per variant on first use); marching uses `infDE` (no orbit trap), the trap is evaluated once at the hit
  (identical result). Solid 31.8 → 22.8 ms, reflective −29 %, glass −21 %, City structure −37 %. The march itself is not
  occupancy-bound (18 ms either way): what's left is folds × steps (enhanced sphere tracing would be the next idea).
- **Composite**: specialised per frame's effect set (`CF_*` function constants 10–20, `Renderer.compositeMask`), compiled
  in the background; the all-effects pipeline is used meanwhile. Default look: 4.9 → 3.6 ms per frame. Add new composite
  effects behind a `CF_` flag and a mask bit. Dither: one hash split into two 16-bit numbers.
- **`constant` address space** for small per-frame lists read with the same index by all pixels (Membrane, Fan, Glass,
  Diamond, Orbs, City lights): Diamond 8.4 → 5 ms. Keep `device` where the index varies per pixel (Ferro grid, Infinity bands).
- Glass packs its ring colour on the CPU (data[17…19]) and uses a bit mask instead of per-pixel arrays (no speed change).
- Tried, no gain: Membrane skipping far bumps (kept, exact to e^-16), cheaper dither hash alone.
- Debug aids: `AUDIOWATCH_SM_DUMP/LOAD=/path` (`DebugReplay`: shader-mode uniforms + data of frame N) and
  `AUDIOWATCH_CITY_DUMP/LOAD` replay a frame exactly for old/new A/B stills (run the LOAD runs without a WAV; differences of
  ±2 levels are dither). Light 2D frames look slower than they are in the harness (GPU clock stays low).
- Not done / ideas: MetalFX spatial (or temporal, needs motion vectors) upscaling instead of the bicubic `copyFrag` for the
  ray-marched modes; Forest near shadow cascade (3.6 ms, alpha-tested leaf overdraw); Glass shell sampling.

## 2026-11-19 performance pass (uncommitted; A/B-verified in the harness, not seen live)

Harness 3600×2250, raymarched modes pinned at scale 0.5, the user's saved settings unless noted. Kept:
- **Forest:** the leaf shadow alpha test samples the atlas trilinear (`triMip`) instead of the 8× anisotropic `linMip`:
  near cascade 3.3 → 1.1 ms; replay rm 11.6 → 9.0 (user), 13.3 → 9.6 (clean); live ~−12 %. Same shadow shape (A/B PSNR =
  A/A PSNR). New debug aid `ForestReplay`: `AUDIOWATCH_FOREST_DUMP=/path.json` (input of the first SNAPSHOT_FRAMES frame) /
  `AUDIOWATCH_FOREST_LOAD=/path.json` (every frame from it) for exact A/B stills; `AUDIOWATCH_FOREST_SKIP` takes `shadow0` / `shadow1`.
- **Glass Stack:** `glassFrag` marches each ring on its own over its bounding-sphere span and integrates the shell's Gaussian
  exactly between samples (erf), so steps follow the shape, not the thin glow: rm 16 → 4.3 (clean), 13 → 10.7 (user); identical
  at full-res crops.
- **Orbs:** `orbsMask` also returns the span of the ray inside the orbs' reach (marches start / stop there) and a reflected ray
  leaving its own orb skips that orb's span (`skip`): replay 26 → 12.7 ms, live 29.9 → 21.8 (user: Blur 1, 8 orbs). The rim
  speckles at Blur 1 were there before (jittered rays). An analytic normal was tried: barely faster, slightly different shading.
- **Field / Image Particles (Points):** dots go into `FrameBuilder.splat`; from 12 px radius they're drawn into a ½-size texture
  (¼ from 32 px when they overlap ≥ 16 deep) and added back with `copyAddPipe` (not with MSAA): Image Particles at Size 4
  75 → 7.7 ms, Field (user) 14 → 9.5 (p90 30 → 14). Mean brightness unchanged.
- **Analyzer CPU** (main thread, every mode): per-bin tier / gain mixing tables cached per FFT size and sample rate, no per-sample
  closures, unsafe buffers: 1.1–1.8 → 0.5 ms per frame.
Rejected (don't retry): City drone/lightning shadow walks moved into `cityWalk` (bit mask in an r16Uint target): no gain, +4 ms
with the user's settings (the shadow walks are ~13 ms of the City's ~47 in the replay: still the main lead). Infinity City
structure stepping to the lot edge *along the ray*: 2× faster but the shading (which darkens with the step count) broke into
blotches. Diamond: hinted facet paths for the Rainbow traces + fraction compares: no gain, clean +16 %. Forest per-tree wind in
`forestScatter`, cascade culling in `treeShadowVert`, leafFrag early-out: no measurable gain.
**Flow bug, not fixed (changes the look):** beat bursts push particles off-screen, the wrap puts them on the opposite edge and the
next burst pushes them out again, so most of 1.4M particles pile up on the borders (glowing frame, 66 ms of blending with the
user's settings). Parking them until their respawn: 66 → 7 ms but the picture turns into a washed-out light field; respawning
at once: 28 ms, flat saturated blue. Needs the user's call.

## 2026-12-01 performance pass (uncommitted; harness + A/B stills, not seen live)

User: "performance pass on UI/App level and visualisation level … don't lose visual quality" + the dark sidebar (see Dark UI).
The user's saved state has **every settings group open** (~150 rows): test the UI with that (`AUDIOWATCH_SETTINGS='{}'` keeps it).
- **Main thread** (sampled with `sample <pid>` during `AUDIOWATCH_SLIDE`): per slider tick SwiftUI re-lays out and re-renders the
  window (display-list walk, AppKit constraints / tracking areas, CA commit), even with one small group open (~4.5 ms a tick).
  Kept: `store.b` bindings (Conventions). No measurable gain (reverted): a fixed-height value label; `explicitAlignment` → nil in
  PixelStack / RevealLayout.
- **The drawable wait** (`view.currentDrawable` in `draw`) is ~3 ms a frame at 120 Hz on the main thread (≈ 40 % of its time when
  idle; more on a 60 Hz screen). Tried and **reverted**: (1) taking it late on the main thread: waits longer, nothing gained;
  (2) composite + present on a background queue (main thread idle 40-96 % → ~19 %, slider drag ~100 → 78 %): frames reached the
  screen one refresh later in light modes (Ember Phase audio→screen 28.5 → 36.5 ms: the drawable wait is what paces the loop, and
  after the audio read it reads the audio a frame early); it also needs `fin.enqueue()` (else the next frame's buffers overwrite
  bloom / DOF textures before the composite reads them, and the rm pass's frameEvent wait deadlocked the queue for ~5 s);
  (3) a pump thread that waits for slot + drawable and then has the main thread draw: with a paused MTKView the layer's size must
  be pushed by hand, and with the sidebar opening at launch drawables came only ~1/s. Not shipped (frame pacing in states that
  can't be tested here: full screen, overlay, minimise, display change). If retried: needs live testing.
  `AUDIOWATCH_PERF` lines now have `draw=` (main-thread ms of the draw from after the drawable) and `PRESENT lat=` (audio read →
  `presentedTime`, ms); measure latency with those, alternating builds.
- **Anime** (Shibuya Mountains 61 → 78 fps at 3600×2250; anime pass 13.1 → 8.9 ms; `AUDIOWATCH_ANIME_PROFILE=1` prints
  `ANIMEPROF layers= mips= post=`): the Particles layer was 12.7 of the 20 ms layer pass (built-in preset's settings: res 1843 lines).
  `anParticles` now skips cells whose particle can't reach the pixel (bounded size + sway + blur; `cov()` is exactly 0 beyond half
  the blur) before hashing, and each particle by its own bound: styles 0/3/4/5 byte-identical, 1/2 differ in a few pixels by one
  level (108-114 dB). The Old-anime paper texture (fbm + fine noise, a fixed picture moved only by the gate weave) is drawn once
  per output size into `paperTex` (r16Float, `anPaperFrag`) and sampled: post 4.65 → 2.8 ms (78-85 dB). The ink lines are ~1.3 ms
  more (per drawing: not cached). No gain (reverted): compiling only the used layer kinds (−2 %), sharing vnoise's corner hashes.
  Note: `AUDIOWATCH_PRESET` overrides `AUDIOWATCH_SETTINGS` (layer edits in SETTINGS did nothing): pass a whole look in SETTINGS.
- Measured, nothing exact to win: DOF gathers (Centre ~3 ms, Depth 2.6-4.2 ms: texture-bound, already tuned), composite (already
  specialised), `Analyzer.blendTiers` (~2.5 % CPU). Anime is not deterministic with Cuts / Impact on (A/B with both 0); City
  differs from itself at ~82 dB run to run.

## 2026-12-05 performance pass (uncommitted; harness A/B, not seen live)

User: "performance improvement round now that we added all of these things … without losing visual quality". Single-layer
frames had not got slower with layers (preset sweep, 24 built-ins, harness 3600×2250). Kept:
- **Small splat dots as point sprites** (`segDotVert` + `dotFrag`, `splatDotPipe`; `FrameBuilder.splatSquare` = round / square
  for the list): the full-size splat path (Field Points, Image Particles: dots < 12 px) drew each dot as a 4-vertex instanced
  quad through `segVert`; same coverage maths, colour carried as half. User's Field (900k, Size 0.2): GPU 14.7 → 8.2 ms,
  60-66 → 104 fps. Field isn't deterministic run to run (random homes); Image Particles A/A 28.7 dB = A/B 28.7 dB, 1:1 crops alike.
  The ½ / ¼ splat textures and MSAA frames keep the quads (point size is capped at 250 px in `makeDot`).
- **Layer stack specialised** (function constants 30-33 `ST_N / ST_SHARED / ST_BEND / ST_FX`, `Renderer.stackPipe`, compiled in
  the background, generic pipelines meanwhile): loops unroll with static texture indices. Stack pass 1.4-1.8 → 0.7-0.9 ms. Shared
  space depth is read from the depth targets inside the stack (`sharedW()`), no extra full-size pass per layer (was 0.3-1 ms);
  the glow source pass is ~0.2 ms dearer with shared layers. Stills: 2D stacks 105-109 dB, shared space max 1 level on ~0.4 % of
  pixels (depth no longer rounded to 16 bits).
Measured, left alone: Flow (Ink Smoke / Neon Marble) is the border pile-up (needs the user's call); Cymatics already uses
sprites; DOF gathers, City / Anime / Forest ray passes were tuned in earlier passes. Slider drag (`AUDIOWATCH_SLIDE`) swings
65-100 % main-thread busy run to run in v1.50 and now alike: no regression visible, nothing measurable to win.

## 2026-11-24/25 performance pass (uncommitted; A/B-verified in the harness with exact stills, not seen live)

User: "in some of the modes and also with DOF performance sometimes really sucks … without losing visual quality". Harness numbers
below at 3600×2250 unless noted (the user's window is 3008×1667 pt = 6016×3334 px, ~2.5× the pixels). Kept:
- **Ray-march timing was wrong, so the adaptive scale was too low everywhere** (the "sometimes"). With two frames in flight the
  off-screen pass's command buffer ran alongside the previous frame's scene / DOF / bloom / composite, and its gpuStart→End time
  (what `updateRaymarchScale` follows) grew with them: Infinity measured 12.6 ms (DOF on: 14.9) for 7.5 ms of work. Now the rm
  command buffer waits (`frameEvent`, an MTLSharedEvent the main buffer signals; released from the CPU if a frame fails) for the
  previous frame's main buffer; throughput 0 … −3 %, but **not for the Forest** (−10 %: its geometry gains from the overlap; its
  scale is clamped to 0.5 … 1 anyway). `AUDIOWATCH_NOSERIAL=1` turns it off.
  Budget: frame time × 0.92 − `restEMA` (GPU time from the rm pass's end to the frame's end), clamped to 0.6 … 1.6 × the old fixed
  9.5 / 3.3 ms. Result (adaptive, same harness): Infinity 0.40 → 0.58 (DOF depth 0.40 → 0.50), Glass 0.50 → 1.07, Splashs 0.68 →
  1.0, Liquids (Orbs) 0.23 → 0.50, Diamond (120 Hz tier) ~same. At the user's window on the 60 Hz screen: Glass 0.5 @ 106 fps →
  0.94 @ 76, Diamond 0.23 → 0.42, Splashs 0.5 → 0.75 (all still > 60 fps). The old values sat near the floors because of the
  inflated timings; the 120-Hz-if-≥-0.5 rule (`rmFast`) is unchanged.
- **Orbs** (Liquids preset rm 34 → 18 ms, 1.9×; images 71 dB): `orbsMap` walks only the mask's bits (`ctz`), the CPU stores
  0.5 / goo in the orb's unused slot 4 (multiply instead of divide), and a reflected ray's hit normal is `orbsGrad` (the exact
  gradient through the smooth-min, one pass instead of four). The reflection rays are ~⅔ of the cost.
- **DOF tile pass** 1.3–2.0 → 0.04 ms (pixel-identical): `dofPrepFrag` writes a third target `l` (|radius| where lit, else 0,
  from the half-float value the old pass read back) and `dofTileFrag` reduces it with 16 `gather`s.
- **Scene passes without Depth focus have no depth attachment** (`noDepth` twins of every `pipe(…, depth:)` pipeline, chosen by
  `dz(…)`; `depthOn` per frame; Infinity's pipelines keyed by it): blending a second target nobody reads cost ~10 % in
  blend-heavy scenes (Sphere).
- **Sphere spikes**: `spherePrepKernel` computes each point once (`SpikeP`, 32 B; the spike's 4 vertices all ran `spherePoint`):
  ~5–10 % (the cost is the long thin quads themselves: Lines style 45–80 ms with 1.3M points vs Points 5 ms).
- **Field, Points style, on the GPU** (`fieldKernel`, `FieldGPUDraw` / `FieldState`; same sums as `simulate()`, colours from the
  palette's stops like `Palette.rgb`): writes the dots into `fieldSegBufs[slot]`, drawn by the splat path. Ice Planet (900k):
  main-thread CPU 9 → 0.8 ms, 59 → 74–81 fps. Lines / Both still run on the CPU; `FieldState.takeBack()` / `!gpu` hand the state
  over when the style changes. The CPU loop also reads the bodies from a plain buffer now.
- City `rayGlow`: one `atan2` instead of two `atan`, core term skipped below e^-16 (identical stills, no measurable gain).
Rejected / measured (don't retry): `[[flat]]` slim outputs for the spikes (2.5× slower; for particle streaks flat vs smooth makes
no difference, dots are faster flat); `orbsGrad` for the primary normal (−5 %, shading shifts: 57.8 dB); hoisting the Image
Particles wave array (no change: 1M particles = 16.8 ms CPU of real work → a GPU port like Field's is the fix, not done; default
150k = 3.3 ms). Centre DOF gather (~3 ms) is bound by trilinear reads at a continuous mip level (nearest-mip would change it).
**Primitives / Mushrooms in Chrome** (Jade Blocks: scene 13–16 ms at zoom 2.5) = chrome shading × overdraw of painter-sorted 97 %
layers: the cost is the per-sample maths (atan2 / acos / pow ×4), not the texture or MSAA; layers can't be culled exactly (a
fading layer passes up to 27 %). Not fixed. City at the user's size: ~15 fps at 0.5 (City Wave). Membrane / Fan run at full res
(7 / 6 ms here, ×2.5 there). The Flow border pile-up (above) is still open.
