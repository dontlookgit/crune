# Crune

Crune is an **agent-first GUI library for Crystal**, inspired by
[Rust's `rune`](https://github.com/anomalyco/rune). It supports two first-class
modes over the same widget tree, layout engine, event queue, spring clock, and
WGSL render pass:

- **Desktop:** a live GLFW window with a WebGPU surface, mouse/key input, and
  live resizing.
- **Headless:** no window and no GLFW initialization; render offscreen to a PNG
  and dump the accessibility/layout tree as JSON.

<p align="center">
  <img src="calculator-example.png" width="420" alt="Crune Calculator built with Crune and Inter">
</p>

*Example app: a calculator built with Crune, using Inter typography, Yoga
layout, GLFW windowing, and the wgpu quad renderer.*

Under the hood:

- **Layout:** Meta's [Yoga](https://github.com/facebook/yoga) flexbox engine via
  a Crystal C FFI (`libyogacore`)
- **Window:** GLFW 3.4 with `GLFW_CLIENT_API = GLFW_NO_API`
- **GPU rendering:** [`raj/wgpu-cr`](https://github.com/raj/wgpu-cr) and
  wgpu-native, targeting an offscreen texture or a live window surface
- **Text:** runtime TTF/OTF fonts through FreeType 2, rasterized on the CPU into
  antialiased alpha quads; Inter is the bundled reference font
- **Fallback:** the original 5×7 bitmap font and pure-Crystal `stumpy_png`
  software rasterizer
- **Inspection:** serialized laid-out widget/accessibility trees
- **Interaction:** one deterministic event queue and spring clock for both
  scripted and real OS input

## Why agent-first?

An AI coding agent should be able to verify a UI the same way it verifies code:

```text
build tree -> Yoga layout -> enqueue/OS input -> tick/fast-forward -> inspect PNG + JSON
```

The headless path has no event loop, OS window, hidden timer, or wall-clock
dependency. The desktop path adds only a thin GLFW input/render loop around the
same `App`.

## Features

- Declarative `Box`, `Text`, and `Button` widget tree
- Agent/accessibility data on every node: ID, role, label, interaction state,
  style, and computed `Rect`
- Yoga-backed flexbox layout with row/column flow, padding, margins, gaps,
  explicit sizes, flex-grow, cross-axis stretch, and intrinsic text/button
  measurement
- Real TTF/OTF text with per-style `font_family` and `font_size`, runtime
  registration, cached FreeType metrics/glyphs, UTF-8 fallback handling, and
  antialiased rendering through the existing quad batch
- Automatic fallback to the original 5×7 bitmap font when no font resolves
- Pluggable `LayoutEngine` with the original pure-Crystal `FlexLayout` still
  available as a compatibility backend
- **`GlfwWindow`** desktop layer with framebuffer resize callbacks and native
  handle access for Windows, macOS, Wayland, and X11
- Pluggable `Renderer` with:
  - **`WgpuRenderer`** — one WGSL batched-quad pipeline for both offscreen PNG
    readback and live surface presentation
  - **`SoftwareRenderer`** — offscreen CPU rasterizer using `stumpy_png`
- Real mouse hover/press/release and keyboard events bridged into the same
  `Click`, `Hover`, and `KeyPress` queue
- Scripted helpers: `App#click`, `App#hover`, `App#key_press`, `App#tick`
- Deterministic damped springs plus `App#advance_time`
- `TreeSnapshot` uses `JSON::Serializable` for machine inspection
- Headless PNG + JSON export with the original CLI flags

## Requirements

- Crystal `>= 1.18.0`
- `shards`
- Meta Yoga's `libyogacore`
- GLFW 3.4 development files
- FreeType 2 development files (`libfreetype-dev` / `freetype2`)
- Vulkan (or another wgpu backend supported by wgpu-native); a software Vulkan
  driver such as lavapipe is sufficient
- `curl` and `unzip` for the wgpu-native post-install download

### Install

```sh
# Ubuntu/Debian install the system packages; other Linux systems use their
# package manager, with a CMake fallback for Yoga.
./scripts/install_yoga.sh
./scripts/install_glfw.sh
./scripts/install_freetype.sh

# Installs Crystal shards and downloads wgpu-native.
shards install
```

The Yoga linker uses `-lyogacore`, `-lstdc++`, and `-lm`. Distro packages often
provide only the static `libyogacore.a`; Crystal's link annotation order is set
up for that case. If Yoga lives in a non-standard prefix:

```sh
crystal build ... --link-flags="-L/opt/yoga/lib"
```

Check the runtime GPU stack with:

```sh
vulkaninfo --summary
```

## Run the counter

### Desktop window (default)

```sh
crystal run examples/hello.cr
```

This opens a resizable 640×480 GLFW window. Click **Increment** or focus it and
press Enter/Space. Close the window to exit.

![Crune running in a GLFW window](windowed.png)

For automated smoke runs, an optional frame limit avoids a hanging window:

```sh
CRUNE_WINDOW_FRAMES=180 crystal run examples/hello.cr
```

You can force a GLFW backend without changing code:

```sh
CRUNE_GLFW_PLATFORM=x11 crystal run examples/hello.cr
CRUNE_GLFW_PLATFORM=wayland crystal run examples/hello.cr
```

### Headless

```sh
crystal run examples/hello.cr -- \
  --headless \
  --screenshot frame.png \
  --dump-tree tree.json
```

![Headless render](frame.png)

Expected output:

```text
screenshot: frame.png (640x480)
renderer: wgpu (Mesa ... (Vulkan))
tree: tree.json (5 root children)
```

This path does **not** call `glfwInit`. It also works with no `DISPLAY` or
`WAYLAND_DISPLAY` set. `--screenshot` and `--dump-tree` imply headless mode even
if `--headless` is omitted.

Use the original software renderer for a zero-GPU headless path:

```sh
crystal run examples/hello.cr -- \
  --headless \
  --renderer software \
  --screenshot frame.png \
  --dump-tree tree.json
```

Scripted interactions are deterministic:

```sh
crystal run examples/hello.cr -- \
  --headless \
  --click increment \
  --click increment \
  --screenshot frame.png \
  --dump-tree tree.json
```

### CLI options

| Option | Description |
| --- | --- |
| `--headless` | Skip GLFW entirely and render offscreen |
| `--renderer NAME` | `wgpu` (default) or `software`; windowed mode requires `wgpu` |
| `--screenshot FILE` | Headless: render the current frame to an RGBA PNG |
| `--dump-tree FILE` | Headless: write the accessibility/layout tree as pretty JSON |
| `--width PIXELS` | Window/viewport width, default `640` |
| `--height PIXELS` | Window/viewport height, default `480` |
| `--click NODE_ID` | Queue a click before rendering; repeatable |
| `--advance SECONDS` | Fast-forward all registered springs by N seconds |
| `-h`, `--help` | Show CLI help |

## Fonts

Real fonts are opt-in at runtime. With no registered font, Crune uses the
original 5×7 bitmap font exactly as before.

```crystal
font = Crune::Fonts.register("inter", "assets/fonts/InterVariable.ttf")
Crune::Fonts.default = "inter"

title = Crune::Text.new(
  id: "title",
  text: "Real fonts in Crystal",
  font_family: "inter",
  font_size: 32,
)
```

The same keywords are available on `Box`, `Text`, and `Button`. At the style
level they appear as:

```crystal
style.font_family # => "default"
style.font_size   # => nil, or an explicit pixel size
```

- `font_family` is resolved through the process-global `Fonts` registry.
- If `font_size` is nil, Crune derives it as `font_scale * 8` when a real font
  is active.
- `Fonts.default = "inter"` (or registering a font under `"default"`) makes that
  font the fallback for unknown families.
- When no font resolves, layout measurement and rendering use `BitmapFont`
  unchanged.
- Any TTF or OTF accepted by FreeType can be loaded at runtime with
  `Crune::Font` / `Crune::Fonts`. Inter is only the reference asset.

Metrics are exposed directly on loaded fonts:

```crystal
font.measure_width("Hello", 24)
font.measure_height("Hello", 24)
font.line_height(24)
font.ascent(24)

font.each_glyph_run("Hello", 24, origin_x: 10.0, baseline_y: 30.0) do |x, y, w, h, alpha|
  # Pixel-aligned antialiased glyph coverage run.
end
```

Glyph bitmaps and size metrics are cached per face. Text layout and rendering
share a single `TextMetrics` / `TextPainter` path, so JSON bounds and rasterized
glyphs agree in both renderers. `FT_Get_Kerning` is used where a font provides
legacy kern pairs; fonts that store kerning only in GPOS (including Inter 4.1)
fall back to unkerned advances.

The bundled font assets are in `assets/fonts/` (`InterVariable.ttf`, its
`OFL.txt`, and provenance notes).

### Typography example

```sh
crystal run examples/fonts.cr -- \
  --headless \
  --screenshot fonts.png \
  --dump-tree fonts.json
```

![Inter typography through the headless renderer](fonts.png)

The calculator example also uses Inter. It supports the same headless and
windowed modes:

```sh
crystal run examples/calculator.cr -- --headless --screenshot calculator.png
```

![Calculator using Inter](calculator.png)

## Build a counter

The same app supports both modes:

```crystal
require "crune"

count = 0

title = Crune::Text.new(id: "title", text: "Counter", font_scale: 3)
count_text = Crune::Text.new(id: "count", text: "0", font_scale: 5)
button = Crune::Button.new(id: "increment", label: "Increment", width: 180.0)

root = Crune::Box.new(
  id: "root",
  direction: :column,
  padding: 24.0,
  gap: 12.0,
  background: "#0B0F17",
)
root << title << count_text << button

button.on_click do
  count += 1
  count_text.label = count.to_s
end

# Yoga + WgpuRenderer are the defaults. The GPU is initialized lazily.
app = Crune::App.new(root, width: 400, height: 300)

# Desktop mode: real-time GLFW/WebGPU loop.
app.run_windowed(title: "Counter", width: 400, height: 300)

# Or headless mode, using the same app:
# app.click("increment")
# app.tick
# puts app.node("count").label # => 1
# app.screenshot("counter.png")
# app.dump_tree("counter.json")
# app.renderer.close
```

Choose backends explicitly when needed:

```crystal
app = Crune::App.new(
  root,
  width: 400,
  height: 300,
  layout_engine: Crune::FlexLayout.new,      # compatibility layout fallback
  renderer: Crune::SoftwareRenderer.new,    # headless only
)
```

`WgpuRenderer` initializes its wgpu instance/adapter/device lazily on the first
render or surface attachment. `run_windowed` detaches the surface when the loop
ends; call `renderer.close` to release the rest of the GPU context.

## Desktop window and input

`GlfwWindow`:

- Initializes GLFW with `GLFW_NO_API`, so wgpu exclusively owns presentation.
- Exposes framebuffer/window sizes and a framebuffer-resize callback.
- Converts cursor coordinates to framebuffer pixels for HiDPI-correct layout.
- Provides native handles for Wayland, X11, Cocoa/Metal, and Win32 surfaces.

`App#run_windowed`:

1. Attaches a `WGPUSurface` created from the GLFW native handle.
2. Configures the surface with the adapter-preferred format and framebuffer
   size.
3. Polls GLFW, converts pointer positions to the deepest interactive node, and
   enqueues `Hover` / `Click` / `KeyPress`.
4. Computes real-time `dt` with `Time.monotonic`, advances springs, and relayouts
   with Yoga.
5. Reuses the same `QuadBuilder` + WGSL quad pass to render and present.
6. Reconfigures the swapchain and layout viewport on resize callbacks.

Headless events remain fully scripted and deterministic; desktop events share
the queue but are driven by the OS.

## Headless testing contract

| Method | Behavior |
| --- | --- |
| `app.click(id)` | Validates the ID and enqueues a `Click` |
| `app.hover(id)` | Validates the ID and enqueues a `Hover` |
| `app.key_press(key, node_id: nil)` | Enqueues a key event for a node or the focused node |
| `app.tick(span = 16.milliseconds)` | Drains events, steps animations, runs frame hooks, relayouts |
| `app.advance_time(span)` | Drains events, fast-forwards animations in fixed simulation steps, relayouts |
| `app.resize_to(width, height)` | Updates the layout viewport |
| `app.hit_test(x, y, interactive_only: true)` | Finds the deepest node at a point |
| `app.render` | Returns an offscreen `Frame` |
| `app.screenshot(path)` | Renders and writes a PNG |
| `app.tree_snapshot` | Returns a serializable `TreeSnapshot` |
| `app.dump_tree(path)` | Writes pretty accessibility/layout JSON |
| `app.run_windowed(...)` | Runs the real-time GLFW/WebGPU desktop loop |
| `renderer.close` | Releases cached GPU resources |

Events are applied on `tick` (or `advance_time`), mirroring a real event loop.

### Tree JSON

Every node in `tree.json` has the following shape:

```json
{
  "id": "increment",
  "role": "button",
  "label": "Increment",
  "state": {
    "hovered": false,
    "focused": true,
    "pressed": false
  },
  "frame": { "x": 36.0, "y": 256.0, "width": 180.0, "height": 50.0 },
  "style": {
    "flex_direction": "row",
    "padding": 14.0,
    "margin": 0.0,
    "gap": 0.0,
    "flex_grow": 0.0,
    "background": "#2563EB",
    "foreground": "#FFFFFF",
    "border_color": "#3B82F6",
    "border_width": 1.0,
    "font_scale": 2,
    "font_family": "inter",
    "font_size": 18
  },
  "children": []
}
```

The top-level object contains `viewport` and `root`.

## Animations

Springs are value structs with deterministic fixed-substep integration:

```crystal
app.register_spring(
  "panel",
  initial: 0.0,
  target: 1.0,
  stiffness: 170.0,
  damping: 26.0,
)

app.on_frame do
  progress = app.spring_value("panel")
  # Apply `progress` to labels, styles, or future transform properties.
  nil
end

app.advance_time(2.seconds) # immediately reaches 1.0, without sleeping
app.spring_at_rest?("panel") # => true
```

In windowed mode the clock is driven by real frame deltas; in headless mode it
is driven only by `tick`/`advance_time`.

## Architecture

| File | Responsibility |
| --- | --- |
| `src/ui/node.cr` | Widget tree, styles, geometry, accessibility state, JSON snapshots |
| `src/ui/layout.cr` | `Size`, `LayoutEngine`, and the legacy `FlexLayout` |
| `src/ui/layout/yoga_layout.cr` | Yoga tree construction, measurement callbacks, absolute frame copy, and recursive cleanup |
| `src/bindings/lib_yoga.cr` | C FFI to `libyogacore` |
| `src/bindings/lib_freetype.cr` | Minimal public-prefix C FFI to FreeType 2 |
| `src/ui/font.cr` | Runtime font face, metrics/glyph caches, UTF-8 glyph runs, kerning |
| `src/ui/fonts.cr` | Process-global named font registry and fallback resolution |
| `src/ui/text_metrics.cr` | Font-aware measurement with BitmapFont fallback |
| `src/ui/text_painter.cr` | Shared text positioning and glyph-run emission |
| `src/ui/window/glfw_window.cr` | GLFW FFI, window lifecycle, callbacks, native handles, input records |
| `src/ui/renderer.cr` | `Renderer`, `Frame`, PNG output, and `SoftwareRenderer` |
| `src/ui/renderer/quad_builder.cr` | Tree-to-colored-quads expansion, including borders and antialiased glyph runs |
| `src/ui/renderer/wgpu_renderer.cr` | Offscreen/surface GPU targets, WGSL quad pipeline, readback, swapchain resize |
| `src/ui/events.cr` | OS-independent events and FIFO `EventQueue` |
| `src/ui/spring.cr` | Deterministic damped spring |
| `src/ui/app.cr` | Headless shell + windowed input loop, event bridge, animation clock, PNG/JSON export |
| `src/ui/bitmap_font.cr` | Legacy 5×7 text measurement and glyph fallback |
| `assets/fonts/InterVariable.ttf` | Inter 4.1 variable reference font (SIL OFL 1.1) |
| `scripts/install_yoga.sh` | Installs `libyogacore` via apt or CMake |
| `scripts/install_glfw.sh` | Installs GLFW 3.4 development files |
| `scripts/install_freetype.sh` | Installs FreeType 2 development files |

### Yoga layout

`YogaLayoutEngine` builds a temporary Yoga node for every Crystal widget,
mirrors the style, and attaches a per-leaf measurement callback for text and
button intrinsics. It calls `YGNodeCalculateLayout` with the viewport size, then
walks the Yoga tree accumulating parent offsets into absolute `Rect`s. The
temporary Yoga tree is always released with `YGNodeFreeRecursive` in an `ensure`
block, and measurement-context allocations are freed in the same block.

`TextMetrics` uses the same resolved font and cached FreeType metrics as the
renderers, so JSON bounds and rasterized glyphs agree. Without a registered font,
the exact 5×7 bitmap measurements remain in effect.

### GPU rendering

`WgpuRenderer` uses one shader and quad batch for both targets:

1. Create a headless `WGPU::Instance`, surface-compatible adapter, and device.
2. For windows, create a `WGPUSurface` from the GLFW native handle, configure
   it with the preferred format and current framebuffer size.
3. Expand the tree into quads (backgrounds, borders, focus rings, and
   antialiased glyph alpha runs).
4. Render into either the live surface texture or an offscreen
   `RGBA8Unorm` texture.
5. Windowed: present the surface. Headless: copy into a `MapRead | CopyDst`
   staging buffer with 256-byte-aligned `bytes_per_row`, map it, strip padding,
   and build a `stumpy_png`-backed frame.

The target texture, pipeline, and device are cached between frames. Call
`renderer.close` to release them explicitly.

### Current scope

- Borders are rendered as colored quads; rounded-corner clipping is not exposed
  by `Style` yet.
- The 5×7 bitmap font remains as the no-font fallback; it is no longer the only
  text backend.
- FreeType's `FT_Get_Kerning` reads legacy kern tables. Fonts with only GPOS
  kerning (including Inter 4.1) render with unkerned advances.
- Windowed presentation was exercised on Linux/X11 and Wayland; Cocoa/Metal
  and Win32 native-handle paths are implemented behind compile-time platform
  gates but were not run on this host.
- The GPU path renders every quad each frame; there is no incremental damage
  tracking yet.

## Tests

```sh
crystal spec
```

The 56 specs cover layout arithmetic, Yoga flex-grow/margins, nested intrinsic
sizes, JSON serialization/deserialization, event-queue ordering, scripted
clicks/hover/keys, viewport resizing, hit testing, software PNG output,
deterministic spring time travel, GPU offscreen readback, FreeType face loading,
font metric scaling, missing-glyph handling, legacy-table kerning, bitmap
fallback parity, font-aware layout, and font rendering through both software and
wgpu paths.

Desktop behavior was additionally exercised by launching the real GLFW window,
clicking the button with X11 input, pressing Enter after focus, resizing the
window, and capturing the presented frames. A Wayland run presented all 120
controlled frames successfully.

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for release notes.

## License

MIT. See [LICENSE](LICENSE).
