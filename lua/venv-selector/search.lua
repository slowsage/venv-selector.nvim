-- lua/venv-selector/search.lua
--
-- Concurrent search engine built on vim.async + vim.system.

local async = vim.async
local config = require("venv-selector.config")
local path = require("venv-selector.path")

local M = {}

---@type vim.async.Task|nil
local search_task = nil
local current_run = 0

function M.stop_search()
    current_run = current_run + 1
    if search_task then
        search_task:close()
        search_task = nil
        config.log.debug("All searches stopped.")
    end
end

---@param s string
---@param vars table<string, string|nil>
---@return string|nil
local function substitute(s, vars)
    local missing = false
    local out = s:gsub("%$([%u_]+)", function(k)
        if vars[k] ~= nil then
            return vars[k]
        end
        if k == "FILE_DIR" or k == "CURRENT_FILE" or k == "WORKSPACE_PATH" then
            missing = true
            return ""
        end
        return "$" .. k
    end)
    return not missing and out or nil
end

---@param has_ws boolean
---@param base_vars table<string, string|nil>
---@param workspaces string[]
---@param fn fun(vars: table<string, string|nil>): any
---@return any[]
local function expand_with_workspaces(has_ws, base_vars, workspaces, fn)
    local out = {}
    if has_ws then
        for _, ws in ipairs(workspaces) do
            local v = fn(vim.tbl_extend("force", base_vars, { WORKSPACE_PATH = ws }))
            if v then
                out[#out + 1] = v
            end
        end
    else
        local v = fn(base_vars)
        if v then
            out[1] = v
        end
    end
    return out
end

---Expand a SearchDef into zero or more argv lists ready for vim.system().
---@param def venv-selector.SearchDef
---@param ctx { fd: string, cwd: string, file: string|nil, file_dir: string|nil, workspaces: string[] }
---@return string[][]
local function build_argvs(def, ctx)
    local base_vars = { FD = ctx.fd, CWD = ctx.cwd, FILE_DIR = ctx.file_dir, CURRENT_FILE = ctx.file }

    if def.pattern and def.dirs then
        local dirs, seen = {}, {}
        for _, tmpl in ipairs(def.dirs) do
            local expanded = expand_with_workspaces(tmpl:find("$WORKSPACE_PATH", 1, true) ~= nil, base_vars, ctx.workspaces, function(vars)
                return substitute(tmpl, vars)
            end)
            for _, d in ipairs(expanded) do
                d = vim.fs.normalize(d)
                local st = d ~= "" and not seen[d] and vim.uv.fs_stat(d)
                if st and st.type == "directory" then
                    seen[d] = true
                    dirs[#dirs + 1] = d
                end
            end
        end
        if #dirs == 0 then
            return {}
        end
        local argv = { ctx.fd, def.pattern }
        vim.list_extend(argv, dirs)
        vim.list_extend(argv, { "--color", "never" })
        if def.flags then
            vim.list_extend(argv, def.flags)
        end
        return { argv }
    end

    if not def.command then
        return {}
    end

    local is_str = type(def.command) == "string"
    local shell_prefix = is_str and vim.list_extend({ vim.o.shell }, vim.split(vim.o.shellcmdflag, "%s+", { trimempty = true })) or nil
    local raw = is_str and def.command or table.concat(def.command --[[@as string[] ]], " ")

    return expand_with_workspaces(raw:find("$WORKSPACE_PATH", 1, true) ~= nil, base_vars, ctx.workspaces, function(vars)
        if shell_prefix then
            local expanded = substitute(def.command --[[@as string]], vars)
            return expanded and vim.list_extend(vim.deepcopy(shell_prefix), { expanded }) or nil
        end
        local argv = {}
        for _, tok in ipairs(def.command --[[@as string[] ]]) do
            local expanded = substitute(tok, vars)
            if not expanded then
                return nil
            end
            argv[#argv + 1] = vim.fs.normalize(expanded)
        end
        return argv
    end)
end

---@param picker venv-selector.Picker
---@param opts? { args?: string, bufnr?: integer }
function M.run_search(picker, opts)
    M.stop_search()

    local run_id = current_run
    local settings = config.user_settings
    local options = settings.options
    local bufnr = path.find_python_buf(opts and opts.bufnr)
    local file = vim.api.nvim_buf_get_name(bufnr)
    if file == "" then
        file = vim.fn.expand("#:p")
    end

    local ctx = {
        fd = options.fd_binary_name,
        cwd = vim.fn.getcwd(),
        file = file ~= "" and file or nil,
        file_dir = file ~= "" and vim.fs.dirname(file) or nil,
        workspaces = path.workspace_folders(bufnr),
    }

    local searches = (opts and type(opts.args) == "string" and opts.args ~= "")
        and { interactive = { command = opts.args } }
        or settings.search
    local timeout_ms = (options.search_timeout or 5) * 1000

    local task = async.run(function()
        for name, def in pairs(searches) do
            if type(def) == "table" then
                local cb = def.on_result or options.on_result
                for _, argv in ipairs(build_argvs(def, ctx)) do
                    async.run(function()
                        config.log.debug("Executing search", name, argv)
                        local buf = ""
                        local function emit(lines)
                            vim.schedule(function()
                                if run_id ~= current_run then
                                    return
                                end
                                for _, line in ipairs(lines) do
                                    if line ~= "" then
                                        ---@type venv-selector.SearchResult
                                        local result = {
                                            path = line,
                                            name = cb and cb(line, name) or line,
                                            type = def.type or "venv",
                                            source = name,
                                        }
                                        config.log.trace("Found", result.type, result.source, result.name)
                                        picker:insert_result(result)
                                    end
                                end
                            end)
                        end

                        local res = async.await(3, vim.system, argv, {
                            text = true,
                            timeout = timeout_ms,
                            stdout = function(_, data)
                                if not data then
                                    if buf ~= "" then
                                        emit({ buf })
                                        buf = ""
                                    end
                                    return
                                end
                                local lines = vim.split(buf .. data, "\r?\n")
                                buf = table.remove(lines) or ""
                                if #lines > 0 then
                                    emit(lines)
                                end
                            end,
                        })

                        if res.code == 124 and run_id == current_run then
                            async.await(1, vim.schedule)
                            local msg = ("Search '%s' timed out after %ds."):format(name, options.search_timeout)
                            config.log.warn(msg)
                            vim.notify(msg, vim.log.levels.WARN, { title = "VenvSelect" })
                        elseif res.code ~= 0 then
                            config.log.trace("Search failed", name, res.code, res.stderr)
                        end
                    end)
                end
            end
        end
    end)

    search_task = task
    task:on_complete(function(err)
        if search_task == task then
            search_task = nil
        end
        if not err and run_id == current_run then
            config.log.info("Searching finished.")
            vim.schedule(function()
                if run_id == current_run then
                    picker:search_done()
                end
            end)
        end
    end)
end

return M
