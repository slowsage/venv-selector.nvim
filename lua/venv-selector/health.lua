-- lua/venv-selector/health.lua

local M = {}

function M.check()
    vim.health.start("venv-selector")

    if vim.version.ge(vim.version(), { 0, 13, 0 }) then
        vim.health.ok("Neovim " .. tostring(vim.version()))
    else
        vim.health.error("Neovim 0.13+ required, found " .. tostring(vim.version()))
    end

    local fd = require("venv-selector.config").user_settings.options.fd_binary_name
    if fd and vim.fn.executable(fd) == 1 then
        vim.health.ok("fd binary: " .. fd)
    else
        vim.health.error("fd binary not found (set options.fd_binary_name)")
    end

    if vim.fn.executable("uv") == 1 then
        vim.health.ok("uv binary available (PEP 723 script support enabled)")
    else
        vim.health.info("uv not found (optional, used for PEP 723 inline scripts)")
    end

    local py = require("venv-selector").python()
    vim.health.info("Active python: " .. (py or "none"))
end

return M
