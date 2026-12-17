-- lua/venv-selector/autocmds.lua
--
-- Keeps the active environment in step with the buffer being worked on.

require("venv-selector.types")

local M = {}

-- How long the first activation of a uv script buffer may block for uv (see uv2.lua).
local UV_WAIT_MS = 150

function M.create()
    local group = vim.api.nvim_create_augroup("VenvSelector", { clear = true })

    ---Give a python buffer its environment: uv script, else its remembered/cached venv.
    ---@param bufnr integer
    local function activate(bufnr)
        if
            not (
                vim.api.nvim_buf_is_valid(bufnr)
                and vim.bo[bufnr].buftype == ""
                and vim.bo[bufnr].filetype == "python"
            )
        then
            return
        end
        if vim.b[bufnr].venv_selector_disabled then
            -- A deactivated buffer must not inherit another buffer's environment.
            return require("venv-selector.venv").clear_active_state(bufnr)
        end

        local uv2 = require("venv-selector.uv2")
        if uv2.is_uv_buffer(bufnr) then
            uv2.activate(bufnr, { wait_ms = UV_WAIT_MS })
        else
            require("venv-selector.cached_venv").restore(bufnr)
        end
    end

    vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile", "FileType", "BufEnter" }, {
        group = group,
        callback = function(args)
            activate(args.buf)
        end,
    })

    -- Dependencies may have changed.
    vim.api.nvim_create_autocmd("BufWritePost", {
        group = group,
        callback = function(args)
            require("venv-selector.uv2").activate(args.buf, { refresh = true })
        end,
    })

    -- A server attaching under a different environment than its buffer wants (it was spawned
    -- before the environment was activated, e.g. while uv was still building it) is restarted.
    vim.api.nvim_create_autocmd("LspAttach", {
        group = group,
        callback = function(args)
            require("venv-selector.hooks").restart_python_lsps(args.buf, true)
        end,
    })
end

return M
