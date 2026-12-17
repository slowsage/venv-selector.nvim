-- lua/venv-selector/config.lua
--
-- Configuration, default searches, and plugin logger (vim.log).

local M = {}

local NOOP = function() end
local noop_log = { trace = NOOP, debug = NOOP, info = NOOP, warn = NOOP, error = NOOP }

local function create_logger()
    return vim.npcall(vim.log.new, { name = "venv-selector", level = vim.log.levels.OFF }) or noop_log
end

---@type vim.Log
M.log = create_logger()

---@param level? string|integer
function M.set_log_level(level)
    if M.log == noop_log or level == nil then
        return
    end
    local n = type(level) == "number" and level or vim.log.levels[tostring(level):upper()]
    if n then
        vim.log.set_level(M.log, n)
    end
end

---@return string|nil
local function find_fd()
    for _, cmd in ipairs({ "fd", "fdfind", "fd_find" }) do
        if vim.fn.executable(cmd) == 1 then
            return cmd
        end
    end
end

---OS-specific default fd searches.
---@return table<string, venv-selector.SearchDef>
function M.get_default_searches()
    local sys = (vim.uv.os_uname() or {}).sysname

    if sys == "Windows_NT" then
        local no_vcs = { "--no-ignore-vcs", "--full-path" }
        local conda = { "--no-ignore-vcs", "--full-path", "-a", "-E", "Lib" }
        local local_flags = { "--full-path", "-HI", "-a", "-L" }
        return {
            hatch = { pattern = "python.exe", dirs = { "$HOME/AppData/Local/hatch/env/virtual" }, flags = no_vcs },
            poetry = { pattern = "python.exe$", dirs = { "$HOME/AppData/Local/pypoetry/Cache/virtualenvs" }, flags = no_vcs },
            pyenv = { pattern = "python.exe$", dirs = { "$HOME/.pyenv/pyenv-win/versions", "$HOME/.pyenv-win-venv/envs" }, flags = { "--no-ignore-vcs", "-E", "Lib" } },
            pipenv = { pattern = "python.exe$", dirs = { "$HOME/.virtualenvs" }, flags = no_vcs },
            pixi = { pattern = "python.exe$", dirs = { "$HOME/.pixi", "$CWD/.pixi", "$CWD/.pixi/envs", "$WORKSPACE_PATH/.pixi/envs" }, flags = { "-HI", "--no-ignore-vcs", "--full-path", "-a" }, type = "anaconda" },
            anaconda_envs = { pattern = "python.exe$", dirs = { "$HOME/anaconda3/envs" }, flags = conda, type = "anaconda" },
            anaconda_base = { pattern = "anaconda3\\\\python.exe$", dirs = { "$HOME/anaconda3" }, flags = { "--no-ignore-vcs", "--full-path", "-a" }, type = "anaconda" },
            miniconda_envs = { pattern = "python.exe$", dirs = { "$HOME/miniconda3/envs" }, flags = conda, type = "anaconda" },
            miniconda_base = { pattern = "miniconda3\\\\python.exe$", dirs = { "$HOME/miniconda3" }, flags = { "--no-ignore-vcs", "--full-path", "-a" }, type = "anaconda" },
            pipx = { pattern = "Scripts\\\\python.exe$", dirs = { "$HOME/pipx/venvs" }, flags = { "--no-ignore-vcs", "--full-path", "-a" } },
            cwd = { pattern = "Scripts\\\\python.exe$", dirs = { "$CWD" }, flags = local_flags },
            workspace = { pattern = "Scripts\\\\python.exe$", dirs = { "$WORKSPACE_PATH" }, flags = local_flags },
            file = { pattern = "Scripts\\\\python.exe$", dirs = { "$FILE_DIR" }, flags = local_flags },
        }
    end

    local darwin = sys == "Darwin"
    local no_vcs = { "--no-ignore-vcs", "--full-path" }
    local local_flags = { "--full-path", "-E", "/proc", "-HI", "-a", "-L" }
    return {
        virtualenvs = { pattern = "python$", dirs = { "~/.virtualenvs" }, flags = { "--no-ignore-vcs" } },
        hatch = { pattern = "python$", dirs = { darwin and "~/Library/Application Support/hatch/env/virtual" or "~/.local/share/hatch" }, flags = { "--no-ignore-vcs", "-E", "*-build*" } },
        poetry = { pattern = "/bin/python$", dirs = { darwin and "~/Library/Caches/pypoetry/virtualenvs" or "~/.cache/pypoetry/virtualenvs" }, flags = no_vcs },
        pyenv = { pattern = "/bin/python$", dirs = { "~/.pyenv/versions" }, flags = { "--no-ignore-vcs", "--full-path", "-E", "pkgs/", "-E", "envs/", "-L" } },
        pipenv = { pattern = "/bin/python$", dirs = { "~/.local/share/virtualenvs" }, flags = no_vcs },
        pixi = { pattern = "/bin/python$", dirs = { "~/.pixi/envs", "$PIXI_HOME", "$CWD/.pixi/envs", "$WORKSPACE_PATH/.pixi/envs" }, flags = { "-HI", "--no-ignore-vcs", "--full-path" }, type = "anaconda" },
        anaconda_envs = { pattern = "bin/python$", dirs = { "~/.conda/envs" }, flags = no_vcs, type = "anaconda" },
        anaconda_base = { pattern = "/python$", dirs = { "/opt/anaconda/bin" }, flags = { "--full-path" }, type = "anaconda" },
        miniconda_envs = { pattern = "bin/python$", dirs = { "~/miniconda3/envs" }, flags = no_vcs, type = "anaconda" },
        miniconda_base = { pattern = "/python$", dirs = { "~/miniconda3/bin" }, flags = no_vcs, type = "anaconda" },
        pipx = { pattern = "/bin/python$", dirs = { "~/.local/share/pipx/venvs", "~/.local/pipx/venvs" }, flags = no_vcs },
        cwd = { pattern = "/bin/python$", dirs = { "$CWD" }, flags = { "--full-path", "-HI", "-a", "-L", "-E", "/proc", "-E", ".git/", "-E", ".wine/", "-E", ".steam/", "-E", "Steam/", "-E", "site-packages/" } },
        workspace = { pattern = "/bin/python$", dirs = { "$WORKSPACE_PATH" }, flags = local_flags },
        file = { pattern = "/bin/python$", dirs = { "$FILE_DIR" }, flags = local_flags },
    }
