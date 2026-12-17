-- lua/venv-selector/autocmds.lua
--
-- Keeps the active environment in step with the buffer being worked on.

local path = require("venv-selector.path")

local M = {}

local UV_WAIT_MS = 150

function M.create()
    local group = vim.api.nvim_create_augroup("VenvSelector", { clear = true })

    vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile", "FileType", "BufEnter" }, {
        group = group,
        callback = function(args)
            local bufnr = args.buf
            if not path.is_python_buf(bufnr) then
                return
            end
            if vim.b[bufnr].venv_selector_disabled then
                return require("venv-selector.venv").clear_active_state(bufnr)
            end

            local uv2 = require("venv-selector.uv2")
            if uv2.is_uv_buffer(bufnr) then
                uv2.activate(bufnr, { wait_ms = UV_WAIT_MS })
            else
                require("venv-selector.cached_venv").restore(bufnr)
            end
        end,
    })

    vim.api.nvim_create_autocmd("BufWritePost", {
        group = group,
        callback = function(args)
            require("venv-selector.uv2").activate(args.buf, { refresh = true })
        end,
    })

    vim.api.nvim_create_autocmd("LspAttach", {
        group = group,
        callback = function(args)
            require("venv-selector.hooks").restart_python_lsps(args.buf, true)
        end,
    })
end

return M
