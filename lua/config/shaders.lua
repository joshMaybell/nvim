-- GLSL shaders. Neovim already treats .glsl, .vert, .frag, .geom, .comp,
-- .tesc and .tese as GLSL; this adds the short names some projects use.
--
-- .fs is also F# (and Forth) to Neovim, which defaults to F#: that is why a
-- fragment shader in a .fs file looked highlighted, but as the wrong
-- language. Here a .fs file is GLSL unless its contents look like F#.
--
-- Highlighting comes from the glsl tree-sitter parser
-- (lua/plugins/treesitter.lua); completion, hover, go-to-definition and
-- formatting from glsl_analyzer (lua/plugins/lsp.lua). glsl_analyzer reports
-- no errors at all, so compile errors come from glslangValidator, run by
-- nvim-lint on open and on save (lua/plugins/format.lua). It needs
-- glslang-tools installed.

local M = {}

--- GLSL unless the first lines look like F#. A new, empty file is GLSL.
local function fs_filetype(_, bufnr)
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, 50, false)
    for _, line in ipairs(lines) do
        if line:match("^%s*#version") or line:match("gl_%u") then
            return "glsl"
        end
        if
            line:match("^%s*module%s")
            or line:match("^%s*namespace%s")
            or line:match("^%s*open%s+%u")
            or line:match("^%s*let%s")
            or line:match("^%s*type%s+%u")
        then
            return "fsharp"
        end
    end
    return "glsl"
end

vim.filetype.add({
    extension = {
        vs = "glsl", -- vertex
        fs = fs_filetype, -- fragment
        vsh = "glsl",
        fsh = "glsl",
        gsh = "glsl", -- geometry
    },
})

-- glslang has to be told the shader stage. It only guesses it from the long
-- extensions, and the stage decides which built-ins exist (gl_Position,
-- gl_FragCoord, ...).
local stages = {
    vert = "vert",
    vs = "vert",
    vsh = "vert",
    frag = "frag",
    fs = "frag",
    fsh = "frag",
    geom = "geom",
    gsh = "geom",
    comp = "comp",
    tesc = "tesc",
    tese = "tese",
}

--- The shader stage of a buffer, or nil when the name doesn't say. A plain
--- .glsl file can be any stage, or only included by others, so it is checked
--- only when named like `water.frag.glsl`.
function M.stage(bufnr)
    local name = vim.fs.basename(vim.api.nvim_buf_get_name(bufnr))
    local ext = name:match("%.([^.]+)$")
    if ext == "glsl" then
        ext = name:match("%.([^.]+)%.glsl$")
    end
    return ext and stages[ext]
end

local severities = {
    ERROR = vim.diagnostic.severity.ERROR,
    WARNING = vim.diagnostic.severity.WARN,
}

--- An nvim-lint linter for glslangValidator. Each error covers its whole line,
--- since glslang reports lines but not columns.
M.linter = {
    cmd = "glslangValidator",
    stdin = true,
    -- --stdin has to come before -S, or glslang says -S is missing.
    args = {
        "--stdin",
        "-S",
        function()
            return M.stage(0)
        end,
    },
    ignore_exitcode = true,
    parser = function(output, bufnr)
        local diagnostics = {}
        for line in vim.gsplit(output, "\n", { plain = true }) do
            -- ERROR: 0:3: 'undeclaredVar' : undeclared identifier
            local kind, lnum, message = line:match("^(%u+): %d+:(%d+): (.-)%s*$")
            -- Every failed compile ends with this; it says nothing new.
            if kind and not message:match("compilation terminated") then
                local row = math.max(tonumber(lnum) - 1, 0)
                local text = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1]
                    or ""
                diagnostics[#diagnostics + 1] = {
                    lnum = row,
                    col = #text:match("^%s*"),
                    end_col = #text,
                    severity = severities[kind] or vim.diagnostic.severity.INFO,
                    -- 'x' : undeclared identifier -> x: undeclared identifier
                    message = (message
                        :gsub("^''%s*:%s*", "")
                        :gsub("^'(.-)'%s*:%s*", "%1: ")),
                    source = "glslang",
                }
            end
        end
        return diagnostics
    end,
}

return M
