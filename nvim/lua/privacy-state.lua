return {
  focused_win = vim.api.nvim_get_current_win(),
  foreground = vim.api.nvim_get_current_buf(),
  switching = false,
  deleted = {},
}