end

---@type venv-selector.Settings
local default_settings = {
    cache = {
        file = vim.fs.joinpath(vim.fn.stdpath("cache"), "venv-selector", "venvs.json"),
    },
    hooks = {},
    options = {
        on_venv_activate_callback = nil,
        enable_default_searches = true,
        enable_cached_venvs = true,
        cached_venv_automatic_activation = true,
        activate_venv_in_terminal = true,
        set_environment_variables = true,
        search_timeout = 5,
        log_level = "OFF",
        fd_binary_name = nil,
        on_result = nil,
        selected_venv_marker_icon = "✔",
        picker_icons = {},
        picker_columns = { "marker", "search_icon", "search_name", "search_result" },
        picker = "auto",
        statusline_func = {},
    },
    search = {},
}

---@param s venv-selector.Settings
---@return venv-selector.Settings
local function finalize(s)
    M.set_log_level(s.options.log_level)

    if not s.options.fd_binary_name or s.options.fd_binary_name == "" then
        s.options.fd_binary_name = find_fd()
    end

    if s.options.enable_default_searches then
        s.search = vim.tbl_extend("keep", s.search or {}, M.get_default_searches())
    end

    if type(s.hooks) ~= "table" or #s.hooks == 0 then
        s.hooks = { require("venv-selector.hooks").dynamic_python_lsp_hook }
    end

    return s
end

---@type venv-selector.Settings
M.user_settings = finalize(vim.deepcopy(default_settings))

---@param settings? venv-selector.Settings
---@return venv-selector.Settings
function M.store(settings)
    M.user_settings = finalize(vim.tbl_deep_extend("force", vim.deepcopy(default_settings), settings or {}))
    M.log.debug("Settings stored:", settings)
    return M.user_settings
end

return M
