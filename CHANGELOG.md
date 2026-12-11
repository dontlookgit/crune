# Changelog

## [1.0.0] - 2026-12-11

First stable release.

### Added

- `ScrollView` with inherited clipping, clamped horizontal and vertical offsets,
  fling-free wheel scrolling, and deterministic `App#scroll`.
- GPU scissor batching, including intersection with ancestor clips.
- Focus management with `App#focused_node_id`, click-to-focus, Tab/Shift+Tab
  cycling, and global `App#on_key` handlers.
- Single-line `TextInput` with placeholder/value rendering, blinking caret,
  character input, Backspace/Delete/Left/Right/Home/End, Ctrl/Cmd+C/V clipboard
  support, `App#type_text`, and JSON value/focus fields.
- `Crune.app` block DSL with `column`, `row`, `box`, `text`, `button`,
  `text_input`, `scroll_view`, and `spacer`.
- `Theme.dark` / `Theme.light` token palettes and live token remapping through
  `App#apply_theme`.
- Deterministic JSON flow runner (`Crune::ScriptRunner`) and `--script` support
  in the counter and gallery examples, covering click, hover, type, key, scroll,
  and advance-time actions.
- `examples/gallery.cr`, `examples/gallery-flow.json`, `gallery.png`, and
  `gallery_tree.json`.
- `AGENTS.md` contributor/agent guide.
- Specs for scrolling/clipping, text editing/focus/clipboard, themes/DSL/scripts,
  and physical-pixel HiDPI rendering.

### Changed

- Layout and app geometry remain logical, while wgpu targets, clipping,
  scissor rectangles, and font rasterization scale to physical pixels.
- GLFW cursor coordinates are logical, matching Yoga hit testing.
- The counter example now uses the DSL and supports scripted flows.
- README and installation docs were rewritten for the v1.0 API.
- Version is now `1.0.0`.

### Compatibility

- Existing `App`, `Box`, `Text`, `Button`, layout, spring, renderer, and JSON APIs
  remain source compatible.
- No registered font still uses the original 5×7 bitmap metrics and rendering.
- Headless tests and software rendering remain logical-pixel and deterministic.

## [0.4.0] - 2026-12-11

### Added

- Runtime TTF/OTF loading through FreeType 2.
- Process-global `Crune::Fonts` registry with exact-name, configured-default,
  and `"default"` fallback resolution.
- FreeType size-metric and rasterized-glyph caching, including kerning cache.
- Antialiased grayscale and mono bitmap glyph runs rendered as alpha quads
  through both `SoftwareRenderer` and the existing wgpu quad pipeline.
- Per-style `font_family` and `font_size`, including JSON snapshot fields and
  `font_scale * 8` fallback sizing.
- `TextMetrics` and `TextPainter` shared by Yoga layout, `FlexLayout`, software
  rendering, and `QuadBuilder`.
- Bundled Inter 4.1 variable font and SIL OFL 1.1 license under `assets/fonts/`.
- `examples/fonts.cr` typography showcase and Inter-powered calculator example.
- FreeType installation script and documentation.

### Compatibility

- No registered font still uses the original 5×7 bitmap metrics and rendering
  path.
- Existing layout, JSON, event, animation, headless, and GLFW surface behavior
  is retained.

## [0.3.0] - 2026-12-11

Initial public release of Crune.

### Added

- Declarative `Box`, `Text`, and `Button` widget/accessibility tree with
  `JSON::Serializable` tree snapshots and computed rectangles.
- Pluggable layout engines:
  - Meta Yoga via a small Crystal C FFI (`YogaLayoutEngine`, default)
  - Pure-Crystal `FlexLayout` compatibility backend
- Pluggable renderers:
  - Headless wgpu-native renderer with an offscreen `RGBA8Unorm` target,
    256-byte-aligned readback, and PNG export
  - `stumpy_png` software rasterizer fallback
  - Shared WGSL batched-quad pipeline for offscreen and live surfaces
- GLFW desktop mode:
  - `GLFW_NO_API` initialization with WebGPU-owned presentation
  - Native Wayland, X11, Cocoa, and Win32 surface integration
  - Mouse hover/click and keyboard event bridging
  - Live resize handling for the surface and Yoga viewport
- Deterministic event queue, scripted click/hover/key helpers, and fast-forward
  spring animations.
- Headless CLI screenshots and accessibility-tree dumps.
- Example counter app with desktop and headless modes.
- Installation helpers for Yoga and GLFW.

### Notes

- The `wgpu` dependency is pinned to a tested `raj/wgpu-cr` commit because its
  current stable tag predates the required surface/render object layer.
