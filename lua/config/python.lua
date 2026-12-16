-- Python project detection, shared by lua/plugins/format.lua and
-- lua/plugins/lsp.lua so that they always agree on which tools a project gets.

local M = {}

--- The path of `<venv>/bin/<exe>` in the nearest `.venv` at or above `dir`
--- that provides it, or nil. Works whether or not the venv is activated.
function M.venv_executable(dir, exe)
    local venvs = vim.fs.find(".venv", {
        path = dir,
        upward = true,
        type = "directory",
        limit = math.huge,
    })
    for _, venv in ipairs(venvs) do
        local path = venv .. "/bin/" .. exe
        if vim.fn.executable(path) == 1 then
            return path
        end
    end
    return nil
end

--- The project's own black (<project>/.venv/bin/black), so the version pinned
--- by the project decides the style; mason's black otherwise.
function M.black_command(bufnr)
    local name = vim.api.nvim_buf_get_name(bufnr)
    local dir = name ~= "" and vim.fs.dirname(name) or vim.fn.getcwd()
    return M.venv_executable(dir, "black") or "black"
end

--- True when the buffer belongs to a project configured for ruff.
function M.uses_ruff(bufnr)
    if vim.g.python_formatter == "ruff" then
        return true
    elseif vim.g.python_formatter == "black" then
        return false
    end

    local name = vim.api.nvim_buf_get_name(bufnr)
    local dir = name ~= "" and vim.fs.dirname(name) or vim.fn.getcwd()

    if vim.fs.find({ "ruff.toml", ".ruff.toml" }, { path = dir, upward = true })[1] then
        return true
    end

    -- Otherwise look for a [tool.ruff] section in pyproject.toml.
    local pyproject = vim.fs.find("pyproject.toml", { path = dir, upward = true })[1]
    if pyproject then
        local ok, lines = pcall(vim.fn.readfile, pyproject)
        if ok then
            for _, line in ipairs(lines) do
                if line:match("^%s*%[tool%.ruff") then
                    return true
                end
            end
        end
    end
    return false
end

--- Sorts the buffer's imports with pyright's "organize imports" command.
--- Waits up to `timeout_ms` for pyright to attach (a file that was just
--- opened) and for the edit to be applied. Returns false when pyright is not
--- available, so the caller can say so.
function M.organize_imports(bufnr, timeout_ms)
    bufnr = bufnr == 0 and vim.api.nvim_get_current_buf() or bufnr
    timeout_ms = timeout_ms or 5000
    local function pyright()
        return vim.lsp.get_clients({ bufnr = bufnr, name = "pyright" })[1]
    end
    vim.wait(timeout_ms, function()
        return pyright() ~= nil and pyright().initialized
    end, 20)
    local client = pyright()
    if not client then
        return false
    end
    -- pyright replies with the edit and also sends it as workspace/applyEdit,
    -- which Neovim applies before this request returns.
    local response = client:request_sync("workspace/executeCommand", {
        command = "pyright.organizeimports",
        arguments = { vim.uri_from_bufnr(bufnr) },
    }, timeout_ms, bufnr)
    return response ~= nil and response.err == nil
end

return M
