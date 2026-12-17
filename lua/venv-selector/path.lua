-- lua/venv-selector/path.lua
--
-- Global selection state (what the public API and picker highlighting read) and the PATH entry
-- of the active environment.

require("venv-selector.types")

local M = {}

---@type string|nil
M.current_python_path = nil -- Full path to the selected python executable.

---@type string|nil
M.current_venv_path = nil -- Environment root (parent of bin/Scripts).

---@type string|nil
M.current_source = nil -- Where the selection came from (cwd/workspace/pipx/etc).

---@type venv-selector.VenvType|nil
M.current_type = nil -- "venv", "anaconda", "uv", ...

local PATH_SEP = vim.fn.has("win32") == 1 and ";" or ":"

---@type string|nil
local path_dir = nil -- The directory this module currently has at the front of PATH.

---Put `dir` (or nothing) at the front of PATH, replacing the directory placed there before.
---@param dir string|nil
local function set_path_dir(dir)
    local parts = vim.split(vim.env.PATH or "", PATH_SEP, { plain = true, trimempty = true })
    parts = vim.tbl_filter(function(p)
        return p ~= path_dir and p ~= dir
    end, parts)
    if dir then
        table.insert(parts, 1, dir)
    end
    vim.env.PATH = table.concat(parts, PATH_SEP)
    path_dir = dir
end

---Activate `dir` (typically .../bin or .../Scripts) on PATH. No-op if terminal activation is off.
---@param dir string
function M.add(dir)
    if require("venv-selector.config").user_settings.options.activate_venv_in_terminal == true then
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
    local has_dap_python, dap_python = pcall(require, "dap-python")
    if has_dap_python and pcall(require, "dap") then
        dap_python.resolve_python = function()
            return python_path
        end
    end
end

---@return string|nil dir directory of the current buffer's file
function M.get_current_file_directory()
    local name = vim.api.nvim_buf_get_name(0)
    return name ~= "" and vim.fn.fnamemodify(name, ":p:h") or nil
end

return M
