-- mise (go, gopls...) nao esta no PATH de shells nao-interativos
-- (o activate do mise so roda em shells interativos), entao adiciona
-- os shims aqui para o LSP do Go funcionar tambem no nvim.
vim.env.PATH = (vim.fn.expand("~/.local/share/mise/shims") .. ":" .. vim.env.PATH)

-- Leitura confortavel para .md e codigo simples. LSP desativado por
-- escolha (sem extras de lang/* no lazyvim.json).
vim.opt.wrap = true
vim.opt.linebreak = true
vim.opt.scrolloff = 8
vim.opt.cursorline = true
vim.opt.tabstop = 2
vim.opt.shiftwidth = 2
vim.opt.expandtab = true

-- Desativa o harper-ls (corretor de gramatica ruidoso).
vim.lsp.enable("harper_ls", false)

-- .md editado pelo opencode (no browser) recarrega sozinho.
vim.o.autoread = true
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter" }, {
  command = "checktime",
})

-- Spell em codigo: so comentarios e strings (via @spell acima).
-- Documentacao (.md, .typ, .txt, gitcommit) ja tem spell pelo autocmd
-- do LazyVim (wrap_spell).
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "go", "rust" },
  callback = function()
    vim.opt_local.spell = true
    vim.opt_local.spelllang = { "en" }
  end,
})
