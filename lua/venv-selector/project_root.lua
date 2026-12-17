-- lua/venv-selector/project_root.lua
--
-- The key under which a buffer's venv is remembered: its deepest LSP root, else its directory.

require("venv-selector.types")

local M = {}

---@param bufnr? integer
---@return string|nil root nil for non-file buffers
function M.key_for_buf(bufnr)
    bufnr = bufnr or vim.api.nvim_get_current_buf()
    local file = vim.api.nvim_buf_get_name(bufnr)
    if not vim.api.nvim_buf_is_valid(bufnr) or vim.bo[bufnr].buftype ~= "" or file == "" then
        return nil
    end

    local best = vim.fs.dirname(file)
    local deepest = 0
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
        local root = client.config.root_dir
        if type(root) == "string" and #root > deepest then
            best, deepest = root, #root
        end
    end
    return best
end

return M
