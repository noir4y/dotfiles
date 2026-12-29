require("lualine").setup({
  options = {
    theme = "onedark",
    globalstatus = false,
  },
  tabline = {
    lualine_a = { { "buffers", mode = 4, show_filename_only = false } },
    lualine_z = { { "tabs", padding = { left = 1 }, symbols = { modified = "+" } } },
  },
})
