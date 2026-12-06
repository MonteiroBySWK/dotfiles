-- gopls ja esta no PATH via mise (shims). Desliga o mason para ele,
-- assim o LSP sobe imediatamente, sem esperar a instalacao dos
-- formatadores (gofumpt, goimports) que o extra do LazyVim pede.
return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        gopls = { mason = false },
      },
    },
  },
}
