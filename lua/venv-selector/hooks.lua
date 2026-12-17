-- lua/venv-selector/hooks.lua
--
-- Default activation hook: keep python language servers in the environment their buffer wants.

local path = require("venv-selector.path")

local M = {}

---@type { first_id: integer, python: string|nil }[]
local epochs = {}

---Record that the process environment now belongs to `python` (nil: no environment).
---@param python string|nil
function M.env_changed(python)
    local last = epochs[#epochs]
    if (last and last.python) == python then
        return
    end
    local newest = 0
    for _, client in ipairs(vim.lsp.get_clients({ _uninitialized = true })) do
        newest = math.max(newest, client.id)
    end
    epochs[#epochs + 1] = { first_id = newest + 1, python = python }
end

---@param client vim.lsp.Client
---@return string|nil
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

---Stop a client and, once exited, start an identical one on the same buffers.
---@param client vim.lsp.Client
local function restart(client)
    local id, bufs = client.id, vim.tbl_keys(client.attached_buffers)
    vim.api.nvim_create_autocmd("LspDetach", {
        callback = function(args)
            if args.data.client_id ~= id then
                return
            end
            vim.schedule(function()
                if not vim.isnil(vim.v.exiting) then
                    return
                end
                local live = vim.tbl_filter(vim.api.nvim_buf_is_valid, bufs)
                if #live == 0 then
                    return
                end
                local new_id = vim.lsp.start(client.config, { attach = false })
                if new_id then
                    for _, b in ipairs(live) do
                        vim.lsp.buf_attach_client(b, new_id)
                    end
                end
            end)
            return true
        end,
    })
    client:stop(client.exit_timeout)
end

---Restart python language servers attached to a buffer.
---@param bufnr integer
---@param only_stale? boolean
function M.restart_python_lsps(bufnr, only_stale)
    local want = vim.b[bufnr].venv_selector_last_python or path.current_python_path
    if only_stale and want ~= path.current_python_path then
        return
    end
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
        -- Only external-process servers (`cmd` is a table) inherit a process env.
        if
            M.is_python_lsp(client)
            and type(client.config.cmd) == "table"
            and not (only_stale and spawned_in(client) == want)
        then
            restart(client)
        end
    end
end

---Stop python language servers attached to a buffer (without restarting).
---@param bufnr integer
function M.stop_python_lsps(bufnr)
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
        if M.is_python_lsp(client) then
            client:stop(client.exit_timeout)
        end
    end
end

---Default hook invoked by venv.activate() after the environment is updated.
---@param bufnr? integer
---@return integer
function M.dynamic_python_lsp_hook(_, _, bufnr)
    M.restart_python_lsps(bufnr or vim.api.nvim_get_current_buf(), true)
    return 1
end

return M
