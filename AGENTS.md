# AGENTS.md

Guidance for coding agents working in the Crune repository.

## Project

Crune is a Crystal GUI library with one widget tree shared by a GLFW/WebGPU
desktop loop and a deterministic headless renderer. The release target is the
v1.0 API documented in `README.md`.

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
distrobox enter dev -- bash -lc 'cd /home/dontlook/Projects/Crystal/crune && crystal spec'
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
  frame intersected with the parent's inherited clip.
- A scroll view clips descendants to its own frame. Its own background may paint
  inside its parent's clip.
- `post_layout` runs after Yoga and before clips are recomputed. `ScrollView`
  measures untranslated children, clamps offsets, then translates its subtree.
- Positive vertical scroll reveals lower content. Mouse-wheel deltas are negated.
- Focus is represented both by `App#focused_node_id` and `Node#state.focused`;
  keep them in sync through `App#focus`/`clear_focus`.
- Queued input is applied on `tick` or `advance_time`, never at enqueue time.
- Bitmap-fallback metrics must remain byte-for-byte compatible with the original
  5×7 path when no font is registered.
- Headless tests must not initialize GLFW. GPU initialization is lazy.

## Widgets and rendering

- Shared rasterization goes through `QuadBuilder`. If you add a visual feature,
  implement it in both `QuadBuilder`/`WgpuRenderer` and `SoftwareRenderer`
  unless it is explicitly GPU-only.
- `Quad#clip` and glyph/quad coordinates in `QuadBuilder` are physical pixels.
- Keep `TextMetrics` (layout) and `TextPainter` (rendering) in agreement.
  Text input measurement uses `text_for_render`, which switches between the
  placeholder and the value.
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

`Spec.before_each` clears the global font registry. Register fonts inside each
spec that needs real metrics and do not rely on registration order.

## Generated assets

Regenerate checked-in assets when examples or visuals change:

```sh
crystal run examples/gallery.cr -- \
  --headless --script examples/gallery-flow.json \
  --screenshot gallery.png --dump-tree gallery_tree.json

crystal run examples/hello.cr -- \
  --headless --script examples/hello-flow.json \
  --screenshot frame.png --dump-tree tree.json
```

`gallery.png` is the README hero. Keep `gallery_tree.json` in sync with it.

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
