# AGENTS.md

Guidance for coding agents working in the Crune repository.

## Project

Crune is a Crystal GUI library with one widget tree shared by a GLFW/WebGPU
desktop loop and a deterministic headless renderer. The release target is the
v1.3 API documented in `README.md`.

Keep these boundaries intact:

- `App` and Yoga use **logical** pixels.
- `GlfwWindow` reports cursor coordinates in **logical** pixels and exposes
  `content_scale` for the framebuffer ratio.
- `WgpuRenderer` renders and scissors in **physical** pixels.
- `TextPainter` receives a physical scale and rasterizes fonts at physical sizes.
- The software renderer remains a logical-pixel, 1× headless fallback.

## Commands

Use the repository's development container on this host:

```sh
distrobox enter dev -- bash -lc 'cd "$PWD" && crystal spec'
```

Other useful checks:

```sh
crystal tool format src spec examples
crystal build examples/hello.cr
crystal build examples/gallery.cr
crystal run examples/hello.cr -- --headless --screenshot /tmp/opencode/hello.png
crystal run examples/gallery.cr -- \
  --headless --script examples/gallery-flow.json \
  --screenshot /tmp/opencode/gallery.png \
  --dump-tree /tmp/opencode/gallery.json
```

Run the whole spec suite before committing. GPU specs initialize wgpu-native and
may take a few hundred milliseconds; they must remain in the default suite.

## Core invariants

- A root node has no inherited clip. Every child node receives its parent's
  frame, inset by the parent's border width, intersected with the parent's
  inherited clip.
- Content sits at `Style#content_inset` (border + padding) from the frame edge.
  Yoga, `FlexLayout`, `TextPainter`, both renderers, and the caret all use it.
- A scroll view clips descendants to its own frame. Its own background may paint
  inside its parent's clip.
- `post_layout` runs after Yoga and before clips are recomputed. `ScrollView`
  measures untranslated children, clamps offsets, then translates its subtree.
- Positive vertical scroll reveals lower content. Mouse-wheel deltas are negated.
- Focus is represented both by `App#focused_node_id` and `Node#state.focused`;
  keep them in sync through `App#focus`/`clear_focus`. Every focus transition
  fires `Node#perform_focus`/`perform_blur` exactly once; dropping focus because
  a node becomes hidden or disabled must also fire blur.
- `App#hide`/`show` toggle `@hidden`. Hidden windows keep ticking but skip GPU
  presentation. `keep_running_on_close` turns the OS close callback into a hide
  and clears GLFW's should-close flag.
- `ClipboardContent` carries text, image, and file-list forms. Linux image/files
  use wl-clipboard or xclip; headless storage is in-process. Text paste still
  uses GLFW/headless text.
- Queued input is applied on `tick` or `advance_time`, never at enqueue time.
  Synthetic pointer input (`App#pointer_down/move/up`) follows the same rule;
  text selection drags enqueue `SelectText`.
- Bitmap-fallback metrics must remain byte-for-byte compatible with the original
  5×7 path when no font is registered.
- Headless tests must not initialize GLFW. GPU initialization is lazy.
- Node ids are reconciliation keys. `App#rebuild!` (reactive `Crune.view`) runs
  only from `tick`/`advance_time`/`invalidate!` paths after events are applied,
  and calls `Node#adopt_retained_state` for every new node whose id existed
  before. Retained state yields to the view whenever the view changes the
  initial value it passes in.
- `App#layout!` re-indexes the tree, raises on duplicate ids, and drops a focus
  id that no longer exists. Queued events for missing or disabled nodes are
  skipped. It runs `post_layout`, then `late_post_layout`, then computes clips.
- `disabled` is inherited: check `effectively_disabled?`, never the flag alone.
- `Node#visible == false` hides the whole subtree from paint, hit testing, Tab
  order, and queued key/text/IME dispatch. Use `visible_in_tree?` to test
  ancestors too. `paint_children` sorts by `z_index` (stable), and hit testing
  follows paint order so the highest/last drawn node wins.
- `Node#on_paint`, `Canvas`, and `Shape` emit logical, node-local draw calls.
  `QuadBuilder` converts them to `PaintOp`s in render-target pixels.
- Scroll views set `stick_bottom` only when the user was already at the bottom.
  `VirtualList` lays out visible rows with its own `LayoutEngine` during
  `post_layout`; rows must have stable, index-based ids.
- Popups position themselves in `late_post_layout`, after scroll translation
  and normal layout are final.

## Widgets and rendering

- Shared rasterization goes through `QuadBuilder`. Both renderers draw its
  `PaintOp` list. Rounded and stroked shapes carry `radius`/`stroke` and are
  shaded by the same SDF in WGSL and in `Quad#coverage`; keep the two in step.
  Images carry RGBA pixels, a destination rect, a normalized source window, and
  opacity/radius; the GPU path uses a textured pipeline and the software path a
  bilinear or nearest blit.
