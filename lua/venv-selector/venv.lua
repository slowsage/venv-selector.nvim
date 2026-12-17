-- lua/venv-selector/venv.lua
--
-- Activation: makes a python interpreter the active environment of this Neovim process.

local path = require("venv-selector.path")
local config = require("venv-selector.config")

local M = {}

---@param root string|nil
---@param env_type string|nil
local function export_env(root, env_type)
    if config.user_settings.options.set_environment_variables then
        local conda = env_type == "anaconda"
        vim.env.VIRTUAL_ENV = not conda and root or nil
        vim.env.CONDA_PREFIX = conda and root or nil
    end
end

---Remove the active environment (PATH, environment variables, selection state).
---@param bufnr? integer
function M.clear_active_state(bufnr)
    config.log.debug("Clearing active environment")
    path.remove_current()
    export_env(nil)
    require("venv-selector.hooks").env_changed(nil)

    path.current_python_path, path.current_venv_path, path.current_type, path.current_source = nil, nil, nil, nil
    vim.g.venv_selector_activated = false

    if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
        vim.b[bufnr].venv_selector_last_python = nil
        vim.b[bufnr].venv_selector_last_type = nil
    end
end

---@param python_path string
---@param env_type? venv-selector.VenvType
---@param bufnr? integer
---@param opts? { save_cache?: boolean, source?: string }
---@return boolean
function M.activate_for_buffer(python_path, env_type, bufnr, opts)
    opts = opts or {}
    env_type = env_type or "venv"

    if not python_path or not vim.uv.fs_stat(python_path) then
        return false
    end
    if bufnr and (not vim.api.nvim_buf_is_valid(bufnr) or vim.bo[bufnr].buftype ~= "") then
        bufnr = nil
    end

    if bufnr then
        vim.b[bufnr].venv_selector_last_python = python_path
        vim.b[bufnr].venv_selector_last_type = env_type
        if opts.save_cache ~= false then
            vim.b[bufnr].venv_selector_disabled = nil
        end
    end

    if path.current_python_path ~= python_path or path.current_type ~= env_type then
        path.current_python_path = python_path
        path.current_type = env_type
        if opts.source ~= nil then
            path.current_source = opts.source
        end

        local bin = vim.fs.dirname(python_path)
        path.current_venv_path = (env_type == "anaconda" and vim.fn.has("win32") == 1) and bin or vim.fs.dirname(bin)

        if opts.save_cache ~= false then
            require("venv-selector.cached_venv").save(python_path, env_type, bufnr)
        end

        config.log.debug("Activated", env_type, python_path)

        -- Environment first: language servers (re)started by hooks inherit it.
        path.add(bin)
        path.update_python_dap(python_path)
        export_env(path.current_venv_path, env_type)
        require("venv-selector.hooks").env_changed(python_path)

        for _, hook in pairs(config.user_settings.hooks) do
            hook(python_path, env_type, bufnr)
        end

        local cb = config.user_settings.options.on_venv_activate_callback
        if cb then
            cb()
        end
    end

    vim.g.venv_selector_activated = true
    return true
end

---@param python_path string
---@param env_type? venv-selector.VenvType
---@return boolean
function M.activate(python_path, env_type)
    return M.activate_for_buffer(python_path, env_type, vim.api.nvim_get_current_buf())
end

return M
