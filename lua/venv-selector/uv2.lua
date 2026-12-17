-- lua/venv-selector/uv2.lua
--
-- UV (PEP 723 script metadata) integration using vim.async + vim.system + uv sync JSON output.

local async = vim.async
local path = require("venv-selector.path")
local config = require("venv-selector.config")

local M = {}

local has_uv = vim.fn.executable("uv") == 1

---@type table<integer, vim.async.Task>
local tasks = {}

---@param bufnr integer
---@return boolean
local function eligible(bufnr)
    return has_uv and path.is_python_buf(bufnr) and vim.b[bufnr].venv_selector_disabled ~= true
end

---True if the buffer contains a closed PEP 723 script metadata block.
---@param bufnr integer
---@return boolean
function M.is_uv_buffer(bufnr)
    if not path.is_python_buf(bufnr) then
        return false
    end
    local open = false
    for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, 200, false)) do
        if open and line:match("^%s*#%s*///%s*$") then
            return true
        end
        open = open or line:match("^%s*#%s*///%s*script%s*$") ~= nil
    end
    return false
end

---@param bufnr integer
---@param python string
local function apply(bufnr, python)
    if vim.api.nvim_get_current_buf() == bufnr then
        require("venv-selector.venv").activate_for_buffer(python, "uv", bufnr, { save_cache = false })
    end
end

---@param bufnr integer
---@return vim.async.Task
local function start_flow(bufnr)
    local file = vim.api.nvim_buf_get_name(bufnr)
    local cmd = { "uv", "sync", "--script", file, "--output-format", "json", "--preview-features", "json-output" }

    local task = async.run(function()
        local res = async.await(3, vim.system, cmd, { text = true, cwd = vim.fs.dirname(file) })
        async.await(1, vim.schedule)

        if res.code ~= 0 then
            local msg = vim.trim(res.stderr ~= "" and res.stderr or res.stdout)
            vim.notify(msg ~= "" and msg or "uv sync failed", vim.log.levels.ERROR, { title = "VenvSelector" })
            return
        end

        local data = vim.npcall(vim.json.decode, res.stdout)
        local sync = data and data.sync
        local python = sync and sync.environment and sync.environment.python and sync.environment.python.path
        if not python or python == "" then
            config.log.debug("uv sync JSON missing python path:", res.stdout)
            return
        end

        if eligible(bufnr) then
            local unchanged = path.current_python_path == python
            vim.b[bufnr].venv_selector_uv_python = python
            apply(bufnr, python)
            -- Dependencies changed under the same interpreter path: restart LSPs to pick them up.
            if unchanged and sync.changes and #sync.changes > 0 then
                require("venv-selector.hooks").restart_python_lsps(bufnr)
            end
        end
    end)

    tasks[bufnr] = task
    task:on_complete(function()
        if tasks[bufnr] == task then
            tasks[bufnr] = nil
        end
    end)
    return task
end

---Make the buffer's uv environment active.
---@param bufnr integer
---@param opts? { refresh?: boolean, wait_ms?: integer }
function M.activate(bufnr, opts)
    opts = opts or {}
    if not (eligible(bufnr) and M.is_uv_buffer(bufnr)) then
        return
    end

    local known = vim.b[bufnr].venv_selector_uv_python
    if known and not opts.refresh then
        return apply(bufnr, known)
    end

    local task = tasks[bufnr]
    if task and opts.refresh then
        task:close()
        task = nil
    end

    task = task or start_flow(bufnr)
    if opts.wait_ms then
        task:pwait(opts.wait_ms)
    end
end

return M
