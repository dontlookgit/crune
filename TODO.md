# Crune Follow-ups

Items deferred from the v1.2 review. Completed in this round:

- [x] GPU image texture cache with LRU eviction.
- [x] Single render pass per frame (quads + images batched together).
- [x] Software filled/stroked rounded-shape row/band fast paths.
- [x] Opaque software fills and aligned 1:1 image blits.

## Completed in 1.3.0

- [x] Bundled pure-Crystal SVG rasterization through `nanosvg`.
- [x] Image tint/recolor (`:multiply` and `:replace`).
- [x] `on_focus` / `on_blur` callbacks for nodes and text inputs.
- [x] Multi-file file dialog (`Desktop.open_files`).
- [x] Clipboard text/image/file-list content (Linux native).
- [x] Variable-height `VirtualList` rows.
- [x] Window show/hide/reopen and keep-running-on-close.
- [x] Tray in-process actions, mutable state, and show/hide/reopen on Linux.

## Still open

- [ ] Windows and macOS tray backends. Linux uses `yad --notification
      --listen`; other platforms currently report `available? == false`.
- [ ] Native image/file clipboard formats on Windows and macOS.
- [ ] Replace the tray action-file polling with a FIFO or Unix socket to remove
      the polling latency/race window.
- [ ] Variable-height lists resolve all row heights on layout/`refresh` (O(n));
      use a Fenwick tree or lazy heights for very large dynamic lists.
- [ ] SVG clip paths, masks, filters, patterns, and markers. The bundled
      parser intentionally supports the common shape/path/gradient subset.

## Performance

- [ ] Make `TextInput#index_at` incremental. It currently measures a growing
      prefix for every character, which is O(n²) for very long values.
      Track pen advances and kerning between adjacent characters instead.
- [ ] Make `TextMetrics.wrap` incremental. It re-measures each growing word to
      find line breaks. Cache advances or break at word boundaries using
      accumulated widths.
- [ ] Cache `Text#text_for_render`. Wrapped/ellipsized text is recomputed every
      frame; key the cache on label, frame width, font metrics, `text_wrap`,
      `max_lines`, and `ellipsis`.
- [ ] Remove per-line allocation in `Font#each_glyph_run`. It currently builds
      `line.chars` for every line on every paint; iterate characters and track
      the character count without materializing an array.
- [ ] Combine hit testing and cursor lookup. Pointer moves currently walk the
      tree for the topmost node and again for the interactive node. A single
      traversal can return both.
- [ ] Avoid ancestor walks in hot hit-test paths. `visible_in_tree?` and
      `effectively_disabled?` walk parents per candidate node; propagate
      visibility/disabled state during traversal instead.
- [ ] Add a GPU texture atlas. The image cache removes re-uploads, but each
      image still gets its own bind group and vertex buffer. An atlas would let
      many small icons share one bind group and one draw run.
- [ ] Reuse per-frame vertex buffers/bind groups where possible. Quads and
      images currently allocate fresh GPU buffers every frame.
- [ ] Cache `TextInput` masked/prefixed strings for secure inputs. Caret,
      selection, and hit testing rebuild masked strings repeatedly.
- [ ] Extend software shape fast paths. Filled integer-aligned rounded boxes
      now bulk-fill interior rows; fractional rectangles and complex strokes
      still fall back to per-pixel SDF evaluation.
- [ ] Consider analytic or span-based coverage for rounded corner rows instead
      of evaluating the SDF for every pixel in the corner bands.

## Correctness and UX

- [ ] Add modal focus trapping. Tab can still reach form controls behind an
      open modal unless the app hides or disables them.
- [ ] Render IME preedit text. `App#ime_preedit` stores the composition string,
      but no widget paints it or shows a candidate/caret preview.
- [ ] Auto-scroll text inputs during pointer-drag selection when the pointer
      leaves the visible area.
- [ ] Decide whether focused nodes that become non-focusable (not just hidden or
      disabled) should lose focus. Programmatic focus of arbitrary nodes is
      currently preserved.
- [ ] Define or enforce `Pixels` immutability for GPU cache correctness. The
      cache keys on the pixel-buffer address and assumes the bytes are never
      mutated in place; a version/hash or a read-only buffer would make this
      explicit.
- [ ] Add hover/pressed styling for `Menu` rows that uses theme-specific
      `surface_hover` rather than only lightening the menu background.
- [ ] Document and test virtual-list row identity rules. Rows must use stable,
      index-based ids; in-place data changes require `VirtualList#refresh`.

## Desktop and platform

- [ ] Add an integration test or manual smoke script for GLFW drag-and-drop,
      window close callbacks, window icons, and standard cursors. These paths
      compile but are not exercised headlessly.
- [ ] Exercise macOS `osascript` and Windows PowerShell file dialogs on real
      hosts. Only the Linux `zenity`/`kdialog` path is practical in this
      environment.
- [ ] Add tray backends beyond Linux `yad`, or explicitly document that tray
      support is Linux-only.
- [ ] Improve SVG tool detection on Windows (`rsvg-convert.exe`,
      `magick.exe`) and report which rasterizer was used.
- [ ] Consider a native IME backend (Wayland/X11, Cocoa, Win32) that feeds
      `App#ime_preedit` and `App#ime_commit` with composition state.

## Testing and diagnostics

- [ ] Add a test for GPU image-cache eviction and bounded memory use. The cache
      is capped at 64 entries / 64 MiB, but eviction is only indirectly covered.
- [ ] Expose cache metrics (entries, bytes, hits/misses) for debugging large
      image sets and leaks.
- [ ] Add a small benchmark suite for headless software rendering, virtual-list
      scrolling, and GPU image presentation so performance regressions are
      visible.
- [ ] Add a renderer parity test with multiple images and rounded borders at
      fractional HiDPI scales.
- [ ] Add font-backed text-editing tests for selection/caret placement with
      tracking, alignment, and multi-line layout.

## Documentation

- [ ] Document GPU image-cache limits and eviction behavior in the README.
- [ ] Document the single-pass renderer architecture and when pipeline switches
      occur.
- [ ] Add a note that secure inputs expose only a selected range to the
      clipboard and redact `value` in tree snapshots.
- [ ] Update `CHANGELOG.md` after these follow-ups land.
