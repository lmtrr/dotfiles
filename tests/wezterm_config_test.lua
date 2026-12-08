local repo_root = arg[0]:match("^(.*)/tests/[^/]+$") or "."
if repo_root == "." then
  local pwd = assert(io.popen("pwd"))
  repo_root = assert(pwd:read("*l"))
  pwd:close()
end

-- The config builds its paths from wezterm.home_dir .. "/dotfiles", so the fake
-- home directory is the parent of the repository.
local home_dir = assert(repo_root:match("^(.*)/[^/]+$"), "repo_root has no parent directory")

local function action_stub()
  return setmetatable({}, {
    __index = function(_, name)
      return function(args) return { name = name, args = args } end
    end,
  })
end

local event_handlers = {}

package.preload["wezterm"] = function()
  return {
    home_dir = home_dir,
    config_dir = home_dir,
    target_triple = "aarch64-apple-darwin",
    action = action_stub(),
    action_callback = function(fn) return fn end,
    format = function(_) return "" end,
    nerdfonts = setmetatable({}, { __index = function() return "x" end }),
    on = function(event, handler) event_handlers[event] = handler end,
    strftime = function() return "" end,
    column_width = function(s) return #s end,
    font_with_fallback = function(fonts) return fonts end,
    config_builder = nil,
  }
end

local config = dofile(repo_root .. "/.wezterm.lua")

local checkout_hint = "repo must be checked out at " .. home_dir .. "/dotfiles, got " .. repo_root

assert(config.background == nil, "background image must only be applied in fullscreen")

local palette_background = "#141415"

local function fake_window(is_full_screen)
  local window = { overrides = {}, override_calls = 0, is_full_screen = is_full_screen }
  function window:get_dimensions() return { is_full_screen = self.is_full_screen } end
  function window:effective_config() return { resolved_palette = { background = palette_background } } end
  function window:get_config_overrides() return self.overrides end
  function window:set_config_overrides(overrides)
    self.overrides = overrides
    self.override_calls = self.override_calls + 1
  end
  return window
end

local on_resized = assert(event_handlers["window-resized"], "window-resized handler is missing")

local windowed = fake_window(false)
on_resized(windowed)
assert(windowed.overrides.background == nil)
assert(windowed.override_calls == 0)

local fullscreen = fake_window(true)
on_resized(fullscreen)
local image_layer = fullscreen.overrides.background[1]
local background_path = repo_root .. "/assets/fletschhorn_blur.jpg"
assert(image_layer.source.File == background_path, checkout_hint)
local background_file = assert(io.open(background_path, "r"), "background image is missing")
background_file:close()
assert(image_layer.opacity == nil or image_layer.opacity == 1.0, "image layer must be fully opaque")
local color_layer = fullscreen.overrides.background[2]
assert(color_layer.source.Color == palette_background, "color layer must use the theme background")
assert(color_layer.opacity == config.window_background_opacity, "color layer must match windowed opacity")

on_resized(fullscreen)
assert(fullscreen.override_calls == 1, "overrides must not be reapplied when state is unchanged")

palette_background = "#F2ECBC"
on_resized(fullscreen)
assert(fullscreen.overrides.background[2].source.Color == palette_background, "color layer must follow a theme change")
assert(fullscreen.override_calls == 2)

fullscreen.is_full_screen = false
on_resized(fullscreen)
assert(fullscreen.overrides.background == nil)
assert(fullscreen.override_calls == 3)

assert(config.color_scheme_dirs[1] == repo_root .. "/wezterm/colors", checkout_hint)

local function launch_menu_cwd(label)
  for _, entry in ipairs(config.launch_menu) do
    if entry.label == label then
      return entry.cwd
    end
  end
  return nil
end

assert(launch_menu_cwd("Dotfiles") == repo_root, checkout_hint)
assert(launch_menu_cwd("Neovim Config") == repo_root .. "/nvim", checkout_hint)

assert(config.window_decorations == "RESIZE")

local format_tab_title = assert(event_handlers["format-tab-title"], "format-tab-title handler is missing")

local function title_cells(progress)
  local tab = {
    tab_index = 0,
    tab_title = "",
    is_active = true,
    active_pane = { foreground_process_name = "/bin/zsh", user_vars = {}, progress = progress },
  }
  return format_tab_title(tab, { tab }, { tab.active_pane }, config, false, 32)
end

local function text_color(cells, pattern)
  local color = nil
  for _, cell in ipairs(cells) do
    if cell.Foreground then
      color = cell.Foreground.Color
    end
    if cell.Text and cell.Text:find(pattern) then
      return color
    end
  end
  return nil
end

local function count_marks(cells)
  local count = 0
  for _, cell in ipairs(cells) do
    if cell.Text and cell.Text:match("^ x") then
      count = count + 1
    end
  end
  return count
end

assert(text_color(title_cells({ Percentage = 42 }), "42%%") == "#7aa2f7", "progress percentage must use the accent color")
assert(text_color(title_cells({ Error = 50 }), "^ x$") == "#f7768e", "progress error must use the error color")
assert(text_color(title_cells("Indeterminate"), "^ x$") == "#e0af68", "indeterminate progress must use the warn color")
assert(count_marks(title_cells("None")) == 0, "no progress must show no mark")

local function find_key(key, mods)
  for _, binding in ipairs(config.keys) do
    if binding.key == key and binding.mods == mods then
      return binding
    end
  end
  error("no key binding for " .. mods .. "+" .. key)
end

local open_select = find_key("F", "LEADER|SHIFT").action
assert(open_select.name == "QuickSelectArgs")
assert(open_select.args.skip_action_on_paste == true, "pasting a label must not also open the text")

assert(config.window_content_alignment.horizontal == "Center")
assert(config.window_content_alignment.vertical == "Center")

local accent, on_color = "#7aa2f7", "#0f1012"
assert(config.colors.launcher_label_bg.Color == accent)
assert(config.colors.launcher_label_fg.Color == on_color)
assert(config.colors.input_selector_label_bg.Color == accent)
assert(config.colors.input_selector_label_fg.Color == on_color)

local copy_last_output = find_key("y", "LEADER").action

local function fake_pane(zone_types)
  local pane = {}
  function pane:get_semantic_zones(zone_type)
    assert(zone_type == nil, "all zone types are needed")
    local zones = {}
    for i, semantic_type in ipairs(zone_types) do
      zones[i] = { id = i, semantic_type = semantic_type }
    end
    return zones
  end
  function pane:get_text_from_semantic_zone(zone) return "zone " .. zone.id .. "\n" end
  return pane
end

local function copied_text(zone_types)
  local window = { copied = {} }
  function window:copy_to_clipboard(text, target)
    table.insert(self.copied, { text = text, target = target })
  end
  copy_last_output(window, fake_pane(zone_types))
  assert(#window.copied <= 1)
  local copy = window.copied[1]
  if copy then
    assert(copy.target == "Clipboard")
    return copy.text
  end
  return nil
end

-- Copy only the output of the command just before the current prompt.
assert(copied_text({ "Output", "Prompt" }) == "zone 1\n", "copy the output before the prompt")
assert(copied_text({ "Output", "Prompt", "Input" }) == "zone 1\n", "text being typed does not matter")
assert(copied_text({ "Output", "Prompt", "Input", "Prompt" }) == nil, "a command with no output copies nothing")
assert(copied_text({}) == nil, "no zones copies nothing")
