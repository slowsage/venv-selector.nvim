-- lua/venv-selector/gui.lua
--
-- Shared streaming picker controller + thin backend drivers (telescope, fzf-lua, snacks, mini-pick, native/vim.ui.select).

local config = require("venv-selector.config")
local path = require("venv-selector.path")

local M = {}

local PICKERS = {
    { name = "telescope", module = "telescope" },
    { name = "fzf-lua", module = "fzf-lua" },
    { name = "snacks", module = "snacks" },
    { name = "mini-pick", module = "mini.pick" },
    { name = "native", module = nil },
}

local DEFAULT_ICONS = {
    cwd = "🏠",
    workspace = "💼",
    file = "📄",
    virtualenvs = "🐍",
    hatch = "🥚",
    poetry = "📜",
    pyenv = "⚙️",
    anaconda_envs = "🐊",
    anaconda_base = "🐊",
    miniconda_envs = "🔬",
    miniconda_base = "🔬",
    pipx = "📦",
}

local SOURCE_PRIO = (function()
    local order = {
        "workspace", "file", "pixi", "poetry", "pipenv", "virtualenvs",
        "pyenv", "hatch", "anaconda_envs", "anaconda_base",
        "miniconda_envs", "miniconda_base", "pipx", "cwd",
    }
    local p = {}
    for i, name in ipairs(order) do
        p[name] = #order - i + 1
    end
    return p
end)()

