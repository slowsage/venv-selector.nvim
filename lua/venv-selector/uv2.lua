-- lua/venv-selector/uv2.lua
--
-- UV (PEP 723 "script metadata") integration for venv-selector.nvim.
--
-- For a buffer containing a script block (`# /// script` ... `# ///`) this runs
--     uv sync --script <file>        (create/refresh the script's environment)
--     uv python find --script <file> (locate its interpreter)
-- and activates the interpreter as env_type="uv".
--
-- Design notes:
-- - The flow is asynchronous, but the first activation of a buffer waits briefly for it
--   (`wait_ms`). With a warm uv cache it completes in ~30ms, so the environment is active before
--   language servers are spawned and nothing needs restarting. A cold cache outlasts the wait,
--   the editor carries on, and activation happens when uv finishes.
-- - One flow per buffer at a time; a refresh request during a run queues exactly one re-run.

require("venv-selector.types")
local log = require("venv-selector.logger")

local M = {}

local has_uv = vim.fn.executable("uv") == 1

---@type table<integer, "running"|"queued">
local flows = {}

---@param bufnr integer
---@return boolean
local function eligible(bufnr)
    return has_uv
        and vim.api.nvim_buf_is_valid(bufnr)
        and vim.bo[bufnr].buftype == ""
        and vim.bo[bufnr].filetype == "python"
        and vim.b[bufnr].venv_selector_disabled ~= true
end

---True if the buffer starts a PEP 723 script block and closes it.
---@param bufnr integer
---@return boolean
function M.is_uv_buffer(bufnr)
    if not (vim.api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].filetype == "python") then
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

---@param cmd string[]
---@param cwd string
---@param on_done fun(stdout: string)
---@param on_fail fun(msg: string)
local function uv_run(cmd, cwd, on_done, on_fail)
    vim.system(cmd, { text = true, cwd = cwd }, function(res)
        vim.schedule(function()
            if res.code == 0 then
                on_done(vim.trim(res.stdout or ""):match("[^\r\n]+") or "")
            else
                on_fail(vim.trim(res.stderr ~= "" and res.stderr or res.stdout))
            end
        end)
    end)
end

---@param bufnr integer
local function run_flow(bufnr)
    local file = vim.api.nvim_buf_get_name(bufnr)
    local cwd = vim.fn.fnamemodify(file, ":h")

    local function finish()
        local queued = flows[bufnr] == "queued"
        flows[bufnr] = nil
        if queued and eligible(bufnr) then
            M.activate(bufnr, { refresh = true })
        end
    end

    flows[bufnr] = "running"
    uv_run({ "uv", "sync", "--script", file }, cwd, function()
        uv_run({ "uv", "python", "find", "--script", file }, cwd, function(python)
            if python ~= "" and eligible(bufnr) then
                vim.b[bufnr].venv_selector_uv_python = python
                apply(bufnr, python)
            end
            finish()
        end, function(msg)
            log.debug("uv python find failed: " .. msg)
            finish()
        end)
    end, function(msg)
        vim.notify(msg ~= "" and msg or "uv sync failed", vim.log.levels.ERROR, { title = "VenvSelector" })
        finish()
    end)
end

---Make the buffer's uv environment the active one.
---@param bufnr integer
---@param opts? { refresh?: boolean, wait_ms?: integer } refresh: re-run uv even if already resolved;
---  wait_ms: block up to this long for a flow that is started or already running.
function M.activate(bufnr, opts)
    opts = opts or {}
    if not (eligible(bufnr) and M.is_uv_buffer(bufnr)) then
        return
    end

    local known = vim.b[bufnr].venv_selector_uv_python
    if known and not opts.refresh then
        return apply(bufnr, known)
    end

    if flows[bufnr] then
        flows[bufnr] = opts.refresh and "queued" or flows[bufnr]
        return
    end

    run_flow(bufnr)
    if opts.wait_ms then
        vim.wait(opts.wait_ms, function()
            return flows[bufnr] == nil
        end, 5)
    end
end

return M
