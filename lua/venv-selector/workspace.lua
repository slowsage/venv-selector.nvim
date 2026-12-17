-- lua/venv-selector/workspace.lua
--
-- Workspace folders of the language servers serving python (used by the $WORKSPACE_PATH search).

require("venv-selector.types")

local M = {}

---@param bufnr? integer only servers attached to this buffer (default: all python servers)
---@return string[] folders
function M.list_folders(bufnr)
    local folders, seen = {}, {}
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
        if bufnr or require("venv-selector.hooks").is_python_lsp(client) then
            for _, folder in ipairs(client.workspace_folders or {}) do
                if folder.name ~= "" and not seen[folder.name] then
                    seen[folder.name] = true
                    folders[#folders + 1] = folder.name
                end
            end
        end
    end
    require("venv-selector.logger").debug("Workspace folders: ", folders)
    return folders
end

return M
