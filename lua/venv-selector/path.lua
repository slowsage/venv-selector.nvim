-- lua/venv-selector/path.lua
--
-- Active selection state, PATH manipulation, DAP integration, and buffer/workspace helpers.

local M = {}

---@type string|nil
M.current_python_path = nil

---@type string|nil
M.current_venv_path = nil

---@type string|nil
M.current_source = nil

---@type venv-selector.VenvType|nil
M.current_type = nil

local PATH_SEP = vim.fn.has("win32") == 1 and ";" or ":"

---@type string|nil
local path_dir = nil

---@param dir string|nil
local function set_path_dir(dir)
    local parts = vim.tbl_filter(function(p)
        return p ~= path_dir and p ~= dir
    end, vim.split(vim.env.PATH or "", PATH_SEP, { plain = true, trimempty = true }))
    if dir then
        table.insert(parts, 1, dir)
    end
    vim.env.PATH = table.concat(parts, PATH_SEP)
    path_dir = dir
end

---Activate `dir` (typically .../bin or .../Scripts) on PATH.
---@param dir string
function M.add(dir)
    if require("venv-selector.config").user_settings.options.activate_venv_in_terminal then
        set_path_dir(dir)
    end
end

---Remove the directory this module added to PATH, if any.
function M.remove_current()
    if path_dir then
        set_path_dir(nil)
    end
end

---Configure dap-python (if installed) to use the selected python interpreter.
---@param python_path string
function M.update_python_dap(python_path)
    local dap_python = vim.npcall(require, "dap-python")
    if dap_python and vim.npcall(require, "dap") then
        dap_python.resolve_python = function()
            return python_path
        end
    end
end

---@param bufnr? integer
---@return boolean
function M.is_python_buf(bufnr)
    return type(bufnr) == "number"
        and bufnr > 0
        and vim.api.nvim_buf_is_valid(bufnr)
        and vim.bo[bufnr].buftype == ""
        and vim.bo[bufnr].filetype == "python"
end

---Best-effort python context buffer (explicit -> current -> alternate -> any named python buf -> current).
---@param preferred? integer
---@return integer
function M.find_python_buf(preferred)
    if type(preferred) == "number" and vim.api.nvim_buf_is_valid(preferred) then
        return preferred
    end
    local cur = vim.api.nvim_get_current_buf()
    if M.is_python_buf(cur) then
        return cur
    end
    local alt = vim.fn.bufnr("#")
    if M.is_python_buf(alt) then
        return alt
    end
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if M.is_python_buf(b) and vim.api.nvim_buf_get_name(b) ~= "" then
            return b
        end
    end
    return cur
end

---@param bufnr? integer
---@return string|nil
function M.file_dir(bufnr)
    local name = vim.api.nvim_buf_get_name(bufnr or 0)
    return name ~= "" and vim.fs.dirname(name) or nil
end

---Workspace folders of LSP clients attached to `bufnr`.
---@param bufnr integer
---@return string[]
function M.workspace_folders(bufnr)
    local folders = vim.iter(vim.lsp.get_clients({ bufnr = bufnr }))
        :map(function(c)
            return c.workspace_folders or {}
        end)
        :flatten()
        :map(function(f)
            return f.name
        end)
        :filter(function(n)
            return type(n) == "string" and n ~= ""
        end)
        :unique()
        :totable()
    require("venv-selector.config").log.debug("Workspace folders:", folders)
    return folders
end

return M
