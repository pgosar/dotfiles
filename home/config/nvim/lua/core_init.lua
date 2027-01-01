-- Core init using native vim pack package manager

-- Disable default plugins early to optimize startup time
vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1
vim.g.loaded_gzip = 1
vim.g.loaded_zip = 1
vim.g.loaded_zipPlugin = 1
vim.g.loaded_tar = 1
vim.g.loaded_tarPlugin = 1
vim.g.loaded_tohtml = 1
vim.g.loaded_tutor_mode_plugin = 1

-- 1. Define custom vim.notify wrapper early to capture any startup notifications
local original_notify = vim.notify
local notify_utils = require("core.utils.notify")
---@diagnostic disable-next-line: duplicate-set-field
vim.notify = function(msg, level, opts)
  if notify_utils.should_ignore(msg) then return end
  original_notify(msg, level, opts)
end

-- Load defaults and options
local ok, defaults = pcall(require, "defaults")
if not ok then vim.notify("Failed to load defaults.lua") end
_G.group = defaults.group
-- vim.pack manages plugins under stdpath("data")/site/pack/core/opt.
-- One-time migration: move dirs from the old hand-rolled bootstrapper
-- (config/pack/plugins/{start,opt}) so nothing re-clones on first run.
local plugins = require("core.plugins")
local pack_dir = vim.fn.stdpath("data") .. "/site/pack/core/opt"
vim.fn.mkdir(pack_dir, "p")
local lazy = {}
for _, plugin in ipairs(plugins) do
  lazy[plugin.name] = plugin.lazy == true
  local target = pack_dir .. "/" .. plugin.name
  if vim.fn.isdirectory(target) == 0 then
    for _, kind in ipairs({ "start", "opt" }) do
      local old = vim.fn.stdpath("config") .. "/pack/plugins/" .. kind .. "/" .. plugin.name
      if vim.fn.isdirectory(old) == 1 then
        vim.uv.fs_rename(old, target)
        break
      end
    end
  end
end

vim.pack.add(
  vim.tbl_map(
    function(plugin) return { src = plugin.url, name = plugin.name, version = plugin.version } end,
    plugins
  ),
  {
    confirm = false,
    load = function(plug)
      -- Lazy plugins stay off runtimepath until packadd via the loader.
      if not lazy[plug.spec.name] then vim.cmd.packadd({ plug.spec.name, bang = true }) end
    end,
  }
)

-- Load core modules
for _, source in ipairs({
  "core.main-options",
  "core.keybindings",
  "core.autocommands",
  "core.commands",
}) do
  local status_ok, fault = pcall(require, source)
  if not status_ok then vim.notify("Failed to load " .. source .. "\n\n" .. fault) end
end

-- Custom rename function
vim.lsp.buf.rename = require("core.utils.rename").rename
-- Run plugin configurations
local plugin_loader = require("core.utils.plugins")
-- Load all non-lazy start configs
for _, name in ipairs({
  "catppuccin",
  "nvim_treesitter",
  "dropbar",
  "lualine",
  "snacks",
  "surround",
  "which_key",
  "mini_ai",
  "mini_align",
  "autopairs",
  "nvim_ts_autotag",
  "bufferline",
  "vim_visual_multi",
}) do
  if plugin_loader.enabled(name) then
    local load_ok, err = pcall(require, "core.configs." .. name)
    if not load_ok then
      vim.notify("Failed to load config " .. name .. ": " .. tostring(err), vim.log.levels.ERROR)
    end
  end
end

-- Immediate load of Neo-tree if opened with a directory
if vim.fn.argc() > 0 then
  local arg = vim.fn.argv(0)
  if type(arg) == "string" and arg ~= "" then
    local stats = vim.uv.fs_stat(arg)
    if stats and stats.type == "directory" then
      local cmd_ok, commands = pcall(require, "core.commands")
      if cmd_ok and commands.load_neotree then commands.load_neotree() end
    end
  end
end

-- Colorscheme setting
local color_ok, _ = pcall(vim.cmd.colorscheme, require("defaults").colorscheme)
if not color_ok then vim.cmd.colorscheme("default") end

-- Ensure solid background from theme (not transparent/terminal bg)
do
  local theme_ok, theme = pcall(require, "theme_colors")
  if theme_ok and theme and theme.base then
    for _, name in ipairs({ "Normal", "NormalNC" }) do
      local hl = vim.api.nvim_get_hl(0, { name = name })
      hl.link = nil
      hl.bg = theme.base
      vim.api.nvim_set_hl(0, name, hl)
    end
  end
end

-- Only update LSP diagnostics on insert leave
vim.diagnostic.config({
  update_in_insert = false,
})

-- DAP signs
vim.fn.sign_define("DapBreakpoint", { text = icons.dap.breakpoint })
vim.fn.sign_define("DapStopped", { text = icons.dap.stopped })

-- Set default border for floating windows
local orig_util_open_floating_preview = vim.lsp.util.open_floating_preview
---@diagnostic disable-next-line: duplicate-set-field
function vim.lsp.util.open_floating_preview(contents, syntax, opts, ...)
  opts = opts or {}
  opts.border = opts.border or "rounded"
  return orig_util_open_floating_preview(contents, syntax, opts, ...)
end
