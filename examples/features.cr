require "../src/crune"

# Crune 1.3 feature showcase: images, custom drawing, typography, textareas,
# virtualized rows, popups, menus, modals, and desktop helpers.
#
# Windowed:
#   crystal run examples/features.cr
#
# Headless:
#   crystal run examples/features.cr -- --headless \
#     --screenshot examples/showcase/features.png \
#     --dump-tree examples/showcase/features-tree.json
#
# Scripted:
#   crystal run examples/features.cr -- --headless \
#     --script examples/features-flow.json \
#     --screenshot examples/showcase/features.png

Crune::CLI.run("Crune Features", 820, 640) do |options|
  Crune::Fonts.register("inter", File.expand_path("../assets/fonts/InterVariable.ttf", __DIR__))
  Crune::Fonts.default = "inter"

  logo = Crune::Pixels.solid(64, 64, Crune::Color.from_hex("#2563EB"))
    .with_rect(14, 14, 36, 36, Crune::Color.from_hex("#0B0F17"))
    .with_rect(24, 24, 16, 16, Crune::Color.from_hex("#38BDF8"))

  about : Crune::Modal? = nil
  actions : Crune::Popup? = nil
  status : Crune::Text? = nil

  app = Crune.app(
    "Crune Features",
    options.width,
    options.height,
    theme: options.theme,
    renderer: options.renderer,
  ) do
    text "Crune 1.3", id: "title", font_size: 34
    text "Images, custom drawing, editable text, and overlays",
      id: "subtitle", font_size: 14, color: theme.text_muted

    row gap: 18.0, align_items: :center do
      image logo, id: "logo", width: 72.0, height: 72.0, radius: 18.0
      column gap: 8.0, flex_grow: 1.0 do
        text "Everything is in the same testable node tree.",
          id: "blurb", font_size: 15
        row gap: 10.0, flex_wrap: true do
          button "Actions", id: "actions", padding: 10.0
          button "Show modal", id: "show-about", padding: 10.0
          button "Context menu", id: "open-context", padding: 10.0
          button "Copy notes", id: "copy", padding: 10.0
        end
      end
    end

    row gap: 16.0, flex_grow: 1.0 do
      canvas id: "art", width: 260.0, height: 180.0 do |p|
        p.rect 0, 0, p.width, p.height, "#0F172A", radius: 12
        p.line 12, 150, 80, 70, "#38BDF8", width: 3
        p.line 80, 70, 150, 110, "#38BDF8", width: 3
        p.line 150, 110, 244, 30, "#38BDF8", width: 3
        p.circle 80, 70, 8, "#22C55E"
        p.circle 150, 110, 8, "#F59E0B"
        p.polygon [{210.0, 130.0}, {244.0, 148.0}, {210.0, 166.0}], "#38BDF8"
      end

      column gap: 8.0, flex_grow: 1.0 do
        text "Notes", id: "notes-label", font_size: 13, color: theme.text_muted
        text_area "Type a few lines...", id: "notes", value: "Multiline text.\nEnter adds a line.",
          min_lines: 5, flex_grow: 1.0
        text "Ctrl/Cmd+Enter submits; selection and undo work.",
          id: "notes-hint", font_size: 11, color: theme.text_muted
      end
    end

    column gap: 6.0 do
      text "Virtualized servers", id: "servers-label", font_size: 13, color: theme.text_muted
      virtual_list 500, id: "servers", row_height: 28.0, height: 150.0,
        edge_fade: 14.0 do |ui, index|
        ui.text "Server #{index + 1}  ·  region #{index % 8}",
          id: "server-#{index}", font_size: 13
      end
    end

    status = text "Menu actions, modals, and clipboard are wired up.",
      id: "status", font_size: 12, color: theme.text_muted

    actions = popup id: "actions-menu", width: 190.0 do
      text "Popup contents", id: "popup-title", font_size: 12, color: theme.text_muted
      button "Rename", id: "rename", padding: 8.0,
        background: theme.surface_hover, foreground: theme.text
      button "Duplicate", id: "duplicate", padding: 8.0,
        background: theme.surface_hover, foreground: theme.text
    end

    about = modal id: "about", width: 380.0, height: 230.0 do
      text "Overlay modal", id: "about-title", font_size: 24
      text "Panels are centered over a dimmed backdrop. Click the backdrop or Close to dismiss.",
        id: "about-body", font_size: 13, color: theme.text_muted, text_wrap: true
      spacer
      row gap: 10.0, justify_content: :end do
        button "Close", id: "close-about", padding: 10.0,
          background: theme.surface_hover, foreground: theme.text
      end
    end

    menu [
      Crune::MenuItem.new("Copy"),
      Crune::MenuItem.new("Paste"),
      Crune::MenuItem.new("Disabled", disabled: true),
      Crune::MenuItem.new("Clear"),
    ], id: "context" do |_index, item|
      status.try { |node| node.label = "Context menu: #{item.label}" }
    end
  end

  app.node("actions").on_click do
    actions.try &.open(app.node("actions"))
  end
  app.node("show-about").on_click do
    about.try &.open
  end
  app.node("open-context").on_click do
    app.node("context").as(Crune::Menu).open_at(220.0, 150.0)
  end
  app.node("close-about").on_click do
    about.try &.close
  end
  app.node("copy").on_click do
    notes = app.node("notes").as(Crune::TextInput)
    app.clipboard = notes.selected_text || notes.input_value || ""
    status.try { |node| node.label = "Copied notes to the clipboard." }
  end
  app.node("rename").on_click do
    status.try { |node| node.label = "Renamed from the popup." }
    actions.try &.close
  end
  app.node("duplicate").on_click do
    status.try { |node| node.label = "Duplicated from the popup." }
    actions.try &.close
  end
  app.on_close do
    # Desktop shutdown hook.
  end
  app
end
