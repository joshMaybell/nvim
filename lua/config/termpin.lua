-- Pin a floating toggleterm over a split.
--
-- The terminal stays a floating window, but sized and anchored to cover one
-- split exactly, so it behaves like that split while the split itself (its
-- buffer, cursor, size) is never touched. Unpinning puts the float back in
-- the middle of the screen and the split is just as it was.
--
--   <C-\>p   pin the terminal over a split (pick it with the letter shown),
--            or unpin it if it is already pinned
--   :TermPin [winnr]   pin (to window number `winnr`, or pick one)
--   :TermUnpin         unpin
--
-- While pinned:
--   * <C-\><C-\> hides and reshows it as usual, and it comes back pinned.
--     Hiding it is the way to get at the split underneath.
--   * Moving into the split (<C-w>h etc. from a neighbour) lands in the
--     terminal. <C-\>h/j/k/l (lua/config/keymaps.lua) and <C-w>h/j/k/l move
--     out of it as if from the split.
--   * It follows the split when windows are resized, and floats back to the
--     middle if the split is closed.

local M = {}

local api = vim.api

-- toggleterm id -> window id of the split it covers
local pins = {}

local group = api.nvim_create_augroup("config.termpin", { clear = true })

local function terms()
    return require("toggleterm.terminal")
end

--- The toggleterm terminal shown in `win` (default: the current window).
local function term_in(win)
    win = win or api.nvim_get_current_win()
    local id = vim.b[api.nvim_win_get_buf(win)].toggle_number
    return id and terms().get(id, true) or nil
end

--- The terminal to act on: the one in the current window, or else the only
--- open floating one.
local function subject()
    local term = term_in()
    if term then
        return term
    end
    for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        if api.nvim_win_get_config(win).relative ~= "" then
            term = term_in(win)
            if term then
                return term
            end
        end
    end
end

local function is_open(term)
    return term.window and api.nvim_win_is_valid(term.window)
end

--- Size and anchor the terminal's float to cover `target`'s text area. The
--- border sits inside it, and the split's statusline stays visible below.
local function place(term)
    local target = pins[term.id]
    if not (is_open(term) and target and api.nvim_win_is_valid(target)) then
        return
    end
    api.nvim_win_set_config(term.window, {
        relative = "win",
        win = target,
        row = 0,
        col = 0,
        width = math.max(1, api.nvim_win_get_width(target) - 2),
        height = math.max(1, api.nvim_win_get_height(target) - 2),
        -- Below other floats (diagnostics, telescope, a second terminal)
        zindex = 10,
    })
end

--- Leave the pinned terminal for the split next to the one under it.
local function move(term, dir)
    local target = pins[term.id]
    if not (target and api.nvim_win_is_valid(target)) then
        return vim.cmd.wincmd(dir)
    end
    local next_win = api.nvim_win_call(target, function()
        return vim.fn.win_getid(vim.fn.winnr(dir))
    end)
    if next_win ~= 0 and next_win ~= target then
        api.nvim_set_current_win(next_win)
    end
end

--- <C-w>h/j/k/l (and <C-w><C-h> etc.) in the pinned terminal move as if from the split under it;
--- Neovim's own would move relative to the float. (<C-\>h/j/k/l, the global
--- window keys in lua/config/keymaps.lua, call M.move for this.)
local function set_nav_maps(term, on)
    for _, dir in ipairs({ "h", "j", "k", "l" }) do
        for _, lhs in ipairs({ "<C-w>" .. dir, ("<C-w><C-%s>"):format(dir) }) do
            if on then
                vim.keymap.set("n", lhs, function()
                    move(term, dir)
                end, {
                    buffer = term.bufnr,
                    desc = "Window " .. dir .. " (pinned terminal)",
                })
            else
                pcall(vim.keymap.del, "n", lhs, { buffer = term.bufnr })
            end
        end
    end
end

--- If the current window is a pinned terminal, move out of it towards `dir`
--- as if from the split under it and return true.
function M.move(dir)
    local term = term_in()
    if term and pins[term.id] and term.window == api.nvim_get_current_win() then
        move(term, dir)
        return true
    end
    return false
end

function M.pin(term, target)
    pins[term.id] = target
    place(term)
    set_nav_maps(term, true)
end

function M.unpin(term)
    if not pins[term.id] then
        return
    end
    pins[term.id] = nil
    set_nav_maps(term, false)
    if is_open(term) then
        local config = require("toggleterm.ui")._get_float_config(term, false)
        config.zindex = 50
        api.nvim_win_set_config(term.window, config)
    end
end

