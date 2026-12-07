-- rustfmt explicito (alem do fallback do rust-analyzer), para formatar
-- sem depender do LSP estar ativo.
return {
  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        rust = { "rustfmt" },
      },
    },
  },
}
