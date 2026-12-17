-- lua/venv-selector/cached_venv.lua
--
-- Remembers the chosen venv per project root (deepest LSP root, else file dir) in `cache.file`.

local config = require("venv-selector.config")
local path = require("venv-selector.path")

local M = {}

---@return string
local function cache_file()
    local f = config.user_settings.cache.file
    return f and f ~= "" and vim.fs.normalize(f) or ""
end

---@return table<string, venv-selector.CachedVenvInfo>
local function read()
    local decoded = vim.npcall(function()
        return vim.json.decode(table.concat(vim.fn.readfile(cache_file()), "\n"))
    end)
    return type(decoded) == "table" and decoded or {}
end

---@param bufnr? integer
---@return string|nil
local function project_root(bufnr)
    bufnr = bufnr or vim.api.nvim_get_current_buf()
    if not vim.api.nvim_buf_is_valid(bufnr) or vim.bo[bufnr].buftype ~= "" then
        return nil
    end
    local file = vim.api.nvim_buf_get_name(bufnr)
    if file == "" then
        return nil
    end

    local best, deepest = vim.fs.dirname(file), 0
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
        local root = client.config.root_dir
        if type(root) == "string" and #root > deepest then
            best, deepest = root, #root
        end
    end
    return best
end

function M.cache_feature_enabled()
    return config.user_settings.options.enable_cached_venvs and cache_file() ~= ""
end

function M.cache_auto_enabled()
    return M.cache_feature_enabled() and config.user_settings.options.cached_venv_automatic_activation
end

---@param python_path string
---@param venv_type venv-selector.VenvType
---@param bufnr? integer
function M.save(python_path, venv_type, bufnr)
    if venv_type == "uv" or not M.cache_feature_enabled() then
        return
    end
    local root = project_root(bufnr) or vim.fn.getcwd()
    config.log.debug("Caching", python_path, "for", root)
    local cache = read()
    cache[root] = { value = python_path, type = venv_type, source = path.current_source }

    local file = cache_file()
    vim.fs.mkdir(vim.fs.dirname(file), { parents = true })
    vim.fn.writefile({ vim.json.encode(cache) }, file)
end

---@param bufnr integer
---@param force? boolean
function M.restore(bufnr, force)
    local python = vim.b[bufnr].venv_selector_last_python
    local venv_type = vim.b[bufnr].venv_selector_last_type
    local source = nil

    if not python and (force or (M.cache_auto_enabled() and not vim.b[bufnr].venv_selector_cache_checked)) then
        vim.b[bufnr].venv_selector_cache_checked = true
        local root = project_root(bufnr)
        local cached = root and read()[root]
        if cached and cached.value and vim.uv.fs_stat(cached.value) then
            config.log.debug("Restoring cached", cached.value, "for", root)
            python, venv_type, source = cached.value, cached.type, cached.source
        end
    end

    if python and python ~= path.current_python_path then
        require("venv-selector.venv").activate_for_buffer(python, venv_type or "venv", bufnr, {
            save_cache = false,
            source = source,
        })
    end
end

return M
