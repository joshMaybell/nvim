-- Prose (~/sheep/autolang): filetype, language server and highlighting.
--
-- The server gives diagnostics, hover (<C-n>), go to definition (gd),
-- completion (through blink.cmp) and semantic highlighting. It has no
-- rename, references or formatting yet.

local root = vim.fn.expand("~/sheep/autolang")

-- editors/nvim holds the ftplugin (2-space indent, `#` comments) and a regex
-- syntax file that colours the buffer before the server's highlights arrive.
vim.opt.runtimepath:append(root .. "/editors/nvim")
vim.filetype.add({ extension = { prose = "prose" } })

-- Set up like every other server, so :LspStatus, :LspRestart and the
-- LspAttach keymaps in lua/plugins/lsp.lua apply to it.
vim.lsp.config("prose", {
    cmd = { root .. "/prose.sh", "lsp" },
    filetypes = { "prose" },
    root_markers = { "prose.toml", ".git" },
})
vim.lsp.enable("prose")

-- Semantic highlighting. Neovim's defaults already colour each token type
-- (types, functions, parameters, properties, ...); these add the
-- distinctions specific to Prose. A colourscheme clears custom groups when it
-- loads, so they are set again after every :colorscheme.
local function prose_highlights()
    local hl = vim.api.nvim_set_hl
    -- `var` bindings (mutable) and every use of them. Bold rather than
    -- underline, which reads as a diagnostic. Alternatives:
    --   { italic = true }  (codedark also italicises comments)
    --   { fg = "#4fc1ff" } (a brighter blue next to codedark's #9cdcfe variables)
    hl(0, "@lsp.mod.mutable.prose", { bold = true })
    -- builtins like print, map, length
    hl(0, "@lsp.typemod.function.defaultLibrary.prose", { link = "@function.builtin" })
    hl(0, "@lsp.typemod.method.defaultLibrary.prose", { link = "@function.builtin" })
    -- constructors: Some, None, Circle, Red ... (the default, @constant, is
    -- the same yellow as function calls in codedark)
    hl(0, "@lsp.type.enumMember.prose", { link = "@constructor" })
end

prose_highlights()
vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("config.prose", { clear = true }),
    callback = prose_highlights,
})
