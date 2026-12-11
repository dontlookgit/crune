# Crune

Crune is an **agent-first GUI library for Crystal**, inspired by
[Rust's `rune`](https://github.com/anomalyco/rune). It runs the same widget tree,
Yoga layout, event queue, and render pass in two first-class modes:

- **Desktop:** a live GLFW window with a WebGPU surface, mouse/keyboard/scroll
  input, and HiDPI-aware rendering.
- **Headless:** no window and no GLFW initialization; render an offscreen PNG,
  inspect the accessibility/layout tree as JSON, and drive deterministic flows.

<p align="center">
  <img src="gallery.png" width="900" alt="Crune Gallery running with the v1.0 DSL, dark theme, scrolling, and text input">
</p>

*The v1.0 gallery: block DSL, Inter typography, dark theme, clipped scrolling,
text input, focus rings, and scripted interactions.*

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
- **Inspection:** serialized laid-out widget/accessibility trees, including
  clipping, focus, text values, and scroll metadata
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

## What's in v1.0

- Declarative `Box`, `Text`, `Button`, `TextInput`, and `ScrollView` widgets
- A compact `Crune.app` block DSL with `column`, `row`, `box`, `text`, `button`,
  `text_input`, `scroll_view`, and `spacer`
- `Theme.dark` and `Theme.light`, token remapping via `app.apply_theme`, and
  standard tokens for background, surface, hover, border, primary, text,
  muted text, and radius
- Focus management:
  - `app.focused_node_id`
  - click-to-focus
  - Tab / Shift+Tab cycling
  - global `app.on_key` handlers
- Single-line `TextInput` editing:
  - placeholder and value
  - blinking caret
  - character entry through GLFW or `app.type_text`
  - Backspace, Delete, Left, Right, Home, End
  - Ctrl/Cmd+C and Ctrl/Cmd+V
  - focus/value fields in tree JSON
- Clipped scrolling:
  - inherited clip rectangles
  - clamped horizontal and vertical offsets
  - mouse-wheel input in desktop mode
  - deterministic `app.scroll(node_id, dy, dx = 0)`
  - GPU scissor rectangles in the wgpu renderer
- HiDPI separation:
  - Yoga and app coordinates stay logical
  - GLFW cursor coordinates stay logical
  - wgpu targets, glyph rasterization, quads, and scissors use physical pixels
- Deterministic JSON flows with `--script` for click, hover, type, scroll,
  key, and advance-time actions
- Runtime TTF/OTF fonts, per-node font family/size, and exact bitmap fallback
- Headless PNG + accessibility JSON export
- A gallery example plus a counter, calculator, and typography example

## New since 1.0 (unreleased)

- **Reactive views.** `Crune.view` reruns its block after every input and
  reconciles the new tree with the old one by node id. Focus, hover, caret,
  typed text, toggles, and scroll offsets carry over between rebuilds.
- **Tree mutation.** `insert`, `remove`, `detach`, `clear_children`, and
  `replace_children`, with duplicate ids rejected at the next layout.
- **Richer flexbox.** `align_items`, `align_self`, `justify_content`,
  `flex_shrink`, `flex_wrap`, min/max sizes, and absolute positioning.
- **Shapes and text.** A `radius` style for antialiased rounded corners and
  borders (identical SDF in both renderers), plus `text_wrap` for paragraphs.
- **Controls.** `Checkbox`, `Switch`, `ProgressBar`, a `divider`, and a
  `disabled` state that blocks input, skips focus, and dims a whole subtree.
- **Agent tooling.**
  - CSS-like selectors through `app.query`.
  - `expect` assertions inside JSON flows.
  - A compact tree format sized for model context.
  - A Model Context Protocol server: `--mcp` on any app built with
    `Crune::CLI.run`.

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

## Gallery

The gallery exercises the full v1.0 surface. It supports dark/light themes,
windowed mode, headless output, and JSON flows.

```sh
# Desktop window
crystal run examples/gallery.cr

# Deterministic headless image and tree
crystal run examples/gallery.cr -- \
  --headless \
  --theme dark \
  --script examples/gallery-flow.json \
  --screenshot gallery.png \
  --dump-tree gallery_tree.json

# Try the light palette
crystal run examples/gallery.cr -- \
  --headless --theme light \
  --screenshot gallery-light.png
```

The checked-in `gallery.png` and `gallery_tree.json` were generated with:

```sh
crystal run examples/gallery.cr -- \
  --headless --script examples/gallery-flow.json \
  --screenshot gallery.png --dump-tree gallery_tree.json
```


## More examples

```sh
# Inter-powered calculator
crystal run examples/calculator.cr
crystal run examples/calculator.cr -- --headless --screenshot calculator.png

# Typography showcase
crystal run examples/fonts.cr -- --headless --screenshot fonts.png

# Reactive todo list with a scripted, self-checking flow
crystal run examples/todo.cr
crystal run examples/todo.cr -- --script examples/todo-flow.json --screenshot todo.png
```

<p align="center">
  <img src="calculator-example.png" width="420" alt="Crune Calculator with Inter typography">
</p>

## Build a counter with the DSL

```crystal
require "crune"

count = 0

# Crune.view reruns this block after each input, so the UI is a plain
# function of `count`. Nodes are matched by id between rebuilds.
app = Crune.view("Counter", 400, 300, theme: Crune::Theme.dark) do
  text "Counter", id: "title", font_size: 30
  text count.to_s, id: "count", font_size: 48, color: "#60A5FA"

  button "Increment", id: "increment" do
    count += 1
  end
  button "Reset", id: "reset", disabled: count == 0 do
    count = 0
  end
end

# Desktop: real-time GLFW/WebGPU loop.
# app.run_windowed(title: "Counter", width: 400, height: 300)

# Headless: same app, deterministic output.
app.click("increment")
app.tick
puts app.node("count").label       # => 1
app.screenshot("counter.png")
app.dump_tree("counter.json")
app.renderer.close
```

Choose backends explicitly when needed:

```crystal
app = Crune.app(
  "Counter", 400, 300,
  renderer: Crune::SoftwareRenderer.new,       # headless only
  layout_engine: Crune::FlexLayout.new,        # compatibility fallback
) do
  text "Counter", id: "title"
end
```

`Crune.app` uses `WgpuRenderer` and `YogaLayoutEngine` by default. GPU
initialization is lazy, so constructing an app does not require a GPU.

`Crune.app` builds its tree once; keep it when you want to mutate nodes yourself
(`label=`, `root << node`, `node.remove(child)`). `Crune.view` takes the same
arguments and rebuilds on demand. Call `app.invalidate!` after changing state
outside an event handler. Retained widget state yields to the view when the
view changes the value it passes in. For example, `text_input value: ""`
clears an input after submit.

## Layout and style options

Every widget constructor and DSL method accepts these style keywords. Enum
values take symbols or strings (`:space_between`, `"space_between"`).

| Option | Values |
| --- | --- |
| `direction` | `:column` (default), `:row` |
| `align_items`, `align_self` | `:auto`, `:start`, `:center`, `:end`, `:stretch`, `:baseline` |
| `justify_content` | `:start`, `:center`, `:end`, `:space_between`, `:space_around`, `:space_evenly` |
| `flex_grow`, `flex_shrink`, `flex_wrap` | `Float64`, `Float64`, `Bool` |
| `width`, `height`, `min_*`, `max_*` | logical pixels |
| `position`, `top`/`right`/`bottom`/`left` | `:relative`/`:absolute`, logical pixels |
| `padding`, `margin`, `gap`, `border_width` | logical pixels |
| `radius` | corner radius for backgrounds, borders, and focus rings |
| `text_wrap` | wrap text to the frame width |
| `background`, `foreground`, `border` | `"#RRGGBB"`, `"#RRGGBBAA"`, or `Color` |

## Controls

```crystal
Crune.view("Settings", 360, 240) do
  switch "Dark mode", id: "dark", checked: dark do |value|
    dark = value
  end
  checkbox "Send reports", id: "reports", checked: reports do |value|
    reports = value
  end
  progress_bar 0.4, id: "upload", label: "Upload"
  divider
  button "Delete account", id: "delete", disabled: !admin
end
```

Checkboxes and switches toggle on click, Enter, or Space. They expose
`checked` in tree JSON; progress bars expose `progress`. A disabled node, and
every node under it, ignores queued input, leaves Tab order and hit testing,
renders dimmed, and reports `"disabled": true` in its state.

## Selectors

`app.query(selector)`, `app.query_one`, and `app.find!` match nodes with a
small CSS-like grammar:

| Form | Example |
| --- | --- |
| role or `*` | `button`, `text_input`, `*` |
| id | `#save` |
| attribute (`=`, `*=`, `^=`, `$=`) on `label`, `value`, `id`, `role` | `button[label="Save"]`, `[id^=todo-]` |
| pseudo-class | `:focused`, `:hovered`, `:pressed`, `:disabled`, `:enabled`, `:checked`, `:unchecked`, `:visible`, `:interactive` |
| descendant | `#sidebar button:enabled` |

Flows and MCP tools accept `"select"` (a selector) or `"target"` (an id, or a
selector when no node has that id) wherever they take a node.

## Themes

```crystal
app = Crune.app("Settings", 640, 480, theme: Crune::Theme.light) do
  text "Settings", id: "title"
  text_input "Search", id: "search"
end

# Both forms remap standard tokens across a live tree. Custom colors that do
# not match the previous theme are preserved.
app.apply_theme(Crune::Theme.dark)
app.theme = Crune::Theme.light
```

Available tokens:

```crystal
theme.background
theme.surface
theme.surface_hover
theme.border
theme.primary
theme.text
theme.text_muted
theme.radius
```

## Text input and focus

```crystal
name = nil

app = Crune.app("Profile", 400, 240) do
  name = text_input "Your name", id: "name", value: "Ada"
  button "Save", id: "save" do
    puts "saved #{name.not_nil!.value}"
  end
end

app.click("name")
app.tick
app.type_text("name", " Lovelace")
app.key_press("Left")
app.key_press("Backspace")
app.tick

app.key_press("Tab")                 # focus Save
app.key_press("Tab", ["shift"])      # back to the name input
app.key_press("v", ["control"])      # paste into the focused input
```

- `app.focused_node_id` is the stable focus identifier.
- Clicking a focusable widget focuses it.
- Tab and Shift+Tab cycle through buttons, text inputs, and nodes with input
  handlers.
- `app.on_key` sees every queued key event before focused-node dispatch.
- `app.type_text` is the deterministic equivalent of GLFW character input.
- Ctrl/Cmd+C and Ctrl/Cmd+V use the active GLFW clipboard in desktop mode and an
  app-local clipboard in headless mode.

## Scrolling

`ScrollView` clips its descendants to its frame intersected with ancestor clips.
Content extents are measured after Yoga layout, offsets are clamped, and only
then is the child subtree translated.

```crystal
app = Crune.app("Feed", 480, 360) do
  scroll_view id: "feed", height: 180.0, gap: 8.0 do
    20.times do |index|
      text "Item #{index + 1}", id: "item-#{index}"
    end
  end
end

app.scroll("feed", 64.0)       # positive dy reveals lower content
app.scroll("feed", 0.0, 24.0)  # horizontal offset
app.tick
```

In a live window, the mouse wheel over a scroll view becomes a `Scroll` event.
The same clipped geometry and scissor rectangles are used by headless and
windowed rendering.

## JSON flows

`examples/hello.cr` and `examples/gallery.cr` accept `--script FILE`. A flow is
either a bare JSON array or an object with an `"actions"` array:

```json
{
  "actions": [
    { "type": "click", "node": "project-name" },
    { "type": "type", "node": "project-name", "text": "Crune" },
    { "type": "key", "node": "project-name", "key": "End" },
    { "type": "click", "node": "new-item" },
    { "type": "scroll", "node": "activity", "dy": 58 },
    { "type": "advance_time", "seconds": 0.25 }
  ]
}
```

Supported actions:

| Type | Fields | Behavior |
| --- | --- | --- |
| `click` | `node` or `id` | Queue a click and tick |
| `hover` | `node` or `id` | Move hover state and tick |
| `type` | `node`/`id`, `text` | Insert into a text input and tick |
| `scroll` | `node`/`id`, `dy`, optional `dx` | Scroll and tick |
| `key` | `node`/`id`, `key`, optional `modifiers` | Queue a key event and tick |
| `fill` | target, `text` | Replace a text input's whole value and tick |
| `press` / `release` | target (optional for `release`) | Hold or release the pointer |
| `focus` | target | Move keyboard focus |
| `advance_time` | `seconds` or `duration` | Fast-forward the deterministic clock |
| `tick` | — | Apply queued input and rebuild |
| `resize` | `width`, `height` | Change the logical viewport |
| `screenshot` / `dump_tree` | `path`, optional `compact` | Write output mid-flow |
| `expect` | target, plus checks | Assert state; a failure stops the flow |

Every node-taking action accepts `node`/`id`, `select`, or `target`. `expect`
checks any of:

- `label`, `label_contains`, `value`
- `checked`, `progress`
- `focused`, `hovered`, `disabled`, `visible`
- `exists`, or `count` (with `select`)

A failed check raises `Crune::ExpectationFailed`, naming the action index and
the actual value. The example CLIs then exit with status 2, so flows double as
CI tests:

```json
{ "type": "expect", "select": "#list checkbox:checked", "count": 2 }
```

`Crune::ScriptRunner.run(app, path)` is also available directly from tests.

## Agents over MCP

Any app whose `main` goes through `Crune::CLI.run` can serve the
[Model Context Protocol](https://modelcontextprotocol.io) on stdio:

```sh
crystal build examples/todo.cr -o todo
./todo --mcp              # headless; add --window to also show the desktop UI
```

The server provides these tools: `get_tree` (compact by default), `query`,
`screenshot` (returns a PNG image), `click`, `hover`, `type`, `fill`, `key`,
`scroll`, `focus`, `advance_time`, `resize`, `expect`, and `run_flow`. Failures
come back as tool results with `isError: true`, so an agent can read them and
retry. Logs go to stderr.

A typical MCP client entry:

```json
{ "mcpServers": { "todo": { "command": "/path/to/todo", "args": ["--mcp"] } } }
```

Embed it yourself with `Crune::MCPServer.new(app).serve(STDIN, STDOUT)`, or call
`handle_line` from tests.

`app.compact_tree` (`--dump-tree FILE --compact`) is the token-friendly tree.
Each node has:

- `[x, y, w, h]` frames;
- label, value, checked and progress;
- a list of active state flags;
- `hidden: true` when it is clipped out of view.

Styles are omitted.

### Writing your own CLI

```crystal
Crune::CLI.run("My App", 800, 600) do |options|
  Crune.view("My App", options.width, options.height,
    theme: options.theme, renderer: options.renderer) do
    text "Hello", id: "hello"
  end
end
```

`CLI.run` parses the options below, runs flows, writes screenshots and trees,
serves MCP, or opens the window.

## Headless counter

```sh
crystal run examples/hello.cr -- \
  --headless \
  --screenshot frame.png \
  --dump-tree tree.json

crystal run examples/hello.cr -- \
  --headless \
  --script examples/hello-flow.json \
  --screenshot frame.png \
  --dump-tree tree.json
```

![Headless counter render](frame.png)

`--screenshot`, `--dump-tree`, `--script`, and `--mcp` imply headless mode even if
`--headless` is omitted. The headless path does **not** call `glfwInit` and works
without `DISPLAY` or `WAYLAND_DISPLAY`.

Software fallback:

```sh
crystal run examples/hello.cr -- \
  --headless --renderer software \
  --screenshot frame.png --dump-tree tree.json
```

### CLI options

| Option | Description |
| --- | --- |
| `--headless` | Skip GLFW entirely and render offscreen |
| `--renderer NAME` | `wgpu` (default) or `software`; windowed mode requires `wgpu` |
| `--theme NAME` | `dark` (default) or `light` |
| `--script FILE` | Run deterministic flow actions before rendering |
| `--screenshot FILE` | Headless: render the current frame to an RGBA PNG |
| `--dump-tree FILE` | Headless: write the accessibility/layout tree as pretty JSON |
| `--compact` | Write `--dump-tree` in the compact agent format |
| `--mcp` | Serve the Model Context Protocol on stdin/stdout (headless) |
| `--window` | With `--mcp`, also open the desktop window |
| `--width PIXELS` | Window/viewport width |
| `--height PIXELS` | Window/viewport height |
| `--advance SECONDS` | Fast-forward all registered springs by N seconds |
| `-h`, `--help` | Show CLI help |

## Desktop window and input

`GlfwWindow`:

- Initializes GLFW with `GLFW_NO_API`, so wgpu exclusively owns presentation.
- Exposes framebuffer/window sizes, `content_scale`, and a resize callback.
- Keeps cursor coordinates in logical window pixels for Yoga hit testing.
- Bridges character, key, cursor, mouse-button, and scroll callbacks.
- Reads/writes the native clipboard.
- Provides native handles for Wayland, X11, Cocoa/Metal, and Win32 surfaces.

`App#run_windowed`:

1. Attaches a `WGPUSurface` created from the GLFW native handle.
2. Configures the surface with the adapter-preferred format and physical
   framebuffer size.
3. Polls GLFW, hit-tests logical coordinates against clipped interactive nodes,
   and enqueues `Hover`, `Click`, `KeyPress`, `TypeText`, and `Scroll` events.
4. Computes real-time `dt` with `Time.monotonic`, advances springs, and
   relayouts with Yoga.
5. Reuses the same `QuadBuilder` + WGSL quad pass to render and present.
6. Reconfigures the swapchain and layout viewport on resize callbacks.

For automated smoke runs:

```sh
CRUNE_WINDOW_FRAMES=180 crystal run examples/hello.cr
CRUNE_GLFW_PLATFORM=x11 crystal run examples/hello.cr
CRUNE_GLFW_PLATFORM=wayland crystal run examples/hello.cr
```

## HiDPI

Layout remains in logical pixels from top to bottom:

```text
GLFW window coordinates -> Yoga layout -> node frames / clips / hit testing
```

Rendering scales at the backend boundary:

```text
logical frame * content_scale -> wgpu target pixels
font size * content_scale      -> FreeType glyph rasterization
clip * content_scale           -> GPU scissor rectangle
```

`WgpuRenderer#pixel_scale` defaults to `1.0` for deterministic headless tests.
Windowed mode updates it from `GlfwWindow#content_scale`; offscreen tests can set
it explicitly:

```crystal
renderer = Crune::WgpuRenderer.new
renderer.pixel_scale = 2.0
app = Crune::App.new(root, width: 400, height: 300, renderer: renderer)
frame = app.render
frame.width  # => 800 physical pixels
frame.height # => 600 physical pixels
```

## Fonts

Real fonts are opt-in at runtime. With no registered font, Crune uses the
original 5×7 bitmap font exactly as before.

```crystal
Crune::Fonts.register("inter", "assets/fonts/InterVariable.ttf")
Crune::Fonts.default = "inter"

title = Crune::Text.new(
  id: "title",
  text: "Real fonts in Crystal",
  font_family: "inter",
  font_size: 32,
)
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
glyphs agree in both renderers, including HiDPI scaling.

The bundled font assets are in `assets/fonts/` (`InterVariable.ttf`, its
`OFL.txt`, and provenance notes).

## Headless testing contract

| Method | Behavior |
| --- | --- |
| `app.click(id)` | Validates the ID and enqueues a `Click` |
| `app.hover(id)` | Validates the ID and enqueues a `Hover` |
| `app.key_press(key, modifiers = [], node_id: nil)` | Enqueues a key event |
| `app.type_text(id, text)` | Enqueues text insertion for a `TextInput` |
| `app.scroll(id, dy, dx = 0.0)` | Enqueues a scroll offset change |
| `app.focus(id)` | Immediately moves accessibility focus |
| `app.tick(span = 16.milliseconds)` | Drains events, steps animations, relayouts |
| `app.advance_time(span)` | Fast-forwards animations in fixed steps |
| `app.resize_to(width, height)` | Updates the logical layout viewport |
| `app.hit_test(x, y, interactive_only: true)` | Finds the deepest clipped node |
| `app.render` | Returns an offscreen `Frame` |
| `app.screenshot(path)` | Renders and writes a PNG |
| `app.tree_snapshot` | Returns a serializable `TreeSnapshot` |
| `app.dump_tree(path)` | Writes pretty accessibility/layout JSON |
| `app.on_key { |event| }` | Registers a global key handler |
| `app.apply_theme(theme)` | Remaps standard theme tokens in place |
| `app.run_windowed(...)` | Runs the real-time GLFW/WebGPU loop |
| `renderer.close` | Releases cached GPU resources |

Events are applied on `tick` (or `advance_time`), mirroring a real event loop.

### Tree JSON

Every node includes its computed frame, inherited clip, focus state, optional
text-input value, optional scroll metadata, and style. For example:

```json
{
  "id": "project-name",
  "role": "text_input",
  "label": "Project name",
  "state": {
    "hovered": false,
    "focused": true,
    "pressed": false
  },
  "frame": { "x": 284.0, "y": 246.0, "width": 526.0, "height": 44.0 },
  "clip": { "x": 266.0, "y": 228.0, "width": 670.0, "height": 342.0 },
  "value": "Crune v1 · Atlas",
  "scroll_offset_x": null,
  "scroll_offset_y": null,
  "content_width": null,
  "content_height": null,
  "style": {
    "flex_direction": "row",
    "padding": 10.0,
    "margin": 0.0,
    "gap": 0.0,
    "flex_grow": 1.0,
    "background": "#0B0F17",
    "foreground": "#F8FAFC",
    "border_color": "#2A3445",
    "border_width": 1.0,
    "font_scale": 2,
    "font_family": "inter",
    "font_size": 14
  },
  "children": []
}
```

Scroll views additionally expose `scroll_offset_x`, `scroll_offset_y`,
`content_width`, and `content_height`. The top-level object contains `viewport`
and `root`.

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
| `src/crune.cr` | Public entrypoint and version |
| `src/ui/app.cr` | Headless shell + windowed loop, events, focus, input, themes, PNG/JSON export |
| `src/ui/node.cr` | Widget tree, styles, geometry, clipping, accessibility state, JSON snapshots |
| `src/ui/dsl.cr` | `Crune.app` / `Crune.view` block DSL |
| `src/ui/theme.cr` | Dark/light theme tokens |
| `src/ui/widgets/scroll_view.cr` | Clamped scrolling and post-layout content translation |
| `src/ui/widgets/text_input.cr` | Value editing, cursor, placeholder, blink state |
| `src/ui/widgets/controls.cr` | `Checkbox`, `Switch`, `ProgressBar` |
| `src/ui/script_runner.cr` | JSON flow actions and `expect` assertions |
| `src/ui/selector.cr` | CSS-like node selectors |
| `src/ui/compact_tree.cr` | Token-friendly tree for agents |
| `src/ui/mcp_server.cr` | Model Context Protocol server over stdio |
| `src/ui/cli.cr` | Shared example/app command line (`Crune::CLI.run`) |
| `src/ui/layout.cr` | `Size`, `LayoutEngine`, and the legacy `FlexLayout` |
| `src/ui/layout/yoga_layout.cr` | Yoga tree construction and intrinsic measurement |
| `src/ui/font.cr` | Runtime font face, metrics/glyph caches, UTF-8 glyph runs, kerning |
| `src/ui/fonts.cr` | Process-global named font registry and fallback resolution |
| `src/ui/text_metrics.cr` | Font-aware measurement with BitmapFont fallback |
| `src/ui/text_painter.cr` | Shared logical-to-physical text positioning and glyph runs |
| `src/ui/window/glfw_window.cr` | GLFW FFI, callbacks, clipboard, logical cursor, content scale |
| `src/ui/renderer.cr` | `Renderer`, `Frame`, PNG output, software quad rasterizer |
| `src/ui/renderer/quad_builder.cr` | Tree-to-quads expansion for both renderers: clipping, shapes, decorations, HiDPI, caret |
| `src/ui/renderer/wgpu_renderer.cr` | Offscreen/surface targets, scissor batches, swapchain resize |
| `src/ui/events.cr` | OS-independent events and FIFO queue |
| `src/ui/spring.cr` | Deterministic damped spring |
| `examples/gallery.cr` | v1.0 showcase and scripted gallery asset generator |
| `examples/hello.cr` | Reactive counter with desktop/headless/script/MCP modes |
| `examples/todo.cr` | Reactive todo list with keyed rows and a self-checking flow |
| `examples/calculator.cr` | Inter-powered calculator |
| `examples/fonts.cr` | Typography showcase |

### Clipping and scrolling

After Yoga produces fresh logical frames, `App#layout!` runs widget
`post_layout` hooks and then computes clips. A root has no clip; each child
receives (or intersects with) its parent's frame inset by the parent's border,
so children never paint over a border. Borders take part in layout: content
starts at border + padding. Scroll views measure content
from their still-untranslated children, clamp offsets, and translate descendants
by the final offsets. `QuadBuilder` emits clip rectangles in physical pixels;
the wgpu renderer turns each contiguous clip run into a scissor rectangle, while
the software renderer clips each fill directly. Both renderers draw the same
quad list. Rounded rectangles and ring borders carry a radius and stroke width
and are shaded with one signed-distance function: in WGSL on the GPU, and per
pixel in `Quad#coverage` for the software path.

### Yoga layout

`YogaLayoutEngine` builds a temporary Yoga node for every Crystal widget,
mirrors the style, and attaches a per-leaf measurement callback for text,
button, and text-input intrinsics. It calls `YGNodeCalculateLayout` with the
logical viewport size, then walks the Yoga tree accumulating parent offsets into
absolute `Rect`s. Temporary Yoga nodes and measurement contexts are released in
an `ensure` block.

### GPU rendering

`WgpuRenderer` uses one shader and quad batch for both targets:

1. Create a lazy headless `WGPU::Instance`, adapter, and device.
2. For windows, create a `WGPUSurface` from the GLFW native handle and configure
   it with the physical framebuffer size.
3. Expand the tree into physical-pixel quads (backgrounds, borders, focus rings,
   text glyph runs, and the text caret).
4. Submit contiguous clip runs with GPU scissor rectangles.
5. Headless: copy into a 256-byte-row-aligned staging buffer, map it, strip
   padding, and build a frame. Windowed: present the surface texture.

The target texture, pipeline, and device are cached between frames. Call
`renderer.close` to release them explicitly.

## Current scope

- Rounded corners shape backgrounds, borders, and focus rings. Child clips are
  still rectangular, so content does not follow the curve.
- Reactive views rebuild the entire tree after each input. That is fine for
  hundreds of nodes, but there is no partial diffing yet.
- The 5×7 bitmap font remains the no-font fallback.
- FreeType's `FT_Get_Kerning` reads legacy kern tables. Fonts with only GPOS
  kerning (including Inter 4.1) render with unkerned advances.
- Windowed presentation is exercised on Linux/X11 and Wayland. Cocoa/Metal and
  Win32 native-handle paths are implemented behind compile-time platform gates
  but were not run on this host.
- Text input is single-line; selection, IME composition, and undo are future
  work.
- The GPU path renders every quad each frame; there is no incremental damage
  tracking yet.

## Tests

```sh
crystal spec
```

The 122 specs cover layout arithmetic, tree mutation, reactive rebuilds and
retained state, flex alignment/min-max/absolute positioning, text wrapping,
rounded-shape coverage (software vs. wgpu), checkbox/switch/progress/disabled
controls, selectors, flow expectations, the compact tree, the MCP server, CLI
parsing, Yoga flex-grow/margins, nested intrinsic
sizes, event ordering, scripted clicks/hover/keys, focus cycling, text editing,
clipboard flows, caret blinking, scroll clamping/clipping, JSON
serialization/deserialization, viewport resize, hit testing, themes and the
DSL, scripted JSON flows, software PNG output, font metrics/rendering, bitmap
fallback parity, GPU offscreen readback, scissor clipping, and physical-pixel
HiDPI rendering.

Desktop behavior was additionally exercised by launching the real GLFW window,
clicking with X11 input, pressing Enter after focus, resizing the window, and
capturing presented frames. A Wayland run presented all 120 controlled frames
successfully.

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for release notes.

## License

MIT. See [LICENSE](LICENSE).
