-- Formatting (conform.nvim) and linting (nvim-lint).
-- Nothing runs on save: <leader>ff formats (DoAutoFormat), linters run when a
-- file is opened or written. Tools are installed by mason (lua/plugins/lsp.lua).
--
-- Python: a project carrying a ruff config uses ruff for formatting and import
-- sorting, and the ruff language server (lua/plugins/lsp.lua) for linting.
-- Everything else gets its imports sorted by pyright (see DoAutoFormat in
-- lua/config/functions.lua), then black, and is linted by pylint. Set
-- `vim.g.python_formatter` to "ruff" or "black" in a project's .nvim.lua to
-- decide explicitly; see :help exrc.

local uses_ruff = require("config.python").uses_ruff

return {
    {
        "stevearc/conform.nvim",
        cmd = "ConformInfo",
        opts = {
            formatters_by_ft = {
                python = function(bufnr)
                    if uses_ruff(bufnr) then
                        return { "ruff_organize_imports", "ruff_format" }
                    end
                    return { "black" }
                end,
                lua = { "stylua" },
                markdown = { "markdownlint-cli2" },
                javascript = { "prettier" },
                javascriptreact = { "prettier" },
                typescript = { "prettier" },
                typescriptreact = { "prettier" },
                json = { "prettier" },
                jsonc = { "prettier" },
                yaml = { "prettier" },
                html = { "prettier" },
                css = { "prettier" },
                scss = { "prettier" },
                odin = { "odinfmt" }, -- installed with ols
                -- Anything else (rust, c, swift, c#, elixir, ...) is formatted by its language server.
            },
            default_format_opts = { lsp_format = "fallback" },
            formatters = {
                black = {
                    command = function(_, ctx)
                        return require("config.python").black_command(ctx.buf)
                    end,
                },
            },
        },
    },
    {
        "mfussenegger/nvim-lint",
        event = { "BufReadPost", "BufNewFile", "BufWritePost" },
        config = function()
            local lint = require("lint")
            lint.linters_by_ft = {
                markdown = { "markdownlint-cli2" },
                glsl = { "glslang" },
            }
            -- Compile errors for shaders; see lua/config/shaders.lua.
            lint.linters.glslang = require("config.shaders").linter

            -- pylint comes from the active Python environment rather than
            -- mason, so it can see the project's packages. Like the old coc
            -- setup, ./modules is added to pylint's import path.
            lint.linters.pylint.args = vim.list_extend(
                { "--init-hook", "import sys; sys.path.insert(0, './modules')" },
                lint.linters.pylint.args
            )

            --- The linters to run for a buffer.
            local function linters_for(bufnr)
                local ft = vim.bo[bufnr].filetype
                if ft == "glsl" and not require("config.shaders").stage(bufnr) then
                    return {} -- no stage to compile it as
                end
                if ft == "python" then
                    -- ruff projects are linted by the ruff language server.
                    return uses_ruff(bufnr) and {} or { "pylint" }
                end
                return lint.linters_by_ft[ft] or {}
            end

            --- Runs the installed linters for the current buffer.
            local function lint_buffer(bufnr)
                local names = vim.tbl_filter(function(name)
                    local linter = lint.linters[name]
                    if type(linter) == "function" then
                        linter = linter()
                    end
                    local cmd = linter
                        and (
                            type(linter.cmd) == "function" and linter.cmd()
                            or linter.cmd
                        )
                    return cmd ~= nil and vim.fn.executable(cmd) == 1
                end, linters_for(bufnr))
                if #names > 0 then
                    lint.try_lint(names)
                end
            end

            vim.api.nvim_create_autocmd(
                { "BufReadPost", "BufNewFile", "BufWritePost" },
                {
                    group = vim.api.nvim_create_augroup(
                        "config.lint",
                        { clear = true }
                    ),
                    callback = function(args)
                        lint_buffer(args.buf)
                    end,
                }
            )

            -- This plugin is loaded by the first file's BufReadPost, which
            -- has fired by the time the autocommand above exists, so that
            -- file is linted here instead. Scheduled so its filetype is set.
            vim.schedule(function()
                lint_buffer(vim.api.nvim_get_current_buf())
            end)

            -- Reports which formatters and linters this buffer would use.
            vim.api.nvim_create_user_command("LintInfo", function()
                local bufnr = vim.api.nvim_get_current_buf()
                local formatters = vim.tbl_map(function(f)
                    return f.name
                end, require("conform").list_formatters_to_run(bufnr))
                local linters = vim.deepcopy(linters_for(bufnr))
                if vim.bo[bufnr].filetype == "python" and uses_ruff(bufnr) then
                    linters[#linters + 1] = "ruff (language server)"
                end
                vim.notify(
                    ("filetype: %s\nformatters: %s\nlinters: %s"):format(
                        vim.bo[bufnr].filetype,
                        #formatters > 0 and table.concat(formatters, ", ")
                            or "none, LSP fallback",
                        #linters > 0 and table.concat(linters, ", ") or "none"
                    ),
                    vim.log.levels.INFO
                )
            end, { desc = "Show the formatters and linters for this buffer" })
        end,
    },
}