--- Show a letter over each split and return the window picked (nil on <Esc>).
local function pick(candidates)
    local letters = "asdfghjkl"
    local labels, by_letter = {}, {}
    for i, win in ipairs(candidates) do
        local letter = letters:sub(i, i)
        if letter == "" then
            break
        end
        by_letter[letter] = win
        local buf = api.nvim_create_buf(false, true)
        api.nvim_buf_set_lines(buf, 0, -1, false, { " " .. letter .. " " })
        table.insert(
            labels,
            api.nvim_open_win(buf, false, {
                relative = "win",
                win = win,
                row = math.floor(api.nvim_win_get_height(win) / 2) - 1,
                col = math.floor(api.nvim_win_get_width(win) / 2) - 2,
                width = 3,
                height = 1,
                style = "minimal",
                border = "rounded",
                focusable = false,
                zindex = 250,
            })
        )
    end
    vim.cmd.redraw()
    local ok, key = pcall(vim.fn.getcharstr)
    for _, label in ipairs(labels) do
        pcall(api.nvim_win_close, label, true)
    end
    return ok and by_letter[key] or nil
end

--- Pin the terminal over window number `winnr`, or over a split picked from
--- the screen (straight away if there is only one).
function M.pin_prompt(winnr)
    local term = subject()
    if not term then
        return vim.notify("No floating terminal to pin", vim.log.levels.WARN)
    end

    local target
    if winnr and winnr > 0 then
        target = vim.fn.win_getid(winnr)
        if target == 0 or api.nvim_win_get_config(target).relative ~= "" then
            return vim.notify("No split number " .. winnr, vim.log.levels.WARN)
        end
    else
        local candidates = {}
        for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
            if api.nvim_win_get_config(win).relative == "" then
                table.insert(candidates, win)
            end
        end
        target = #candidates == 1 and candidates[1] or pick(candidates)
    end
    if target then
        M.pin(term, target)
    end
end

--- Unpin if pinned, otherwise pick a split to pin to.
function M.toggle()
    local term = subject()
    if term and pins[term.id] then
        M.unpin(term)
    else
        M.pin_prompt()
    end
end

function M.setup()
    local Terminal = terms().Terminal

    -- toggleterm closes floats when you leave them, and re-centres them when
    -- the editor is resized. Neither should happen to a pinned one, and both
    -- are keyed off is_float().
    local is_float = Terminal.is_float
    function Terminal:is_float()
        if pins[self.id] then
            return false
        end
        return is_float(self)
    end

    -- toggleterm remembers whether you left a terminal in normal or terminal
    -- mode and puts you back in it. Coming back to a pinned terminal in normal
    -- mode shows Neovim's cursor where the program's own (often hidden)
    -- cursor is parked, e.g. below Claude Code's input box, instead of where
    -- the program draws it. So a pinned terminal always comes back in
    -- terminal mode.
    local persist_mode = Terminal.persist_mode
    function Terminal:persist_mode()
        persist_mode(self)
        if pins[self.id] then
            self.__state.mode = terms().mode.INSERT
        end
    end

    -- Re-showing a hidden pinned terminal opens a centred float; move it back.
    local open = Terminal.open
    function Terminal:open(...)
        open(self, ...)
        if pins[self.id] then
            if api.nvim_win_is_valid(pins[self.id]) then
                place(self)
            else
                M.unpin(self)
            end
        end
    end

    api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
        group = group,
        callback = function()
            for id in pairs(pins) do
                local term = terms().get(id, true)
                if term then
                    place(term)
                end
            end
        end,
    })

    -- The split went away: float back to the middle.
    api.nvim_create_autocmd("WinClosed", {
        group = group,
        callback = function(args)
            local closed = tonumber(args.match)
            for id, target in pairs(pins) do
                if target == closed then
                    local term = terms().get(id, true)
                    if term then
                        M.unpin(term)
                    else
                        pins[id] = nil
                    end
                end
            end
        end,
    })

    -- Entering a covered split goes into the terminal on top of it.
    api.nvim_create_autocmd("WinEnter", {
        group = group,
        callback = function()
            local win = api.nvim_get_current_win()
            for id, target in pairs(pins) do
                if target == win then
                    local term = terms().get(id, true)
                    vim.schedule(function()
                        if
                            term
                            and is_open(term)
                            and api.nvim_get_current_win() == win
                        then
                            api.nvim_set_current_win(term.window)
                        end
                    end)
                    return
                end
            end
        end,
    })

    -- The shell exited: forget the pin.
    api.nvim_create_autocmd("TermClose", {
        group = group,
        callback = function(args)
            local id = vim.b[args.buf].toggle_number
            if id then
                pins[id] = nil
            end
        end,
    })

    api.nvim_create_user_command("TermPin", function(opts)
        M.pin_prompt(opts.count)
    end, { count = 0, desc = "Pin the floating terminal over a split" })
    api.nvim_create_user_command("TermUnpin", function()
        local term = subject()
        if term then
            M.unpin(term)
        end
    end, { desc = "Float the pinned terminal back to the middle" })
end

--- Whether `win` is a pinned terminal (other floats may treat it as part of
--- the layout rather than as a popup).
function M.is_pinned_win(win)
    local term = api.nvim_win_is_valid(win) and term_in(win)
    return term and pins[term.id] ~= nil and term.window == win or false
end

return M
