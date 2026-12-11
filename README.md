# Crune

Crune is an **agent-first GUI library for Crystal**, inspired by
[Rust's `rune`](https://github.com/anomalyco/rune). It supports two first-class
modes over the same widget tree, layout engine, event queue, spring clock, and
WGSL render pass:

- **Desktop:** a live GLFW window with a WebGPU surface, mouse/key input, and
  live resizing.
- **Headless:** no window and no GLFW initialization; render offscreen to a PNG
  and dump the accessibility/layout tree as JSON.

![Crune running in a GLFW window](windowed.png)

Under the hood:

- **Layout:** Meta's [Yoga](https://github.com/facebook/yoga) flexbox engine via
  a Crystal C FFI (`libyogacore`)
- **Window:** GLFW 3.4 with `GLFW_CLIENT_API = GLFW_NO_API`
- **GPU rendering:** [`raj/wgpu-cr`](https://github.com/raj/wgpu-cr) and
  wgpu-native, targeting an offscreen texture or a live window surface
- **Fallback rendering:** the original pure-Crystal `stumpy_png` software
  rasterizer, for headless mode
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
- Vulkan (or another wgpu backend supported by wgpu-native); a software Vulkan
  driver such as lavapipe is sufficient
- `curl` and `unzip` for the wgpu-native post-install download

### Install

```sh
# Ubuntu/Debian install libyoga-dev/libglfw3-dev; other Linux systems build
# Yoga with CMake and install GLFW through their package manager.
./scripts/install_yoga.sh
./scripts/install_glfw.sh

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
  "frame": { "x": 36.0, "y": 208.0, "width": 180.0, "height": 42.0 },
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
    "font_scale": 2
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
| `src/ui/window/glfw_window.cr` | GLFW FFI, window lifecycle, callbacks, native handles, input records |
| `src/ui/renderer.cr` | `Renderer`, `Frame`, PNG output, and `SoftwareRenderer` |
| `src/ui/renderer/quad_builder.cr` | Tree-to-colored-quads expansion, including borders and bitmap glyphs |
| `src/ui/renderer/wgpu_renderer.cr` | Offscreen/surface GPU targets, WGSL quad pipeline, readback, swapchain resize |
| `src/ui/events.cr` | OS-independent events and FIFO `EventQueue` |
| `src/ui/spring.cr` | Deterministic damped spring |
| `src/ui/app.cr` | Headless shell + windowed input loop, event bridge, animation clock, PNG/JSON export |
| `src/ui/bitmap_font.cr` | Shared text measurement and 5x7 glyphs |
| `scripts/install_yoga.sh` | Installs `libyogacore` via apt or CMake |
| `scripts/install_glfw.sh` | Installs GLFW 3.4 development files |

### Yoga layout

`YogaLayoutEngine` builds a temporary Yoga node for every Crystal widget,
mirrors the style, and attaches a per-leaf measurement callback for text and
button intrinsics. It calls `YGNodeCalculateLayout` with the viewport size, then
walks the Yoga tree accumulating parent offsets into absolute `Rect`s. The
temporary Yoga tree is always released with `YGNodeFreeRecursive` in an `ensure`
block, and measurement-context allocations are freed in the same block.

Because layout and rendering both use the shared 5x7 font metrics, the JSON
bounds and rendered glyphs agree.

### GPU rendering

`WgpuRenderer` uses one shader and quad batch for both targets:

1. Create a headless `WGPU::Instance`, surface-compatible adapter, and device.
2. For windows, create a `WGPUSurface` from the GLFW native handle, configure
   it with the preferred format and current framebuffer size.
3. Expand the tree into quads (backgrounds, borders, focus rings, glyph pixels).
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
- The bundled font is a monospaced 5x7 placeholder that folds lowercase to
  uppercase.
- Windowed presentation was exercised on Linux/X11 and Wayland; Cocoa/Metal
  and Win32 native-handle paths are implemented behind compile-time platform
  gates but were not run on this host.
- The GPU path renders every quad each frame; there is no incremental damage
  tracking yet.

## Tests

```sh
crystal spec
```

The 38 specs cover layout arithmetic, Yoga flex-grow/margins, nested intrinsic
sizes, JSON serialization/deserialization, event-queue ordering, scripted
clicks/hover/keys, viewport resizing, hit testing, software PNG output,
deterministic spring time travel, and GPU offscreen readback at the button
rectangle from `tree.json` (including a viewport whose row stride requires
staging-buffer padding).

Desktop behavior was additionally exercised by launching the real GLFW window,
clicking the button with X11 input, pressing Enter after focus, resizing the
window, and capturing the presented frames. A Wayland run presented all 120
controlled frames successfully.

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for release notes.

## License

MIT. See [LICENSE](LICENSE).
