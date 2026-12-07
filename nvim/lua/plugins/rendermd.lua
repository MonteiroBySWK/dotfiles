-- render-markdown.nvim: foco em leitura de .md (checkboxes, headings com
-- icone, tabelas arredondadas, code blocks com icone de linguagem).
return {
  {
    "meanderingprogrammer/render-markdown.nvim",
    opts = {
      anti_conceal = { enabled = true, above = 0, below = 0 },
      max_file_size = 10.0,
      heading = {
        sign = false,
        icons = { "󰼏 ", "󰎨 ", "󰼑 ", "󰼓 ", "󰼕 ", "󰼗 " },
        border = true,
      },
      checkbox = {
        enabled = true,
        unchecked = { icon = "󰄱 " },
        checked = { icon = "󰱒 " },
      },
      pipe_table = { preset = "round", cell = "padded", wrap = true },
      code = {
        sign = false,
        width = "block",
        right_pad = 1,
        language_icon = true,
        language_name = true,
        disable_background = { "diff" },
      },
    },
  },
}
