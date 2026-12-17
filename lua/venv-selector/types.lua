-- lua/venv-selector/types.lua
--
-- Shared LuaLS type definitions for venv-selector.nvim.

---@alias venv-selector.VenvType "venv"|"anaconda"|"uv"
---@alias venv-selector.PickerName "telescope"|"fzf-lua"|"snacks"|"mini-pick"|"native"|"auto"
---@alias venv-selector.LogLevel "TRACE"|"DEBUG"|"INFO"|"WARN"|"ERROR"|"OFF"
---@alias venv-selector.Hook fun(python_path: string|nil, env_type: venv-selector.VenvType|nil, bufnr: integer|nil): integer|nil

---@class venv-selector.SearchResult
---@field path string
---@field name string
---@field text? string
---@field type venv-selector.VenvType
---@field source string

---@class venv-selector.Picker
---@field insert_result fun(self: venv-selector.Picker, result: venv-selector.SearchResult)
---@field search_done fun(self: venv-selector.Picker)

---@class venv-selector.SearchDef
---@field pattern? string fd regex pattern (paired with `dirs`)
---@field dirs? string[] Directories to search (supports ~, $ENV, $CWD, $FILE_DIR, $WORKSPACE_PATH)
---@field flags? string[] Extra fd flags
---@field command? string|string[] Custom command (argv list or shell command string)
---@field type? venv-selector.VenvType
---@field on_result? fun(line: string, source: string): string

---@class venv-selector.CachedVenvInfo
---@field value string
---@field type venv-selector.VenvType
---@field source? string

---@class venv-selector.Options
---@field on_venv_activate_callback? fun()
---@field enable_default_searches? boolean
---@field enable_cached_venvs? boolean
---@field cached_venv_automatic_activation? boolean
---@field activate_venv_in_terminal? boolean
---@field set_environment_variables? boolean
---@field search_timeout? number
---@field log_level? venv-selector.LogLevel|integer
---@field fd_binary_name? string
---@field on_result? fun(line: string, source: string): string
---@field selected_venv_marker_icon? string
---@field picker_icons? table<string, string>
---@field picker_columns? string[]
---@field picker? venv-selector.PickerName
---@field statusline_func? fun(): string|table<string, fun(): string>

---@class venv-selector.Settings
---@field cache? { file?: string }
---@field hooks? venv-selector.Hook[]
---@field options? venv-selector.Options
---@field search? table<string, venv-selector.SearchDef|false>
