-- harper-ls (corretor de gramatica) spamma "Settings must be an object"
-- e nao usamos corretor no editor.
return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        harper_ls = { enabled = false },
      },
    },
  },
}
