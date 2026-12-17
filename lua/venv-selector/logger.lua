-- lua/venv-selector/logger.lua
--
-- Logging for venv-selector.nvim. Messages at or above the configured level are appended to a
-- scratch buffer that `:VenvSelectLog` shows. Non-string arguments are logged with vim.inspect.

require("venv-selector.types")

local M = {}

---@type table<string, integer>
local levels = { TRACE = 0, DEBUG = 1, INFO = 2, WARNING = 3, ERROR = 4, NONE = 5 }

local level, buf = levels.NONE, nil

---@param name venv-selector.LogLevel
function M.set_level(name)
    level = assert(levels[name], "Invalid log level: " .. tostring(name))
end

---Apply options.log_level, or the legacy options.debug (false: off, true: DEBUG).
---@param conf venv-selector.Settings
function M.setup_debug_logging(conf)
    local opts = (conf and conf.options) or {}
    local name = opts.log_level or (opts.debug == true and "DEBUG") or "NONE"
    opts.log_level = (opts.debug == false or not levels[tostring(name):upper()]) and "NONE" or tostring(name):upper()
    M.set_level(opts.log_level)
end

local function log_buf()
    if not (buf and vim.api.nvim_buf_is_valid(buf)) then
        buf = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_buf_set_name(buf, "VenvSelectLog")
    end
    return buf
end

for name, value in pairs(levels) do
    if value < levels.NONE then
        M[name:lower()] = function(...)
            if value < level then
                return
            end
            local args = vim.F.pack_len(...)
            vim.schedule(function() -- not allowed to edit buffers in every context (E565)
                local lines = {}
                for i = 1, args.n do
                    local text = type(args[i]) == "string" and args[i] or vim.inspect(args[i])
                    vim.list_extend(lines, vim.split(("%s [%s]: %s"):format(os.date("%H:%M:%S"), name, text), "\n"))
                end
                local b = log_buf()
                local fresh = vim.api.nvim_buf_line_count(b) == 1
                    and vim.api.nvim_buf_get_lines(b, 0, 1, false)[1] == ""
                vim.api.nvim_buf_set_lines(b, fresh and 0 or -1, -1, false, lines)
            end)
        end
    end
end
M.warn = M.warning

---Show the log in the current window, or go back if it is already shown.
---@return integer|nil status 1 if logging is disabled
function M.toggle()
    if level == levels.NONE then
        return 1
    end
    vim.cmd.buffer(vim.api.nvim_get_current_buf() == buf and "#" or log_buf())
end

return M
