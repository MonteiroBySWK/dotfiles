-- gopls nao sobe sozinho neste setup (mason em background); este
-- autocmd garante o LSP em todo .go.
vim.api.nvim_create_autocmd("FileType", {
  pattern = "go",
  callback = function(args)
    vim.lsp.start(vim.lsp.config.gopls, { bufnr = args.buf })
  end,
})

-- harper_ls spamma "Settings must be an object" e nao usamos corretor
-- de gramatica no editor.
vim.lsp.enable("harper_ls", false)
