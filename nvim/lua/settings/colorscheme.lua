require("kanagawa").setup({
  theme = "wave",
  colors = {
    theme = { all = { ui = { bg = "none", bg_gutter = "none" } } },
  },
  overrides = function(colors)
    local theme = colors.theme
    return {
      NormalFloat = { bg = "none" },
      FloatBorder = { bg = "none" },
      FloatTitle = { bg = "none" },

      -- Keep these plugin windows dark even when ordinary floats are transparent.
      NormalDark = { fg = theme.ui.fg_dim, bg = theme.ui.bg_m3 },
      LazyNormal = { link = "NormalDark" },
      MasonNormal = { link = "NormalDark" },
      FzfLuaNormal = { link = "NormalDark" },
    }
  end,
})

vim.cmd("colorscheme kanagawa")