---@param p1 string
---@param p2 string
---@return integer
local function path_similarity(p1, p2)
    if p1 == "" or p2 == "" then
        return 0
    end
    local s1 = vim.split(vim.fs.normalize(p1), "/")
    local s2 = vim.split(vim.fs.normalize(p2), "/")
    local n = 0
    for i = 1, math.min(#s1, #s2) do
        if s1[i] ~= s2[i] then
            break
        end
        n = n + 1
    end
    return n
end

---@param r venv-selector.SearchResult
---@return string
local function format_item(r)
    local opts = config.user_settings.options
    local icons = opts.picker_icons or {}
    local active = r.path == path.current_python_path
    local cols = {
        marker = active and (opts.selected_venv_marker_icon or "✔") or " ",
        search_icon = icons.default or icons[r.source] or DEFAULT_ICONS[r.source] or "🐍",
        search_name = ("%-15s"):format(r.source),
        search_result = r.name,
    }
    local parts = {}
    for _, col in ipairs(opts.picker_columns or { "marker", "search_icon", "search_name", "search_result" }) do
        if cols[col] then
            parts[#parts + 1] = cols[col]
        end
    end
    return table.concat(parts, "  ")
end

---Sort and deduplicate results in-place (active first, then source priority, then path proximity).
---@param results venv-selector.SearchResult[]
---@return venv-selector.SearchResult[]
local function prepare_results(results)
    local active_py = path.current_python_path
    local cur_dir = path.file_dir() or ""
    table.sort(results, function(a, b)
        local aa, ba = a.path == active_py, b.path == active_py
        if aa ~= ba then
            return aa
        end
        local pa, pb = SOURCE_PRIO[a.source] or 0, SOURCE_PRIO[b.source] or 0
        if pa ~= pb then
            return pa > pb
        end
        local sa, sb = path_similarity(a.path, cur_dir), path_similarity(b.path, cur_dir)
        if sa ~= sb then
            return sa > sb
        end
        return (a.name or "") < (b.name or "")
    end)
    return vim.list.unique(results, "path")
end

---@param entry venv-selector.SearchResult|nil
local function select_entry(entry)
    if not entry then
        return
    end
    local alt = vim.fn.bufnr("#")
    local bufnr = path.is_python_buf(alt) and alt or nil
    if not bufnr then
        for _, b in ipairs(vim.api.nvim_list_bufs()) do
            if path.is_python_buf(b) and vim.api.nvim_buf_get_name(b) ~= "" then
                bufnr = b
                break
            end
        end
    end
    require("venv-selector.venv").activate_for_buffer(
        entry.path,
        entry.type,
        bufnr or vim.api.nvim_get_current_buf(),
        { save_cache = true, source = entry.source }
    )
end

-- ============================================================================
-- Thin picker drivers
-- ============================================================================

local DRIVERS = {}

function DRIVERS.snacks(on_select, on_close)
    ---@diagnostic disable-next-line: undefined-global
    local Snacks = Snacks
    local picker, current = nil, {}
    local function sync(items)
        current = items
        if not picker then
            if #items == 0 then
                return
            end
            picker = Snacks.picker.pick({
                title = "Virtual environments",
                finder = function()
                    return current
                end,
                format = "text",
                confirm = function(p, item)
                    if item then
                        on_select(item)
                    end
                    p:close()
                end,
                on_close = function()
                    picker = nil
                    on_close()
                end,
            })
        else
            picker:find()
        end
    end
    return { on_update = sync, on_done = sync }
end

DRIVERS["mini-pick"] = function(on_select, on_close)
    local mini_pick = require("mini.pick")
    local started = false
    local function sync(items)
        if not started then
            if #items == 0 then
                return
            end
            started = true
            vim.api.nvim_create_autocmd("User", {
                pattern = "MiniPickStop",
                once = true,
                callback = on_close,
            })
            mini_pick.start({
                source = { name = "Virtual environments", items = items, choose = on_select },
            })
        elseif mini_pick.is_picker_active() then
            mini_pick.set_picker_items(items)
            mini_pick.refresh()
        end
    end
    return { on_update = sync, on_done = sync }
end

function DRIVERS.telescope(on_select, on_close)
    local finders = require("telescope.finders")
    local pickers = require("telescope.pickers")
    local actions = require("telescope.actions")
    local state = require("telescope.actions.state")
    local conf = require("telescope.config").values

    local function make_finder(items)
        return finders.new_table({
            results = items,
            entry_maker = function(e)
                return { value = e, display = e.text, ordinal = e.text }
            end,
        })
    end

    local closed = false
    local picker = pickers.new({}, {
        prompt_title = "Virtual environments",
        finder = make_finder({}),
        sorter = conf.generic_sorter({}),
        attach_mappings = function(prompt_bufnr, map)
            map({ "i", "n" }, "<CR>", function()
                local sel = state.get_selected_entry()
                actions.close(prompt_bufnr)
                if sel then
                    on_select(sel.value)
                end
            end)
            return true
        end,
    })

    vim.api.nvim_create_autocmd("WinClosed", {
        callback = function(ev)
            local win = tonumber(ev.match)
            if win and picker.prompt_bufnr and vim.npcall(vim.api.nvim_win_get_buf, win) == picker.prompt_bufnr then
                closed = true
                on_close()
                return true
            end
        end,
    })

    picker:find()
    local function sync(items)
        if not closed then
            picker:refresh(make_finder(items), { reset_prompt = false })
        end
    end
    return { on_update = sync, on_done = sync }
end

DRIVERS["fzf-lua"] = function(on_select, on_close)
    local fzf = require("fzf-lua")
    local fzf_cb, done = nil, false
    local seen, by_line, pending = {}, {}, {}

    local function flush()
        if not fzf_cb then
            return
        end
        for _, line in ipairs(pending) do
            fzf_cb(line)
        end
        pending = {}
        if done then
            fzf_cb()
        end
    end

    fzf.fzf_exec(function(cb)
        fzf_cb = cb
        flush()
    end, {
        prompt = "Virtual environments > ",
        actions = {
            default = function(sel)
                if sel and sel[1] then
                    on_select(by_line[sel[1]])
                end
            end,
        },
        winopts = {
            on_close = function()
                fzf_cb = nil
                on_close()
            end,
        },
    })

    return {
        on_item = function(item)
            if seen[item.path] then
                return
            end
            seen[item.path] = true
            by_line[item.text] = item
            pending[#pending + 1] = item.text
            flush()
        end,
        on_done = function()
            done = true
            flush()
        end,
    }
end

function DRIVERS.native(on_select, _)
    return {
        on_done = function(items)
            if #items == 0 then
                vim.notify("No virtual environments found.", vim.log.levels.INFO, { title = "VenvSelect" })
                return
            end
            vim.ui.select(items, {
                prompt = "Virtual environments:",
                format_item = function(item)
                    return item.text
                end,
            }, function(choice)
                if choice then
                    on_select(choice)
                end
            end)
        end,
    }
end

-- ============================================================================
-- Picker resolution & streaming controller
-- ============================================================================

---@param setting string
---@return string|nil
local function resolve_picker(setting)
    if setting == "auto" then
        for _, spec in ipairs(PICKERS) do
            if not spec.module or vim.npcall(require, spec.module) then
                return spec.name
            end
        end
        return "native"
    end
    for _, spec in ipairs(PICKERS) do
        if spec.name == setting then
            if not spec.module or vim.npcall(require, spec.module) then
                return spec.name
            end
            local msg = ("VenvSelect: picker '%s' is not installed."):format(setting)
            config.log.error(msg)
            vim.notify(msg, vim.log.levels.ERROR, { title = "VenvSelect" })
            return nil
        end
    end
    local msg = ("VenvSelect: invalid picker '%s'."):format(setting)
    config.log.error(msg)
    vim.notify(msg, vim.log.levels.ERROR, { title = "VenvSelect" })
    return nil
end

---@param opts? { args?: string, bufnr?: integer }
function M.open(opts)
    opts = opts or {}
    local name = resolve_picker(config.user_settings.options.picker or "auto")
    if not name then
        return
    end

    local closed, scheduled, results = false, false, {}
    local driver = DRIVERS[name](select_entry, function()
        closed = true
        require("venv-selector.search").stop_search()
    end)

    ---@type venv-selector.Picker
    local controller = {
        insert_result = function(_, result)
            if closed then
                return
            end
            result.text = format_item(result)
            if driver.on_item then
                driver.on_item(result)
                return
            end
            results[#results + 1] = result
            if driver.on_update and not scheduled then
                scheduled = true
                vim.defer_fn(function()
                    scheduled = false
                    if not closed then
                        results = prepare_results(results)
                        driver.on_update(results)
                    end
                end, 50)
            end
        end,
        search_done = function()
            if closed then
                return
            end
            results = prepare_results(results)
            if driver.on_done then
                driver.on_done(results)
            end
        end,
    }

    require("venv-selector.search").run_search(controller, opts)
end

return M
