return {
  {
    "folke/tokyonight.nvim",
    lazy = false,
    priority = 1000,
    opts = {
      style = "night",
      transparent = false,
      terminal_colors = true,
      -- Aplica o preto puro durante o colorscheme, para nao ser
      -- sobrescrito pelo tema depois.
      on_highlights = function(hl, c)
        hl.Normal = { bg = "#000000", fg = c.fg }
        hl.NormalNC = { bg = "#000000" }
        hl.SignColumn = { bg = "#000000" }
        hl.LineNr = { fg = c.comment, bg = "#000000" }
        hl.CursorLineNr = { fg = c.blue, bg = "#000000", bold = true }
        hl.EndOfBuffer = { fg = "#1a1b26", bg = "#000000" }
        hl.NormalFloat = { bg = "#0a0a0a" }
        hl.FloatBorder = { fg = c.comment, bg = "#0a0a0a" }
      end,
    },
    config = function(_, opts)
      require("tokyonight").setup(opts)
      vim.cmd([[colorscheme tokyonight-night]])
    end,
  },
}
