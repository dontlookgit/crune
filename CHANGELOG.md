# Changelog

## [Unreleased]

### Changed

- Reorganized the README and moved generated example media into
  `examples/showcase/`.

## [1.1.0] - 2026-12-11

Reactive views, richer layout and controls, and agent tooling.

### Added

- `Crune.view`: a reactive DSL entry point that reruns its block after each
  input or `app.invalidate!`. It reconciles by node id and keeps focus,
  hover, pressed state, text-input values and carets, toggles, and scroll
  offsets, unless the view changes the value it passes in.
- Tree mutation: `Node#insert`, `remove`, `detach`, `clear_children`,
  `replace_children`. Layout re-indexes nodes, rejects duplicate ids, and drops
  focus and queued events for removed nodes.
- Style options:
  - `align_items`, `align_self`, `justify_content`;
  - `flex_shrink`, `flex_wrap`;
  - `min_width`/`max_width`/`min_height`/`max_height`;
  - `position: :absolute` with `top`/`right`/`bottom`/`left`;
  - `radius`, `text_wrap`.
  Snapshots include them only when they differ from the default.
- Antialiased rounded backgrounds, borders, and focus rings, with the same
  signed-distance shading in the wgpu shader and the software renderer.
- `Checkbox`, `Switch`, and `ProgressBar` widgets and DSL methods; a `divider`
  helper; `checked`/`progress` fields in tree JSON.
- A `disabled` state (`Node#disabled=`, a DSL `disabled:` option), inherited by
  descendants. Disabled nodes ignore input, leave focus order and hit testing,
  render dimmed, and report `"disabled": true`.
- `TextInput#on_change`, `#on_submit` (Enter), `App#fill`, and the `fill` flow
  action.
- CSS-like selectors: `App#query`, `#query_one`, `#find!`, and `Crune::Selector`.
- New flow actions: `fill`, `press`, `release`, `focus`, `tick`, `resize`,
  `screenshot`, `dump_tree`, `expect`. Every node-taking action accepts
  `select` and `target`. Failed expectations raise
  `Crune::ExpectationFailed`.
- `App#compact_tree` and `--compact`: a token-friendly tree for agents.
- `Crune::MCPServer` and `--mcp`, which serve the Model Context Protocol on
  stdio. Tools: tree, query, screenshot, input, expect, and run_flow.
- `Crune::CLI.run`, a shared command line for apps and examples.
- `examples/todo.cr` with a self-checking `examples/todo-flow.json`.

### Fixed

- Held Backspace, Delete, arrow, and other non-activation keys now auto-repeat
  in windowed mode. Enter and Space still activate only once per press.
- Leaving `run_windowed` clears `Node#state.focused`, hover, and pressed state
  together with `App#focused_node_id`.
- Buttons show their pressed style while the mouse button is held, through a
  new queued `Press` event that is applied on `tick`.
- Text inputs without an explicit width no longer grow while typing. They size
  from the placeholder or a ten-glyph sample; longer values are clipped.
- `border_width` is now part of layout (Yoga and `FlexLayout`). Text, the caret,
  and child clips sit inside the border instead of underneath it.
- `ScrollView` content extents include trailing child margins and borders, so
  the last item can scroll fully into view.

### Changed

- `SoftwareRenderer` now draws the `QuadBuilder` quad list, so both renderers
  share one rasterization path. Rectangular pixels are unchanged.
- `examples/hello.cr` and `examples/gallery.cr` are reactive views built on
  `Crune::CLI.run`. The gallery's "New item" adds a real row and the gallery
  gains a preferences panel. `--theme` works for every example built on
  `CLI.run`.
- The DSL rounds boxes, buttons, inputs, checkboxes, and switches with the
  theme's `radius`.
- Bordered nodes lay out their content `border_width` further in. Regenerate
  screenshots and tree dumps that include bordered nodes.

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
