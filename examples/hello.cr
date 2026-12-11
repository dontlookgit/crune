require "../src/crune"

# Crune live/headless counter, built as a reactive view.
#
# Windowed:
#   crystal run examples/hello.cr
#
# Headless:
#   crystal run examples/hello.cr -- \
#     --headless --screenshot examples/showcase/counter.png \
#     --dump-tree examples/showcase/counter-tree.json
#
# Scripted:
#   crystal run examples/hello.cr -- \
#     --headless --script examples/hello-flow.json \
#     --screenshot examples/showcase/counter.png \
#     --dump-tree examples/showcase/counter-tree.json
#
# Agent-driven (Model Context Protocol on stdio):
#   crystal run examples/hello.cr -- --mcp

Crune::CLI.run("Crune Counter", 640, 480) do |options|
  Crune::Fonts.register("inter", File.expand_path("../assets/fonts/InterVariable.ttf", __DIR__))
  Crune::Fonts.default = "inter"

  count = 0

  Crune.view("Crune Counter", options.width, options.height, theme: options.theme, renderer: options.renderer) do
    text "Crune Counter", id: "title", font_size: 30
    text "An agent-first GUI with real TTF rendering", id: "subtitle", font_size: 13, color: theme.text_muted

    column padding: 20.0, gap: 8.0, radius: theme.radius, background: theme.surface, border: theme.border, border_width: 1.0 do
      text "CURRENT COUNT", id: "count-caption", font_size: 11, color: theme.text_muted
      text count.to_s, id: "count", font_size: 44, color: "#60A5FA"
    end

    row gap: 10.0 do
      button "Increment", id: "increment", width: 180.0, font_size: 18, padding: 14.0,
        border: "#3B82F6", border_width: 1.0 do
        count += 1
      end
      button "Reset", id: "reset", font_size: 18, padding: 14.0, disabled: count == 0,
        background: theme.surface_hover, foreground: theme.text do
        count = 0
      end
    end

    text count == 0 ? "Drive me with app.click(\"increment\") and app.tick" : "Incremented to #{count}",
      id: "hint", font_size: 12, color: "#64748B"
  end
end
