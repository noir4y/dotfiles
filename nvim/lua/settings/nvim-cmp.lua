local cmp = require("cmp")
local feedkeys = require("cmp.utils.feedkeys")
local map = cmp.mapping

local function restore_input()
  -- A confirmed snippet queues its placeholder selection during the edit.
  feedkeys.call("", "n", vim.fn.inputrestore)
end

local function ordered(action, hidden)
  return function(fallback)
    if not cmp.visible() then
      return (hidden or action)(fallback)
    end

    -- cmp schedules the previous preview's release and appends the next edit after typeahead.
    vim.wait(0)
    if vim.fn.getchar(1) == 0 or vim.fn.inputsave() ~= 0 then
      return action(fallback)
    end

    local ok, err = pcall(function()
      action(fallback)
      feedkeys.call("", "n", restore_input)
    end)
    if not ok then
      vim.fn.inputrestore()
      error(err, 0)
    end
  end
end

cmp.setup({
  mapping = map.preset.insert({
    ["<Tab>"] = ordered(map.select_next_item()),
    ["<S-Tab>"] = ordered(map.select_prev_item()),
    ["<Down>"] = ordered(map.select_next_item()),
    ["<Up>"] = ordered(map.select_prev_item()),
    ["<C-n>"] = ordered(map.select_next_item(), map.complete()),
    ["<C-p>"] = ordered(map.select_prev_item(), map.complete()),
    ["<C-d>"] = map.scroll_docs(-4),
    ["<C-f>"] = map.scroll_docs(4),
    ["<C-a>"] = map.complete(),
    ["<C-e>"] = ordered(map.abort()),
    ["<C-y>"] = ordered(map.confirm({ select = false })),
    ["<CR>"] = function(fallback)
      local active = cmp.get_active_entry()
      cmp.close()
      if not active then
        fallback()
      end
    end,
  }),

  sources = cmp.config.sources({
    { name = "nvim_lsp", keyword_length = 2, max_item_count = 10 },
    { name = "buffer", keyword_length = 2, max_item_count = 10 },
    { name = "calc", keyword_length = 2, max_item_count = 10 },
  }),
})

cmp.setup.cmdline({ "/", "?" }, {
  mapping = map.preset.cmdline(),
  sources = { { name = "buffer" } },
})

cmp.setup.cmdline(":", {
  mapping = map.preset.cmdline(),
  sources = cmp.config.sources({
    { name = "path" },
  }, {
    { name = "cmdline", keyword_length = 2 },
  }),
})
