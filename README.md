# Crune

[![Version](https://img.shields.io/badge/version-1.3.0-blue.svg)](CHANGELOG.md)
[![Crystal](https://img.shields.io/badge/crystal-%3E%3D1.18-000000.svg)](https://crystal-lang.org)
[![License](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

**Crune is an agent-first GUI library for Crystal**, inspired by
[Rust's `rune`](https://github.com/anomalyco/rune). It runs one widget tree,
Yoga layout, event queue, and render pass in two first-class modes:

- **Desktop:** a live GLFW window with a WebGPU surface, mouse and keyboard
  input, clipping, and HiDPI-aware rendering.
- **Headless:** no window and no GLFW initialization; render an offscreen PNG,
  inspect the accessibility tree as JSON, and drive deterministic flows.

<p align="center">
  <img src="examples/showcase/gallery.png" width="900" alt="Crune Gallery with the block DSL, dark theme, scrolling, and text input">
</p>

<p align="center">
  <em>The gallery example: block DSL, Inter typography, dark theme, clipped scrolling,
  text input, focus rings, and scripted interactions.</em>
</p>

## Contents

- [Why Crune](#why-crune)
- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Quick start](#quick-start)
- [Examples](#examples)
- [Core API](#core-api)
  - [Widgets and DSL](#widgets-and-dsl)
  - [Layout and style](#layout-and-style)
  - [Controls](#controls)
  - [Drawing and images](#drawing-and-images)
  - [Selectors](#selectors)
  - [Themes](#themes)
  - [Text input and focus](#text-input-and-focus)
  - [Scrolling and lists](#scrolling-and-lists)
  - [Overlays and popups](#overlays-and-popups)
  - [Animations](#animations)
  - [Fonts](#fonts)
  - [Desktop integration](#desktop-integration)
- [Automation](#automation)
  - [JSON flows](#json-flows)
  - [MCP server](#mcp-server)
  - [CLI](#cli)
- [Headless rendering](#headless-rendering)
  - [Testing API](#testing-api)
  - [Tree JSON](#tree-json)
- [Desktop mode](#desktop-mode)
  - [HiDPI](#hidpi)
- [Architecture](#architecture)
  - [Layout and clipping](#layout-and-clipping)
  - [Rendering](#rendering)
- [Current scope](#current-scope)
- [Development](#development)
- [Changelog](#changelog)
- [License](#license)

## Why Crune

A GUI should be testable the same way as application logic. Crune exposes the
same app to a human and to an agent:

```text
build tree -> Yoga layout -> queue input -> tick/fast-forward -> inspect PNG + JSON
```

The headless path has no event loop, OS window, hidden timer, or wall-clock
dependency. The desktop path adds only a thin GLFW input/render loop around the
same `App`, so scripted and real input share one event queue.

## Features

- **Reactive widget tree.** `Crune.view` rebuilds declaratively and reconciles
  by node id, retaining focus, hover, caret, text values, toggles, and scroll
  offsets.
- **Flexbox layout.** Meta Yoga through a small Crystal FFI, with a pure-Crystal
  `FlexLayout` fallback.
- **Widgets and controls.** `Box`, `Text`, `Button`, `TextInput`, `TextArea`,
  `ScrollView`, `VirtualList`, `Checkbox`, `Switch`, `ProgressBar`, `Image`,
  `Canvas`, `Shape`, `Overlay`, `Popup`, `Menu`, and `Modal`, plus dividers,
  spacing, and disabled subtrees.
- **Images and custom drawing.** PNG decoding through `Pixels`, bundled
  pure-Crystal SVG rasterization, fitted and tinted image nodes, `on_paint`
  vector callbacks, and rectangle/circle/line/polygon shapes rasterized
  identically by the software and wgpu renderers.
- **Text and fonts.** Runtime TTF/OTF loading through FreeType 2, per-node font
  family and size, alignment, tracking, weight-variant selection, wrapping,
  max-lines/ellipsis, focus/blur events, and a 5×7 bitmap fallback.
- **Desktop integration.** Text/image/file clipboard content, multi-file
  dialogs, drag-and-drop, window icons, system dark-mode queries, close and
  show/hide/reopen callbacks, keep-running-to-tray, single-instance locks,
  standard cursors, and an in-process tray API.
- **Lists and scrolling.** Clipped scrolling with sticky-bottom behavior, soft
  edge fades, and a `VirtualList` that only materializes rows near the viewport,
  with fixed or variable row heights.
- **Overlays and popups.** `z_index` paint/hit ordering, full-size overlays,
  anchored popups, context menus, and centered modals with backdrop dismissal.
- **Two renderers.** An offscreen or windowed wgpu-native path and a
  deterministic software renderer, both drawing the same quad list.
- **Inspection.** Serialized layout and accessibility trees with frames, clips,
  state, text values, and scroll metadata.
- **Agent tooling.** CSS-like selectors, assertions inside JSON flows, a compact
  tree format, and a Model Context Protocol server.
- **HiDPI correctness.** Layout stays logical while GPU targets, glyphs, quads,
  and scissor rectangles scale to physical pixels.

## Requirements

- Crystal `>= 1.18.0`
- `shards`
- Meta Yoga's `libyogacore`
- GLFW 3.4 development files
- FreeType 2 development files (`libfreetype-dev` / `freetype2`)
- Optional desktop helpers: `zenity` or `kdialog` for file dialogs, `yad` for
  the Linux tray backend, `wl-clipboard` or `xclip` for image/file clipboard
  formats
- SVG is rasterized by the bundled pure-Crystal `nanosvg` shard; external
  `rsvg-convert`, Inkscape, or ImageMagick remain optional fallbacks
- Vulkan, or another backend supported by wgpu-native; a software Vulkan driver
  such as lavapipe is sufficient
- `curl` and `unzip` for the wgpu-native post-install download

## Installation

```sh
# Ubuntu/Debian system packages; other Linux systems can use their package
# manager, with a CMake fallback for Yoga.
./scripts/install_yoga.sh
./scripts/install_glfw.sh
./scripts/install_freetype.sh

# Install Crystal dependencies and download wgpu-native.
shards install
```

The Yoga linker uses `-lyogacore`, `-lstdc++`, and `-lm`. Distribution packages
often ship only the static `libyogacore.a`; Crune's link annotation order is set
up for that case. If Yoga lives in a non-standard prefix:

```sh
crystal build ... --link-flags="-L/opt/yoga/lib"
```

Check the runtime GPU stack with:

```sh
vulkaninfo --summary
```

## Quick start

```crystal
require "crune"

count = 0

# Crune.view reruns this block after each input, so the UI is a plain function
# of `count`. Nodes are matched by id between rebuilds.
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
outside an event handler. Retained widget state yields to the view when the view
changes the value it passes in, so `text_input value: ""` clears an input after
submit.

## Examples

| Example | Description |
| --- | --- |
| `examples/gallery.cr` | Full widget and styling showcase with a scripted flow |
| `examples/hello.cr` | Reactive counter with desktop, headless, script, and MCP modes |
| `examples/todo.cr` | Reactive todo list with keyed rows and a self-checking flow |
| `examples/calculator.cr` | Inter-powered calculator |
| `examples/fonts.cr` | Typography and font-rendering showcase |
| `examples/features.cr` | Images, drawing, textarea, virtual list, popup, menu, and modal |

```sh
# Desktop
crystal run examples/gallery.cr
crystal run examples/hello.cr
crystal run examples/todo.cr
crystal run examples/calculator.cr
crystal run examples/fonts.cr
crystal run examples/features.cr

# Headless output
crystal run examples/gallery.cr -- \
  --headless --script examples/gallery-flow.json \
  --screenshot examples/showcase/gallery.png \
  --dump-tree examples/showcase/gallery-tree.json

crystal run examples/hello.cr -- \
  --headless --script examples/hello-flow.json \
  --screenshot examples/showcase/counter.png \
  --dump-tree examples/showcase/counter-tree.json

crystal run examples/calculator.cr -- \
  --headless --screenshot examples/showcase/calculator.png

crystal run examples/fonts.cr -- \
  --headless --screenshot examples/showcase/fonts.png

crystal run examples/features.cr -- \
  --headless --screenshot examples/showcase/features.png \
  --dump-tree examples/showcase/features-tree.json
```

<p align="center">
  <img src="examples/showcase/calculator.png" width="260" alt="Crune calculator example">
  <img src="examples/showcase/fonts.png" width="420" alt="Crune typography example">
  <img src="examples/showcase/features.png" width="560" alt="Crune 1.3 features example">
</p>

<p align="center">
  <em>Calculator, typography, and feature examples rendered headlessly.</em>
</p>

All screenshots and tree dumps referenced by this README live in
[`examples/showcase/`](examples/showcase). The folder is generated and safe to
delete; see its README for the commands that recreate it.

## Core API

### Widgets and DSL

The block DSL provides `column`, `row`, `box`, `text`, `button`, `text_input`,
`text_area`, `scroll_view`, `virtual_list`, `checkbox`, `switch`,
`progress_bar`, `image`, `canvas`, `shape`, `overlay`, `popup`, `menu`,
`modal`, `divider`, and `spacer`. Every widget accepts an `id`, style keywords,
and optional input callbacks.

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

The tree also supports direct mutation through `insert`, `remove`, `detach`,
`clear_children`, and `replace_children`. Layout re-indexes nodes, rejects
duplicate ids, and drops focus and queued events for removed nodes.

### Layout and style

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
| `text_align` | `:start`/`:left`, `:center`, `:end`/`:right` |
| `letter_spacing` | extra tracking between characters, logical pixels |
| `font_weight` | preferred weight; selects registered `Family:700` variants |
| `max_lines`, `ellipsis` | line clamp and `"..."` truncation |
| `z_index` | sibling paint/hit order; higher draws above lower |
| `cursor` | `:default`, `:pointer`, `:text`, `:crosshair`, `:resize_horizontal`, `:resize_vertical`, `:not_allowed` |
| `background`, `foreground`, `border` | `"#RRGGBB"`, `"#RRGGBBAA"`, or `Color` |

### Controls

Checkboxes and switches toggle on click, Enter, or Space. They expose `checked`
in tree JSON; progress bars expose `progress`. A disabled node, and every node
under it, ignores queued input, leaves Tab order and hit testing, renders dimmed,
and reports `"disabled": true` in its state.

### Drawing and images

`Pixels` is an RGBA8 buffer with PNG loading, bundled pure-Crystal SVG
rasterization via `nanosvg` (external tools remain a fallback), scaling,
sampling, and saving. `Image` fits it into a frame with `:fill`, `:contain`,
`:cover`, or `:none` and honors opacity, corner radius, clipping, tinting, and
disabled dimming.

```crystal
logo = Crune::Pixels.from_png("assets/logo.png")
image logo, id: "logo", width: 48.0, height: 48.0, fit: :contain

icon = Crune::Pixels.from_svg("assets/icon.svg", width: 64, height: 64)
image icon, id: "icon", width: 32.0, height: 32.0, fit: :contain,
  tint: "#38BDF8", tint_mode: :replace

canvas id: "chart", width: 240.0, height: 120.0 do |p|
  p.rect 0, 0, p.width, p.height, "#0F172A", radius: 8
  p.line 8, 100, 232, 24, "#38BDF8", width: 3
  p.circle 200, 30, 12, "#22C55E"
end

shape :polygon, id: "badge", color: "#F59E0B",
  points: [{0.0, 0.0}, {16.0, 0.0}, {8.0, 14.0}]
```

Any node can also register `node.on_paint do |p| ... end`. Callback coordinates
are logical and local to the node. Drawing operations are converted to physical
pixels and share the same rounded-stroke SDF as normal quads.

### Selectors

`app.query(selector)`, `app.query_one`, and `app.find!` match nodes with a small
CSS-like grammar:

| Form | Example |
| --- | --- |
| role or `*` | `button`, `text_input`, `*` |
| id | `#save` |
| attribute (`=`, `*=`, `^=`, `$=`) on `label`, `value`, `id`, `role` | `button[label="Save"]`, `[id^=todo-]` |
| pseudo-class | `:focused`, `:hovered`, `:pressed`, `:disabled`, `:enabled`, `:checked`, `:unchecked`, `:visible`, `:interactive` |
| descendant | `#sidebar button:enabled` |

Flows and MCP tools accept `"select"` (a selector) or `"target"` (an id, or a
selector when no node has that id) wherever they take a node.

### Themes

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

Available tokens: `background`, `surface`, `surface_hover`, `border`, `primary`,
`text`, `text_muted`, and `radius`.

### Text input and focus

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
- Ctrl/Cmd+C, X, V, A, Z, and Shift+Z/Y use the desktop clipboard in windowed
  mode and an app-local clipboard in headless mode. `app.clipboard` and
  `app.clipboard=` handle text; `app.clipboard_content`, `app.copy_image`, and
  `app.copy_files` cover image and file-list payloads.
- `TextInput` supports Shift+arrow selection, pointer-drag selection,
  Backspace/Delete over a selection, undo/redo, secure (`secure: true`) masking,
  and multiline mode. `TextArea` is a multiline preset with a minimum line
  count; Enter inserts a newline and Ctrl/Cmd+Enter submits.
- Every node has `on_focus`/`on_blur` callbacks. Focus loss from hiding,
  disabling, closing a modal, or shutting down also fires blur.
- `app.ime_preedit` and `app.ime_commit` accept composition updates from a
  platform IME. GLFW character events already cover committed text; wiring a
  full composition UI remains platform work.

Text styles add `text_align`, `letter_spacing`, `font_weight`, `max_lines`, and
`ellipsis`. Secure values are redacted in public tree snapshots and only copy
when explicitly selected.

### Scrolling and lists

`ScrollView` clips its descendants to its frame intersected with ancestor clips.
Content extents are measured after Yoga layout, offsets are clamped, and only
then is the child subtree translated.

```crystal
app = Crune.app("Feed", 480, 360) do
  scroll_view id: "feed", height: 180.0, gap: 8.0,
    stick_bottom: true, edge_fade: 16.0 do
    20.times do |index|
      text "Item #{index + 1}", id: "item-#{index}"
    end
  end
end

app.scroll("feed", 64.0)       # positive dy reveals lower content
app.scroll("feed", 0.0, 24.0)  # horizontal offset
app.tick
```

`stick_bottom: true` keeps log-like content pinned to the newest row while the
user is already at the bottom. `edge_fade:` paints a soft gradient at scrolled
edges. `VirtualList` materializes only the rows near the viewport:

```crystal
virtual_list 10_000, id: "servers", row_height: 44.0, height: 320.0 do |ui, index|
  ui.text "Server #{index}", id: "server-#{index}"
end

virtual_list messages.size, id: "chat", height: 320.0,
  row_height: ->(index : Int32) { messages[index].height } do |ui, index|
  ui.text messages[index].body, id: "message-#{index}"
end
```

Variable row heights are resolved once per layout/`refresh`; use a fixed height
or a cheap provider for very large lists.

In a live window, the mouse wheel over a scroll view becomes a `Scroll` event.
The same clipped geometry and scissor rectangles are used by headless and
windowed rendering.

### Overlays and popups

`z_index` orders siblings for both painting and hit testing. `Overlay` is a
full-size absolute layer, `Popup` anchors to a node or opens at a context-menu
point, `Menu` builds clickable rows, and `Modal` centers a panel over a dimmed
backdrop.

```crystal
trigger = button "Actions", id: "actions"
popup id: "actions-menu", anchor: trigger, width: 160.0 do
  text "Rename", id: "rename"
end

menu [Crune::MenuItem.new("Copy"), Crune::MenuItem.new("Paste")],
  id: "context" do |index, item|
  puts "selected #{item.label}"
end

modal id: "confirm", width: 360.0, height: 200.0 do
  text "Delete this item?", id: "confirm-text"
  button "Cancel", id: "cancel" do
    app.node("confirm").as(Crune::Modal).close
  end
end
```

Open a popup or menu with `open(anchor)`, `open(anchor_id)`, or `open_at(x, y)`;
open a modal with `open`. Modals close on backdrop clicks by default and expose
`on_close`.

### Animations

Springs use deterministic fixed-substep integration:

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

Windowed mode advances the clock from real frame deltas; headless mode advances
it only through `tick` and `advance_time`.

### Fonts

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
- `font_weight` first looks for a registered variant named `"Family:700"`,
  `"Family-700"`, or `"Family 700"`, then falls back to the family face.
- `letter_spacing` adds logical-pixel tracking in both layout and rendering.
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
share one `TextMetrics` / `TextPainter` path, so JSON bounds and rasterized
glyphs agree in both renderers, including HiDPI scaling. The bundled font assets
are in `assets/fonts/`.

### Desktop integration

```crystal
app.clipboard = "shared text"            # text clipboard
app.copy_image(pixels)                   # image/png where supported
app.copy_files(["/tmp/a.txt", "/tmp/b.txt"])
puts app.clipboard_content.summary

app.window_icon = Crune::Pixels.from_png("assets/icon.png")
app.cursor = :pointer                    # or set style.cursor per node

app.on_drop do |paths|
  puts "dropped: #{paths.join(", ")}"
end

app.keep_running_on_close = true
app.on_hide { puts "hidden to tray" }
app.on_reopen { puts "restored" }
app.on_close { puts "exiting" }

tray = Crune::Tray.new(icon: "my-app", tooltip: "My App")
tray.items = [
  Crune::TrayItem.new("Quit", action: -> { app.close; nil }),
]
tray.show

app.theme = Crune::Desktop.system_theme  # dark/light from the OS when known
```

- `Crune::Desktop.open_file`, `open_files`, `save_file`, and `select_directory`
  use `zenity`/`kdialog` on Linux, `osascript` on macOS, and PowerShell on
  Windows. `Desktop.file_dialog_available?` reports whether a backend exists.
- `ClipboardContent` carries text, an image, or a file list. Linux image/file
  formats use wl-clipboard or xclip; headless mode keeps all forms in process.
- `App#hide`, `#show`, and `#toggle_visibility` hide or restore the window.
  With `keep_running_on_close`, the title-bar close button hides instead of
  exiting, and `on_reopen` fires when restored.
- `Crune::Tray` uses `yad --notification --listen` on Linux for live
  tooltip/icon/menu updates and hide/show. Menu items can run in-process
  `action` callbacks or external `command` strings. Other platforms report
  `available? == false`.
- `Crune::Desktop.dark_mode?` returns `true`, `false`, or `nil` when the OS
  preference cannot be determined. Set `CRUNE_DARK_MODE=1`/`0` to override it.
- `Crune::Desktop.system_theme` maps that preference to `Theme.dark` or
  `Theme.light`.
- `Crune::SingleInstance.new("my-app")` takes an exclusive per-user lock;
  `acquired?` reports whether this process is the primary instance.
- Node `style.cursor` values inherit from ancestors. Without an explicit value,
  buttons get a hand and text inputs get an I-beam.
- IME composition is accepted through `app.ime_preedit` / `app.ime_commit`;
  wiring a native composition window is platform-specific work.

## Automation

### JSON flows

Examples built on `Crune::CLI.run` accept `--script FILE`. A flow is either a
bare JSON array or an object with an `"actions"` array:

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
the actual value. Example CLIs exit with status 2, so flows double as CI tests:

```json
{ "type": "expect", "select": "#list checkbox:checked", "count": 2 }
```

`Crune::ScriptRunner.run(app, path)` is also available directly from tests.

### MCP server

Any app whose `main` goes through `Crune::CLI.run` can serve the
[Model Context Protocol](https://modelcontextprotocol.io) on stdio:

```sh
crystal build examples/todo.cr -o todo
./todo --mcp              # headless; add --window to also show the desktop UI
```

The server provides `get_tree` (compact by default), `query`, `screenshot`
(returns a PNG image), `click`, `hover`, `type`, `fill`, `key`, `scroll`, `focus`,
`advance_time`, `resize`, `expect`, and `run_flow`. Failures come back as tool
results with `isError: true`, so an agent can read them and retry. Logs go to
stderr.

A typical MCP client entry:

```json
{ "mcpServers": { "todo": { "command": "/path/to/todo", "args": ["--mcp"] } } }
```

Embed it yourself with `Crune::MCPServer.new(app).serve(STDIN, STDOUT)`, or call
`handle_line` from tests. `app.compact_tree` (also `--dump-tree FILE --compact`)
is the token-friendly tree format: compact frames, label/value/state fields, and
hidden markers, without styles.

### CLI

Apps built with `Crune::CLI.run` share one command line:

```crystal
Crune::CLI.run("My App", 800, 600) do |options|
  Crune.view("My App", options.width, options.height,
    theme: options.theme, renderer: options.renderer) do
    text "Hello", id: "hello"
  end
end
```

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

## Headless rendering

`--screenshot`, `--dump-tree`, `--script`, and `--mcp` imply headless mode even
if `--headless` is omitted. The headless path does **not** call `glfwInit` and
works without `DISPLAY` or `WAYLAND_DISPLAY`.

```sh
crystal run examples/hello.cr -- \
  --headless --renderer software \
  --screenshot examples/showcase/counter.png \
  --dump-tree examples/showcase/counter-tree.json
```

<p align="center">
  <img src="examples/showcase/counter.png" width="640" alt="Headless counter render">
</p>

### Testing API

| Method | Behavior |
| --- | --- |
| `app.click(id)` | Validates the ID and enqueues a `Click` |
| `app.hover(id)` | Validates the ID and enqueues a `Hover` |
| `app.key_press(key, modifiers = [], node_id: nil)` | Enqueues a key event |
| `app.type_text(id, text)` | Enqueues text insertion for a `TextInput` |
| `app.scroll(id, dy, dx = 0.0)` | Enqueues a scroll offset change |
| `app.focus(id)` | Immediately moves accessibility focus |
| `app.pointer_down/move/up(x, y)` | Feeds synthetic pointer input in logical pixels |
| `app.clipboard` / `app.clipboard = text` | Reads/writes the system or headless clipboard |
| `app.ime_commit(text)` | Queues an IME composition commit |
| `app.tick(span = 16.milliseconds)` | Drains events, steps animations, relayouts |
| `app.advance_time(span)` | Fast-forwards animations in fixed steps |
| `app.resize_to(width, height)` | Updates the logical layout viewport |
| `app.hit_test(x, y, interactive_only: true)` | Finds the deepest clipped node |
| `app.render` | Returns an offscreen `Frame` |
| `app.screenshot(path)` | Renders and writes a PNG |
| `app.tree_snapshot` | Returns a serializable `TreeSnapshot` |
| `app.dump_tree(path)` | Writes pretty accessibility/layout JSON |
| `app.on_key(handler)` | Registers a global key handler |
| `app.apply_theme(theme)` | Remaps standard theme tokens in place |
| `app.run_windowed(...)` | Runs the real-time GLFW/WebGPU loop |
| `renderer.close` | Releases cached GPU resources |

Events are applied on `tick` (or `advance_time`), mirroring a real event loop.

### Tree JSON

Every node includes its computed frame, inherited clip, focus state, optional
text-input value, optional scroll metadata, and style:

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
and `root`. Secure text inputs report a masked `value`, and optional style
fields are omitted when they match their defaults.

## Desktop mode

<p align="center">
  <img src="examples/showcase/calculator-desktop.png" width="420" alt="Crune calculator running in a desktop window">
</p>

`GlfwWindow`:

- Initializes GLFW with `GLFW_NO_API`, so wgpu exclusively owns presentation.
- Exposes framebuffer and window sizes, `content_scale`, and a resize callback.
- Keeps cursor coordinates in logical window pixels for Yoga hit testing.
- Bridges character, key, cursor, mouse-button, and scroll callbacks.
- Reads and writes the native clipboard.
- Provides native handles for Wayland, X11, Cocoa/Metal, and Win32 surfaces.

`App#run_windowed` attaches a `WGPUSurface`, configures it with the
adapter-preferred format and physical framebuffer size, polls GLFW, hit-tests
logical coordinates, and renders through the same `QuadBuilder` + WGSL pass. The
swapchain and layout viewport are reconfigured on resize. Frame deltas come from
a monotonic clock.

For automated smoke runs:

```sh
CRUNE_WINDOW_FRAMES=180 crystal run examples/hello.cr
CRUNE_GLFW_PLATFORM=x11 crystal run examples/hello.cr
CRUNE_GLFW_PLATFORM=wayland crystal run examples/hello.cr
```

### HiDPI

Layout remains in logical pixels from top to bottom:

```text
GLFW window coordinates -> Yoga layout -> node frames / clips / hit testing
```

Rendering scales at the backend boundary:

```text
logical frame * content_scale -> wgpu target pixels
font size * content_scale     -> FreeType glyph rasterization
clip * content_scale          -> GPU scissor rectangle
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

## Architecture

| File | Responsibility |
| --- | --- |
| `src/crune.cr` | Public entrypoint and version |
| `src/ui/app.cr` | Headless shell, windowed loop, events, focus, themes, export |
| `src/ui/node.cr` | Widget tree, styles, geometry, clipping, state, JSON snapshots |
| `src/ui/dsl.cr` | `Crune.app` / `Crune.view` block DSL |
| `src/ui/theme.cr` | Dark and light theme tokens |
| `src/ui/widgets/` | Scroll view, text input, checkbox, switch, and progress bar |
| `src/ui/script_runner.cr` | JSON flow actions and `expect` assertions |
| `src/ui/selector.cr` | CSS-like node selectors |
| `src/ui/compact_tree.cr` | Token-friendly tree for agents |
| `src/ui/mcp_server.cr` | Model Context Protocol server over stdio |
| `src/ui/cli.cr` | Shared example and app command line |
| `src/ui/layout.cr` | `Size`, `LayoutEngine`, and the legacy `FlexLayout` |
| `src/ui/layout/yoga_layout.cr` | Yoga tree construction and intrinsic measurement |
| `src/ui/font.cr`, `fonts.cr` | Runtime font faces, caches, registry, and fallback |
| `src/ui/text_metrics.cr`, `text_painter.cr` | Shared measurement and glyph positioning |
| `src/ui/window/glfw_window.cr` | GLFW FFI, callbacks, clipboard, content scale |
| `src/ui/renderer.cr` | `Renderer`, `Frame`, PNG output, software rasterizer |
| `src/ui/renderer/quad_builder.cr` | Tree-to-quads expansion for both renderers |
| `src/ui/renderer/wgpu_renderer.cr` | Offscreen and surface targets, scissor batches |
| `src/ui/events.cr` | OS-independent events and FIFO queue |
| `src/ui/spring.cr` | Deterministic damped spring |

### Layout and clipping

After Yoga produces logical frames, `App#layout!` runs widget `post_layout`
hooks and then computes clips. A root has no clip; each child receives or
intersects its parent's frame inset by the parent's border, so children never
paint over a border. Borders take part in layout: content starts at border plus
padding. Scroll views measure still-untranslated children, clamp offsets, and
translate descendants by the final offsets.

### Rendering

`QuadBuilder` expands the tree into physical-pixel `Quad` and `ImagePaint`
operations for backgrounds, borders, focus rings, glyph runs, the caret, custom
drawing, and images. The wgpu renderer turns each contiguous clip run into a
scissor rectangle; the software renderer clips each fill directly. Rounded
rectangles and ring borders use one signed-distance function in both the WGSL
shader and `Quad#coverage`. Textured images use a second WGSL pipeline and a
bilinear software blit with the same source window. Headless wgpu copies into a
256-byte-row-aligned staging buffer, strips padding, and returns a frame;
windowed mode presents the surface texture. Targets, pipelines, and devices are
cached between frames; image textures use a bounded LRU cache. The wgpu renderer
records quads and images into one render pass per frame. The software renderer
uses bulk row writes for opaque rectangles and rounded interiors, evaluates the
SDF only near rounded/stroked edges, and uses a nearest fast path for aligned
1:1 images. `VirtualList` keeps row layout cached and only re-lays out new or
resized rows.

## Current scope

- Rounded corners shape backgrounds, borders, and focus rings. Child clips are
  still rectangular, so content does not follow the curve.
- Reactive views rebuild the entire tree after each input. This is fine for
  hundreds of nodes, but there is no partial diffing yet. `VirtualList` keeps
  large row counts bounded by materializing only the visible window; variable
  heights resolve all row sizes on layout/`refresh`.
- The 5×7 bitmap font remains the no-font fallback. `font_weight` selects a
  registered weight variant; there is no synthetic bolding.
- FreeType's `FT_Get_Kerning` reads legacy kern tables. Fonts with only GPOS
  kerning (including Inter 4.1) render with unkerned advances.
- Windowed presentation is exercised on Linux/X11 and Wayland. Cocoa/Metal and
  Win32 native-handle paths are implemented behind compile-time platform gates
  but were not run on this host.
- Text editing supports multiline values, secure masking, keyboard and
  pointer-drag selection, undo/redo, and IME commit events. A native IME
  composition window is not wired yet.
- Native file dialogs require `zenity`/`kdialog` on Linux. Image/file clipboard
  formats use wl-clipboard/xclip on Linux; other platforms currently expose the
  in-process clipboard. Tray support is Linux `yad`; Windows/macOS tray
  backends are still follow-ups.
- GPU image textures are cached in a bounded LRU and all draws share one
  render pass, but there is no texture atlas or incremental damage tracking yet.
- SVG uses the bundled pure-Crystal `nanosvg` parser; clip paths, masks,
  filters, patterns, and markers are unsupported. External rasterizers remain
  an optional fallback.

## Development

```sh
crystal spec
crystal tool format --check src spec examples
```

The suite covers layout arithmetic, tree mutation, reactive rebuilds and
retained state, flex alignment and positioning, text wrapping, rounded-shape
coverage, controls, selectors, flow expectations, the compact tree, the MCP
server, CLI parsing, fonts, bitmap fallback parity, GPU readback, scissor
clipping, and HiDPI rendering. GPU specs initialize wgpu-native and remain in the
default suite.

Regenerate the README images with the commands in
[`examples/showcase/`](examples/showcase).

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for release notes.

## License

MIT. See [LICENSE](LICENSE). Third-party dependency licenses, including the
zlib-licensed SVG rasterizer, are listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
