-- lua/venv-selector/init.lua
--
-- Public API, setup(), and user commands for venv-selector.nvim (Neovim 0.13+).

local M = {}

---@return string|nil
function M.python()
    return require("venv-selector.path").current_python_path
end

---@return string|nil
function M.venv()
    return require("venv-selector.path").current_venv_path
end

---@return string|nil
function M.source()
    return require("venv-selector.path").current_source
end

---@return string[]
function M.workspace_paths()
    return require("venv-selector.path").workspace_folders(vim.api.nvim_get_current_buf())
end

---@return string
function M.cwd()
    return vim.fn.getcwd()
end

---@return string|nil
function M.file_dir()
    return require("venv-selector.path").file_dir()
end

function M.restart_lsp_servers()
    require("venv-selector.hooks").restart_python_lsps(vim.api.nvim_get_current_buf())
end

function M.stop_lsp_servers()
    local bufnr = vim.api.nvim_get_current_buf()
    require("venv-selector.hooks").stop_python_lsps(bufnr)
    for _, hook in pairs(require("venv-selector.config").user_settings.hooks) do
        pcall(hook, nil, nil, bufnr)
    end
end

---@param python_path string
---@param env_type? venv-selector.VenvType
function M.activate_from_path(python_path, env_type)
    require("venv-selector.venv").activate(python_path, env_type)
end

function M.deactivate()
    local bufnr = vim.api.nvim_get_current_buf()
    vim.b[bufnr].venv_selector_disabled = true
    require("venv-selector.venv").clear_active_state(bufnr)
    require("venv-selector.hooks").restart_python_lsps(bufnr, true)
end

---Render a statusline snippet for the active venv (used by lualine, nvchad, or custom statuslines).
---@param kind? string Optional key inside options.statusline_func (e.g. "lualine", "nvchad")
---@return string
function M.statusline(kind)
    if vim.bo.filetype ~= "python" then
        return ""
    end
    local fn = require("venv-selector.config").user_settings.options.statusline_func
    local custom = type(fn) == "function" and fn or (type(fn) == "table" and kind and fn[kind])
    if custom then
        return custom()
    end
    local venv_path = M.venv()
    return venv_path and venv_path ~= "" and ("󰈺 " .. vim.fs.basename(venv_path) .. " ") or ""
end

local function register_commands()
    vim.api.nvim_create_user_command("VenvSelect", function(opts)
        require("venv-selector.gui").open({ args = opts.args })
    end, { nargs = "*", desc = "Select Python virtual environment" })

    vim.api.nvim_create_user_command("VenvSelectLog", function()
        local log = require("venv-selector.config").log
        if vim.log.get_level(log) >= vim.log.levels.OFF then
            vim.notify(
                "VenvSelect logging is OFF. Set options.log_level (e.g. 'DEBUG', 'TRACE').",
                vim.log.levels.INFO,
                { title = "VenvSelect" }
            )
            return
        end
        vim.cmd.log("venv-selector.log")
    end, { desc = "Open VenvSelect log file" })

    local cache = require("venv-selector.cached_venv")
    if cache.cache_feature_enabled() and not cache.cache_auto_enabled() then
        vim.api.nvim_create_user_command("VenvSelectCached", function()
            cache.restore(vim.api.nvim_get_current_buf(), true)
        end, { desc = "Activate cached venv for current buffer/project" })
    end
end

---@param conf? venv-selector.Settings
function M.setup(conf)
    if not vim.version.ge(vim.version(), { 0, 13, 0 }) then
        vim.notify(
            ("venv-selector.nvim requires Neovim 0.13+. Current version: %s"):format(tostring(vim.version())),
            vim.log.levels.ERROR,
            { title = "VenvSelect" }
        )
        return
    end

    local config = require("venv-selector.config")
    config.store(conf)
    require("venv-selector.autocmds").create()

    if not config.user_settings.options.fd_binary_name then
        local msg = "Cannot find fd binary on PATH. Set options.fd_binary_name."
        config.log.error(msg)
        vim.notify(msg, vim.log.levels.ERROR, { title = "VenvSelect" })
        return
    end

    register_commands()
end

return M
