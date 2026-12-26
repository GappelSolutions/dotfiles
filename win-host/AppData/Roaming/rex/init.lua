-- Rex keys (%APPDATA%\rex\init.lua, read by the Rex server; synced by win-host/sync.sh).
-- Look lives in the client's config.ini (win-host/AppData/Local/Superlogical/Rex/config.ini).
-- Apply after editing: rex config reload, and again with REX_RUNTIME_DIR=%LOCALAPPDATA%\rex-solo
-- (rex-solo.ps1's own server for yazi and vis keeps the old keys otherwise). Check: rex config
-- check, rex keymap.
--
-- zellij-style keys:
--   ctrl+shift+hjkl/n/m          direct, like zellij's Alt binds; ctrl+shift+o new session
--   ctrl+shift+1..9/0            tab N across all sessions in sidebar order (0 = last)
--   ctrl+a                       zellij's normal mode: p pane, t tab, r resize, m move,
--                                s scroll (copy mode), j/k scroll a row, o session; esc/enter/ctrl+a
--                                back to locked

-- Plain Ctrl keys the client still binds by default, handed back to shells and vis. Since config
-- version 2 (client 0.1.1-preview.60) super is the Win key, not Ctrl, so ctrl+v/d/k/p/n/g/f/./
-- are free already: unbinding a free key is a config problem.
for _, key in ipairs({
  "ctrl+c",                          -- SIGINT (ctrl+shift+c/v copy and paste)
  "ctrl+home", "ctrl+end", "ctrl+pageup", "ctrl+pagedown",
}) do
  rex.unbind(key)
end

-- `name` runs the client actions in order, then leaves every mode (zellij's SwitchToMode "locked").
local function locked(name, title, ...)
  local steps = { ... }
  rex.action{
    name = name,
    title = title,
    run = function()
      for _, s in ipairs(steps) do
        rex.client.queue(s[1], s[2])
      end
      rex.client.queue("client.mode.exit_all")
    end,
  }
  return name
end

local function mode(name, key, back)
  rex.mode(name, { exclusive = true })
  rex.bind(key, "client.mode.enter", { name = name })
  for _, k in ipairs({ "escape", "enter", "ctrl+a" }) do
    rex.bind(name .. "/" .. k, back or "client.mode.exit_all")
  end
end

local dirs = { h = "left", j = "down", k = "up", l = "right" }
local arrows = { left = "left", down = "down", up = "up", right = "right" }

-- Direct keys -------------------------------------------------------------------------------

-- Every tab of every session in sidebar order: session.list, then each session's windows.
local function global_tabs()
  local tabs = {}
  for _, s in ipairs((rex.call("session.list") or {}).sessions or {}) do
    local v = rex.call("session.view", { session_id = s.session_id }) or {}
    for _, w in ipairs(v.windows or {}) do
      tabs[#tabs + 1] = { session_id = s.session_id, window_id = w.window_id, active = w.window_id == v.active_window_id }
    end
  end
  return tabs
end

local function select_tab(t)
  local sel = { session_id = t.session_id, window_id = t.window_id }
  rex.call("session.focus_window", sel)
  rex.client.queue("session.select", sel)
end

-- h/l: zellij's MoveFocusOrTab. Focus the pane that way; at the edge (revision unchanged) go to
-- the previous/next tab instead, across sessions (wrapping at the ends). j/k stop at the edge.
for k, t in pairs({ h = { "left", -1 }, l = { "right", 1 } }) do
  local name = "zj_focus_or_tab_" .. t[1]
  rex.action{
    name = name,
    title = "Focus Pane or Tab " .. t[1],
    run = function(ctx)
      local before = rex.session.view{}.revision
      local r = rex.session.focus_direction{ direction = t[1], wrap = false }
      if not (r and r.revision == before) then return end
      local tabs = global_tabs()
      for i, tab in ipairs(tabs) do
        if tab.session_id == ctx.session_id and tab.active then
          select_tab(tabs[(i - 1 + t[2]) % #tabs + 1])
          return
        end
      end
    end,
  }
  rex.bind("ctrl+shift+" .. k, name)
end
-- j/k: Lua, since the client's pane.focus takes no wrap (it refuses the binding)
for k, d in pairs({ j = "down", k = "up" }) do
  rex.action{
    name = "zj_focus_" .. d,
    title = "Focus Pane " .. d,
    run = function() rex.session.focus_direction{ direction = d, wrap = false } end,
  }
  rex.bind("ctrl+shift+" .. k, "zj_focus_" .. d)
end
rex.bind("ctrl+shift+n", "pane.split.auto")
-- Lua, not pane.close: that one keeps a tab's last pane; zellij closes it (and the tab).
-- client.undo_close brings it back for a minute.
rex.action{
  name = "zj_close_pane",
  title = "Close Pane",
  run = function(ctx)
    rex.call("block.close", { session_id = ctx.session_id, block_id = ctx.block_id, undoable_for_secs = 60 })
  end,
}
-- ctrl+shift+q, not zellij's x: ctrl+shift+x never reaches Rex on this machine
rex.bind("ctrl+shift+q", "zj_close_pane")
rex.bind("ctrl+shift+m", "session.switch")
-- in place of the app's palette there; ctrl+shift+n (its New Session) splits, like zellij's alt+n
rex.bind("ctrl+shift+o", "session.new")
-- ctrl+shift+1..9: tab N counted across every session in sidebar order (session.list, then each
-- session's windows), not just the current session's like client.tab.goto. ctrl+shift+0: the last.
local function goto_global_tab(n)
  local tabs = global_tabs()
  local t = tabs[n < 0 and #tabs or n]
  if t then select_tab(t) end
end
for i = 0, 9 do
  local n = i == 0 and -1 or i
  local name = "zj_global_tab_" .. i
  rex.action{
    name = name,
    title = i == 0 and "Go to Last Tab (all sessions)" or ("Go to Tab " .. i .. " (all sessions)"),
    run = function() goto_global_tab(n) end,
  }
  rex.bind("ctrl+shift+" .. i, name)
end

-- ctrl+a: normal mode, the hub -----------------------------------------------------------------

-- leaving normal mode also ends the copy mode j/k opened (exit_all doesn't: it's the pane's)
mode("normal", "ctrl+a", locked("zj_normal_exit", "Leave Normal Mode", { "pane.copy_mode.exit" }))
for _, m in ipairs({ { "pane", "p" }, { "tab", "t" }, { "resize", "r" }, { "move", "m" }, { "session", "o" } }) do
  mode(m[1], "normal/" .. m[2])
  rex.bind(m[1] .. "/" .. m[2], "client.mode.exit") -- its own key goes back to normal
end
rex.bind("normal/s", locked("zj_scroll", "Scroll (copy mode)", { "pane.copy_mode.enter" }))
-- j/k scroll the pane a row and stay in normal mode (no line scroll outside copy mode, so it
-- opens copy mode underneath); esc leaves both.
for k, to in pairs({ j = "scroll_down", k = "scroll_up" }) do
  rex.action{
    name = "zj_" .. to,
    title = "Scroll " .. to:sub(8),
    run = function()
      rex.client.queue("pane.copy_mode.enter")
      rex.client.queue("pane.copy_mode.move", { to = to })
    end,
  }
  rex.bind("normal/" .. k, "zj_" .. to)
end

-- pane
for _, t in ipairs({ dirs, arrows }) do
  for k, d in pairs(t) do
    rex.bind("pane/" .. k, "pane.focus", { direction = d })
    rex.bind("move/" .. k, "pane.move", { direction = d })
    rex.bind("resize/" .. k, "pane.resize", { direction = d })
  end
end
for k, d in pairs(dirs) do
  rex.bind("resize/shift+" .. k, "pane.resize", { direction = d, amount = 10 })
end
rex.bind("pane/n", "pane.split.auto")
rex.bind("pane/x", "pane.close")
rex.bind("pane/tab", "pane.focus_next")
rex.bind("pane/d", locked("zj_split_down", "Split Down", { "pane.split.down" }))
rex.bind("pane/r", locked("zj_split_right", "Split Right", { "pane.split.right" }))
rex.bind("pane/f", locked("zj_zoom", "Zoom Pane", { "pane.zoom" }))
rex.bind("pane/w", locked("zj_float", "Float Pane", { "pane.float" }))
rex.bind("pane/e", "zj_float")
rex.bind("pane/c", locked("zj_rename_pane", "Rename Pane", { "pane.rename" }))

-- resize
rex.bind("resize/=", "pane.balance")
rex.bind("resize/shift+=", "pane.balance")

-- tab
for k, _ in pairs({ h = 1, k = 1, left = 1, up = 1 }) do rex.bind("tab/" .. k, "client.tab.previous") end
for k, _ in pairs({ j = 1, l = 1, right = 1, down = 1 }) do rex.bind("tab/" .. k, "client.tab.next") end
rex.bind("tab/shift+h", "client.tab.move.backward")
rex.bind("tab/shift+l", "client.tab.move.forward")
for i = 1, 9 do
  rex.bind("tab/" .. i, locked("zj_tab_" .. i, "Go to Tab " .. i, { "client.tab.goto", { index = i } }))
end
rex.bind("tab/n", locked("zj_tab_new", "New Tab", { "client.tab.new" }))
-- PowerShell tabs live in a session of their own, so the sidebar groups them apart from WSL's
-- (every shell gets the same icon)
rex.action{
  name = "zj_tab_pwsh",
  title = "New Tab: PowerShell",
  run = function()
    local layout = rex.layout.block{
      flavor = "com.superlogical.terminal.shell",
      options = { command = { "pwsh.exe", "-NoLogo" } },
    }
    local id
    for _, s in ipairs((rex.call("session.list") or {}).sessions or {}) do
      if s.label == "pwsh" then id = s.session_id end
    end
    if id then
      rex.call("session.new_window", { session_id = id, layout = layout })
    else
      local made, err = rex.call("session.create", { label = "pwsh", initial_windows = { { layout = layout } } })
      if not made then error(err) end
      id = made.session_id
    end
    rex.client.queue("session.select", { session_id = id })
    rex.client.queue("client.mode.exit_all")
  end,
}
rex.bind("tab/shift+n", "zj_tab_pwsh")
rex.bind("tab/x", locked("zj_tab_close", "Close Tab", { "client.tab.close" }))
rex.bind("tab/r", locked("zj_tab_rename", "Rename Tab", { "client.tab.rename" }))
rex.bind("tab/b", locked("zj_break_pane", "Move Pane to Tab", { "pane.move_to_tab" }))

-- session
rex.bind("session/w", locked("zj_sessions", "Change Session", { "session.switch" }))
rex.bind("session/n", locked("zj_session_new", "New Session", { "session.new" }))
rex.bind("session/r", locked("zj_session_rename", "Rename Session", { "session.rename" }))
rex.bind("session/b", locked("zj_sidebar", "Toggle Sidebar", { "client.sidebar.toggle" }))
rex.bind("session/c", locked("zj_settings", "Settings", { "client.settings" }))

-- scroll: zellij's d/u half pages on top of the vi copy mode
rex.bind("copy/d", "pane.copy_mode.move", { to = "half_page_down" })
rex.bind("copy/u", "pane.copy_mode.move", { to = "half_page_up" })
