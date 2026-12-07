-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

-- Outline dos headings do .md (Snacks Treesitter).
vim.keymap.set("n", "<leader>ss", function()
  Snacks.picker.treesitter({ filter = { markdown = true } })
end, { desc = "Symbols (headings do .md)" })
