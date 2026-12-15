-- Global helper functions, callable with `:lua Name(...)`.

--- Switch colourscheme: `:lua ColorMyPencils("codedark")` (the default) or
--- `:lua ColorMyPencils("rose-pine")`.
function ColorMyPencils(color)
    color = color or "rose-pine"

    if color == "rose-pine" then
        vim.cmd.colorscheme("rose-pine")
        vim.api.nvim_set_hl(0, "Normal", { bg = "none" })
        vim.api.nvim_set_hl(0, "NormalFloat", { bg = "none" })
    elseif color == "codedark" then
        vim.g.codedark_italics = 1
        vim.g.codedark_transparent = 1
        vim.cmd.colorscheme("codedark")
    else
        vim.cmd.colorscheme(color)
    end
end

--- Clear (reset == 1: fully reset) the terminal in the current window.
function ClearTerm(reset)
    vim.opt_local.scrollback = 1

    vim.api.nvim_command("startinsert")
    if reset == 1 then
        vim.api.nvim_feedkeys("reset", "t", false)
    else
        vim.api.nvim_feedkeys("clear", "t", false)
    end
    vim.api.nvim_feedkeys(
        vim.api.nvim_replace_termcodes("<cr>", true, false, true),
        "t",
        true
    )

    vim.opt_local.scrollback = 10000
end

--- True when a Python buffer's imports are sorted by pyright: projects that
--- use ruff have ruff_organize_imports in their formatter list instead.
local function pyright_sorts_imports(bufnr)
    return vim.bo[bufnr].filetype == "python"
        and not require("config.python").uses_ruff(bufnr)
end

--- Sort Python imports in the current buffer: pyright's organize imports, or
--- ruff in a ruff project.
function SortImports()
    local bufnr = vim.api.nvim_get_current_buf()
    if vim.bo[bufnr].filetype ~= "python" then
        return
    end
    if pyright_sorts_imports(bufnr) then
        if not require("config.python").organize_imports(bufnr) then
            vim.notify("pyright is not attached", vim.log.levels.WARN)
        end
    else
        require("conform").format({
            formatters = { "ruff_organize_imports" },
            timeout_ms = 5000,
        })
    end
end

--- Format the current buffer with the formatter configured in
--- lua/plugins/format.lua, falling back to the language server.
--- Python gets its imports sorted as well; Markdown is fixed with markdownlint.
function DoAutoFormat()
    local bufnr = vim.api.nvim_get_current_buf()
    if pyright_sorts_imports(bufnr) then
        require("config.python").organize_imports(bufnr)
    end
    require("conform").format({ lsp_format = "fallback", timeout_ms = 5000 })
end

--- Format every file under the current working directory, write them all,
--- close their buffers and return to the file explorer.
function FormatAll()
    local conform = require("conform")
    local paths =
        vim.split(vim.fn.glob(vim.fn.getcwd() .. "/**/*"), "\n", { trimempty = true })

    print("Visiting...")

    -- Each file is written straight after it is formatted, so that moving to
    -- the next one is never blocked by unsaved changes.
    local function save_current()
        if vim.bo.modified and vim.api.nvim_buf_get_name(0) ~= "" then
            pcall(vim.cmd, "silent write")
        end
    end

    save_current()

    for _, file in ipairs(paths) do
        if vim.fn.filereadable(file) == 1 then
            if pcall(vim.cmd.edit, vim.fn.fnameescape(file)) then
                if pyright_sorts_imports(0) then
                    require("config.python").organize_imports(0)
                end
                if
                    conform.format({
                        lsp_format = "fallback",
                        timeout_ms = 5000,
                        quiet = true,
                    })
                then
                    print("formatted ", file)
                end
                save_current()
            end
        end
    end

    pcall(vim.cmd, "silent! bufdo bd")
    vim.cmd.Ex()
end
