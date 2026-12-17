-- lua/venv-selector/hooks.lua
--
-- Default activation hook: keep python language servers in the environment their buffer wants.
--
-- Model:
-- - Activation updates this process's environment (PATH, VIRTUAL_ENV, ...) *before* hooks run.
-- - A language server keeps the environment it was spawned in. A server spawned after an
--   activation therefore needs nothing; only a server spawned under a different environment
--   than the one its buffer wants is restarted (same config, same buffers).
-- - Client ids only grow, so "which environment was this client spawned in" is answered by
--   recording, at every environment change, the first client id that can inherit it.

require("venv-selector.types")
local path = require("venv-selector.path")

local M = {}

---@type { first_id: integer, python: string|nil }[]
local epochs = {}

---Record that the process environment now belongs to `python` (nil: no environment).
---@param python string|nil
function M.env_changed(python)
    local newest = 0
    -- `_uninitialized` also lists clients that are spawned but still initializing.
    for _, client in ipairs(vim.lsp.get_clients({ _uninitialized = true })) do
        newest = math.max(newest, client.id)
    end
    epochs[#epochs + 1] = { first_id = newest + 1, python = python }
end

---@param client vim.lsp.Client
---@return string|nil python the interpreter whose environment the client was spawned in
local function spawned_in(client)
    for i = #epochs, 1, -1 do
        if client.id >= epochs[i].first_id then
            return epochs[i].python
        end
    end
end

---@param client vim.lsp.Client
---@return boolean
function M.is_python_lsp(client)
    return vim.tbl_contains(client.config.filetypes or {}, "python")
end

---Only servers started from a command are separate processes that inherit an environment;
---in-process clients (`cmd` is a function, e.g. null-ls) run in Neovim's current one.
---@param client vim.lsp.Client
---@return boolean
local function has_own_environment(client)
    return type(client.config.cmd) == "table"
end

---Stop a client and, once it has exited, start an identical one on the same buffers.
---@param client vim.lsp.Client
local function restart(client)
    local id, bufs = client.id, vim.tbl_keys(client.attached_buffers)
    vim.api.nvim_create_autocmd("LspDetach", {
        callback = function(args)
            if args.data.client_id ~= id then
                return
            end
            vim.schedule(function()
                local live = vim.tbl_filter(vim.api.nvim_buf_is_valid, bufs)
                if #live == 0 or vim.v.exiting ~= vim.NIL then
                    return
                end
                local new_id = vim.lsp.start(client.config, { bufnr = live[1] })
                for i = 2, new_id and #live or 0 do
                    vim.lsp.buf_attach_client(live[i], new_id)
                end
            end)
            return true -- one-shot
        end,
    })
    client:stop()
end

---Restart the python language servers attached to a buffer.
---@param bufnr integer
---@param only_stale? boolean only those spawned in a different environment than the buffer wants
function M.restart_python_lsps(bufnr, only_stale)
    -- A buffer without an environment of its own lives in whatever the process has.
    local want = vim.b[bufnr].venv_selector_last_python or path.current_python_path
    -- A restart only helps if the process environment is the one the buffer wants; otherwise
    -- the buffer's own activation (on BufEnter) will do it.
    if only_stale and want ~= path.current_python_path then
        return
    end
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
        if
            M.is_python_lsp(client)
            and has_own_environment(client)
            and not (only_stale and spawned_in(client) == want)
        then
            restart(client)
        end
    end
end

---Stop the python language servers attached to a buffer (without restarting them).
---@param bufnr integer
function M.stop_python_lsps(bufnr)
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
        if M.is_python_lsp(client) then
            client:stop()
        end
    end
end

---Default hook, invoked by venv.activate() after the environment has been updated.
---@param bufnr? integer
---@return integer handled
function M.dynamic_python_lsp_hook(_, _, bufnr)
    M.restart_python_lsps(bufnr or vim.api.nvim_get_current_buf(), true)
    return 1
end

return M
