require "../src/crune"

# A gallery of the Crune widget surface, built as a reactive `Crune.view`:
# clicking "New item" really adds a row, switches and checkboxes restyle the
# list, and the whole tree is rebuilt from the state below after each input.
#
#   crystal run examples/gallery.cr
#   crystal run examples/gallery.cr -- \
#     --headless --script examples/gallery-flow.json \
#     --screenshot examples/showcase/gallery.png \
#     --dump-tree examples/showcase/gallery-tree.json
#   crystal run examples/gallery.cr -- --mcp      # drive it from an agent

record ActivityItem, number : Int32, title : String, age : String

Crune::CLI.run("Crune Gallery", 960, 640) do |options|
  Crune::Fonts.register("inter", File.expand_path("../assets/fonts/InterVariable.ttf", __DIR__))
  Crune::Fonts.default = "inter"

  items = (1..12).map { |number| ActivityItem.new(number, "Activity item #{number}", number <= 3 ? "today" : "#{number}d") }
  project = "Crune v1"
  status = "Ready · tab cycles focus · wheel scrolls activity"
  compact = false
  timestamps = true
  renderer_label = options.renderer_name

  Crune.view("Crune Gallery", options.width, options.height, theme: options.theme, renderer: options.renderer) do
    row height: 58.0, gap: 14.0 do
      column gap: 2.0 do
        text "Crune Gallery", id: "title", font_size: 28
        text "A reactive tour of the widget surface", id: "subtitle", font_size: 12, color: theme.text_muted
      end
      spacer
      text "v#{Crune::VERSION}", id: "version", font_size: 12, color: theme.primary
    end

    row flex_grow: 1.0, gap: 16.0 do
      column id: "sidebar", width: 226.0, padding: 18.0, gap: 9.0, radius: theme.radius,
        background: theme.surface, border: theme.border, border_width: 1.0 do
        text "WORKSPACE", id: "workspace-label", font_size: 10, color: theme.text_muted
        button "Overview", id: "nav-overview", height: 38.0, padding: 10.0, font_size: 13 do
          status = "Overview selected"
        end
        button "Components", id: "nav-components", height: 38.0, padding: 10.0, font_size: 13,
          background: theme.surface_hover, foreground: theme.text, border: theme.border, border_width: 1.0 do
          status = "Components selected"
        end
        button "Accessibility", id: "nav-accessibility", height: 38.0, padding: 10.0, font_size: 13,
          background: theme.surface_hover, foreground: theme.text, border: theme.border, border_width: 1.0 do
          status = "Accessibility tree ready"
        end

        divider id: "sidebar-divider", margin: 4.0
        text "PREFERENCES", id: "preferences-label", font_size: 10, color: theme.text_muted
        switch "Compact rows", id: "compact-rows", checked: compact, font_size: 13 do |value|
          compact = value
          status = value ? "Compact rows on" : "Compact rows off"
        end
        checkbox "Show timestamps", id: "show-timestamps", checked: timestamps, font_size: 13 do |value|
          timestamps = value
        end

        spacer
        button "Export (soon)", id: "export", height: 34.0, padding: 8.0, font_size: 12, disabled: true,
          background: theme.surface_hover, foreground: theme.text
        text "Inter · Yoga · wgpu quads", id: "stack-note", font_size: 11, color: theme.text_muted
      end

      column flex_grow: 1.0, gap: 12.0 do
        row height: 40.0, gap: 10.0, align_items: :center do
          column gap: 2.0 do
            text "Overview", id: "overview-title", font_size: 20
            text "Everything on this canvas is inspectable JSON",
              id: "overview-subtitle", font_size: 11, color: theme.text_muted
          end
          spacer
          button "New item", id: "new-item", width: 108.0, height: 38.0, padding: 10.0, font_size: 13 do
            number = items.max_of(&.number) + 1
            items.unshift(ActivityItem.new(number, "Activity item #{number}", "now"))
            status = "Added activity item #{number}"
          end
        end

        row height: 86.0, gap: 12.0 do
          box id: "metric-items", flex_grow: 1.0, padding: 14.0, gap: 4.0, border: theme.border, border_width: 1.0 do
            text "ITEMS", id: "metric-items-label", font_size: 10, color: theme.text_muted
            text "#{items.size} items", id: "items-count", font_size: 24
          end
          box id: "metric-sprint", flex_grow: 1.0, padding: 14.0, gap: 8.0, border: theme.border, border_width: 1.0 do
            text "SPRINT", id: "metric-sprint-label", font_size: 10, color: theme.text_muted
            text "68% complete", id: "sprint-label", font_size: 16
            progress_bar 0.68, id: "sprint-progress", label: "Sprint progress"
          end
          box id: "metric-renderer", flex_grow: 1.0, padding: 14.0, gap: 4.0, border: theme.border, border_width: 1.0 do
            text "RENDERER", id: "metric-renderer-label", font_size: 10, color: theme.text_muted
            text renderer_label, id: "renderer-name", font_size: 24
          end
        end

        column flex_grow: 1.0, padding: 18.0, gap: 10.0, radius: theme.radius,
          background: theme.surface, border: theme.border, border_width: 1.0 do
          row height: 44.0, gap: 8.0 do
            text_input "Project name", id: "project-name", value: project,
              height: 44.0, flex_grow: 1.0, font_size: 14, background: theme.background do |value|
              project = value
            end
            button "Add note", id: "add-note", width: 100.0, height: 44.0, padding: 10.0, font_size: 13 do
              status = project.empty? ? "Type a project name first" : "Saved note for #{project}"
            end
          end

          text "ACTIVITY", id: "activity-label", font_size: 10, color: theme.text_muted
          scroll_view id: "activity", flex_grow: 1.0, height: 150.0, padding: 4.0, gap: compact ? 4.0 : 6.0,
            background: theme.background do
            items.each_with_index do |item, index|
              box id: "activity-#{item.number}", height: compact ? 30.0 : 38.0, padding: compact ? 6.0 : 10.0, gap: 6.0,
                direction: :row, align_items: :center, radius: theme.control_radius,
                background: index == 0 ? theme.surface_hover : theme.surface, border: theme.border, border_width: 1.0 do
                text "•", id: "activity-dot-#{item.number}", font_size: 14, color: theme.primary
                text item.title, id: "activity-item-#{item.number}", font_size: 13
                spacer
                text item.age, id: "activity-time-#{item.number}", font_size: 11, color: theme.text_muted if timestamps
              end
            end
          end

          text status, id: "status", font_size: 11, color: theme.text_muted
        end
      end
    end

    row height: 18.0 do
      text "Every rectangle, glyph, clip, and focus flag is available through tree_snapshot, compact_tree, and --mcp",
        id: "footer", font_size: 10, color: theme.text_muted
    end
  end
end
