local wezterm = require 'wezterm'
local config = wezterm.config_builder()

-- Text
config.font = wezterm.font 'JetBrains Mono'
config.font_size = 18.0
config.line_height = 1.1

-- Colors: default palette, but a darker background and brighter (not pure white) text.
-- Pure #fff on pure #000 can cause glare/halation, especially with astigmatism.
config.colors = {
  foreground = '#e8e8e8',
  background = '#08080a',
  cursor_bg = '#e8e8e8',
  cursor_fg = '#08080a',
  selection_bg = '#3a4a6b',
  selection_fg = '#ffffff',
}

-- Breathing room around the text
config.window_padding = {
  left = '1cell',
  right = '1cell',
  top = '0.5cell',
  bottom = '0.5cell',
}

-- Tabs: bar only appears once you open a second tab; its text is sized separately
config.hide_tab_bar_if_only_one_tab = true
config.window_frame = {
  font_size = 16.0,
}

-- Everyday convenience
config.adjust_window_size_when_changing_font_size = false -- Cmd +/- won't resize the window
config.scrollback_lines = 10000
config.audible_bell = 'Disabled'

-- Copy/paste: Cmd+C copies WezTerm's own selection if there is one; otherwise it is passed through
-- to the program in the pane (Herdr keeps its own selection when copy_on_select = false).
-- Cmd+V is WezTerm's default paste.
config.keys = {
  {
    key = 'c',
    mods = 'SUPER',
    action = wezterm.action_callback(function(window, pane)
      local selection = window:get_selection_text_for_pane(pane)
      if selection and selection ~= '' then
        window:perform_action(wezterm.action.CopyTo 'Clipboard', pane)
        window:perform_action(wezterm.action.ClearSelection, pane)
      else
        -- send the raw "Cmd+C" key report (CSI 99;9u) instead of SendKey, which arrived as a bare `c`
        window:perform_action(wezterm.action.SendString '\x1b[99;9u', pane)
      end
    end),
  },
  -- Reorder WezTerm tabs (dragging them in the tab bar is not supported in this WezTerm version)
  { key = 'LeftArrow', mods = 'SUPER|SHIFT', action = wezterm.action.MoveTabRelative(-1) },
  { key = 'RightArrow', mods = 'SUPER|SHIFT', action = wezterm.action.MoveTabRelative(1) },
}

return config
