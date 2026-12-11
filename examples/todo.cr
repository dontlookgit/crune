require "../src/crune"

# A reactive todo list: a dynamic, keyed list built from plain Crystal state.
#
#   crystal run examples/todo.cr
#   crystal run examples/todo.cr -- \
#     --headless --script examples/todo-flow.json \
#     --screenshot examples/showcase/todo.png
#   crystal run examples/todo.cr -- --mcp

class Todo
  getter id : Int32
  property title : String
  property? done : Bool

  def initialize(@id : Int32, @title : String, @done : Bool = false)
  end
end

Crune::CLI.run("Crune Todo", 520, 620) do |options|
  Crune::Fonts.register("inter", File.expand_path("../assets/fonts/InterVariable.ttf", __DIR__))
  Crune::Fonts.default = "inter"

  todos = [
    Todo.new(1, "Sketch the settings screen"),
    Todo.new(2, "Write specs for the reactive view, including focus and scroll carry-over between rebuilds", done: true),
    Todo.new(3, "Ship v1.1"),
  ]
  next_id = 4
  draft = ""
  filter = "all"

  add_todo = -> {
    title = draft.strip
    unless title.empty?
      todos << Todo.new(next_id, title)
      next_id += 1
      draft = ""
    end
    nil
  }

  Crune.view("Crune Todo", options.width, options.height, theme: options.theme, renderer: options.renderer) do
    done_count = todos.count(&.done?)
    visible = todos.select do |todo|
      case filter
      when "open" then !todo.done?
      when "done" then todo.done?
      else             true
      end
    end

    row align_items: :end do
      column gap: 2.0, flex_grow: 1.0 do
        text "Todo", id: "title", font_size: 28
        text "#{done_count} of #{todos.size} done", id: "summary", font_size: 12, color: theme.text_muted
      end
    end
    progress_bar todos.empty? ? 0.0 : done_count / todos.size, id: "progress", label: "Completion"

    row gap: 8.0 do
      # Submitting clears `draft`; the new initial value makes the rebuilt input
      # take it instead of keeping the typed text.
      input = text_input "What needs doing?", id: "new-todo", value: draft, flex_grow: 1.0, font_size: 14 do |value|
        draft = value
      end
      input.on_submit { add_todo.call }
      button "Add", id: "add", font_size: 14, padding: 10.0, disabled: draft.strip.empty? do
        add_todo.call
      end
    end

    row gap: 6.0 do
      {"all", "open", "done"}.each do |name|
        selected = filter == name
        button name.capitalize, id: "filter-#{name}", font_size: 12, padding: 8.0,
          background: selected ? theme.primary : theme.surface_hover,
          foreground: selected ? Crune::Color::WHITE : theme.text do
          filter = name
        end
      end
    end

    scroll_view id: "list", flex_grow: 1.0, padding: 6.0, gap: 6.0, radius: theme.radius do
      if visible.empty?
        text "Nothing here yet", id: "empty", font_size: 13, color: theme.text_muted, padding: 8.0
      end
      visible.each do |todo|
        row id: "todo-#{todo.id}", padding: 8.0, gap: 8.0, align_items: :center, radius: theme.control_radius,
          background: theme.background do
          checkbox "", id: "todo-#{todo.id}-done", checked: todo.done? do |value|
            todo.done = value
          end
          text todo.title, id: "todo-#{todo.id}-title", font_size: 14, flex_grow: 1.0, flex_shrink: 1.0, text_wrap: true,
            color: todo.done? ? theme.text_muted : theme.text
          button "Delete", id: "todo-#{todo.id}-delete", font_size: 11, padding: 6.0,
            background: theme.surface_hover, foreground: theme.text do
            todos.reject! { |item| item.id == todo.id }
          end
        end
      end
    end

    text "Enter adds · Tab moves focus · Space toggles", id: "hint", font_size: 11, color: theme.text_muted
  end
end
