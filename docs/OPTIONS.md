# ⚙️ Options

## All options

```lua
options = {
  -- on_venv_activate_callback = nil,            -- default: nil (function|nil)
  -- Callback called after a venv is activated. Signature: function(venv_path, env_type)
  on_venv_activate_callback = nil,

  -- enable_default_searches = true,            -- default: true (boolean)
  -- When true, use built-in fd-based searches. Set false to provide your own `search` table.
  enable_default_searches = true,

  -- enable_cached_venvs = true,                -- default: true (boolean)
  -- Cache last-selected venv per workspace and optionally reapply.
  enable_cached_venvs = true,

  -- cached_venv_automatic_activation = true,   -- default: true (boolean)
  -- When true, cached venvs are applied automatically for known workspaces. Set false to require manual activation.
  cached_venv_automatic_activation = true,

  -- activate_venv_in_terminal = true,          -- default: true (boolean)
  -- If true, new terminals spawned from Neovim will attempt to use the selected venv.
  activate_venv_in_terminal = true,

  -- set_environment_variables = true,          -- default: true (boolean)
  -- If true, sets VIRTUAL_ENV or CONDA_PREFIX in Neovim's environment on activation.
  set_environment_variables = true,

  -- search_timeout = 5,                        -- default: 5 (number - seconds)
  -- Timeout in seconds for individual search commands (fd). Longer values for slow disks.
  search_timeout = 5,

  -- log_level = "OFF",                         -- default: "OFF" ("TRACE"|"DEBUG"|"INFO"|"WARN"|"ERROR"|"OFF")
  -- Enables file logging via vim.log. Use `:VenvSelectLog` (or `:log venv-selector.log`) to inspect.
  log_level = "OFF",

  -- fd_binary_name = nil,                      -- default: auto-detected (string|nil)
  -- Force the fd binary name (e.g., "fd" or "fdfind"). Nil = auto-detect.
  fd_binary_name = nil,

  -- on_result = nil,                           -- default: nil (function|nil)
  -- Optional transform function for picker results: function(path, source) -> display_string
  on_result = nil,

  -- selected_venv_marker_icon = "✔",           -- default: "✔" (string)
  -- Icon/text used to mark the currently-selected venv in the picker UI.
  selected_venv_marker_icon = "✔",

  -- picker_icons = {},                         -- default: {} (table)
  -- Map of icons for venv/search types, e.g. { poetry = "📝", hatch = "🔨", default = "🐍" }.
  picker_icons = {},

  -- picker_columns = { "marker", "search_icon", "search_name", "search_result" } -- default (array)
  -- Control which columns appear in pickers and their order. Omit to hide.
  picker_columns = { "marker", "search_icon", "search_name", "search_result" },

  -- picker = "auto",                           -- default: "auto" (string)
  -- Picker backend to prefer: "telescope", "fzf-lua", "snacks", "mini-pick", "native" (vim.ui.select), or "auto".
  picker = "auto",

  -- statusline_func = {}                       -- default (table or function)
  -- Provide a function or { nvchad = fn, lualine = fn } for statusline integrations.
  statusline_func = {},
}
```

## Examples
<details>
<summary>⚙️  on_venv_activate_callback</summary>
<br>

Use this if you want your own code to get notified when a venv is activated.

In this case, we want to run `poetry env use <python_path>` when these conditions are met:

1. A virtual environment found by the poetry search was activated by the user (its `source` is `poetry`)
2. A terminal was opened afterwards.

The function `on_venv_activate_callback` sets up a neovim autocommand to run the function `run_shell_command` when the terminal opens.

```lua
{
  options = {
    on_venv_activate_callback = function()
      local command_run = false

      local function run_shell_command()
        local source = require("venv-selector").source()
        local python = require("venv-selector").python()

        if source == "poetry" and command_run == false then
          local command = "poetry env use " .. python
          vim.api.nvim_feedkeys(command .. "\n", "n", false)
          command_run = true
        end

      end

      vim.api.nvim_create_augroup("TerminalCommands", { clear = true })

      vim.api.nvim_create_autocmd("TermEnter", {
        group = "TerminalCommands",
        pattern = "*",
        callback = run_shell_command,
      })
    end
  },
}
```
</details>


<details>
<summary>⚙️ on_result</summary>
<br>

The example below shortens results shown in the picker. The picker still knows the full path, but displays a shorter version.

```lua
local function shorter_name(filename)
   return filename:gsub(vim.env.HOME, "~"):gsub("/bin/python", "")
end

return {
  "linux-cultist/venv-selector.nvim",
  ft = "python",
  keys = { { ",v", "<cmd>VenvSelect<cr>" } },
  opts = {
    options = {
      on_result = shorter_name,
    },
    search = {
      my_venvs = {
        pattern = "python$",
        dirs = { "~/Code" },
        on_result = shorter_name,
      },
    },
  },
}
```
</details>


<details>
<summary>⚙️ statusline_func</summary>
<br>

Lualine or nvchad will call this function if you have [configured your neovim to do so](USAGE.md#support-for-lualine-and-nvchad-statusbars).

```lua
options = {
  statusline_func = {
    lualine = function() -- called by lualine
      local venv_path = require("venv-selector").venv()
      if not venv_path or venv_path == "" then
        return ""
      end
    
      local venv_name = vim.fn.fnamemodify(venv_path, ":t")
      if not venv_name then
        return ""
      end
    
      local output = "🐍 " .. venv_name .. " " -- Changes only the icon but you can change colors or use powerline symbols here.
      return output
    end,
    nvchad = function() -- called by nvchad
      local venv_path = require("venv-selector").venv()
      if not venv_path or venv_path == "" then
        return ""
      end
        
      local venv_name = vim.fn.fnamemodify(venv_path, ":t")
      if not venv_name then
        return ""
      end
        
      local output = "🐍 " .. venv_name .. " " -- Changes only the icon but you can change colors or use powerline symbols here.
        return output
      end,
  }
}
```
</details>
