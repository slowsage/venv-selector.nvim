-- lua/venv-selector/cached_venv.lua
--
-- Remembers the venv chosen for each project root (one JSON file, `cache.file`) and restores it
-- the first time a python buffer of that project is opened. Within a session a buffer remembers
-- its own last venv (b:venv_selector_last_python), which is what BufEnter restores.
-- uv (PEP 723) environments are derived from the script and are never cached.

require("venv-selector.types")

local config = require("venv-selector.config")
local path = require("venv-selector.path")
local log = require("venv-selector.logger")

local M = {}

---@return string file "" when unset
local function cache_file()
    return vim.fn.expand(config.user_settings.cache.file or "")
end

---@return venv-selector.CachedVenvTable
local function read()
    local ok, decoded = pcall(function()
        return vim.json.decode(table.concat(vim.fn.readfile(cache_file()), "\n"))
    end)
    return ok and type(decoded) == "table" and decoded or {}
end

function M.cache_feature_enabled()
    return config.user_settings.options.enable_cached_venvs == true and cache_file() ~= ""
end

function M.cache_auto_enabled()
    return M.cache_feature_enabled() and config.user_settings.options.cached_venv_automatic_activation == true
end

---@param python_path string
---@param venv_type venv-selector.VenvType
---@param bufnr? integer
function M.save(python_path, venv_type, bufnr)
    if venv_type == "uv" or not M.cache_feature_enabled() then
        return
    end
    local root = require("venv-selector.project_root").key_for_buf(bufnr or 0) or vim.fn.getcwd()
    log.debug("Caching " .. python_path .. " for " .. root)
    local cache = read()
    cache[root] = { value = python_path, type = venv_type, source = path.current_source }

    local file = cache_file()
    vim.fn.mkdir(vim.fs.dirname(file), "p")
    vim.fn.writefile({ vim.json.encode(cache) }, file)
end

---Activate the venv a (non-uv) python buffer should have: the one it last used this session, else
---its project's cached one (looked up once per buffer, and only when automatic restore is on).
---@param bufnr integer
---@param force? boolean look up the cache even if automatic restore is off or was already done
function M.restore(bufnr, force)
    local python = vim.b[bufnr].venv_selector_last_python
    local venv_type = vim.b[bufnr].venv_selector_last_type

    if not python and (force or (M.cache_auto_enabled() and not vim.b[bufnr].venv_selector_cache_checked)) then
        vim.b[bufnr].venv_selector_cache_checked = true
        local root = require("venv-selector.project_root").key_for_buf(bufnr)
        local cached = root and read()[root]
        if cached and vim.fn.filereadable(cached.value) == 1 then
            log.debug("Restoring cached " .. cached.value .. " for " .. root)
            python, venv_type = cached.value, cached.type
            if cached.source then
                require("venv-selector.venv").set_source(cached.source)
            end
        end
    end

    if python and python ~= path.current_python_path then
        require("venv-selector.venv").activate_for_buffer(python, venv_type or "venv", bufnr, { save_cache = false })
    end
end

return M