- `WgpuRenderer` records all quads and images into one render pass per frame and
  caches image textures in a bounded LRU keyed by pixel-buffer identity,
  linearization, tint, and tint mode. Release the cache in `close`; never
  release cached textures in the per-frame ensure path. Software fast paths
  (bulk rounded interiors, edge bands) must preserve pixel parity with the full
  SDF at fractional scales.
- SVG paths are rasterized by the bundled `nanosvg` shard. Keep the external
  rsvg-convert/Inkscape/ImageMagick path as a fallback only.
- `VirtualList` supports fixed and provider-based variable row heights; height
  arrays are rebuilt on layout/refresh, so keep providers cheap.
- Widget-specific visuals (checkbox marks, switch tracks, progress fills) come
  from `Node#decorations`. Content offsets such as indicators go through
  `label_offset_x`, and layout, `TextPainter`, and bitmap labels all honor it.
  Foreground overlays such as scroll fades come from `Node#overlays` and paint
  after descendants. `QuadBuilder` only calls these hooks when
  `has_decorations?`/`has_overlays?`/`has_paint_ops?` is true, so override the
  matching predicate when adding a visual hook.
- `Quad#clip` and glyph/quad coordinates in `QuadBuilder` are physical pixels.
- Keep `TextMetrics` (layout) and `TextPainter` (rendering) in agreement.
  Layout measures `Node#measure_text` (default: `text_for_render`). `TextInput`
  measures its placeholder or a fixed sample, never the typed value, so its
  frame stays stable while typing. `text_align`, `letter_spacing`, `max_lines`,
  and `ellipsis` must be applied in both paths.
- Secure `TextInput` values render masked and are redacted by
  `Node#snapshot_value`; `input_value` keeps the real value for editing and
  clipboard logic.
- Tree snapshots are part of the public API. Add new fields carefully and keep
  `JSON::Serializable` round trips working.

## Tests

Add specs for every behavior change. Existing coverage lives in:

- `spec/app_spec.cr` — events, focus, viewport changes
- `spec/layout_spec.cr`, `spec/yoga_layout_spec.cr` — layout backends
- `spec/renderer_spec.cr`, `spec/wgpu_renderer_spec.cr` — rasterization
- `spec/font_spec.cr` — FreeType, metrics, fallback parity
- `spec/tree_spec.cr` — JSON snapshots
- `spec/scroll_spec.cr` — clipping, extents, clamping
- `spec/text_input_spec.cr` — editing, focus, clipboard, caret
- `spec/dsl_theme_spec.cr` — DSL, themes, script runner
- `spec/hidpi_spec.cr` — physical scaling and scissor clipping
- `spec/tree_mutation_spec.cr`, `spec/reactive_spec.cr` — mutation, `Crune.view`
- `spec/style_spec.cr`, `spec/shape_spec.cr` — flex options, wrapping, radius
- `spec/controls_spec.cr` — checkbox, switch, progress bar, disabled state
- `spec/selector_spec.cr`, `spec/agent_spec.cr` — selectors, flows, MCP, CLI
- `spec/drawing_spec.cr` — pixels, image fits, canvas/shape painting
- `spec/typography_spec.cr` — alignment, spacing, clamping, weight variants
- `spec/text_editing_spec.cr` — multiline, secure, selection, undo, IME, textarea
- `spec/overlay_spec.cr` — z-order, popups, menus, modals, sticky scrolling,
  virtual lists
- `spec/desktop_spec.cr` — dark-mode override, single-instance locks, cursors,
  icons, drop events, tray availability
- `spec/dsl_features_spec.cr` — new DSL widget helpers

`Spec.before_each` clears the global font registry. Register fonts inside each
spec that needs real metrics and do not rely on registration order.

## Generated assets

Regenerate checked-in assets when examples or visuals change:

```sh
crystal run examples/gallery.cr -- \
  --headless --script examples/gallery-flow.json \
  --screenshot examples/showcase/gallery.png \
  --dump-tree examples/showcase/gallery-tree.json

crystal run examples/hello.cr -- \
  --headless --script examples/hello-flow.json \
  --screenshot examples/showcase/counter.png \
  --dump-tree examples/showcase/counter-tree.json

crystal run examples/features.cr -- \
  --headless --screenshot examples/showcase/features.png \
  --dump-tree examples/showcase/features-tree.json
```

`examples/showcase/` holds every image and tree dump used by the README.
`gallery.png` is the hero image; keep `gallery-tree.json` in sync with it.

## Release checklist

1. Run `crystal tool format src spec examples`.
2. Run the full `crystal spec` suite and confirm zero failures.
3. Regenerate example PNG/JSON assets.
4. Update `CHANGELOG.md`, `README.md`, `shard.yml`, and `Crune::VERSION`.
5. Build `examples/hello.cr` and `examples/gallery.cr`.
6. Verify a headless wgpu screenshot and a software-renderer screenshot.
7. Commit and tag the release only after the checks above pass.

Do not overwrite the GitHub repository's existing MIT `LICENSE` copyright text
when syncing histories.
